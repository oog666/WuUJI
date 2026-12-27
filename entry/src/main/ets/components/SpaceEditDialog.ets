import { PrivacySwitch } from './PrivacySwitch';
import { IconPicker } from './IconPicker';
import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors, BackupLimits } from '../common/Constants';
import { Motion } from '../common/Motion';

@Component
export struct SpaceEditDialog {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop initialLocked: boolean = false;
  @State draftLocked: boolean = false;
  @Prop initialName: string = '';
  @Prop initialColor: string = AppColors.PRIMARY;
  @Prop dialogTitle: string = '新建空间';
  @Prop showDelete: boolean = false;
  @State draftName: string = '';
  @State draftColor: string = AppColors.PRIMARY;
  @Prop initialIcon: string = 'home';
  @State draftIcon: string = 'home';
  onCancel: () => void = () => {};
  onConfirm: (name: string, color: string, icon: string, locked: boolean) => void = () => {};
  onDelete: () => void = () => {};

  aboutToAppear(): void {
    this.draftLocked = this.initialLocked;
    this.draftName = this.initialName;
    this.draftColor = this.initialColor;
    this.draftIcon = this.initialIcon;
  }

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
          this.onCancel();
        })
      Scroll() {
        Column() {
        Text(this.dialogTitle)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().TEXT_MAIN)
        TextInput({ text: this.draftName, placeholder: '收纳处名称' })
          .maxLength(BackupLimits.MAX_NAME_LENGTH)
          .height(48)
          .margin({ top: 16 })
          .backgroundColor(this.colors().CHIP_BG)
          .borderRadius(14)
          .fontColor(this.colors().TEXT_MAIN)
          .placeholderColor(this.colors().TEXT_AUX)
          .caretColor(this.colors().PRIMARY)
          .onChange((value: string) => {
            this.draftName = value;
          })
        Text('主题色')
          .fontSize(13)
          .fontColor(this.colors().TEXT_SUB)
          .margin({ top: 16 })
        IconPicker({ icon: $draftIcon, color: $draftColor, space: true })
        PrivacySwitch({ locked: this.draftLocked, onDraft: (value: boolean) => { this.draftLocked = value; } })
        Row({ space: 12 }) {
          Button('取消')
            .layoutWeight(1)
            .height(46)
            .backgroundColor(this.colors().INPUT_BG)
            .fontColor(this.colors().TEXT_SUB)
            .borderRadius(14)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.onCancel();
            })
          Button('保存')
            .layoutWeight(1)
            .height(46)
            .backgroundColor(this.colors().PRIMARY)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(14)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              const trimmed: string = this.draftName.trim();
              if (trimmed.length === 0) {
                return;
              }
              this.onConfirm(trimmed, this.draftColor, this.draftIcon, this.draftLocked);
            })
        }
        .width('100%')
        .margin({ top: 24 })
        if (this.showDelete) {
          Text('删除该收纳处及其箱盒物品')
            .fontSize(13)
            .fontColor(this.colors().BRICK)
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 16 })
            .onClick(() => {
              this.onDelete();
            })
        }
        }.width('100%').alignItems(HorizontalAlign.Start)
      }
      .width('86%')
      .constraintSize({ maxWidth: 420, maxHeight: '90%' })
      .padding(22)
      .borderRadius(24)
      .backgroundColor(this.colors().CARD_BG)
      .shadow({ radius: 24, color: this.colors().SHADOW_COLOR, offsetY: 8 })
    }
    .width('100%')
    .height('100%')
    .transition(Motion.dialogTransition())
  }
}
