import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';

/**
 * 通用破坏性操作确认弹窗（删除收纳处 / 收纳盒 / 物品，以及永久删除二次确认）。
 * - 点击遮罩、取消按钮、系统返回或 Esc 均视为取消（由宿主页面处理 Esc / 返回）
 * - busy 为 true 时禁用取消与确认，防止异步删除期间重复触发
 */
@Component
export struct DeleteConfirmDialog {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop title: string = '确认删除';
  @Prop targetName: string = '';
  @Prop lines: Array<string> = [];
  @Prop hint: string = '删除后可在「最近删除」中恢复。';
  @Prop confirmLabel: string = '确认删除';
  @Prop dangerColor: string = AppColors.BRICK;
  @Prop busy: boolean = false;
  @Prop errorText: string = '';
  onCancel: () => void = () => {};
  onConfirm: () => void = () => {};

  build() {
    Stack() {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column()
        // 略大于屏幕，避免整框缩放/上移转场时在边缘露出缝隙
        .width('112%')
        .height('112%')
        .backgroundColor(this.colors().SCRIM)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          if (!this.busy) {
            this.onCancel();
          }
        })

      Column({ space: 10 }) {
        Text(this.title)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().TEXT_MAIN)
          .alignSelf(ItemAlign.Start)

        Text(`「${this.targetName}」`)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().TEXT_MAIN)
          .lineHeight(22)
          .alignSelf(ItemAlign.Start)

        Scroll() {
        Column({ space: 4 }) {
          ForEach(this.lines, (line: string, index: number) => {
            Text(line)
              .fontSize(13)
              .lineHeight(20)
              .fontColor(this.colors().TEXT_SUB)
              .width('100%')
          }, (line: string, index: number): string => this.themeRev + '_' + (`${index}_${line}`))
        }
        .width('100%')
        .padding(12)
        .borderRadius(14)
        .backgroundColor(this.dangerColor === this.colors().BRICK ? this.colors().BRICK_SOFT : this.colors().PRIMARY_SOFT)
        .alignItems(HorizontalAlign.Start)
        }.constraintSize({ maxHeight: 180 }).width('100%')

        Text(this.hint)
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.colors().TEXT_AUX)
          .alignSelf(ItemAlign.Start)

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(12)
            .lineHeight(18)
            .fontColor(this.colors().BRICK)
            .width('100%')
            .padding(10)
            .borderRadius(12)
            .backgroundColor(this.colors().BRICK_SOFT)
        }

        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .backgroundColor(this.colors().INPUT_BG)
            .fontColor(this.colors().TEXT_SUB)
            .borderRadius(14)
            .enabled(!this.busy)
            .opacity(this.busy ? 0.5 : 1)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              if (!this.busy) {
                this.onCancel();
              }
            })
          Button(this.busy ? '处理中…' : this.confirmLabel)
            .layoutWeight(1.4)
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.dangerColor)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(14)
            .enabled(!this.busy)
            .opacity(this.busy ? 0.6 : 1)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              if (!this.busy) {
                this.onConfirm();
              }
            })
        }
        .width('100%')
        .margin({ top: 6 })
      }
      .width('86%')
      .constraintSize({ maxWidth: 420 })
      .padding(22)
      .borderRadius(24)
      .backgroundColor(this.colors().CARD_BG)
      .shadow({ radius: 24, color: this.colors().SHADOW_COLOR, offsetY: 8 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .transition(Motion.dialogTransition())
  }
}