import { PrivacyLockPrefsService } from '../services/PrivacyLockPrefsService';
import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';
import { Context } from '@kit.AbilityKit';
import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { BoxSummary, RouteParams } from '../common/Types';
import { Motion } from '../common/Motion';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { StickerPoint, StickerCropRect } from '../common/StickerStyleRules';
import { computeImageFitRect, transformFit, hasValidPin, mapNormalizedToScreen,
  screenToMapNormalized, resolvePinOffsets, clampZoom } from '../common/SpaceMapRules';
import { SpotBoxRepository as Repo } from '../data/SpotBoxRepository';
import { SpaceMapService } from '../services/SpaceMapService';

interface ScreenPin {
  box: BoxSummary;
  point: StickerPoint;
  index: number;
}

@Entry
@Component
struct SpaceMapPage {
  @StorageProp('themeRev') themeRev: number = 0;
  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }
  @StorageProp('safeTopVp') top: number = 0;
  @StorageProp('safeBottomVp') bottom: number = 0;
  private ctx?: Context;
  private spaceLocked: boolean = false;
  private spaceId: string = '';
  private alive: boolean = true;
  private seq: number = 0;
  private focus: string = '';
  private startZ: number = 1;
  private startX: number = 0;
  private startY: number = 0;
  @State title: string = '';
  @State boxes: BoxSummary[] = [];
  @State uri: string = '';
  @State selected: string = '';
  @State notice: string = '';
  @State busy: boolean = false;
  @State w: number = 0;
  @State h: number = 0;
  @State iw: number = 0;
  @State ih: number = 0;
  @State zoom: number = 1;
  @State dx: number = 0;
  @State dy: number = 0;
  @State pulse: number = 1;
  @State dragging: string = '';
  @State dragX: number = 0;
  @State dragY: number = 0;

  aboutToAppear(): void {
    this.ctx = this.getUIContext().getHostContext();
    const params = this.getUIContext().getRouter().getParams() as RouteParams;
    this.spaceId = params?.spaceId ?? '';
    this.focus = params?.focusBoxId ?? '';
    this.selected = this.focus;
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.seq++;
  }

  onPageShow(): void {
    if (!this.busy) this.load();
  }

  private async load(): Promise<void> {
    if (!this.ctx) return;
    const seq = ++this.seq;
    try {
      const space = await Repo.getSpaceWithBoxes(this.ctx, this.spaceId);
      if (!this.alive || seq !== this.seq) return;
      if (!space) {
        this.boxes = [];
        this.uri = '';
        this.notice = '收纳处已不存在';
        return;
      }
      this.spaceLocked = space.isLocked === 1;
      const next = space.mapImagePath ? 'file://' + this.ctx.filesDir + '/' + space.mapImagePath : '';
      if (next !== this.uri) {
        this.iw = 0;
        this.ih = 0;
        this.setZoom(1);
        this.uri = next;
      }
      this.title = space.name;
      this.boxes = space.boxes;
      if (!this.active()) this.selected = '';
    } catch {
      this.notice = '地图读取失败，请返回后重试';
    }
  }

  private active(): BoxSummary | undefined {
    return this.boxes.find((b: BoxSummary) => b.id === this.selected);
  }

  private async changeMap(clear: boolean, camera: boolean = false): Promise<void> {
    if (!this.ctx || this.busy) return;
    this.busy = true;
    this.notice = '';
    try {
      if (clear) {
        const answer = await this.getUIContext().getPromptAction().showDialog({
          title: '清除实景地图？', message: '将同时清除本收纳处的全部图钉，收纳盒与物品会保留。',
          buttons: [{ text: '取消', color: this.colors().TEXT_SUB }, { text: '清除', color: this.colors().BRICK }]
        });
        if (answer.index !== 1 || !this.alive) return;
        await SpaceMapService.clear(this.ctx, this.spaceId);
        this.selected = '';
      } else {
        await SpaceMapService.replace(this.ctx, this.spaceId, camera, () => this.alive);
      }
      if (this.alive) await this.load();
    } catch {
      if (this.alive) this.notice = '地图未更新，请重试';
    } finally {
      if (this.alive) this.busy = false;
    }
  }

  private fit(): StickerCropRect {
    return transformFit(computeImageFitRect(this.w, this.h, this.iw, this.ih), this.zoom, this.dx, this.dy);
  }

  private pan(x: number, y: number): void {
    const fit = computeImageFitRect(this.w, this.h, this.iw, this.ih);
    const mx = Math.max(0, (fit.w * this.zoom - this.w) / 2);
    const my = Math.max(0, (fit.h * this.zoom - this.h) / 2);
    this.dx = Math.max(-mx, Math.min(mx, x));
    this.dy = Math.max(-my, Math.min(my, y));
  }

  private setZoom(value: number): void {
    const next = clampZoom(value);
    const factor = next / this.zoom;
    this.zoom = next;
    this.pan(this.dx * factor, this.dy * factor);
  }

  private highlight(): void {
    if (!this.focus || !this.iw || !this.w || !this.active()) return;
    this.focus = '';
    if (Motion.reduced()) return;
    this.getUIContext().animateTo({ duration: 400, iterations: 4, playMode: PlayMode.Alternate,
      onFinish: () => { if (this.alive) this.pulse = 1; } }, () => { this.pulse = 1.35; });
  }

  private choose(b: BoxSummary): void {
    this.selected = b.id;
    this.notice = '';
    if (hasValidPin(b.mapX, b.mapY)) {
      const fit = this.fit();
      this.pan((0.5 - (b.mapX ?? 0)) * fit.w, (0.5 - (b.mapY ?? 0)) * fit.h);
    }
  }

  private pins(): ScreenPin[] {
    const fit = this.fit();
    if (fit.w <= 0 || fit.h <= 0) return [];
    const pins: ScreenPin[] = [];
    this.boxes.forEach((box: BoxSummary, i: number) => {
      if (hasValidPin(box.mapX, box.mapY)) {
        const p = mapNormalizedToScreen(box.mapX ?? 0, box.mapY ?? 0, fit);
        pins.push({ box: box, index: i + 1, point: p });
      }
    });
    const positions = resolvePinOffsets(pins.map((p: ScreenPin) => p.point), 34);
    pins.forEach((pin: ScreenPin, i: number) => { pin.point = positions[i]; });
    return pins;
  }

  private async savePin(id: string, x: number, y: number): Promise<void> {
    if (!this.ctx || this.busy) return;
    this.busy = true;
    this.notice = '';
    try {
      if (x === -1 && y === -1) {
        await Repo.clearBoxMapPin(this.ctx, this.spaceId, id);
      } else {
        await Repo.updateBoxMapPin(this.ctx, this.spaceId, id, x, y);
      }
      DataChangeSignal.markBoxSaved();
      if (this.alive) await this.load();
    } catch {
      if (this.alive) this.notice = '保存位置失败，请重试';
    } finally {
      if (this.alive) this.busy = false;
    }
  }

  private place(x: number, y: number): void {
    const b = this.active();
    if (!b || hasValidPin(b.mapX, b.mapY)) return;
    const hit = screenToMapNormalized(x, y, this.fit());
    if (hit.inside) this.savePin(b.id, hit.x, hit.y);
    else this.notice = '请点在照片内';
  }

  private finishDrag(box: BoxSummary, event: GestureEvent): void {
    this.dragging = '';
    const fit = this.fit();
    // Move relative to the true pin, never persist the collision-avoidance offset.
    const p = mapNormalizedToScreen(box.mapX ?? 0, box.mapY ?? 0, fit);
    const hit = screenToMapNormalized(p.x + event.offsetX, p.y + event.offsetY, fit);
    this.savePin(box.id, hit.x, hit.y);
  }

  private async openBox(): Promise<void> {
    const b = this.active();
    if (!b) return;
    const keys: string[] = [];
    if (this.spaceLocked && !PrivacyLockPrefsService.unlocked('space:' + b.spaceId)) keys.push('space:' + b.spaceId);
    if (b.isLocked === 1 && !PrivacyLockPrefsService.unlocked('box:' + b.id)) keys.push('box:' + b.id);
    if (keys.length > 0 && !await PrivacyLockPrefsService.verify(this.ctx, '解锁收纳盒', keys)) {
      this.notice = '未通过验证，请重试';
      return;
    }
    try {
      if (b.isLocked === 1) AppStorage.setOrCreate('privateRoute', true);
      const params: RouteParams = { boxId: b.id };
      await this.getUIContext().getRouter().pushUrl({ url: 'pages/BoxDetailPage', params: params });
    } catch {
      this.notice = '无法打开收纳盒';
    }
  }

  @Builder
  Scene() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() {
        Image(this.uri).width('100%').height('100%').objectFit(ImageFit.Contain)
          .scale({ x: this.zoom, y: this.zoom }).translate({ x: this.dx, y: this.dy })
          .onComplete((e) => {
            if (e && e.width > 0 && e.height > 0) {
              this.iw = e.width;
              this.ih = e.height;
              this.highlight();
            }
          }).onError(() => { this.notice = '图片无法读取，请更换实景图'; })
      }.width('100%').height('100%')
      .onClick((e: ClickEvent) => this.place(e.x, e.y))
      .gesture(GestureGroup(GestureMode.Parallel,
        PinchGesture().onActionStart(() => { this.startZ = this.zoom; })
          .onActionUpdate((e: GestureEvent) => this.setZoom(this.startZ * e.scale)),
        PanGesture().onActionStart(() => { this.startX = this.dx; this.startY = this.dy; })
          .onActionUpdate((e: GestureEvent) => this.pan(this.startX + e.offsetX, this.startY + e.offsetY))
      ))
      ForEach(this.pins(), (pin: ScreenPin) => {
        Text(String(pin.index)).fontSize(13).fontWeight(FontWeight.Bold).textAlign(TextAlign.Center)
          .width(32).height(32).borderRadius(16).fontColor(this.selected === pin.box.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
          .backgroundColor(this.selected === pin.box.id ? this.colors().PRIMARY : this.colors().CARD_BG)
          .border({ width: 2, color: this.selected === pin.box.id ? this.colors().CARD_BG : this.colors().PRIMARY })
          .shadow({ radius: 5, color: this.colors().SHADOW_COLOR, offsetY: 2 })
          .scale({ x: this.selected === pin.box.id ? this.pulse : 1, y: this.selected === pin.box.id ? this.pulse : 1 })
          .position({ x: pin.point.x - 16, y: pin.point.y - 16 })
          .translate({ x: this.dragging === pin.box.id ? this.dragX : 0, y: this.dragging === pin.box.id ? this.dragY : 0 })
          .zIndex(this.selected === pin.box.id ? 2 : 1)
          .onClick(() => { this.selected = pin.box.id; this.notice = ''; })
          .gesture(PanGesture({ distance: 2 }).onActionStart(() => {
            this.dragX = 0;
            this.dragY = 0;
            this.selected = pin.box.id;
            this.dragging = pin.box.id;
          }).onActionUpdate((e: GestureEvent) => {
            this.dragX = e.offsetX;
            this.dragY = e.offsetY;
          }).onActionEnd((e: GestureEvent) => this.finishDrag(pin.box, e))
            .onActionCancel(() => { this.dragging = ''; }))
      }, (p: ScreenPin): string => p.box.id + '_' + p.index + '_' + p.point.x + '_' + p.point.y + '_' +
        p.box.mapX + '_' + p.box.mapY + '_' + this.themeRev)
    }.width('100%').layoutWeight(1).backgroundColor(this.colors().SURFACE_TRAY).borderRadius(16).clip(true)
    .onAreaChange((_old: Area, area: Area) => {
      this.w = Number(area.width);
      this.h = Number(area.height);
      this.pan(this.dx, this.dy);
      this.highlight();
    })
  }

  @Builder
  Summary() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text((this.active()?.codeLabel ?? '') + ' · ' + (this.active()?.name ?? ''))
          .fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN).layoutWeight(1).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text((this.active()?.itemCount ?? 0) + ' 件').fontColor(this.colors().TEXT_SUB).fontSize(13)
        if ((this.active()?.alertCount ?? 0) > 0) {
          Text(this.active()?.alertCount + ' 临期').fontSize(12).fontColor(this.colors().BRICK)
            .backgroundColor(this.colors().BRICK_SOFT).padding(5).borderRadius(8)
        }
      }.width('100%')
      Row({ space: 8 }) {
        if (hasValidPin(this.active()?.mapX, this.active()?.mapY)) {
          Button('清除位置').fontSize(13).backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().BRICK)
            .onClick(() => { this.savePin(this.selected, -1, -1); })
        } else {
          Text('点击照片打点').fontSize(13).fontColor(this.colors().TEXT_SUB)
        }
        Blank()
        Button('打开收纳盒').fontSize(13).backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
          .onClick(() => { this.openBox(); })
      }.width('100%')
    }.width('100%').backgroundColor(this.colors().CARD_BG).padding(12).borderRadius(14)
  }

  @StorageProp('privacyCovered') privacyCovered: boolean = false;

  onBackPress(): boolean {
    return this.privacyCovered;
  }

  build() {
    Stack() {
      this.pageBody()
      if (this.privacyCovered) {
        PrivacyLockOverlay()
      }
    }.width('100%').height('100%')
  }

  @Builder
  private pageBody() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Button('返回').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => this.getUIContext().getRouter().back())
        Text(this.title + ' · 实景地图').fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.busy) {
          LoadingProgress().width(24).height(24).color(this.colors().PRIMARY)
        }
      }.width('100%')
      Row({ space: 8 }) {
        Button(this.uri ? '更换照片' : '相册上传').fontSize(14).backgroundColor(this.colors().PRIMARY)
          .fontColor(this.colors().ON_PRIMARY).onClick(() => { this.changeMap(false); })
        Button('拍照').fontSize(14).backgroundColor(this.colors().CHIP_BG)
          .fontColor(this.colors().TEXT_MAIN).onClick(() => { this.changeMap(false, true); })
        Blank()
        if (this.uri) {
          Button('清除地图').fontSize(13).backgroundColor(this.colors().BRICK_SOFT)
            .fontColor(this.colors().BRICK).onClick(() => { this.changeMap(true); })
        }
      }.width('100%')
      if (this.uri) {
        this.Scene()
        Row({ space: 8 }) {
          Button('−').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
            .onClick(() => this.setZoom(this.zoom - 0.5))
          Button(Math.round(this.zoom * 100) + '%').fontSize(13).backgroundColor(this.colors().PRIMARY_SOFT)
            .fontColor(this.colors().PRIMARY_DEEP).onClick(() => this.setZoom(1))
          Button('＋').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
            .onClick(() => this.setZoom(this.zoom + 0.5))
        }
      } else {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.map')).fontSize(42).fontColor([this.colors().PRIMARY])
          Text('拍下房间或柜体，标记收纳盒的位置').fontColor(this.colors().TEXT_SUB).fontSize(14)
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
        .backgroundColor(this.colors().CARD_BG).borderRadius(16)
      }
      Text(this.notice || (!this.boxes.length ? '请先在收纳处添加收纳盒' :
        (this.uri ? '选择收纳盒后点图标记，拖动图钉可微调' : '上传照片后即可打点')))
        .fontColor(this.notice ? this.colors().BRICK : this.colors().TEXT_SUB).fontSize(13)
      if (this.active() && this.uri) {
        this.Summary()
      }
      Scroll() {
        Column({ space: 6 }) {
          ForEach(this.boxes, (b: BoxSummary, i: number) => {
            Row({ space: 8 }) {
              Text(String(i + 1)).width(28).height(28).borderRadius(14).textAlign(TextAlign.Center)
                .backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY).fontSize(13)
              Text(b.name).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontColor(this.colors().TEXT_MAIN)
              Text(hasValidPin(b.mapX, b.mapY) ? '已打点' : '未打点').fontSize(13)
                .fontColor(hasValidPin(b.mapX, b.mapY) ? this.colors().GREEN : this.colors().TEXT_SUB)
            }.padding(10).width('100%').borderRadius(12)
            .backgroundColor(this.selected === b.id ? this.colors().PRIMARY_SOFT : this.colors().CARD_BG)
            .onClick(() => this.choose(b))
          }, (b: BoxSummary, i: number): string => JSON.stringify(b) + '_' + i + '_' + this.selected + '_' + this.themeRev)
        }.width('100%')
      }.width('100%').constraintSize({ maxHeight: '23%' })
    }.width('100%').height('100%').enabled(!this.busy).backgroundColor(this.colors().PAGE_BG)
    .padding({ left: 16, right: 16, top: this.top + 10, bottom: this.bottom + 10 })
    .visibility(this.privacyCovered ? Visibility.Hidden : Visibility.Visible)
  }
}
