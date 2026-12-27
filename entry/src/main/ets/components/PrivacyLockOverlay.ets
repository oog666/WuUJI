import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { PrivacyLockPrefsService } from '../services/PrivacyLockPrefsService';

@Component
export struct PrivacyLockOverlay {
  @StorageProp('themeRev') themeRev: number = 0;
  @Prop unlockKeys: string[] = [];
  @State busy: boolean = false;
  @State failed: boolean = false;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  private async unlock(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.failed = !await PrivacyLockPrefsService.verify(this.getUIContext().getHostContext(), '解锁私密空间', this.unlockKeys);
    this.busy = false;
    if (!this.failed) AppStorage.setOrCreate('privacyCovered', false);
  }

  build() {
    Column() {
      Column({ space: 16 }) {
        Row().width(48).height(6).borderRadius(3).backgroundColor(this.colors().PRIMARY)
        Text('🔒').fontSize(42)
        Text('私密空间').fontSize(25).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
        Text(this.failed ? '未能验证身份，请重试' : '验证身份后继续查看收纳手账')
          .fontColor(this.failed ? this.colors().BRICK : this.colors().TEXT_SUB).fontSize(14)
        Button(this.busy ? '验证中…' : (this.failed ? '重新验证' : '点击解锁'))
          .width('100%').height(46).backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
          .enabled(!this.busy).defaultFocus(true).onClick(() => this.unlock())
      }.width('84%').constraintSize({ maxWidth: 360 }).padding(28).borderRadius(24)
      .backgroundColor(this.colors().CARD_BG).shadow({ radius: 22, color: this.colors().SHADOW_COLOR, offsetY: 8 })
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    .backgroundColor(this.colors().PAGE_BG).hitTestBehavior(HitTestMode.Block)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
