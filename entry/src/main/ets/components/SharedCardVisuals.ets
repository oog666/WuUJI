import { IconCatalog } from '../common/IconCatalog';
import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { BoxSummary, CardRect, CardTriggerInfo, CardTriggerSources, ExpiryLevel } from '../common/Types';
import { SharedElementRules } from '../common/SharedElementRules';
import { ExpiryBadge } from './ExpiryBadge';

/**
 * 共享元素卡片视觉组件：
 * - 列表原卡片与长按悬浮预览使用同一套渲染结构与数据，避免出现“另一张预览卡”；
 * - 视觉组件自身不改变布局约束，列表通过外层包装处理占位隐藏与动画；
 * - interactive=false 时关闭指针/手势业务回调，仅保留完全一致的静态视觉内容。
 */

function emptyShadow(): ShadowOptions {
  return { radius: 0, color: AppColors.CLEAR, offsetY: 0 };
}

@Component
export struct StickerCardVisual {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop stickerUri: string = '';
  @Prop itemName: string = '';
  @Prop quantity: number = 1;
  @Prop level: number = ExpiryLevel.NONE;
  @Prop badgeText: string = '长期';
  @Prop tilt: number = 0;
  @Prop hasImage: boolean = false;
  @Prop hovered: boolean = false;
  @Prop pressed: boolean = false;
  @Prop showShadow: boolean = true;
  /** 仅悬浮预览/准备阶段启用同步加载，优先复用已缓存贴纸，避免首帧空白 */
  @Prop syncLoad: boolean = false;
  /** 贴纸图片首帧就绪（加载完成或失败均视为已结算，供交接机制判断） */
  onImageSettled: () => void = () => {};

  private hoverActive(): boolean {
    return this.hovered && !Motion.lite();
  }

  private cardShadow(): ShadowOptions {
    if (!this.showShadow) {
      return emptyShadow();
    }
    if (Motion.lowPerf()) {
      return { radius: this.pressed ? 4 : 6, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 2 };
    }
    const active: boolean = this.hoverActive();
    if (this.pressed) {
      const pressRadius: number = active ? 12 : 8;
      return { radius: pressRadius, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 2 };
    }
    return {
      radius: active ? 18 : 12,
      color: active ? this.colors().SHADOW_COLOR : this.colors().SHADOW_COLOR_SOFT,
      offsetY: active ? 6 : 4
    };
  }

