import { Context } from '@kit.AbilityKit';
import { FormSyncService } from './FormSyncService';
import { ExpiryReminderService } from './ExpiryReminderService';

export class ExpirySyncCoordinator {
  static async syncAll(context: Context, forceReminders: boolean = false): Promise<void> {
    try {
      await FormSyncService.refreshAllForms(context);
    } catch {
      // 卡片不可用时仍需对账提醒。
    }
    try {
      await ExpiryReminderService.syncReminders(context, forceReminders);
    } catch {
      // 业务写入已完成，系统服务失败不影响业务结果。
    }
  }
}
