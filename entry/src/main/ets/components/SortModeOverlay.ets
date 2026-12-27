import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { SortOrderRules } from '../common/SortOrderRules';
import { SortableCardData } from '../common/Types';
import { HelpEntry } from './HelpEntry';
import { HelpTopicIds } from '../common/HelpCatalog';

const SORT_LIST_TOP_PADDING: number = 4;
const SORT_LIST_BOTTOM_PADDING: number = 12;
const SORT_AUTO_SCROLL_MAX_SPEED: number = 26;

/**
 * 持久化排序模式覆盖层（收纳处 / 收纳盒 / 物品通用）：
 * - 所有行统一行高（Motion.SORT_ROW_HEIGHT），ForEach 顺序固定，视觉槽位完全由 translate 驱动，
 *   因此顶部/底部/上移/下移/拖拽让位都可以平滑动画且不会导致列表重建；
 * - 按住卡片上下拖动：被拖卡片跟随手指，其余卡片按 SortOrderRules.rowShiftY 平滑让位，
 *   拖到顶部/底部即置顶/置底；列表较长时靠近视口上下边缘自动滚动；
 * - 每行提供上移 / 下移按钮（每步一格）；
 * - 「取消」不改动父页面数据，原顺序完整保留；「完成」把完整有序 ID 列表交给父页面在单个事务中保存。
 */
@Component
export struct SortModeOverlay {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Require @Prop items: Array<SortableCardData>;
  @Prop title: string = '调整排序';
  @Prop busy: boolean = false;
  @Prop errorText: string = '';
  @Prop safeTopVp: number = 0;
  @Prop safeBottomVp: number = 0;
  onCancel: () => void = () => {};
  onDone: (orderedIds: Array<string>) => void = () => {};

  @State orderIds: Array<string> = [];
  @State dragId: string = '';
  @State dragFromIndex: number = -1;
  @State dragHoverIndex: number = -1;
  @State dragOffsetY: number = 0;
  @State viewportH: number = 0;
  private baseIds: Array<string> = [];
  /** 本次拖拽开始前的排序草稿：手势取消/中断时恢复，正常松手后据此更新草稿 */
  private dragStartOrderIds: Array<string> = [];
  private dragBaseOffsetY: number = 0;
  private dragScrollDelta: number = 0;
  private dragStartScroll: number = 0;
  private dragStartFingerViewportY: number = 0;
  private dragFingerY: number = 0;
  private dragMaxScroll: number = 0;
  private viewportGlobalY: number = 0;
  private scroller: Scroller = new Scroller();
  private autoScrollTimer: number = -1;

  aboutToAppear(): void {
    const ids: Array<string> = [];
    for (let i = 0; i < this.items.length; i++) {
      ids.push(this.items[i].id);
    }
    this.baseIds = ids.slice();
    this.orderIds = ids;
  }

  aboutToDisappear(): void {
    this.stopAutoScroll();
  }

  private stride(): number {
    return Motion.SORT_ROW_HEIGHT + Motion.SORT_ROW_GAP;
  }

  private contentHeight(): number {
    if (this.baseIds.length === 0) {
      return 0;
    }
    return SORT_LIST_TOP_PADDING + SORT_LIST_BOTTOM_PADDING +
      this.baseIds.length * Motion.SORT_ROW_HEIGHT + (this.baseIds.length - 1) * Motion.SORT_ROW_GAP;
  }