  build() {
    Column() {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(18)
          .backgroundColor(this.colors().SURFACE_SOFT)
        if (this.hasImage) {
          Image(this.stickerUri)
            .width('88%')
            .height('88%')
            .objectFit(ImageFit.Contain)
            .syncLoad(this.syncLoad)
            .onComplete(() => {
              this.onImageSettled();
            })
            .onError(() => {
              this.onImageSettled();
            })
        } else {
          Text('暂无贴纸')
            .fontSize(12)
            .fontColor(this.colors().TEXT_AUX)
        }
        if (this.quantity > 1) {
          Text(`×${this.quantity}`)
            .fontSize(11)
            .fontColor(this.colors().ON_PRIMARY)
            .backgroundColor(this.colors().PRIMARY)
            .borderRadius(999)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .position({ x: 8, y: 8 })
        }
      }
      .width('100%')
      .aspectRatio(1)
      .rotate({ angle: this.tilt })

      Row() {
        Text(this.itemName)
          .fontSize(13)
          .fontColor(this.colors().TEXT_MAIN)
          .fontWeight(FontWeight.Medium)
          .lineHeight(18)
          .textAlign(TextAlign.Center)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .backgroundColor(this.colors().NAME_TAPE_BG)
          .borderRadius(4)
          .constraintSize({ maxWidth: '100%' })
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .margin({ top: 6 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      ExpiryBadge({ level: this.level, labelText: this.badgeText })
        .margin({ top: 6 })
    }
    .width('100%')
    .padding(10)
    .borderRadius(20)
    .backgroundColor(this.hoverActive() ? this.colors().SURFACE_ELEVATED : this.colors().CARD_BG)
    .border({
      width: 1,
      color: this.hoverActive() ? this.colors().PRIMARY_BORDER : this.colors().CARD_STROKE
    })
  }
}

@Component
export struct SpaceSummaryVisual {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop spaceId: string = '';
  @Prop spaceName: string = '';
  @Prop iconKey: string = 'home';
  @Prop accentColor: string = AppColors.PRIMARY;
  @Prop nfcBound: boolean = false;
  @Prop boxCount: number = 0;
  @Prop totalItems: number = 0;
  @Prop alertCount: number = 0;
  @Prop expanded: boolean = false;
  @Prop focused: boolean = false;
  @Prop interactive: boolean = true;
  @Prop showShadow: boolean = true;
  onEdit: () => void = () => {};
  onCreateBox: () => void = () => {};
  onOpenNfc: () => void = () => {};
  onToggle: () => void = () => {};
  onLongPress: (rect: CardRect, trigger: CardTriggerInfo) => void = () => {};
  onRectChange: (rect: CardRect) => void = () => {};
  @State pressed: boolean = false;
  @State hovered: boolean = false;
  private summaryRect: CardRect = { x: 0, y: 0, width: 0, height: 0 };
  private longPressFired: boolean = false;
  private movedFar: boolean = false;
  private touchDownX: number = 0;
  private touchDownY: number = 0;

  private rootId(): string {
    if (this.interactive) {
      return `space_summary_${this.spaceId}`;
    }
    return `shared_space_preview_${this.spaceId}`;
  }

  private touchId(): string {
    if (this.interactive) {
      return `space_summary_touch_${this.spaceId}`;
    }
    return `shared_space_preview_touch_${this.spaceId}`;
  }

  /** 紧凑统计：收纳盒数量与物品数量同行呈现 */
  private summaryText(): string {
    return `${this.boxCount} 盒 · ${this.totalItems} 件`;
  }

  private hoverActive(): boolean {
    return this.interactive && this.hovered && !Motion.lite();
  }

  private buttonHoverEffect(): HoverEffect {
    return this.interactive ? HoverEffect.Highlight : HoverEffect.None;
  }

  private cardShadow(): ShadowOptions {
    if (!this.showShadow) {
      return emptyShadow();
    }
    if (Motion.lowPerf()) {
      return { radius: this.pressed ? 4 : 6, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 2 };
    }
    if (this.pressed) {
      return { radius: 4, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 };
    }
    return {
      radius: this.expanded ? 10 : 6,
      color: this.colors().SHADOW_COLOR_SOFT,
      offsetY: 2
    };
  }

  private applyPressed(next: boolean): void {
    if (!this.interactive || Motion.reduced()) {
      return;
    }
    if (this.pressed !== next) {
      this.pressed = next;
    }
  }

  private currentRect(): CardRect {
    if (this.interactive) {
      try {
        const ui = this.getUIContext();
        const info = ui.getComponentUtils().getRectangleById(this.rootId());
        const x: number = ui.px2vp(info.windowOffset.x);
        const y: number = ui.px2vp(info.windowOffset.y);
        const w: number = ui.px2vp(info.size.width);
        const h: number = ui.px2vp(info.size.height);
        if (w > 0 && h > 0) {
          return { x: x, y: y, width: w, height: h };
        }
      } catch (err) {
        // 退回 onAreaChange 记录的摘要卡片矩形
      }
    }
    if (this.summaryRect.width > 0 && this.summaryRect.height > 0) {
      return this.summaryRect;
    }
    return { x: 0, y: 0, width: 0, height: 0 };
  }

  /** 触摸长按从当前真实挤压比例起浮；右键从正常 1.0 起浮，区分布局矩形与视觉矩形 */
  private buildTrigger(source: string): CardTriggerInfo {
    const layoutRect: CardRect = this.interactive ? this.summaryRect : { x: 0, y: 0, width: 0, height: 0 };
    let layout: CardRect = this.currentRect();
    if ((layout.width <= 0 || layout.height <= 0) && layoutRect.width > 0 && layoutRect.height > 0) {
      layout = layoutRect;
    }
    let scale: number = 1.0;
    if (source === CardTriggerSources.TOUCH_LONG_PRESS) {
      scale = this.pressed ? Motion.cardPressScale() : 1.0;
    }
    return SharedElementRules.buildTriggerInfo(source, layout, scale);
  }

  private triggerLongPress(): void {
    if (!this.interactive || this.longPressFired || this.movedFar) {
      return;
    }
    this.longPressFired = true;
    this.hovered = false;
    Motion.cardLongPressHaptic();
    const rect: CardRect = this.currentRect();
    if (rect.width > 0 && rect.height > 0) {
      this.onLongPress(rect, this.buildTrigger(CardTriggerSources.TOUCH_LONG_PRESS));
    }
  }

  private handleSummaryTouch(event: TouchEvent): void {
    if (!this.interactive) {
      return;
    }
    if (event.type === TouchType.Down) {
      this.longPressFired = false;
      this.movedFar = false;
      if (event.touches.length > 0) {
        this.touchDownX = event.touches[0].x;
        this.touchDownY = event.touches[0].y;
      }
      this.applyPressed(true);
    } else if (event.type === TouchType.Move) {
      if (!this.longPressFired && event.touches.length > 0) {
        const dx: number = event.touches[0].x - this.touchDownX;
        const dy: number = event.touches[0].y - this.touchDownY;
        if (dx * dx + dy * dy > Motion.CARD_LONG_PRESS_MOVE_VP * Motion.CARD_LONG_PRESS_MOVE_VP) {
          this.movedFar = true;
          this.applyPressed(false);
        }
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.applyPressed(false);
      if (event.type === TouchType.Cancel) {
        this.movedFar = false;
      }
    }
  }

  private handleSummaryClick(): void {
    if (!this.interactive) {
      return;
    }
    if (this.longPressFired || this.movedFar) {
      this.longPressFired = false;
      this.movedFar = false;
      return;
    }
    this.onToggle();
  }

  private handleRightClick(): void {
    if (!this.interactive) {
      return;
    }
    this.longPressFired = true;
    this.hovered = false;
    this.applyPressed(false);
    const rect: CardRect = this.currentRect();
    if (rect.width > 0 && rect.height > 0) {
      this.onLongPress(rect, this.buildTrigger(CardTriggerSources.MOUSE_RIGHT));
    }
  }

  build() {
    Row({ space: 6 }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      // 摘要内容区承担按压、长按与右键；右侧按钮为兄弟节点，拥有独立点击区域
      Row({ space: 10 }) {
        Column() {
          SymbolGlyph(IconCatalog.symbol(this.iconKey))
            .fontSize(16)
            .fontColor([this.accentColor])
        }
        .width(32)
        .height(32)
        .borderRadius(10)
        .backgroundColor(this.colors().CHIP_BG)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Column({ space: 3 }) {
          Text(this.spaceName)
            .fontSize(15)
            .lineHeight(20)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
            .textAlign(TextAlign.Start)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .width('100%')
          Row({ space: 6 }) {
            Text(this.summaryText())
              .fontSize(11.5)
              .lineHeight(16)
              .fontColor(this.colors().TEXT_SUB)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (this.alertCount > 0) {
              Text(`${this.alertCount} 临期`)
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().BRICK)
                .backgroundColor(this.colors().BRICK_SOFT)
                .borderRadius(999)
                .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                .flexShrink(0)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .id(this.touchId())
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
      .onTouch((event: TouchEvent) => {
        this.handleSummaryTouch(event);
      })
      .onClick(() => {
        this.handleSummaryClick();
      })
      .onMouse((event: MouseEvent) => {
        if (event.button === MouseButton.Right && event.action === MouseAction.Press) {
          this.handleRightClick();
        }
      })
      .gesture(LongPressGesture({ repeat: false, duration: Motion.cardLongPressMs() })
        .onAction(() => {
          this.triggerLongPress();
        }))

      if (this.nfcBound) {
        Row({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.nfc'))
            .fontSize(12)
            .fontColor([this.colors().GREEN])
          Text('NFC')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().GREEN)
        }
        .height(26)
        .padding({ left: 6, right: 6 })
        .borderRadius(13)
        .backgroundColor(this.colors().GREEN_SOFT)
        .hoverEffect(this.buttonHoverEffect())
        .onClick(() => {
          if (this.interactive) {
            this.onOpenNfc();
          }
        })
      } else {
        Column() {
          SymbolGlyph($r('sys.symbol.nfc'))
            .fontSize(13)
            .fontColor([this.colors().TEXT_AUX])
        }
        .width(26)
        .height(26)
        .borderRadius(8)
        .backgroundColor(this.colors().CHIP_BG)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .hoverEffect(this.buttonHoverEffect())
        .onClick(() => {
          if (this.interactive) {
            this.onOpenNfc();
          }
        })
      }

      Text('编辑')
        .fontSize(11)
        .fontColor(this.colors().TEXT_AUX)
        .padding({ left: 4, right: 4, top: 4, bottom: 4 })
        .borderRadius(7)
        .hoverEffect(this.buttonHoverEffect())
        .onClick(() => {
          if (this.interactive) {
            this.onEdit();
          }
        })

      Text('+ 盒')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.accentColor)
        .padding({ left: 7, right: 7, top: 4, bottom: 4 })
        .backgroundColor(this.colors().CHIP_BG)
        .borderRadius(9)
        .hoverEffect(this.buttonHoverEffect())
        .onClick(() => {
          if (this.interactive) {
            this.onCreateBox();
          }
        })

      Column() {
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(15)
          .fontColor([this.colors().TEXT_SUB])
          .rotate({ angle: this.expanded ? 180 : 0 })
          .animation(Motion.collapseArrowAnimation())
      }
      .width(28)
      .height(28)
      .borderRadius(9)
      .backgroundColor(this.expanded ? this.colors().CHIP_BG : Color.Transparent)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .hoverEffect(this.buttonHoverEffect())
      .clickEffect(this.interactive ? Motion.pressEffect() : null)
      .onClick(() => {
        if (this.interactive) {
          this.onToggle();
        }
      })
    }
    .id(this.rootId())
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(18)
    .clip(true)
    .backgroundColor(this.hoverActive() ? this.colors().SURFACE_ELEVATED : this.colors().CARD_BG)
    .border({
      width: this.focused ? 1.5 : 1,
      color: this.focused ? this.colors().GREEN : this.colors().CARD_STROKE
    })
    .scale({
      x: this.pressed ? Motion.cardPressScale() : 1.0,
      y: this.pressed ? Motion.cardPressScale() : 1.0
    })
    .animation(Motion.cardPressAnimation())
    .hoverEffect(HoverEffect.None)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      const gx: number = Number(newArea.globalPosition.x);
      const gy: number = Number(newArea.globalPosition.y);
      if (!Number.isNaN(w) && !Number.isNaN(h) && w > 0 && h > 0) {
        const rect: CardRect = {
          x: Number.isNaN(gx) ? 0 : gx,
          y: Number.isNaN(gy) ? 0 : gy,
          width: w,
          height: h
        };
        this.summaryRect = rect;
        if (this.interactive) {
          this.onRectChange(rect);
        }
      }
    })
    .onHover((isHover: boolean) => {
      if (!this.interactive || Motion.lite()) {
        return;
      }
      this.hovered = isHover;
    })
  }
}

@Component
export struct BoxCardVisual {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Require @Prop box: BoxSummary;
  @Prop masked: boolean = false;
  @Prop expanded: boolean = false;
  @Prop fullWidth: boolean = true;
  @Prop filesDir: string = '';
  @Prop interactive: boolean = true;
  @Prop showShadow: boolean = true;
  /** 悬浮预览准备阶段同步加载贴纸首帧，避免冷缓存出现空白贴纸 */
  @Prop syncLoad: boolean = false;
  /** 单张贴纸首帧结算回调（加载完成或失败均计数） */
  onImageSettled: () => void = () => {};
  onOpen: (box: BoxSummary) => void = () => {};
  onEdit: (box: BoxSummary) => void = () => {};
  onToggleExpand: (box: BoxSummary) => void = () => {};
  onLongPressCard: (box: BoxSummary, rect: CardRect, trigger: CardTriggerInfo) => void = () => {};
  @State pressed: boolean = false;
  @State hovered: boolean = false;
  private fallbackRect: CardRect = { x: 0, y: 0, width: 0, height: 0 };
  private longPressFired: boolean = false;
  private movedFar: boolean = false;
  private touchDownX: number = 0;
  private touchDownY: number = 0;

  private rootId(): string {
    return this.interactive ? `box_card_${this.box.id}` : `shared_box_preview_${this.box.id}`;
  }

  private headerId(): string {
    return this.interactive ? `box_header_${this.box.id}` : `shared_box_preview_header_${this.box.id}`;
  }

  private detailId(): string {
    return this.interactive ? `box_detail_${this.box.id}` : `shared_box_preview_detail_${this.box.id}`;
  }

  private previewUri(rel: string): string {
    if (rel.length === 0) {
      return '';
    }
    return `file://${this.filesDir}/${rel}`;
  }

  private hoverActive(): boolean {
    return this.interactive && this.hovered && !Motion.lite();
  }

  private buttonHoverEffect(): HoverEffect {
    return this.interactive ? HoverEffect.Highlight : HoverEffect.None;
  }

  private applyPressed(next: boolean): void {
    if (!this.interactive || Motion.reduced()) {
      return;
    }
    if (this.pressed !== next) {
      this.pressed = next;
    }
  }

  private cardShadow(): ShadowOptions {
    if (!this.showShadow) {
      return emptyShadow();
    }
    if (Motion.lowPerf()) {
      return { radius: this.pressed ? 4 : 6, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 2 };
    }
    const active: boolean = this.hoverActive();
    if (this.pressed) {
      return { radius: active ? 8 : 5, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 };
    }
    return {
      radius: active ? 14 : 8,
      color: active ? this.colors().SHADOW_COLOR : this.colors().SHADOW_COLOR_SOFT,
      offsetY: active ? 4 : 2
    };
  }

  private currentCardRect(): CardRect {
    if (this.interactive) {
      try {
        const ui = this.getUIContext();
        const info = ui.getComponentUtils().getRectangleById(this.rootId());
        const x: number = ui.px2vp(info.windowOffset.x);
        const y: number = ui.px2vp(info.windowOffset.y);
        const w: number = ui.px2vp(info.size.width);
        const h: number = ui.px2vp(info.size.height);
        if (w > 0 && h > 0) {
          return { x: x, y: y, width: w, height: h };
        }
      } catch (err) {
        // 退回 onAreaChange 记录的整卡矩形
      }
    }
    if (this.fallbackRect.width > 0 && this.fallbackRect.height > 0) {
      return this.fallbackRect;
    }
    return { x: 0, y: 0, width: 0, height: 0 };
  }

  private buildTrigger(source: string): CardTriggerInfo {
    let layout: CardRect = this.currentCardRect();
    if ((layout.width <= 0 || layout.height <= 0) && this.fallbackRect.width > 0 && this.fallbackRect.height > 0) {
      layout = this.fallbackRect;
    }
    let scale: number = 1.0;
    if (source === CardTriggerSources.TOUCH_LONG_PRESS) {
      scale = this.pressed ? Motion.cardPressScale() : 1.0;
    }
    return SharedElementRules.buildTriggerInfo(source, layout, scale);
  }

  private triggerLongPress(): void {
    if (!this.interactive || this.longPressFired || this.movedFar) {
      return;
    }
    this.longPressFired = true;
    this.hovered = false;
    Motion.cardLongPressHaptic();
    const rect: CardRect = this.currentCardRect();
    if (rect.width > 0 && rect.height > 0) {
      this.onLongPressCard(this.box, rect, this.buildTrigger(CardTriggerSources.TOUCH_LONG_PRESS));
    }
  }

  private handleRegionTouch(event: TouchEvent): void {
    if (!this.interactive) {
      return;
    }
    if (event.type === TouchType.Down) {
      this.longPressFired = false;
      this.movedFar = false;
      if (event.touches.length > 0) {
        this.touchDownX = event.touches[0].x;
        this.touchDownY = event.touches[0].y;
      }
      this.applyPressed(true);
    } else if (event.type === TouchType.Move) {
      if (!this.longPressFired && event.touches.length > 0) {
        const dx: number = event.touches[0].x - this.touchDownX;
        const dy: number = event.touches[0].y - this.touchDownY;
        if (dx * dx + dy * dy > Motion.CARD_LONG_PRESS_MOVE_VP * Motion.CARD_LONG_PRESS_MOVE_VP) {
          this.movedFar = true;
          this.applyPressed(false);
        }
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.applyPressed(false);
      if (event.type === TouchType.Cancel) {
        this.movedFar = false;
      }
    }
  }

  private handleRegionRightClick(): void {
    if (!this.interactive) {
      return;
    }
    this.longPressFired = true;
    this.hovered = false;
    this.applyPressed(false);
    const rect: CardRect = this.currentCardRect();
    if (rect.width > 0 && rect.height > 0) {
      this.onLongPressCard(this.box, rect, this.buildTrigger(CardTriggerSources.MOUSE_RIGHT));
    }
  }

  private handleOpenClick(): void {
    if (!this.interactive) {
      return;
    }
    if (this.longPressFired || this.movedFar) {
      this.longPressFired = false;
      this.movedFar = false;
      return;
    }
    this.onOpen(this.box);
  }

  private handleToggleClick(): void {
    if (!this.interactive) {
      return;
    }
    this.onToggleExpand(this.box);
  }

  private handleEditClick(): void {
    if (!this.interactive) {
      return;
    }
    this.onEdit(this.box);
  }

  private alertText(): string {
    return `${this.box.alertCount} 临期`;
  }

  private alertColor(): string {
    return this.colors().BRICK;
  }

  private alertBg(): string {
    return this.colors().BRICK_SOFT;
  }

  /** 紧凑同行统计：物品数量 + 仅在有临期时展示的临期徽标 + 仅在已绑定时展示的 NFC 徽标 */
  @Builder
  CollapsedMeta() {
    Row({ space: 6 }) {
      Text(`${this.box.itemCount} 件`)
        .fontSize(11.5)
        .fontColor(this.colors().TEXT_SUB)
      if (this.box.alertCount > 0) {
        Text(this.alertText())
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.alertColor())
          .backgroundColor(this.alertBg())
          .borderRadius(999)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      }
      if (this.box.nfcBoundAt > 0) {
        Text('NFC')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().GREEN)
          .backgroundColor(this.colors().GREEN_SOFT)
          .borderRadius(999)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ExpandedContent() {
    Column({ space: 8 }) {
      Row()
        .width('100%')
        .height(0.5)
        .backgroundColor(this.colors().SURFACE_TRAY)
        .margin({ top: 2, bottom: 2 })

      // 位置备注：仅用户实际填写时展示，未填写直接隐藏，不保留占位说明
      if (this.box.locationNote.length > 0) {
        Text(this.box.locationNote)
          .fontSize(12)
          .lineHeight(17)
          .fontColor(this.colors().TEXT_SUB)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)
          .width('100%')
      }

      Row() {
        this.CollapsedMeta()
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        if (!this.masked && this.box.previewStickers.length > 0) {
          ForEach(this.box.previewStickers, (rel: string) => {
            Image(this.previewUri(rel))
              .width(32)
              .height(32)
              .borderRadius(8)
              .backgroundColor(this.colors().SURFACE_SOFT)
              .objectFit(ImageFit.Contain)
              .syncLoad(this.syncLoad)
              .onComplete(() => {
                this.onImageSettled();
              })
              .onError(() => {
                this.onImageSettled();
              })
          }, (rel: string, idx: number): string => this.themeRev + '_' + (`${idx}_${rel}`))
        } else {
          Text('暂无贴纸')
            .fontSize(11.5)
            .fontColor(this.colors().TEXT_AUX)
        }
        Blank()
        Row({ space: 2 }) {
          Text('详情')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().PRIMARY)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .fontColor([this.colors().PRIMARY])
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .id(this.detailId())
    .width('100%')
    .margin({ top: 8 })
    .transition(Motion.collapseTransition())
    .onTouch((event: TouchEvent) => {
      this.handleRegionTouch(event);
    })
    .onClick(() => {
      this.handleOpenClick();
    })
    .onMouse((event: MouseEvent) => {
      if (event.button === MouseButton.Right && event.action === MouseAction.Press) {
        this.handleRegionRightClick();
      }
    })
    .gesture(LongPressGesture({ repeat: false, duration: Motion.cardLongPressMs() })
      .onAction(() => {
        this.triggerLongPress();
      }))
  }

  build() {
    Column() {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Row({ space: 8 }) {
        Column() {
          Row({ space: 6 }) {
            SymbolGlyph(IconCatalog.symbol(this.box.iconKey)).fontSize(16).fontColor([this.box.colorTag])
            Text(this.box.codeLabel)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.box.colorTag)
              .backgroundColor(this.colors().CHIP_BG)
              .borderRadius(6)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .flexShrink(0)
            Text((this.masked ? '🔒 ' : '') + this.box.name)
              .fontSize(this.expanded ? 15 : 14)
              .lineHeight(this.expanded ? 21 : 20)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
              .textAlign(TextAlign.Start)
              .maxLines(this.expanded ? 2 : 1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .wordBreak(WordBreak.BREAK_ALL)
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (!this.masked && !this.expanded) {
            Row() {
              this.CollapsedMeta()
            }
            .width('100%')
            .margin({ top: 5 })
          }
        }
        .id(this.headerId())
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .onTouch((event: TouchEvent) => {
          this.handleRegionTouch(event);
        })
        .onClick(() => {
          this.handleOpenClick();
        })
        .onMouse((event: MouseEvent) => {
          if (event.button === MouseButton.Right && event.action === MouseAction.Press) {
            this.handleRegionRightClick();
          }
        })
        .gesture(LongPressGesture({ repeat: false, duration: Motion.cardLongPressMs() })
          .onAction(() => {
            this.triggerLongPress();
          }))

        // 编辑与折叠箭头为独立事件区域，不参与卡片按压/长按手势
        Row({ space: 2 }) {
          Text('···')
            .fontSize(14)
            .fontColor(this.colors().TEXT_AUX)
            .width(26)
            .height(30)
            .textAlign(TextAlign.Center)
            .borderRadius(8)
            .hoverEffect(this.buttonHoverEffect())
            .clickEffect(this.interactive ? Motion.pressEffect() : null)
            .onClick(() => {
              this.handleEditClick();
            })
          Column() {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(15)
              .fontColor([this.colors().TEXT_SUB])
              .rotate({ angle: this.expanded ? 180 : 0 })
              .animation(Motion.collapseArrowAnimation())
          }
          .width(30)
          .height(30)
          .borderRadius(9)
          .backgroundColor(this.expanded ? this.colors().CHIP_BG : Color.Transparent)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .hoverEffect(this.buttonHoverEffect())
          .clickEffect(this.interactive ? Motion.pressEffect() : null)
          .onClick(() => {
            this.handleToggleClick();
          })
        }
        .flexShrink(0)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.expanded) {
        this.ExpandedContent()
      }
    }
    .id(this.rootId())
    .width(this.fullWidth ? '100%' : 228)
    .padding({ left: 12, right: 12, top: 10, bottom: this.expanded ? 12 : 10 })
    .borderRadius(16)
    .clip(true)
    .backgroundColor(this.hoverActive() ? this.colors().SURFACE_ELEVATED : this.colors().CARD_BG)
    .border({
      width: 1,
      color: this.expanded ? this.colors().PRIMARY_BORDER : (this.hoverActive() ? this.colors().PRIMARY_BORDER : this.colors().CARD_STROKE)
    })
    .scale({
      x: this.pressed ? Motion.cardPressScale() : 1.0,
      y: this.pressed ? Motion.cardPressScale() : 1.0
    })
    .animation(Motion.cardPressAnimation())
    .hoverEffect(HoverEffect.None)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      const gx: number = Number(newArea.globalPosition.x);
      const gy: number = Number(newArea.globalPosition.y);
      if (!Number.isNaN(w) && !Number.isNaN(h) && w > 0 && h > 0) {
        this.fallbackRect = {
          x: Number.isNaN(gx) ? 0 : gx,
          y: Number.isNaN(gy) ? 0 : gy,
          width: w,
          height: h
        };
      }
    })
    .onHover((isHover: boolean) => {
      if (!this.interactive || Motion.lite()) {
        return;
      }
      this.hovered = isHover;
    })
  }
}