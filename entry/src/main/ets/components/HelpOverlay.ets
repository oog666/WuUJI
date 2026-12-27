import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { HelpCatalog, HelpSection, HelpTopic } from '../common/HelpCatalog';
import { Motion } from '../common/Motion';

/**
 * 二级帮助界面状态中心：所有 HelpEntry 只负责写入主题 ID，
 * 各 @Entry 页面通过 @StorageLink('helpTopicId') 监听并渲染唯一的 HelpOverlay。
 * 返回键 / Esc 由页面在 onBackPress / handleKeyEvent 中优先关闭帮助。
 */
export class HelpCenter {
  static readonly STORAGE_KEY: string = 'helpTopicId';

  static open(topicId: string): void {
    if (!HelpCatalog.has(topicId)) {
      return;
    }
    AppStorage.setOrCreate<string>(HelpCenter.STORAGE_KEY, topicId);
  }

  static close(): void {
    // 未打开帮助时不再重复写 AppStorage，避免页面 onPageHide 触发其他页面的 @StorageLink 无谓重绘
    const current: string | undefined = AppStorage.get<string>(HelpCenter.STORAGE_KEY);
    if (current === undefined || current.length === 0) {
      return;
    }
    AppStorage.setOrCreate<string>(HelpCenter.STORAGE_KEY, '');
  }
}

/**
 * 二级帮助半屏弹层：
 * - 统一暖色手账风格：底部半屏面板（最大宽度 640、最大高度 78%），内部 Scroll 支持长内容滚动；
 * - 关闭入口：右上角关闭按钮、底部「关闭」按钮、点击遮罩空白处（返回键 / Esc 由宿主页面转发到 HelpCenter.close）；
 * - 动效复用 Motion.dialogTransition()，系统开启减弱动效时瞬时切换；
 * - 覆盖层独立于页面滚动容器，关闭后页面状态与滚动位置保持不变。
 */
@Component
export struct HelpOverlay {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop topicId: string = '';
  @Prop isWide: boolean = false;
  onClose: () => void = () => {};
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;

  private topicTitle(): string {
    const topic: HelpTopic | null = HelpCatalog.get(this.topicId);
    return topic !== null ? topic.title : '';
  }

  private topicSections(): Array<HelpSection> {
    const topic: HelpTopic | null = HelpCatalog.get(this.topicId);
    return topic !== null ? topic.sections : [];
  }

  @Builder
  SectionBlock(section: HelpSection, index: number) {
    Column({ space: 6 }) {
      Text(section.heading)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().PRIMARY_DEEP)
        .lineHeight(19)
        .width('100%')
        .textAlign(TextAlign.Start)
      ForEach(section.lines, (line: string, lineIndex: number) => {
        Row() {
          Column()
            .width(4)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.colors().CARD_STROKE)
            .margin({ top: 8, right: 8 })
            .flexShrink(0)
          Text(line)
            .fontSize(13.5)
            .lineHeight(21)
            .fontColor(this.colors().TEXT_SUB)
            .layoutWeight(1)
            .textAlign(TextAlign.Start)
            .wordBreak(WordBreak.BREAK_ALL)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (line: string, lineIndex: number): string => this.themeRev + '_' + (`${index}_${lineIndex}_${line}`))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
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

      if (this.topicTitle().length > 0) {
        Column() {
          Column()
            .width(36)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.colors().CARD_STROKE)
            .margin({ bottom: 12 })

          Row() {
            Column({ space: 2 }) {
              Text('帮助')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().PRIMARY)
                .letterSpacing(1.2)
                .width('100%')
                .textAlign(TextAlign.Start)
              Text(this.topicTitle())
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.colors().TEXT_MAIN)
                .lineHeight(25)
                .width('100%')
                .textAlign(TextAlign.Start)
                .wordBreak(WordBreak.BREAK_ALL)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(15)
                .fontColor([this.colors().TEXT_SUB])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.colors().INPUT_BG)
            .margin({ left: 12 })
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.onClose();
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          Scroll() {
            Column({ space: 16 }) {
              ForEach(this.topicSections(), (section: HelpSection, index: number) => {
                this.SectionBlock(section, index)
              }, (section: HelpSection, index: number): string => this.themeRev + '_' + (`${index}_${section.heading}`))
            }
            .width('100%')
            .padding({ top: 16, bottom: 4 })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .layoutWeight(1)
          .constraintSize({ minHeight: 0 })
          .align(Alignment.Top)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)

          Text('关闭')
            .width('100%')
            .height(42)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .fontColor(this.colors().TEXT_SUB)
            .backgroundColor(this.colors().INPUT_BG)
            .borderRadius(14)
            .margin({ top: 12 })
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
        .constraintSize({ maxWidth: this.isWide ? 560 : 640, maxHeight: '78%' })
        .padding({ left: 22, right: 22, top: 12, bottom: Math.max(18, this.safeBottomVp + 12) })
        .backgroundColor(this.colors().CARD_BG)
        .borderRadius({ topLeft: 26, topRight: 26 })
        .shadow({ radius: 28, color: this.colors().SHADOW_COLOR, offsetY: -4 })
        .margin({ bottom: this.isWide ? 24 : 0 })
        .onClick(() => {
          // 阻止点击面板内部冒泡到遮罩关闭
        })
      }
    }
    .width('100%')
    .height('100%')
    // 高于排序浮层（45）与长按菜单（40）等页面级浮层，保证帮助面板始终位于最上层
    .zIndex(60)
    .transition(Motion.dialogTransition())
  }
}