  private itemOf(id: string): SortableCardData {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === id) {
        return this.items[i];
      }
    }
    const fallback: SortableCardData = {
      id: id, title: '', subtitle: '', badgeText: '', accentColor: this.colors().PRIMARY,
      leadingText: '', imageUri: '', hasImage: false
    };
    return fallback;
  }

  private currentScrollY(): number {
    try {
      return this.scroller.currentOffset().yOffset;
    } catch (err) {
      return 0;
    }
  }

  private isDraggingRow(id: string): boolean {
    return this.dragId.length > 0 && this.dragId === id;
  }

  /** 当前视觉槽位索引：拖拽时其他行按 rowShiftY 偏移，其余时间取 orderIds 中的位置 */
  private displayIndexFor(id: string): number {
    const baseIndex: number = this.baseIds.indexOf(id);
    if (this.dragId.length > 0) {
      if (id === this.dragId) {
        return baseIndex;
      }
      const orderIndex: number = this.orderIds.indexOf(id);
      if (orderIndex < 0) {
        return baseIndex;
      }
      const shift: number = SortOrderRules.rowShiftY(orderIndex, this.dragFromIndex, this.dragHoverIndex, this.stride());
      return orderIndex + shift / this.stride();
    }
    return this.orderIds.indexOf(id);
  }

  private rowTranslateY(id: string): number {
    const baseIndex: number = this.baseIds.indexOf(id);
    if (this.isDraggingRow(id)) {
      return (this.dragFromIndex - baseIndex) * this.stride() + this.dragOffsetY;
    }
    const displayIndex: number = this.displayIndexFor(id);
    const safeIndex: number = displayIndex < 0 ? baseIndex : displayIndex;
    return (safeIndex - baseIndex) * this.stride();
  }

  /** 读取事件中真实手指相对排序 Scroll 视口的 Y 坐标（兼容无 fingerList 时回退到 offsetY） */
  private fingerViewportY(event: GestureEvent, fallbackOffsetY: number): number {
    const fingers = event.fingerList;
    if (fingers !== undefined && fingers.length > 0) {
      const globalY: number = fingers[0].globalY;
      if (typeof globalY === 'number' && Number.isFinite(globalY)) {
        return globalY - this.viewportGlobalY;
      }
    }
    return this.dragStartFingerViewportY + fallbackOffsetY;
  }

  private beginDrag(id: string, event: GestureEvent): void {
    if (this.busy || this.dragId.length > 0) {
      return;
    }
    const index: number = this.orderIds.indexOf(id);
    if (index < 0) {
      return;
    }
    this.dragStartOrderIds = this.orderIds.slice();
    this.dragId = id;
    this.dragFromIndex = index;
    this.dragHoverIndex = index;
    this.dragOffsetY = 0;
    this.dragBaseOffsetY = 0;
    this.dragScrollDelta = 0;
    this.dragStartScroll = this.currentScrollY();
    this.dragStartFingerViewportY = this.fingerViewportY(event, 0);
    this.dragFingerY = this.dragStartFingerViewportY;
    this.dragMaxScroll = Math.max(0, this.contentHeight() - this.viewportH);
    this.startAutoScroll();
  }

  private updateDragByOffset(offsetY: number, fingerViewportY: number): void {
    this.dragBaseOffsetY = offsetY;
    this.dragOffsetY = offsetY + this.dragScrollDelta;
    this.dragFingerY = fingerViewportY;
    this.refreshHoverIndex();
  }

  private refreshHoverIndex(): void {
    if (this.dragId.length === 0) {
      return;
    }
    const target: number = SortOrderRules.computeDragTargetIndex(
      this.dragFromIndex, this.dragOffsetY, this.stride(), this.orderIds.length);
    if (target !== this.dragHoverIndex) {
      this.dragHoverIndex = target;
    }
  }

  /** 正常松手提交本次拖拽；cancel 为 true 时恢复本次拖拽前草稿 */
  private endDrag(commit: boolean): void {
    if (this.dragId.length === 0) {
      return;
    }
    this.stopAutoScroll();
    const from: number = this.dragFromIndex;
    const to: number = this.dragHoverIndex;
    const beforeDrag: Array<string> = this.dragStartOrderIds.length > 0
      ? this.dragStartOrderIds.slice()
      : this.orderIds.slice();
    this.dragId = '';
    this.dragFromIndex = -1;
    this.dragHoverIndex = -1;
    this.dragOffsetY = 0;
    this.dragBaseOffsetY = 0;
    this.dragScrollDelta = 0;
    this.dragStartOrderIds = [];
    this.orderIds = SortOrderRules.applyDragEnd(beforeDrag, from, to, commit);
  }

  /** 取消整个排序模式：恢复进入排序模式前的原始顺序并回调父页面关闭 */
  private cancelAll(): void {
    if (this.busy) {
      return;
    }
    this.stopAutoScroll();
    this.dragId = '';
    this.dragFromIndex = -1;
    this.dragHoverIndex = -1;
    this.dragOffsetY = 0;
    this.dragBaseOffsetY = 0;
    this.dragScrollDelta = 0;
    this.dragStartOrderIds = [];
    this.orderIds = this.baseIds.slice();
    this.onCancel();
  }

  private stepRow(id: string, delta: number): void {
    if (this.busy || this.dragId.length > 0) {
      return;
    }
    const current: Array<string> = this.orderIds;
    const index: number = current.indexOf(id);
    if (index < 0) {
      return;
    }
    const target: number = index + delta;
    if (target < 0 || target >= current.length) {
      return;
    }
    this.orderIds = SortOrderRules.moveStep(current, id, delta);
  }

  private startAutoScroll(): void {
    this.stopAutoScroll();
    if (this.dragMaxScroll <= 1 || this.viewportH <= 10) {
      return;
    }
    this.autoScrollTimer = setInterval(() => {
      this.autoScrollTick();
    }, 60);
  }

  private stopAutoScroll(): void {
    if (this.autoScrollTimer >= 0) {
      clearInterval(this.autoScrollTimer);
      this.autoScrollTimer = -1;
    }
  }

  private autoScrollTick(): void {
    if (this.dragId.length === 0 || this.viewportH <= 10) {
      return;
    }
    // 使用真实手指位置 + 列表内边距计算平滑自动滚动速度
    const delta: number = SortOrderRules.edgeAutoScrollDelta(
      this.dragFingerY, this.viewportH, SORT_LIST_TOP_PADDING, SORT_LIST_BOTTOM_PADDING,
      SORT_AUTO_SCROLL_MAX_SPEED);
    if (Math.abs(delta) < 0.05) {
      return;
    }
    const minDelta: number = -this.dragStartScroll;
    const maxDelta: number = this.dragMaxScroll - this.dragStartScroll;
    let nextDelta: number = this.dragScrollDelta + delta;
    if (nextDelta < minDelta) {
      nextDelta = minDelta;
    }
    if (nextDelta > maxDelta) {
      nextDelta = maxDelta;
    }
    const move: number = nextDelta - this.dragScrollDelta;
    if (Math.abs(move) < 0.5) {
      return;
    }
    this.dragScrollDelta = nextDelta;
    try {
      this.scroller.scrollBy(0, move);
    } catch (err) {
      // 滚动容器尚未挂载时忽略本次自动滚动
    }
    this.dragOffsetY = this.dragBaseOffsetY + this.dragScrollDelta;
    this.refreshHoverIndex();
  }

  @Builder
  RowCard(id: string) {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.line_3_horizontal'))
        .fontSize(16)
        .fontColor([this.isDraggingRow(id) ? this.colors().PRIMARY : this.colors().TEXT_AUX])
        .margin({ left: 2 })

      if (this.itemOf(id).hasImage && this.itemOf(id).imageUri.length > 0) {
        Image(this.itemOf(id).imageUri)
          .width(38)
          .height(38)
          .borderRadius(10)
          .backgroundColor(this.colors().SURFACE_SOFT)
          .objectFit(ImageFit.Contain)
      } else {
        Column() {
          Text(this.itemOf(id).leadingText.length > 0 ? this.itemOf(id).leadingText : this.itemOf(id).title.substring(0, 1))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.itemOf(id).accentColor)
            .maxLines(1)
        }
        .width(38)
        .height(38)
        .borderRadius(10)
        .backgroundColor(this.colors().CHIP_BG)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }

      Column({ space: 3 }) {
        Text(this.itemOf(id).title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 6 }) {
          if (this.itemOf(id).badgeText.length > 0) {
            Text(this.itemOf(id).badgeText)
              .fontSize(10.5)
              .fontColor(this.itemOf(id).accentColor)
              .backgroundColor(this.colors().CHIP_BG)
              .borderRadius(6)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .maxLines(1)
          }
          Text(this.itemOf(id).subtitle)
            .fontSize(11)
            .fontColor(this.colors().TEXT_AUX)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column() {
        SymbolGlyph($r('sys.symbol.arrow_up'))
          .fontSize(15)
          .fontColor([this.orderIds.indexOf(id) > 0 ? this.colors().TEXT_SUB : this.colors().CARD_STROKE])
      }
      .width(34)
      .height(34)
      .borderRadius(10)
      .backgroundColor(this.colors().CHIP_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .opacity(this.busy ? 0.5 : 1)
      .onClick(() => {
        this.stepRow(id, -1);
      })

      Column() {
        SymbolGlyph($r('sys.symbol.arrow_down'))
          .fontSize(15)
          .fontColor([this.orderIds.indexOf(id) >= 0 && this.orderIds.indexOf(id) < this.orderIds.length - 1
            ? this.colors().TEXT_SUB : this.colors().CARD_STROKE])
      }
      .width(34)
      .height(34)
      .borderRadius(10)
      .backgroundColor(this.colors().CHIP_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .opacity(this.busy ? 0.5 : 1)
      .onClick(() => {
        this.stepRow(id, 1);
      })
    }
    .width('100%')
    .height(Motion.SORT_ROW_HEIGHT)
    .padding({ left: 8, right: 10 })
    .borderRadius(16)
    .backgroundColor(this.isDraggingRow(id) ? this.colors().SURFACE_ELEVATED : this.colors().CARD_BG)
    .border({
      width: this.isDraggingRow(id) ? 1.5 : 1,
      color: this.isDraggingRow(id) ? this.colors().PRIMARY : this.colors().CARD_STROKE
    })
    .shadow(this.isDraggingRow(id)
      ? { radius: 18, color: this.colors().SHADOW_COLOR, offsetY: 8 }
      : { radius: 6, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 2 })
    .scale({
      x: this.isDraggingRow(id) ? Motion.sortLiftScale() : 1.0,
      y: this.isDraggingRow(id) ? Motion.sortLiftScale() : 1.0
    })
    .zIndex(this.isDraggingRow(id) ? 5 : 1)
    .translate({ y: this.rowTranslateY(id) })
    .animation(this.isDraggingRow(id)
      ? { duration: 0 }
      : Motion.sortShiftAnimation())
    .gesture(PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 3 })
      .onActionStart((event: GestureEvent) => {
        this.beginDrag(id, event);
        if (this.dragId === id) {
          this.updateDragByOffset(0, this.dragStartFingerViewportY);
        }
      })
      .onActionUpdate((event: GestureEvent) => {
        if (this.dragId === id) {
          const fingerY: number = this.fingerViewportY(event, event.offsetY);
          const hasFinger: boolean = event.fingerList !== undefined && event.fingerList.length > 0;
          const offsetY: number = hasFinger ? fingerY - this.dragStartFingerViewportY : event.offsetY;
          this.updateDragByOffset(offsetY, fingerY);
        }
      })
      .onActionEnd(() => {
        if (this.dragId === id) {
          this.endDrag(true);
        }
      })
      .onActionCancel(() => {
        if (this.dragId === id) {
          // 系统手势取消 / 中断：恢复本次拖拽前顺序
          this.endDrag(false);
        }
      }))
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().SCRIM)

      Column() {
        // 标题行：排序标题 + 问号帮助（拖动/置顶置底/取消语义统一收入二级帮助）+ 取消
        Row({ space: 2 }) {
          Text(this.title)
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          HelpEntry({ topicId: HelpTopicIds.SORT_MODE, iconSize: 16, hitSize: 32 })
          Text('取消')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_SUB)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(16)
            .backgroundColor(this.colors().INPUT_BG)
            .opacity(this.busy ? 0.5 : 1)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.cancelAll();
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: this.safeTopVp + 16 })
        .alignItems(VerticalAlign.Center)

        // 当前项目数量：紧凑一行，不再展示长篇操作提示
        Text(`共 ${this.orderIds.length} 项`)
          .fontSize(12)
          .fontColor(this.colors().TEXT_SUB)
          .width('100%')
          .padding({ left: 20, right: 20, top: 6, bottom: 8 })
          .textAlign(TextAlign.Start)

        if (this.orderIds.length === 0) {
          Column({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.archivebox_fill'))
              .fontSize(28)
              .fontColor([this.colors().PRIMARY])
            Text('暂无可排序内容')
              .fontSize(13)
              .fontColor(this.colors().TEXT_AUX)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll(this.scroller) {
            Column({ space: Motion.SORT_ROW_GAP }) {
              ForEach(this.baseIds, (id: string) => {
                this.RowCard(id)
              }, (id: string): string => this.themeRev + '_' + (id))
            }
            .width('100%')
            .padding({ top: SORT_LIST_TOP_PADDING, bottom: SORT_LIST_BOTTOM_PADDING })
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 14, right: 14 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.None)
          .enableScrollInteraction(this.dragId.length === 0 && !this.busy)
          .onAreaChange((_oldArea: Area, newArea: Area) => {
            const h: number = Number(newArea.height);
            if (!Number.isNaN(h) && h > 0) {
              this.viewportH = h;
            }
            const globalPos: Position = newArea.globalPosition;
            if (globalPos !== undefined && globalPos !== null) {
              const gy: number = Number(globalPos.y);
              if (!Number.isNaN(gy)) {
                this.viewportGlobalY = gy;
              }
            }
          })
        }

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(12)
            .fontColor(this.colors().BRICK)
            .width('100%')
            .padding({ left: 20, right: 20, bottom: 6 })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        Row({ space: 12 }) {
          Button('取消')
            .layoutWeight(1)
            .height(46)
            .backgroundColor(this.colors().INPUT_BG)
            .fontColor(this.colors().TEXT_SUB)
            .borderRadius(14)
            .enabled(!this.busy)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              if (!this.busy) {
                this.cancelAll();
              }
            })
          Button(this.busy ? '保存中…' : (this.errorText.length > 0 ? '重试保存' : '完成'))
            .layoutWeight(1)
            .height(46)
            .backgroundColor(this.busy ? this.colors().CARD_STROKE : this.colors().PRIMARY)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(14)
            .enabled(!this.busy)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              if (!this.busy) {
                this.onDone(this.orderIds.slice());
              }
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: Math.max(16, this.safeBottomVp + 12) })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().SURFACE_SOFT)
    }
    .width('100%')
    .height('100%')
    .position({ x: 0, y: 0 })
    .zIndex(45)
    .transition(Motion.dialogTransition())
  }
}