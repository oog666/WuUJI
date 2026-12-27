import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';
import { RdbHelper } from '../data/RdbHelper';
import { FormSyncService } from '../services/FormSyncService';

export default class SpotBoxBackupExtensionAbility extends BackupExtensionAbility {
  async onBackup(): Promise<void> {}

  async onRestore(bundleVersion: BundleVersion): Promise<void> {
    await RdbHelper.getStore(this.context);
    try {
      await FormSyncService.refreshAllForms(this.context);
    } catch {
      console.warn('恢复完成，桌面卡片刷新失败');
    }
  }

  async onRelease(scenario: number): Promise<void> {}
}
