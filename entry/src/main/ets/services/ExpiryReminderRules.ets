import { effectiveExpiryDate } from '../common/InventoryRules';
import { categoryName } from '../common/CategoryTagRules';
import { CategoryCatalog } from '../common/Constants';
import { DateUtil } from '../common/DateUtil';
import { ReminderNodePolicy, ReminderScheduleSlot, ReminderSettings, SearchHitItem } from '../common/Types';

interface Candidate {
  hit: SearchHitItem;
  remaining: number;
  priority: number;
}

export class ExpiryReminderRules {
  static readonly MAX_SCHEDULED_SLOTS: number = 24;
  static readonly MIN_REMIND_DAYS: number = 1;
  static readonly MAX_REMIND_DAYS: number = 365;
  static readonly PRESET_REMIND_DAYS: number[] = [7, 15, 30, 60, 90];

  static defaultSettings(): ReminderSettings {
    return {
      enabled: false, notifyHour: 9, notifyMinute: 0, nodePolicy: ReminderNodePolicy.SOON_AND_DUE,
      categoryDefaults: { '食品': 7, '药品': 60, '耗材': 30, '数码': 30, '衣物': 30, '其他': 30 }
    };
  }

  static clampRemindDays(days: number): number {
    return Number.isFinite(days) ? Math.max(ExpiryReminderRules.MIN_REMIND_DAYS,
      Math.min(ExpiryReminderRules.MAX_REMIND_DAYS, Math.floor(days))) : 30;
  }

  static defaultRemindDaysForCategory(settings: ReminderSettings, category: string, categoryDefaultDays?: number): number {
    const override = settings.categoryDefaults?.[category];
    const days = Number.isFinite(override) ? override : categoryDefaultDays;
    if (days !== undefined && Number.isFinite(days)) return ExpiryReminderRules.clampRemindDays(days);
    return CategoryCatalog.ALL.includes(category) ? ExpiryReminderRules.defaultSettings().categoryDefaults[category] : 30;
  }

  static normalizeSettings(raw: ReminderSettings | null, knownCategories?: string[],
    defaultsByCategory?: Record<string, number>): ReminderSettings {
    const result = ExpiryReminderRules.defaultSettings();
    if (!raw) {
      raw = ExpiryReminderRules.defaultSettings();
      raw.categoryDefaults = {};
    }
    result.enabled = raw.enabled === true;
    if (Number.isInteger(raw.notifyHour) && raw.notifyHour >= 0 && raw.notifyHour < 24) {
      result.notifyHour = raw.notifyHour;
    }
    if (Number.isInteger(raw.notifyMinute) && raw.notifyMinute >= 0 && raw.notifyMinute < 60) {
      result.notifyMinute = raw.notifyMinute;
    }
    if (raw.nodePolicy === ReminderNodePolicy.SOON_ONLY || raw.nodePolicy === ReminderNodePolicy.THREE_STAGE) {
      result.nodePolicy = raw.nodePolicy;
    }
    if (knownCategories) result.categoryDefaults = {};
    const keys = knownCategories ?? Object.keys(raw.categoryDefaults ?? result.categoryDefaults);
    for (const key of keys) {
      const name = categoryName(key);
      if (!name) continue;
      result.categoryDefaults[name] =
        ExpiryReminderRules.defaultRemindDaysForCategory(raw, name, defaultsByCategory?.[name]);
    }
    return result;
  }

  static computeRemindStartDate(expiryDate: number, remindDays: number): number {
    if (!(expiryDate > 0)) {
      return 0;
    }
    // 按本地日历回退，跨夏令时仍落在目标日零点。
    const date = new Date(DateUtil.startOfDay(expiryDate));
    date.setDate(date.getDate() - remindDays);
    return date.getTime();
  }

