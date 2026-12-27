import { CategoryEntity } from '../common/Types';
import { categoryName } from '../common/CategoryTagRules';
import { Context } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { ReminderSettings, ReminderSyncReport } from '../common/Types';
import { ExpiryReminderRules } from './ExpiryReminderRules';

export class ReminderPrefsService {
  private static store(context: Context): preferences.Preferences {
    return preferences.getPreferencesSync(context, { name: 'spotbox_reminder_prefs' });
  }

  private static read(context: Context, key: string): string {
    try {
      const value = ReminderPrefsService.store(context).getSync(key, '');
      return typeof value === 'string' ? value : '';
    } catch {
      return '';
    }
  }

  private static async write(context: Context, key: string, value: Object): Promise<boolean> {
    try {
      const store = ReminderPrefsService.store(context);
      store.putSync(key, JSON.stringify(value));
      await store.flush();
      return true;
    } catch {
      return false;
    }
  }

  static loadSettings(context: Context, categories?: CategoryEntity[]): ReminderSettings {
    let raw: ReminderSettings | null = null;
    try {
      raw = JSON.parse(ReminderPrefsService.read(context, 'settings')) as ReminderSettings;
    } catch {
      // No saved overrides on first launch.
    }
    if (!categories || categories.length === 0) return ExpiryReminderRules.normalizeSettings(raw);
    const defaults: Record<string, number> = {};
    for (const c of categories) {
      const name = categoryName(c.name);
      if (name) defaults[name] = c.defaultRemindDays;
    }
    return ExpiryReminderRules.normalizeSettings(raw, Object.keys(defaults), defaults);
  }

  static saveSettings(context: Context, settings: ReminderSettings): Promise<boolean> {
    return ReminderPrefsService.write(context, 'settings', ExpiryReminderRules.normalizeSettings(settings));
  }

  static loadReminderIds(context: Context): number[] {
    try {
      const ids = JSON.parse(ReminderPrefsService.read(context, 'reminderIds')) as number[];
      return Array.isArray(ids) ? ids.filter((id: number) => Number.isSafeInteger(id) && id >= 0) : [];
    } catch {
      return [];
    }
  }

  static saveReminderIds(context: Context, ids: number[]): Promise<boolean> {
    return ReminderPrefsService.write(context, 'reminderIds', ids);
  }

  static loadLastPlanSignature(context: Context): string {
    try {
      const value = JSON.parse(ReminderPrefsService.read(context, 'lastPlanSignature')) as string;
      return typeof value === 'string' ? value : '';
    } catch {
      return '';
    }
  }

  static saveLastPlanSignature(context: Context, signature: string): Promise<boolean> {
    return ReminderPrefsService.write(context, 'lastPlanSignature', signature);
  }

  static loadLastSyncReport(context: Context): ReminderSyncReport {
    const fallback: ReminderSyncReport = {
      status: 'idle', scheduledCount: 0, nextTriggerAt: 0, message: '', updatedAt: 0
    };
    try {
      const report = JSON.parse(ReminderPrefsService.read(context, 'lastSyncReport')) as ReminderSyncReport;
      return typeof report.status === 'string' && typeof report.message === 'string' &&
        Number.isInteger(report.scheduledCount) && report.scheduledCount >= 0 &&
        Number.isFinite(report.nextTriggerAt) && Number.isFinite(report.updatedAt) ? report : fallback;
    } catch {
      return fallback;
    }
  }

  static saveLastSyncReport(context: Context, report: ReminderSyncReport): Promise<boolean> {
    return ReminderPrefsService.write(context, 'lastSyncReport', report);
  }
}
