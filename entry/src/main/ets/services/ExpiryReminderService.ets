import { common, Context } from '@kit.AbilityKit';
import { reminderAgentManager as agent } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { AppConstants } from '../common/Constants';
import { ReminderScheduleSlot, ReminderSyncReport } from '../common/Types';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { ExpiryReminderRules } from './ExpiryReminderRules';
import { ReminderPrefsService as Prefs } from './ReminderPrefsService';

export class ExpiryReminderService {
  private static readonly GROUP: string = 'spotbox_expiry_digest';
  private static running: Promise<ReminderSyncReport> | null = null;
  private static pending: Context | null = null;
  private static forcePending: boolean = false;

  static isAgentSupported(): boolean {
    try {
      return canIUse('SystemCapability.Notification.ReminderAgent');
    } catch {
      return false;
    }
  }

  static isNotificationEnabled(): boolean {
    try {
      return notificationManager.isNotificationEnabledSync();
    } catch {
      return false;
    }
  }

  static async requestNotificationEnable(uiContext: common.UIAbilityContext): Promise<boolean> {
    if (ExpiryReminderService.isNotificationEnabled()) {
      return true;
    }
    try {
      await notificationManager.requestEnableNotification(uiContext);
    } catch {
      // 拒绝或系统不再弹窗时，以系统实际授权状态为准。
    }
    if (ExpiryReminderService.isNotificationEnabled()) {
      return true;
    }
    await Prefs.saveLastSyncReport(uiContext, ExpiryReminderService.report('notifications_off',
      '系统通知未开启，请在系统设置中允许物迹发送通知'));
    return false;
  }

  private static report(status: string, message: string, count: number = 0, next: number = 0): ReminderSyncReport {
    return { status, message, scheduledCount: count, nextTriggerAt: next, updatedAt: Date.now() };
  }

  private static failure(code: number, count: number = 0, next: number = 0): ReminderSyncReport {
    let message = '提醒服务暂不可用，请稍后重试';
    if (code === 201) {
      message = '需开启代理提醒能力并重新生成签名 Profile';
    } else if (code === 1700001) {
      message = '系统通知未开启';
    } else if (code === 1700002) {
      message = '系统提醒数量达上限';
    }
    return ExpiryReminderService.report('error', message, count, next);
  }

  static syncReminders(context: Context, force: boolean = false): Promise<ReminderSyncReport> {
    ExpiryReminderService.pending = context;
    ExpiryReminderService.forcePending = ExpiryReminderService.forcePending || force;
    if (!ExpiryReminderService.running) {
      ExpiryReminderService.running = ExpiryReminderService.drain();
    }
    return ExpiryReminderService.running;
  }

  private static async drain(): Promise<ReminderSyncReport> {
    let report = ExpiryReminderService.report('idle', '');
    try {
      while (ExpiryReminderService.pending !== null) {
        const context = ExpiryReminderService.pending;
        const force = ExpiryReminderService.forcePending;
        ExpiryReminderService.pending = null;
        ExpiryReminderService.forcePending = false;
        try {
          report = await ExpiryReminderService.reconcile(context, force);
        } catch (err) {
          report = ExpiryReminderService.failure((err as BusinessError)?.code);
        }
        if (report.status === 'disabled' && !force) {
          const lastReport = Prefs.loadLastSyncReport(context);
          if (lastReport.status === report.status && lastReport.message === report.message &&
            lastReport.scheduledCount === 0 && lastReport.nextTriggerAt === 0) {
            report = lastReport;
            continue;
          }
        }
        await Prefs.saveLastSyncReport(context, report);
      }
      return report;
    } finally {
      ExpiryReminderService.running = null;
    }
  }

