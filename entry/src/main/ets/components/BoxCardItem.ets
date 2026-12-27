import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { BoxCardModel } from '../common/HomeCardModels';
import { BoxSummary, CardRect, CardTriggerInfo } from '../common/Types';
import { BoxCardVisual } from './SharedCardVisuals';

/**
 * 收纳盒卡片（响应式模型 + 共享视觉包装）：
 * - 通过 @ObjectLink BoxCardModel 接收最新数据快照，仅局部刷新当前收纳盒；
 * - 视觉部分全部由 BoxCardVisual 承担，与长按悬浮层使用同一套组件；
 * - sharedHidden=true 时以 opacity 隐藏视觉但保留列表占位与高度。
 */
@Component
export struct BoxCardItem {
  @StorageProp('themeRev') themeRev: number = 0;
  @Prop workspace: boolean = false;
  @Prop selected: boolean = false;
  onItemDrop: (raw: string, box: BoxSummary) => void = () => {};

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  private drop(extra?: string): void {
    if (!extra || extra.length > 1024 || !this.workspace || this.model.masked || this.model.box.isLocked === 1) return;
    try {
      if (extra.startsWith('spotbox_drag_item:')) {
        this.onItemDrop(extra, this.model.box);
        return;
      }
      const info = JSON.parse(extra) as DragItemInfo;
      if (typeof info.extraInfo === 'string') this.onItemDrop(info.extraInfo, this.model.box);
    } catch {
      // 忽略其他拖放格式。
    }
  }

  @ObjectLink model: BoxCardModel;
  @Prop fullWidth: boolean = false;
  @Prop filesDir: string = '';
  @Prop sharedHidden: boolean = false;
  onOpen: (box: BoxSummary) => void = () => {};
  onEdit: (box: BoxSummary) => void = () => {};
  onToggleExpand: (box: BoxSummary) => void = () => {};
  onLongPressCard: (box: BoxSummary, rect: CardRect, trigger: CardTriggerInfo) => void = () => {};

  build() {
    if (this.workspace && !this.model.masked && this.model.box.isLocked !== 1) {
      Column() {
        this.card()
      }.width('100%').borderRadius(18)
      .border({ width: this.selected ? 2 : 0, color: this.colors().PRIMARY })
      .onDrop((_event: DragEvent, extra?: string) => this.drop(extra))
    } else {
      this.card()
    }
  }

  @Builder
  private card() {
    Column() {
      BoxCardVisual({
        box: this.model.box,
        masked: this.model.masked,
        expanded: this.model.expanded,
        fullWidth: this.fullWidth,
        filesDir: this.filesDir,
        interactive: true,
        showShadow: true,
        onOpen: (target: BoxSummary): void => {
          this.onOpen(target);
        },
        onEdit: (target: BoxSummary): void => {
          this.onEdit(target);
        },
        onToggleExpand: (target: BoxSummary): void => {
          this.onToggleExpand(target);
        },
        onLongPressCard: (target: BoxSummary, rect: CardRect, trigger: CardTriggerInfo): void => {
          this.onLongPressCard(target, rect, trigger);
        }
      })
    }
    .width(this.fullWidth ? '100%' : 228)
    .opacity(this.sharedHidden ? 0 : 1)
  }
}