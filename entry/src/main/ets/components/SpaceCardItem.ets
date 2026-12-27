import { FeatureGate, FeatureKeys } from '../common/FeatureGate';
import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { BoxCardModel, SpaceCardModel } from '../common/HomeCardModels';
import { BoxSummary, CardRect, CardTriggerInfo, SpaceWithBoxes } from '../common/Types';
import { BoxCardItem } from './BoxCardItem';
import { SpaceSummaryVisual } from './SharedCardVisuals';

/**
 * 可折叠收纳处卡片（共享元素视觉版）：
 * - 摘要卡片使用 SpaceSummaryVisual，与长按悬浮层完全同一套视觉内容；
 * - 折叠态摘要卡片即整张卡片；展开态摘要卡片保持独立圆角边界，下方以暖色托盘承载子收纳盒；
 * - 长按/按压只绑定摘要内容区，操作按钮与子收纳盒拥有独立手势区域；
 * - sharedHidden=true 时仅隐藏摘要视觉，保留布局高度作为透明占位，供悬浮副本接管。
 */
@Component
export struct SpaceCardItem {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @ObjectLink model: SpaceCardModel;
  @Prop workspace: boolean = false;
  @Prop selectedId: string = '';
  onItemDrop: (raw: string, box: BoxSummary) => void = () => {};
  @Prop focused: boolean = false;
  @Prop filesDir: string = '';
  @Prop sharedHidden: boolean = false;
  @Prop liftedBoxId: string = '';
  onOpenMap: (space: SpaceWithBoxes) => void = () => {};
  onOpenBox: (box: BoxSummary) => void = () => {};
  onEditBox: (box: BoxSummary) => void = () => {};
  onToggleBox: (box: BoxSummary) => void = () => {};
  onLongPressBox: (box: BoxSummary, rect: CardRect, trigger: CardTriggerInfo) => void = () => {};
  onEditSpace: (space: SpaceWithBoxes) => void = () => {};
  onCreateBox: (space: SpaceWithBoxes) => void = () => {};
  onOpenNfc: (space: SpaceWithBoxes) => void = () => {};
  onToggleSpace: (space: SpaceWithBoxes) => void = () => {};
  /** 连同响应式模型中的最新统计、聚焦与展开状态一起回传，避免悬浮预览读取旧 space.boxes 重算 */
  onLongPressSpace: (space: SpaceWithBoxes, rect: CardRect, trigger: CardTriggerInfo,
    boxCount: number, totalItems: number, alertCount: number, focused: boolean, expanded: boolean) => void = () => {};
  onRectChange: (spaceId: string, rect: CardRect) => void = () => {};

  private cardId(): string {
    return `space_card_${this.model.id}`;
  }

  private boxHidden(boxId: string): boolean {
    return this.liftedBoxId.length > 0 && this.liftedBoxId === boxId;
  }

  build() {
    Column() {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      // 摘要视觉层：与长按悬浮预览复用同一组件；隐藏时保留占位高度
      Column() {
        SpaceSummaryVisual({
          iconKey: this.model.iconKey,
          spaceId: this.model.id,
          spaceName: (this.model.masked ? '🔒 ' : '') + this.model.space.name,
          accentColor: this.model.space.accentColor,
          nfcBound: this.model.space.nfcBoundAt > 0,
          boxCount: this.model.boxCount,
          totalItems: this.model.totalItems,
          alertCount: this.model.alertCount,
          expanded: this.model.expanded,
          focused: this.focused,
          interactive: true,
          showShadow: true,
          onEdit: (): void => {
            this.onEditSpace(this.model.space);
          },
          onCreateBox: (): void => {
            this.onCreateBox(this.model.space);
          },
          onOpenNfc: (): void => {
            this.onOpenNfc(this.model.space);
          },
          onToggle: (): void => {
            this.onToggleSpace(this.model.space);
          },
          onLongPress: (rect: CardRect, trigger: CardTriggerInfo): void => {
            this.onLongPressSpace(this.model.space, rect, trigger, this.model.boxCount,
              this.model.totalItems, this.model.alertCount, this.focused, this.model.expanded);
          },
          onRectChange: (rect: CardRect): void => {
            this.onRectChange(this.model.id, rect);
          }
        })
      }
      .width('100%')
      .opacity(this.sharedHidden ? 0 : 1)

      if (!this.model.masked && this.model.expanded) {
        // 独立子级托盘：明确父子边界，避免整个展开区域跟随摘要一起缩放/浮起
        Column({ space: 8 }) {
          if (FeatureGate.isEnabled(FeatureKeys.SPACE_MAP)) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.map')).fontSize(16).fontColor([this.colors().PRIMARY_DEEP])
              Text('实景地图').fontSize(13).fontColor(this.colors().PRIMARY_DEEP)
              Blank()
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([this.colors().TEXT_SUB])
            }.width('100%').padding(10).backgroundColor(this.colors().CARD_BG).borderRadius(12)
            .onClick(() => this.onOpenMap(this.model.space))
          }
          if (this.model.boxes.length === 0) {
            Text('暂无收纳盒')
              .fontSize(12.5)
              .fontColor(this.colors().TEXT_AUX)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 6, bottom: 6 })
          } else {
            ForEach(this.model.boxes, (boxModel: BoxCardModel) => {
              BoxCardItem({
                model: boxModel,
                workspace: this.workspace && !this.model.masked && this.model.space.isLocked !== 1,
                selected: this.selectedId === boxModel.id,
                onItemDrop: (raw: string, box: BoxSummary) => this.onItemDrop(raw, box),
                fullWidth: true,
                filesDir: this.filesDir,
                sharedHidden: this.boxHidden(boxModel.id),
                onOpen: (target: BoxSummary): void => {
                  this.onOpenBox(target);
                },
                onEdit: (target: BoxSummary): void => {
                  this.onEditBox(target);
                },
                onToggleExpand: (target: BoxSummary): void => {
                  this.onToggleBox(target);
                },
                onLongPressCard: (target: BoxSummary, rect: CardRect, trigger: CardTriggerInfo): void => {
                  this.onLongPressBox(target, rect, trigger);
                }
              })
            }, (boxModel: BoxCardModel): string => this.themeRev + '_' + boxModel.id + '_' +
              boxModel.masked + '_' + boxModel.box.isLocked + '_' + this.workspace + '_' +
              (this.selectedId === boxModel.id))
          }
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 8, bottom: 8 })
        .margin({ top: 10 })
        .borderRadius(18)
        .backgroundColor(this.colors().SURFACE_SOFT)
        .border({ width: 1, color: this.colors().SURFACE_TRAY })
        .transition(Motion.collapseTransition())
      }
    }
    .id(this.cardId())
    .width('100%')
  }
}