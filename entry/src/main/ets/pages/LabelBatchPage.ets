import { isBoxEffectivelyLocked } from '../common/PrivacyLockRules';
import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';
import { Context } from '@kit.AbilityKit';
import { KeyCode } from '@kit.InputKit';
import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { BoxSummary, SpaceWithBoxes, RouteParams } from '../common/Types';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { DateUtil } from '../common/DateUtil';
import { RouteDispatcher } from '../common/RouteDispatcher';
import { A4GridPresetId, A4GridPreset, A4_GRID_PRESETS, computeA4GridLayout, LabelColorMode,
  LabelTemplateId, getLabelTemplateMeta, A4_WIDTH_PX, A4_HEIGHT_PX } from '../common/LabelLayoutRules';
import { LabelRenderService, LabelTargetData } from '../services/LabelRenderService';
import { LabelOptionsPanel } from '../components/LabelOptionsPanel';

@Entry
@Component
struct LabelBatchPage {
  @StorageProp('themeRev') themeRev: number = 0;
  @StorageProp('safeTopVp') safeTopVp: number = 0;
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;
  @State spaces: Array<SpaceWithBoxes> = [];
  @State boxes: Array<BoxSummary> = [];
  @State spaceId: string = '';
  @State selected: Array<string> = [];
  @State status: string = '正在加载收纳盒…';
  private ctx: Context | undefined = undefined;
  private disposed: boolean = false;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    this.ctx = this.getUIContext().getHostContext();
    const params = this.getUIContext().getRouter().getParams() as RouteParams;
    this.load(params ?? {});
  }

  private async load(params: RouteParams): Promise<void> {
    if (!this.ctx) {
      this.status = '无法获取应用环境';
      return;
    }
    try {
      const snapshot = await SpotBoxRepository.loadHomeSnapshot(this.ctx);
      if (this.disposed) {
        return;
      }
      this.spaces = snapshot.spaces.filter((s: SpaceWithBoxes) => s.isLocked !== 1);
      this.boxes = snapshot.allBoxes.filter((b: BoxSummary) => !isBoxEffectivelyLocked(b, snapshot.spaces));
      const initial = params.initialBatchSpaceId ?? params.spaceId ?? '';
      this.spaceId = this.spaces.some((s: SpaceWithBoxes): boolean => s.id === initial) ? initial : '';
      this.status = this.boxes.length ? '' : '暂无收纳盒，请先添加收纳盒';
      this.templateId = getLabelTemplateMeta(params.initialLabelTemplate ?? '').id;
      this.selectVisible();
    } catch {
      this.status = '收纳盒加载失败，请返回重试';
    }
  }

  private toggle(id: string): void {
    this.selected = this.selected.includes(id) ? this.selected.filter((v: string): boolean => v !== id) :
      this.selected.concat([id]);
    this.invalidate();
  }

  @Builder
  SpacePicker() {
    Scroll() {
      Row({ space: 6 }) {
        Button('全部').fontSize(13).height(36)
          .backgroundColor(!this.spaceId ? this.colors().PRIMARY : this.colors().INPUT_BG)
          .fontColor(!this.spaceId ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
          .onClick(() => this.filterSpace(''))
        ForEach(this.spaces, (space: SpaceWithBoxes) => {
          Button(space.name).height(36).fontSize(13).constraintSize({ maxWidth: 190 })
            .backgroundColor(this.spaceId === space.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
            .fontColor(this.spaceId === space.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
            .onClick(() => this.filterSpace(space.id))
        }, (s: SpaceWithBoxes): string => JSON.stringify([this.themeRev, s.id, s.name, this.spaceId]))
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
  }

  @State templateId: LabelTemplateId = 'classic';
  @State colorMode: LabelColorMode = 'color';
  @State preset: A4GridPresetId = '3x5';
  @State pages: Array<string> = [];
  @State page: number = 0;
  @State busy: boolean = false;
  private seq: number = 0;

  aboutToDisappear(): void {
    this.disposed = true;
    this.seq++;
  }

  private visibleBoxes(): Array<BoxSummary> {
    return this.boxes.filter((b: BoxSummary): boolean => !this.spaceId || b.spaceId === this.spaceId);
  }

  private filterSpace(id: string): void {
    this.spaceId = id;
  }

  private invalidate(): void {
    this.seq++;
    this.pages = [];
    this.page = 0;
    this.status = this.boxes.length ? '' : '暂无收纳盒，请先添加收纳盒';
  }

  private selectVisible(): void {
    this.selected = this.visibleBoxes().map((b: BoxSummary): string => b.id);
    this.invalidate();
  }

  private estimate(): string {
    const layout = computeA4GridLayout(this.preset, this.selected.length);
    return `已选 ${this.selected.length} 盒   ·   每页 ${layout.perPage} 枚   ·   预计 ${layout.pageCount} 页`;
  }

  private async generate(): Promise<void> {
    if (!this.ctx || this.busy || !this.selected.length) {
      return;
    }
    this.invalidate();
    const request = this.seq;
    this.busy = true;
    this.status = '正在生成拼版…';
    try {
      const selectedIds = this.selected.slice();
      const ids = new Set<string>(selectedIds);
      const stickers = await SpotBoxRepository.listBoxesPreviewStickers(this.ctx, selectedIds, 4);
      if (request !== this.seq) {
        return;
      }
      const targets: Array<LabelTargetData> = [];
      for (const box of this.boxes) {
        if (ids.has(box.id)) {
          targets.push({ uri: RouteDispatcher.urlForBox(box.id), badgeText: box.codeLabel, title: box.name,
            subtitle: box.spaceName, accentHex: box.colorTag, footerText: '物迹 扫码透视开箱',
            stickerPaths: stickers.get(box.id) ?? [] });
        }
      }
      const result = await LabelRenderService.renderA4Sheets(this.ctx, targets, this.preset,
        this.templateId, this.colorMode);
      if (request === this.seq) {
        this.pages = result.pagePaths;
        this.status = '拼版已生成，请核对后导出或打印';
      }
    } catch {
      if (request === this.seq) {
        this.status = '拼版失败，请检查可用空间后重试';
      }
    } finally {
      if (!this.disposed) {
        this.busy = false;
      }
    }
  }

  private async output(action: 'pdf' | 'print' | 'png'): Promise<void> {
    if (!this.ctx || this.busy || !this.pages.length) {
      return;
    }
    this.busy = true;
    try {
      if (action === 'png') {
        const result = await LabelRenderService.saveFileToAlbum(this.ctx, this.pages[this.page]);
        this.status = result.startsWith('ERR:') ? '保存失败，请重新授权' : '当页 PNG 已保存到相册';
        return;
      }
      let paths = this.pages.slice();
      if (LabelRenderService.isPdfSupported()) {
        this.status = '正在生成 PDF…';
        const pdf = await LabelRenderService.buildPdfFromPageImages(this.ctx, paths);
        if (this.disposed) {
          return;
        }
        if (!pdf.success) {
          this.status = pdf.message;
          return;
        }
        if (action === 'pdf') {
          const name = 'spotbox_a4_labels_' + DateUtil.formatCompactDate(Date.now()) + '.pdf';
          const result = await LabelRenderService.exportPdfWithPicker(this.ctx, pdf.filePath, name);
          this.status = result.message;
          return;
        }
        paths = [pdf.filePath];
      } else if (action === 'pdf') {
        this.status = '设备不支持 PDF，请使用下方保存当页 PNG';
        return;
      }
      const printed = await LabelRenderService.printFiles(this.ctx, paths);
      this.status = printed.message;
    } catch {
      this.status = '操作失败，请重试';
    } finally {
      if (!this.disposed) {
        this.busy = false;
      }
    }
  }

  @Builder
  BoxPicker() {
    Column({ space: 10 }) {
      this.SpacePicker()
      Row({ space: 8 }) {
        Button('全选').fontSize(13).layoutWeight(1).backgroundColor(this.colors().INPUT_BG)
          .fontColor(this.colors().TEXT_MAIN).onClick(() => {
            this.selected = this.boxes.map((b: BoxSummary): string => b.id);
            this.invalidate();
          })
        Button('仅选当前空间').fontSize(13).layoutWeight(2).backgroundColor(this.colors().PRIMARY_SOFT)
          .fontColor(this.colors().PRIMARY).enabled(this.spaceId.length > 0).onClick(() => this.selectVisible())
        Button('清空').fontSize(13).layoutWeight(1).backgroundColor(this.colors().INPUT_BG)
          .fontColor(this.colors().TEXT_MAIN).onClick(() => {
            this.selected = [];
            this.invalidate();
          })
      }
      List({ space: 5 }) {
        ForEach(this.visibleBoxes(), (box: BoxSummary) => {
          ListItem() {
            Row({ space: 8 }) {
              Text(this.selected.includes(box.id) ? '✓' : '○').fontColor(this.colors().PRIMARY).width(20)
              Text(box.codeLabel + '  ' + box.name).fontSize(14).layoutWeight(1).maxLines(2)
                .fontColor(this.colors().TEXT_MAIN)
              Text(box.spaceName).fontSize(12).fontColor(this.colors().TEXT_SUB)
                .constraintSize({ maxWidth: '30%' }).maxLines(1)
            }.width('100%').padding(10).borderRadius(10)
            .backgroundColor(this.selected.includes(box.id) ? this.colors().PRIMARY_SOFT : this.colors().INPUT_BG)
            .onClick(() => this.toggle(box.id))
          }
        }, (b: BoxSummary): string => JSON.stringify([this.themeRev, b.id, b.codeLabel, b.name,
          b.spaceName, this.selected.includes(b.id)]))
      }.width('100%').constraintSize({ maxHeight: 220 }).nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST
      })
    }.width('100%').padding(12).borderRadius(18).backgroundColor(this.colors().CARD_BG)
  }

  @Builder
  Preview() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Button('上一页').fontSize(13).fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().INPUT_BG)
          .enabled(this.page > 0).onClick(() => { this.page--; })
        Text(`第 ${this.page + 1} / ${this.pages.length} 页`).layoutWeight(1).textAlign(TextAlign.Center)
          .fontColor(this.colors().TEXT_MAIN)
        Button('下一页').fontSize(13).fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().INPUT_BG)
          .enabled(this.page + 1 < this.pages.length).onClick(() => { this.page++; })
      }
      Image('file://' + this.pages[this.page]).width('100%').aspectRatio(A4_WIDTH_PX / A4_HEIGHT_PX)
        .objectFit(ImageFit.Contain)
      if (this.status.length > 0) {
        Text(this.status).fontSize(14).fontColor(this.colors().TEXT_MAIN)
      }
      Row({ space: 8 }) {
        Button('导出 PDF').layoutWeight(1).fontColor(this.colors().PRIMARY).backgroundColor(this.colors().PRIMARY_SOFT)
          .onClick(() => this.output('pdf'))
        Button('系统打印').layoutWeight(1).fontColor(this.colors().ON_PRIMARY).backgroundColor(this.colors().PRIMARY)
          .onClick(() => this.output('print'))
      }
      Row({ space: 10 }) {
        Text('保存当页 PNG').fontColor(this.colors().TEXT_SUB).fontSize(14)
        SaveButton({ icon: SaveIconStyle.FULL_FILLED, text: SaveDescription.SAVE_IMAGE,
          buttonType: ButtonType.Capsule }).height(44).width('58%')
          .backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY).iconColor(this.colors().ON_PRIMARY)
          .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
            if (result === SaveButtonOnClickResult.SUCCESS) {
              this.output('png');
            }
          })
      }
    }.width('100%').padding(12).borderRadius(18).backgroundColor(this.colors().CARD_BG).enabled(!this.busy)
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
    Column() {
      Row({ space: 12 }) {
        Button('返回').fontSize(14).backgroundColor(this.colors().INPUT_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => this.getUIContext().getRouter().back())
        Text('A4 拼版打印').fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
      }.width('100%').padding(16).constraintSize({ maxWidth: 760 })
      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 12 }) {
            this.BoxPicker()
            Row({ space: 6 }) {
              ForEach(A4_GRID_PRESETS, (preset: A4GridPreset) => {
                Button(preset.cols + ' × ' + preset.rows).layoutWeight(1).height(38).fontSize(15)
                  .backgroundColor(this.preset === preset.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
                  .fontColor(this.preset === preset.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
                  .onClick(() => {
                    this.preset = preset.id;
                    this.invalidate();
                  })
              }, (p: A4GridPreset): string => `${this.themeRev}_${p.id}_${this.preset}`)
            }
            LabelOptionsPanel({
              templateId: this.templateId, colorMode: this.colorMode,
              onTemplate: (id: LabelTemplateId) => {
                this.templateId = id;
                this.invalidate();
              },
              onColor: (mode: LabelColorMode) => {
                this.colorMode = mode;
                this.invalidate();
              }
            })
            Text(this.estimate()).fontColor(this.colors().TEXT_SUB).fontSize(14)
            Button('生成拼版预览').width('100%').height(46).fontColor(this.colors().ON_PRIMARY)
              .backgroundColor(this.colors().PRIMARY).enabled(this.selected.length > 0).onClick(() => this.generate())
          }.enabled(!this.busy)
          if (this.status.length > 0 && !this.pages.length) {
            Text(this.status).fontSize(14).fontColor(this.colors().TEXT_MAIN)
          }
          if (this.pages.length > 0) {
            this.Preview()
          }
        }.width('100%').constraintSize({ maxWidth: 760 }).padding({ left: 16, right: 16, bottom: 24 })
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
    }.width('100%').height('100%').backgroundColor(this.colors().PAGE_BG)
    .padding({ top: this.safeTopVp, bottom: this.safeBottomVp })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .focusable(true).onKeyEvent((event: KeyEvent) => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.getUIContext().getRouter().back();
        return true;
      }
      return false;
    })
    .visibility(this.privacyCovered ? Visibility.Hidden : Visibility.Visible)
  }
}
