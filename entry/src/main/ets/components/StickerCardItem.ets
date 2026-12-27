import { AppColors } from '../common/Constants';
import { ExpiryLevel, CardRect, CardTriggerInfo, CardTriggerSources } from '../common/Types';
import { Motion } from '../common/Motion';
import { SharedElementRules } from '../common/SharedElementRules';
import { StickerCardVisual } from './SharedCardVisuals';

/**
 * 物品贴纸卡片（共享元素视觉包装）：
 * - 外层仅负责测量、按压/长按手势、入场与占位隐藏；
 * - 贴纸区域的视觉内容由 StickerCardVisual 承担，悬浮层复用同一组件、同一贴纸与倾斜角。
 */
@Component
export struct StickerCardItem {
  @StorageProp('themeRev') themeRev: number = 0;
  @Prop inventoryText: string = '';
  @Prop selectedMode: boolean = false;
  @Prop selected: boolean = false;
  @Prop overdue: boolean = false;
  @Prop stickerUri: string = '';
  @Prop itemName: string = '';
  @Prop quantity: number = 1;
  @Prop level: number = ExpiryLevel.NONE;
  @Prop badgeText: string = '长期';
  @Prop tilt: number = 0;
  @Prop hasImage: boolean = false;
  /** 首次展示贴纸网格时的错峰序号；-1 表示不做入场动画 */
  @Prop enterOrder: number = -1;
  /** 卡片在页面内的唯一组件 ID，用于测量长按时的全局位置 */
  @Prop cardElementId: string = '';
  /** 长按悬浮期间隐藏原卡片视觉，仅保留列表占位 */
  @Prop sharedHidden: boolean = false;
  onTap: () => void = () => {};
  /** 统一长按卡片：携带真实触发来源、布局矩形与当前显示比例，供共享元素精确起浮 */
  onLongPressCard: (rect: CardRect, trigger: CardTriggerInfo) => void = () => {};

  @State pressed: boolean = false;
  @State hovered: boolean = false;
  @State cardOpacity: number = 1;
  @State cardOffsetY: number = 0;
  private enterTimer: number = -1;
  private cardRect: CardRect = { x: 0, y: 0, width: 0, height: 0 };
  private longPressFired: boolean = false;
  private movedFar: boolean = false;
  private touchDownX: number = 0;
  private touchDownY: number = 0;

  private applyPressed(next: boolean): void {
    if (Motion.reduced()) {
      return;
    }
    if (this.pressed !== next) {
      this.pressed = next;
    }
  }

  private currentRect(): CardRect {
    try {
      const ui = this.getUIContext();
      if (this.cardElementId.length > 0) {
        const info = ui.getComponentUtils().getRectangleById(this.cardElementId);
        const x: number = ui.px2vp(info.windowOffset.x);
        const y: number = ui.px2vp(info.windowOffset.y);
        const w: number = ui.px2vp(info.size.width);
        const h: number = ui.px2vp(info.size.height);
        if (w > 0 && h > 0) {
          return { x: x, y: y, width: w, height: h };
        }
      }
    } catch (err) {
      // 退回到 onAreaChange 记录的矩形
    }
    return this.cardRect;
  }

  private buildTrigger(source: string): CardTriggerInfo {
    const layout: CardRect = this.currentRect();
    let scale: number = 1.0;
    if (source === CardTriggerSources.TOUCH_LONG_PRESS) {
      scale = this.pressed ? Motion.cardPressScale() : 1.0;
    }
    return SharedElementRules.buildTriggerInfo(source, layout, scale);
  }

  private triggerLongPress(): void {
    if (this.longPressFired || this.movedFar) {
      return;
    }
    this.longPressFired = true;
    this.hovered = false;
    // 长按触发即时轻触觉反馈；保持按压缩放，由共享元素悬浮层在同一位置接管视觉
    Motion.cardLongPressHaptic();
    const rect: CardRect = this.currentRect();
    if (rect.width > 0 && rect.height > 0) {
      this.onLongPressCard(rect, this.buildTrigger(CardTriggerSources.TOUCH_LONG_PRESS));
    }
  }

  aboutToAppear(): void {
    const delay: number = Motion.stickerEnterDelay(this.enterOrder);
    if (delay < 0) {
      this.cardOpacity = 1;
      this.cardOffsetY = 0;
      return;
    }
    this.cardOpacity = 0;
    this.cardOffsetY = Motion.STICKER_OFFSET_Y;
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      this.getUIContext().animateTo({
        duration: Motion.d(Motion.STICKER_ENTER_MS),
        curve: Curve.FastOutSlowIn,
        delay: delay
      }, () => {
        this.cardOpacity = 1;
        this.cardOffsetY = 0;
      });
    }, 16);
  }

  aboutToDisappear(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      StickerCardVisual({
        stickerUri: this.stickerUri,
        itemName: this.itemName,
        quantity: this.quantity,
        level: this.level,
        badgeText: this.badgeText,
        tilt: this.tilt,
        hasImage: this.hasImage,
        hovered: this.hovered,
        pressed: this.pressed,
        showShadow: true
      })
      if (this.selectedMode || this.inventoryText.length > 0 || this.quantity === 0) {
        Text(this.selectedMode ? (this.selected ? '✓ 已选' : '○ 选择') : (this.inventoryText || '已用完'))
          .fontSize(11).fontWeight(FontWeight.Medium).padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
          .fontColor(this.overdue ? AppColors.forRevision(this.themeRev).BRICK : AppColors.forRevision(this.themeRev).PRIMARY_DEEP)
          .backgroundColor(AppColors.forRevision(this.themeRev).PRIMARY_SOFT).borderRadius(10)
      }
    }
    .id(this.cardElementId)
    .width('100%')
    // 按压缩放 0.97~0.975，松手平滑恢复；阴影由共享视觉组件随按压略减弱
    .scale({
      x: this.pressed ? Motion.cardPressScale() : 1.0,
      y: this.pressed ? Motion.cardPressScale() : 1.0
    })
    .animation(Motion.cardPressAnimation())
    // 首次展示的淡入上移由 animateTo 驱动，不放在 .animation 作用范围内
    .opacity(this.sharedHidden ? 0 : this.cardOpacity)
    .translate({ y: this.cardOffsetY })
    .hoverEffect(HoverEffect.None)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      const gx: number = Number(newArea.globalPosition.x);
      const gy: number = Number(newArea.globalPosition.y);
      if (!Number.isNaN(w) && !Number.isNaN(h) && w > 0 && h > 0) {
        this.cardRect = {
          x: Number.isNaN(gx) ? 0 : gx,
          y: Number.isNaN(gy) ? 0 : gy,
          width: w,
          height: h
        };
      }
    })
    .onTouch((event: TouchEvent) => {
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
      }
    })
    .onHover((isHover: boolean) => {
      if (Motion.lite()) {
        return;
      }
      this.hovered = isHover;
    })
    .onMouse((event: MouseEvent) => {
      if (event.button === MouseButton.Right && event.action === MouseAction.Press) {
        this.longPressFired = true;
        this.hovered = false;
        this.applyPressed(false);
        const rect: CardRect = this.currentRect();
        if (rect.width > 0 && rect.height > 0) {
          this.onLongPressCard(rect, this.buildTrigger(CardTriggerSources.MOUSE_RIGHT));
        }
      }
    })
    .onClick(() => {
      if (this.longPressFired) {
        this.longPressFired = false;
        return;
      }
      this.onTap();
    })
    .gesture(LongPressGesture({ repeat: false, duration: Motion.cardLongPressMs() })
      .onAction(() => {
        this.triggerLongPress();
      }))
  }
}