import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { UserAuthService } from '../services/UserAuthService';
import { PrivacyLockPrefsService } from '../services/PrivacyLockPrefsService';

@Component
export struct PrivacySwitch {
  @StorageProp('themeRev') themeRev: number = 0;
  @StorageProp('appLockEnabled') appEnabled: boolean = false;
  @Prop app: boolean = false;
  @State busy: boolean = false;
  @Prop locked: boolean = false;
  onDraft: (value: boolean) => void = () => {};

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  private notifyUser(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch {
      console.warn('私密锁提示暂不可用');
    }
  }

  private async toggle(): Promise<void> {
    if (this.busy) return;
    const next = !(this.app ? this.appEnabled : this.locked);
    const ui = this.getUIContext();
    if (next && !UserAuthService.availableTypes().length) {
      this.notifyUser('请先在系统设置中启用指纹、人脸或锁屏密码');
      return;
    }
    if (!this.app) {
      this.onDraft(next);
      return;
    }
    const ctx = ui.getHostContext();
    if (!ctx) return;
    this.busy = true;
    try {
      if (!next && !await PrivacyLockPrefsService.verify(ctx, '关闭应用私密锁')) {
        this.notifyUser('未通过验证，私密锁仍开启');
        return;
      }
      if (!await PrivacyLockPrefsService.save(ctx, next)) {
        this.notifyUser('私密锁设置保存失败');
      }
    } finally {
      this.busy = false;
    }
  }

  build() {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(this.app ? '应用私密锁（指纹/人脸/锁屏密码）' : '私密锁')
          .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN)
        Text(this.app ? '冷启动或离开 5 秒后需验证身份' : '锁定时从桌面卡片、搜索和分享中隐藏')
          .fontSize(12).fontColor(this.colors().TEXT_SUB)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.app ? this.appEnabled : this.locked })
        .selectedColor(this.colors().PRIMARY).hitTestBehavior(HitTestMode.None).focusable(false)
    }.width('100%').padding({ top: 10, bottom: 6 }).enabled(!this.busy)
    .accessibilityGroup(true).accessibilityDescription((this.app ? this.appEnabled : this.locked) ? '已开启' : '已关闭')
    .onClick(() => this.toggle())
  }
}