  static buildDailyPlan(items: SearchHitItem[], settings: ReminderSettings, nowMs: number): ReminderScheduleSlot[] {
    const prefs = ExpiryReminderRules.normalizeSettings(settings);
    const groups = new Map<number, Map<string, Candidate>>();
    const add = (hit: SearchHitItem, remaining: number, priority: number): void => {
      const date = new Date(ExpiryReminderRules.computeRemindStartDate(effectiveExpiryDate(hit.item), remaining));
      const time = date.setHours(prefs.notifyHour, prefs.notifyMinute, 0, 0);
      if (!Number.isFinite(time) || time <= nowMs + 60000) {
        return;
      }
      let group = groups.get(time);
      if (!group) {
        group = new Map<string, Candidate>();
        groups.set(time, group);
      }
      const previous = group.get(hit.item.id);
      if (!previous || previous.priority < priority ||
        (previous.priority === priority && previous.remaining > remaining)) {
        group.set(hit.item.id, { hit, remaining, priority });
      }
    };
    for (const hit of items) {
      if (!(effectiveExpiryDate(hit.item) > 0)) {
        continue;
      }
      const rawDays = hit.item.remindDays;
      const days = Number.isInteger(rawDays) && rawDays > 0 ? rawDays : 30;
      add(hit, days, 0);
      if (prefs.nodePolicy === ReminderNodePolicy.THREE_STAGE && days > 3) {
        add(hit, 3, 1);
      }
      if (prefs.nodePolicy !== ReminderNodePolicy.SOON_ONLY) {
        add(hit, 0, 2);
      }
    }
    const times = Array.from(groups.keys()).sort((a: number, b: number) => a - b);
    const slots: ReminderScheduleSlot[] = [];
    for (const time of times.slice(0, ExpiryReminderRules.MAX_SCHEDULED_SLOTS)) {
      const group = groups.get(time);
      if (group) {
        slots.push(ExpiryReminderRules.makeSlot(time, Array.from(group.values())));
      }
    }
    return slots;
  }

  private static makeSlot(time: number, candidates: Candidate[]): ReminderScheduleSlot {
    candidates.sort((a: Candidate, b: Candidate): number => {
      return b.priority - a.priority || a.remaining - b.remaining ||
        (a.hit.item.id < b.hit.item.id ? -1 : a.hit.item.id > b.hit.item.id ? 1 : 0);
    });
    const date = new Date(time);
    const first = candidates[0];
    const hit = first.hit;
    const count = candidates.length;
    const boxId = count === 1 ? hit.boxId : '';
    const title = first.remaining === 0 ? '今天到期：' : '临期提醒：';
    const location = hit.spaceName.trim() ? hit.spaceName.trim() + ' · ' + hit.boxName : hit.boxName;
    const detail = first.remaining === 0 ? '请及时检查或处理' : `剩余 ${first.remaining} 天`;
    return {
      dayKey: DateUtil.localDayKey(time), year: date.getFullYear(), month: date.getMonth() + 1,
      day: date.getDate(), hour: date.getHours(), minute: date.getMinutes(), triggerAt: time,
      notificationId: date.getFullYear() * 10000 + (date.getMonth() + 1) * 100 + date.getDate(),
      title: count === 1 ? title + hit.item.name : `今日有 ${count} 件物品需关注有效期`,
      content: count === 1 ? `${location}，${detail}` :
        `${hit.item.name}、${candidates[1].hit.item.name}，共 ${count} 件`,
      itemCount: count, targetBoxId: boxId, targetUri: boxId ? 'spotbox://open?boxId=' + boxId : ''
    };
  }

  static computePlanSignature(slots: ReminderScheduleSlot[]): string {
    // 固定字段顺序，避免对象构造顺序影响对账。
    const data = JSON.stringify(slots.map((s: ReminderScheduleSlot): Array<string | number> =>
      [s.dayKey, s.year, s.month, s.day, s.hour, s.minute, s.triggerAt, s.notificationId,
        s.title, s.content, s.itemCount, s.targetBoxId, s.targetUri]));
    // 仅用于变更检测，避免长名称使偏好值过大或保存明文物品信息。
    let left = 2166136261;
    let right = 5381;
    for (let i = 0; i < data.length; i++) {
      const code = data.charCodeAt(i);
      left = Math.imul(left ^ code, 16777619);
      right = (Math.imul(right, 33) + code) | 0;
    }
    return `v1-${data.length}-${left >>> 0}-${right >>> 0}`;
  }

  static formatNextReminderHint(slot: ReminderScheduleSlot | number): string {
    const time = typeof slot === 'number' ? slot : slot.triggerAt;
    return time > 0 ? '下次提醒 ' + DateUtil.formatDateTime(time) : '暂无提醒';
  }
}