  private static async reconcile(context: Context, force: boolean): Promise<ReminderSyncReport> {
    const settings = Prefs.loadSettings(context);
    const ids = Prefs.loadReminderIds(context);
    const lastSignature = Prefs.loadLastPlanSignature(context);
    const disabled = ExpiryReminderService.report('disabled', '到期提醒已关闭');
    if (!settings.enabled && !force && ids.length === 0 && lastSignature.length === 0) {
      return disabled;
    }
    if (!settings.enabled && lastSignature.length > 0) {
      await Prefs.saveLastPlanSignature(context, '');
    }
    if (!ExpiryReminderService.isAgentSupported()) {
      return settings.enabled ? ExpiryReminderService.report('unsupported', '当前设备不支持代理提醒') : disabled;
    }
    if (settings.enabled && !ExpiryReminderService.isNotificationEnabled()) {
      return ExpiryReminderService.failure(1700001);
    }
    const slots: ReminderScheduleSlot[] = settings.enabled ? ExpiryReminderRules.buildDailyPlan(
      await SpotBoxRepository.listExpiryItems(context), settings, Date.now()) : [];
    const signature = ExpiryReminderRules.computePlanSignature(slots);
    const owned = new Set<number>();
    let queryError = 0;
    try {
      const valid = await agent.getAllValidReminders();
      for (const info of valid) {
        if (info.reminderReq.groupId === ExpiryReminderService.GROUP) {
          owned.add(info.reminderId);
        }
      }
    } catch (err) {
      queryError = (err as BusinessError)?.code || -1;
      if (settings.enabled) {
        return ExpiryReminderService.failure(queryError);
      }
    }
    const next = slots.length > 0 ? slots[0].triggerAt : 0;
    if (settings.enabled && !force && signature === lastSignature &&
      ids.length === slots.length && new Set(ids).size === ids.length && owned.size === ids.length &&
      ids.every((id: number) => owned.has(id))) {
      return ExpiryReminderService.report('unchanged', '提醒计划已是最新', ids.length, next);
    }
    if (settings.enabled) {
      await Prefs.saveLastPlanSignature(context, '');
    }
    const remaining: number[] = [];
    let cancelError = queryError;
    for (const id of Array.from(new Set(ids.concat(Array.from(owned))))) {
      try {
        await agent.cancelReminder(id);
      } catch (err) {
        const code = (err as BusinessError)?.code;
        if (code !== 1700003) {
          remaining.push(id);
          cancelError = code || -1;
        }
      }
    }
    await Prefs.saveReminderIds(context, remaining);
    if (!settings.enabled) {
      if (cancelError !== 0) {
        disabled.message += '，清理待重试：' + ExpiryReminderService.failure(cancelError).message;
      }
      return disabled;
    }
    if (cancelError !== 0) {
      return ExpiryReminderService.failure(cancelError);
    }
    const published: number[] = [];
    try {
      for (const slot of slots) {
        const request: agent.ReminderRequestCalendar = {
          reminderType: agent.ReminderType.REMINDER_TYPE_CALENDAR,
          dateTime: { year: slot.year, month: slot.month, day: slot.day, hour: slot.hour, minute: slot.minute, second: 0 },
          notificationId: slot.notificationId, groupId: ExpiryReminderService.GROUP,
          title: slot.title, content: slot.content, wantAgent: ExpiryReminderService.target(slot),
          ringDuration: 0, snoozeTimes: 0, tapDismissed: true,
          slotType: notificationManager.SlotType.SERVICE_INFORMATION,
          actionButton: [{ title: '知道了', type: agent.ActionButtonType.ACTION_BUTTON_TYPE_CLOSE }]
        };
        published.push(await agent.publishReminder(request));
      }
    } catch (err) {
      await Prefs.saveReminderIds(context, published);
      return ExpiryReminderService.failure((err as BusinessError)?.code, published.length, published.length ? next : 0);
    }
    if (!await Prefs.saveReminderIds(context, published) || !await Prefs.saveLastPlanSignature(context, signature)) {
      return ExpiryReminderService.report('error', '提醒记录保存失败，将在下次同步时核对', published.length, next);
    }
    return ExpiryReminderService.report('scheduled', '提醒计划已同步', published.length, next);
  }

  private static target(slot?: ReminderScheduleSlot): agent.WantAgent {
    const target: agent.WantAgent = {
      pkgName: AppConstants.BUNDLE_NAME, abilityName: AppConstants.ABILITY_NAME, parameters: { 'targetTab': 1 }
    };
    if (slot && slot.targetBoxId.length > 0) {
      target.uri = slot.targetUri;
      target.parameters = { 'targetTab': 1, 'boxId': slot.targetBoxId };
    }
    return target;
  }

  static async sendTestReminder(context: Context): Promise<ReminderSyncReport> {
    if (!ExpiryReminderService.isAgentSupported()) {
      return ExpiryReminderService.report('unsupported', '当前设备不支持代理提醒');
    }
    if (!ExpiryReminderService.isNotificationEnabled()) {
      return ExpiryReminderService.failure(1700001);
    }
    try {
      const request: agent.ReminderRequestTimer = {
        reminderType: agent.ReminderType.REMINDER_TYPE_TIMER, triggerTimeInSeconds: 5,
        title: '物迹 · 测试提醒', content: '点击查看临期物品', wantAgent: ExpiryReminderService.target(),
        notificationId: 1, ringDuration: 0, snoozeTimes: 0, tapDismissed: true,
        slotType: notificationManager.SlotType.SERVICE_INFORMATION
      };
      await agent.publishReminder(request);
      return ExpiryReminderService.report('test', '测试提醒将在 5 秒后触发', 1, Date.now() + 5000);
    } catch (err) {
      return ExpiryReminderService.failure((err as BusinessError)?.code);
    }
  }
}
