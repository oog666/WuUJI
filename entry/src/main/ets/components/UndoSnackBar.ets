import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';

/**
 * 删除成功后的撤销反馈条：显示“已删除「X」 + 撤销”，支持主动关闭或由宿主超时自动收起。
 */
@Component
export struct UndoSnackBar {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop message: string = '';
  @Prop busy: boolean = false;
  @Prop bottomOffset: number = 24;
  onUndo: () => void = () => {};
  onDismiss: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Text(this.message)
        .layoutWeight(1)
        .fontSize(13)
        .fontColor(this.colors().SNACK_TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.busy ? '撤销中…' : '撤销')
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors().SNACK_ACTION)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(10)
        .backgroundColor(this.colors().GLASS_BG)
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          if (!this.busy) {
            this.onUndo();
          }
        })
      Text('×')
        .fontSize(16)
        .fontColor(this.colors().SNACK_TEXT)
        .width(26)
        .height(26)
        .textAlign(TextAlign.Center)
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          if (!this.busy) {
            this.onDismiss();
          }
        })
    }
    .width('92%')
    .constraintSize({ maxWidth: 560 })
    .padding({ left: 16, right: 12, top: 12, bottom: 12 })
    .borderRadius(16)
    .backgroundColor(this.colors().SNACK_BG)
    .shadow({ radius: 18, color: this.colors().SHADOW_COLOR, offsetY: 6 })
    .alignItems(VerticalAlign.Center)
    .margin({ bottom: this.bottomOffset })
    .transition(Motion.snackBarTransition())
  }
}