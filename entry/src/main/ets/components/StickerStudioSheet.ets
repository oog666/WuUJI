import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { Motion } from '../common/Motion';
import { StickerProcessResult } from '../common/Types';
import { StickerStyleConfig, StickerCropRect, StickerTemplate, STICKER_TEMPLATES, STICKER_COLORS,
  defaultStickerStyle, decodeStickerStyle, encodeStickerStyle, fitRect, normalizeCropRect, toDisplay, toSource
} from '../common/StickerStyleRules';
import { StickerPipelineService as Pipeline } from '../services/StickerPipelineService';

@Component
export struct StickerStudioSheet {
  @StorageProp('themeRev') themeRev: number = 0;
  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }
  @StorageProp('safeBottomVp') bottom: number = 0;
  @Prop sourcePath: string = '';
  @Prop initialUri: string = '';
  @Prop initialStyle: string = '';
  @Prop legacy: boolean = false;
  onCancel: () => void = () => {};
  onUse: (result: StickerProcessResult) => void = () => {};
  @State style: StickerStyleConfig = defaultStickerStyle();
  @State crop: StickerCropRect = normalizeCropRect();
  @State cropping: boolean = false;
  @State imageW: number = 0;
  @State imageH: number = 0;
  @State panelW: number = 0;
  @State panelH: number = 0;
  @State preview: string = '';
  @State rendered: string = '';
  @State busy: boolean = false;
  @State notice: string = '';
  private start: StickerCropRect = normalizeCropRect();
  private pending?: StickerProcessResult;
  private closed: boolean = false;

  aboutToAppear(): void {
    this.style = decodeStickerStyle(this.initialStyle);
    this.crop = this.legacy ? normalizeCropRect() : this.style.cropRect;
    this.preview = this.initialUri || 'file://' + this.sourcePath;
  }

  aboutToDisappear(): void {
    this.dispose();
  }

  private dispose(): void {
    this.closed = true;
    Pipeline.discardStagedFiles([this.pending?.stagedStickerPath ?? '']);
    this.pending = undefined;
  }

  private cancel(): void {
    this.dispose();
    this.onCancel();
  }

  private config(): StickerStyleConfig {
    return { templateId: this.style.templateId, borderWidth: this.style.borderWidth,
      borderColor: this.style.borderColor, angleDeg: this.style.angleDeg, seed: this.style.seed, cropRect: this.crop };
  }

  private ready(): boolean {
    return !this.busy && !this.cropping && this.rendered === encodeStickerStyle(this.config());
  }

  private async render(): Promise<void> {
    if (this.busy || this.closed) return;
    this.busy = true;
    this.notice = '';
    try {
      const ctx = this.getUIContext().getHostContext();
      if (!ctx) throw new Error('页面已关闭');
      const result = await Pipeline.renderFromSourceToStage(ctx, this.sourcePath, this.config(), this.legacy);
      if (this.closed) {
        Pipeline.discardStagedFiles([result.stagedStickerPath ?? '']);
        return;
      }
      Pipeline.discardStagedFiles([this.pending?.stagedStickerPath ?? '']);
      this.pending = result;
      this.preview = 'file://' + result.stagedStickerPath;
      this.rendered = result.styleJson ?? '';
      this.notice = result.message;
      this.cropping = false;
    } catch {
      if (!this.closed) this.notice = '生成失败，请重试或重新选图';
    } finally {
      if (!this.closed) this.busy = false;
    }
  }

  private fit(): StickerCropRect {
    return fitRect(this.panelW, this.panelH, this.imageW, this.imageH);
  }

  private drag(corner: number, event: GestureEvent): void {
    const fit = this.fit();
    const b = this.start;
    if (fit.w <= 0 || fit.h <= 0) return;
    const left = corner === 0 || corner === 2;
    const top = corner < 2;
    const p = toDisplay({ x: b.x + (left ? 0 : b.w), y: b.y + (top ? 0 : b.h) }, fit);
    const next = toSource({ x: p.x + event.offsetX, y: p.y + event.offsetY }, fit);
    if (corner < 0) {
      this.crop = normalizeCropRect({ x: b.x + event.offsetX / fit.w, y: b.y + event.offsetY / fit.h, w: b.w, h: b.h });
      return;
    }
    const x = left ? Math.min(next.x, b.x + b.w - 0.2) : b.x;
    const y = top ? Math.min(next.y, b.y + b.h - 0.2) : b.y;
    this.crop = normalizeCropRect({ x: x, y: y, w: (left ? b.x + b.w : next.x) - x,
      h: (top ? b.y + b.h : next.y) - y });
  }

  @Builder
  CropOverlay() {
    Row().width(this.fit().w * this.crop.w).height(this.fit().h * this.crop.h)
      .position(toDisplay(this.crop, this.fit()))
      .backgroundColor(this.colors().GLASS_BG).border({ width: 2, color: this.colors().PRIMARY })
      .shadow({ radius: 4, color: this.colors().SHADOW_COLOR })
      .gesture(PanGesture({ distance: 1 })
        .onActionStart(() => { this.start = this.crop; })
        .onActionUpdate((e: GestureEvent) => this.drag(-1, e)))
    ForEach([0, 1, 2, 3], (corner: number) => {
      Row().width(20).height(20).borderRadius(10)
        .backgroundColor(this.colors().PRIMARY).border({ width: 2, color: this.colors().ON_PRIMARY })
        .position({ x: this.fit().x + this.fit().w * (this.crop.x + (corner % 2) * this.crop.w) - 10,
          y: this.fit().y + this.fit().h * (this.crop.y + (corner < 2 ? 0 : this.crop.h)) - 10 })
        .responseRegion({ x: -8, y: -8, width: 36, height: 36 })
        .gesture(PanGesture({ distance: 1 })
          .onActionStart(() => { this.start = this.crop; })
          .onActionUpdate((e: GestureEvent) => this.drag(corner, e)))
    }, (corner: number): string => corner + '_' + this.themeRev)
  }

  @Builder
  Controls() {
    Column({ space: 12 }) {
      Scroll() {
        Row({ space: 8 }) {
          ForEach(STICKER_TEMPLATES, (t: StickerTemplate) => {
            Column({ space: 6 }) {
              Row().width(34).height(20).borderRadius(5).backgroundColor(t.color)
                .border({ color: this.colors().CARD_STROKE, width: 1 })
                .rotate({ angle: -6 })
              Text(t.label).fontSize(13).fontColor(this.colors().TEXT_MAIN)
            }.width(90).height(68).borderRadius(12).justifyContent(FlexAlign.Center)
            .backgroundColor(t.id === this.style.templateId ? this.colors().PRIMARY_SOFT : this.colors().CARD_BG)
            .border({ width: t.id === this.style.templateId ? 2 : 1,
              color: t.id === this.style.templateId ? this.colors().PRIMARY : this.colors().CARD_STROKE })
            .onClick(() => {
              this.style.templateId = t.id;
              this.style.borderColor = t.color;
            })
          }, (t: StickerTemplate): string => t.id + '_' + this.style.templateId + '_' + this.themeRev)
        }
      }.scrollable(ScrollDirection.Horizontal).width('100%').scrollBar(BarState.Off)
      Row() {
        Text('描边 ' + this.style.borderWidth + ' px').fontColor(this.colors().TEXT_MAIN).fontSize(14).width(88)
        Slider({ value: this.style.borderWidth, min: 0, max: 24, step: 1 }).layoutWeight(1)
          .selectedColor(this.colors().PRIMARY).trackColor(this.colors().CARD_STROKE)
          .onChange((value: number) => { this.style.borderWidth = Math.round(value); })
      }.width('100%')
      Row() {
        ForEach(STICKER_COLORS, (color: string) => {
          Row().width(28).height(28).borderRadius(14).backgroundColor(color)
            .border({ width: this.style.borderColor === color ? 3 : 1,
              color: this.style.borderColor === color ? this.colors().PRIMARY_DEEP : this.colors().CARD_STROKE })
            .onClick(() => { this.style.borderColor = color; })
        }, (color: string): string => color + this.style.borderColor + this.themeRev)
      }.width('100%').justifyContent(FlexAlign.SpaceBetween)
      Row() {
        Text('倾角 ' + this.style.angleDeg + '°').fontColor(this.colors().TEXT_MAIN).fontSize(14).width(78)
        Slider({ value: this.style.angleDeg, min: -12, max: 12, step: 1 }).layoutWeight(1)
          .selectedColor(this.colors().PRIMARY).trackColor(this.colors().CARD_STROKE)
          .onChange((value: number) => { this.style.angleDeg = Math.round(value); })
        Button('回正').fontSize(13).backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => { this.style.angleDeg = 0; })
      }.width('100%')
      if (this.legacy) {
        Text('旧版贴纸，重选图片可重新裁剪').fontSize(13).fontColor(this.colors().TEXT_SUB)
      } else {
        Row({ space: 8 }) {
          Button(this.cropping ? '返回预览' : '手动裁剪').backgroundColor(this.colors().CHIP_BG)
            .fontColor(this.colors().TEXT_MAIN).fontSize(14).onClick(() => { this.cropping = !this.cropping; })
          Button('重置裁剪').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN).fontSize(14)
            .onClick(() => { this.crop = normalizeCropRect(); this.cropping = true; })
        }
      }
    }.width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor(this.colors().SCRIM).onClick(() => this.cancel())
      Column({ space: 10 }) {
        Row() {
          Text('贴纸工坊').fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
          Blank()
          Button('取消').fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().CHIP_BG)
            .onClick(() => this.cancel())
        }.width('100%')
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.cropping) {
            Image('file://' + this.sourcePath).width('100%').height('100%').objectFit(ImageFit.Contain)
              .onComplete((event) => {
                if (event && event.width > 0 && event.height > 0) {
                  this.imageW = event.width;
                  this.imageH = event.height;
                }
              })
            if (this.imageW && this.imageH && this.panelW && this.panelH) {
              this.CropOverlay()
            }
          } else {
            Image(this.preview).width('100%').height('100%').objectFit(ImageFit.Contain)
          }
          if (this.busy) {
            LoadingProgress().width(42).height(42).color(this.colors().PRIMARY)
              .position({ x: '50%', y: '50%' }).translate({ x: -21, y: -21 })
          }
        }.width('100%').enabled(!this.busy)
        .onAreaChange((_old: Area, area: Area) => {
          this.panelW = Number(area.width);
          this.panelH = Number(area.height);
        })
        .layoutWeight(1).margin({ top: 10, bottom: 10 })
        .backgroundColor(this.colors().GRID_DOT).borderRadius(14)
        Text(this.busy ? '正在制作贴纸…' : (this.cropping ? '拖动四角调整范围，拖动框内移动' :
          (this.ready() ? this.notice : (this.notice.startsWith('生成失败') ? this.notice : '调整后请先应用效果，再确认使用'))))
          .fontSize(12).fontColor(this.colors().TEXT_SUB)
        Scroll() {
          this.Controls()
        }.width('100%').constraintSize({ maxHeight: '40%' }).enabled(!this.busy)
        Row({ space: 10 }) {
          Button(this.legacy ? '应用效果' : '重新抠图 / 应用效果').layoutWeight(1.3).fontSize(14)
            .backgroundColor(this.colors().PRIMARY_SOFT).fontColor(this.colors().PRIMARY_DEEP)
            .enabled(!this.busy).onClick(() => { this.render(); })
          Button('使用此贴纸').layoutWeight(1).fontSize(14)
            .backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
            .enabled(this.ready()).onClick(() => {
              if (this.pending && this.ready()) {
                const result = this.pending;
                this.pending = undefined;
                this.closed = true;
                this.onUse(result);
              }
            })
        }.width('100%')
      }.width('100%').height('92%').constraintSize({ maxWidth: 560, maxHeight: 820 })
      .padding({ left: 18, right: 18, top: 16, bottom: this.bottom + 14 })
      .backgroundColor(this.colors().PAGE_BG).borderRadius({ topLeft: 24, topRight: 24 })
      .transition(Motion.sheetTransition(false))
    }.width('100%').height('100%').zIndex(60)
  }
}
