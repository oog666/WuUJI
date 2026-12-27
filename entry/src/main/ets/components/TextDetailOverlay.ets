import { ThemePalette } from '../common/ThemeCatalog';
import { pasteboard } from '@kit.BasicServicesKit';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { TextDetailPayload, TextPreviewUtil } from '../common/TextPreviewUtil';

@Component
export struct TextDetailOverlay {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop badge: string = '完整内容';
  @Prop titleText: string = '';
  @Prop subtitleText: string = '';
  @Prop metaText: string = '';
  @Prop accentColor: string = AppColors.PRIMARY;
  onClose: () => void = () => {
  };

  private fullCopyText(): string {
    return TextPreviewUtil.joinCopyText(TextPreviewUtil.buildPayload(
      this.badge,
      this.titleText,
      this.subtitleText,
      this.metaText,
      this.accentColor
    ));
  }

  private async copyAll(): Promise<void> {
    const text: string = this.fullCopyText();
    if (text.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({ message: '已复制完整内容' });
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: '复制失败，请长按文字手动复制' });
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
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
          this.onClose();
        })

      Column({ space: 14 }) {
        Row({ space: 8 }) {
          Row({ space: 6 }) {
            Column()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(this.accentColor)
            Text(this.badge.length > 0 ? this.badge : '完整内容')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.accentColor)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(999)
          .backgroundColor(this.colors().SURFACE_SOFT)
          .constraintSize({ maxWidth: '80%' })

          Blank()

          Column() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([this.colors().TEXT_SUB])
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.colors().CHIP_BG)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Column({ space: 10 }) {
            if (this.titleText.length > 0) {
              Text(this.titleText)
                .fontSize(17.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.colors().TEXT_MAIN)
                .lineHeight(26)
                .wordBreak(WordBreak.BREAK_ALL)
                .copyOption(CopyOptions.LocalDevice)
                .width('100%')
            }

            if (this.subtitleText.length > 0) {
              Text(this.subtitleText)
                .fontSize(13.5)
                .fontColor(this.colors().TEXT_SUB)
                .lineHeight(21)
                .wordBreak(WordBreak.BREAK_ALL)
                .copyOption(CopyOptions.LocalDevice)
                .width('100%')
                .padding(12)
                .borderRadius(14)
                .backgroundColor(this.colors().PAGE_BG)
                .border({ width: 1, color: this.colors().CARD_STROKE })
            }

            if (this.metaText.length > 0) {
              Text(this.metaText)
                .fontSize(12)
                .fontColor(this.colors().TEXT_AUX)
                .lineHeight(18)
                .wordBreak(WordBreak.BREAK_ALL)
                .copyOption(CopyOptions.LocalDevice)
                .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .constraintSize({ maxHeight: 380 })
        .scrollBar(BarState.Auto)

        Row({ space: 10 }) {
          Text('复制内容')
            .layoutWeight(1)
            .constraintSize({ minHeight: 42 })
            .padding({ left: 10, right: 10, top: 10, bottom: 10 })
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.colors().PRIMARY_SOFT)
            .fontColor(this.colors().PRIMARY_DEEP)
            .borderRadius(14)
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.copyAll();
            })

          Text('知道了')
            .layoutWeight(1)
            .constraintSize({ minHeight: 42 })
            .padding({ left: 10, right: 10, top: 10, bottom: 10 })
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.colors().PRIMARY)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(14)
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
      }
      .width('86%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 16, bottom: 18 })
      .borderRadius(22)
      .backgroundColor(this.colors().CARD_BG)
      .border({ width: 1, color: this.colors().SURFACE_TRAY })
      .shadow({ radius: 26, color: this.colors().SHADOW_COLOR, offsetY: 10 })
      .onClick(() => {
        // 阻止点击卡片内部穿透关闭
      })
    }
    .width('100%')
    .height('100%')
    .transition(Motion.dialogTransition())
  }
}

export function createTextDetail(
  badge: string,
  title: string,
  subtitle: string = '',
  metaLine: string = '',
  accentColor: string = AppColors.PRIMARY
): TextDetailPayload {
  const payload: TextDetailPayload = {
    badge: badge,
    title: title,
    subtitle: subtitle,
    metaLine: metaLine,
    accentColor: accentColor
  };
  return payload;
}