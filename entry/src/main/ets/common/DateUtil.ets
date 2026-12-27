import { ExpiryInput } from './Types';
import { effectiveExpiryDate, addMonthsClamped } from './InventoryRules';
import { ExpiryLevel } from './Types';

export class DateUtil {
  static itemDaysText(item: ExpiryInput): string {
    return DateUtil.daysText(effectiveExpiryDate(item));
  }

  static readonly DAY_MS: number = 24 * 60 * 60 * 1000;

  static startOfDay(timestamp: number): number {
    const d: Date = new Date(timestamp);
    d.setHours(0, 0, 0, 0);
    return d.getTime();
  }

  static todayStart(): number {
    return DateUtil.startOfDay(Date.now());
  }

  /** 本地自然日缓存标识：跨午夜后值变化，用于让临期列表、角标与剩余天数缓存失效 */
  static localDayKey(timestamp: number = Date.now()): string {
    const d: Date = new Date(timestamp);
    return `${d.getFullYear()}-${DateUtil.pad2(d.getMonth() + 1)}-${DateUtil.pad2(d.getDate())}`;
  }

  static hasLocalDayChanged(previousKey: string, now: number = Date.now()): boolean {
    return previousKey.length === 0 || previousKey !== DateUtil.localDayKey(now);
  }

  /** 距离下一个本地午夜（加少量缓冲避免定时器提前触发）的毫秒数 */
  static nextLocalMidnightDelayMs(now: number = Date.now()): number {
    const d: Date = new Date(now);
    const next: Date = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1, 0, 0, 0, 80);
    const delay: number = next.getTime() - now;
    return delay > 0 ? delay : 1000;
  }

  static daysLeft(expiryDate: number): number {
    if (expiryDate <= 0) {
      return 999999;
    }
    return DateUtil.calendarDays(expiryDate, Date.now());
  }

  static calendarDays(end: number, start: number): number {
    const a = new Date(end);
    const b = new Date(start);
    return (Date.UTC(a.getFullYear(), a.getMonth(), a.getDate()) -
      Date.UTC(b.getFullYear(), b.getMonth(), b.getDate())) / DateUtil.DAY_MS;
  }

  static isAlert(item: ExpiryInput, remindDays: number, today: number): boolean {
    const level = DateUtil.levelOf(effectiveExpiryDate(item), remindDays, today);
    return level === ExpiryLevel.SOON || level === ExpiryLevel.EXPIRED;
  }

  static levelOf(expiryDate: number, remindDays: number, today: number = Date.now()): ExpiryLevel {
    if (expiryDate <= 0) {
      return ExpiryLevel.NONE;
    }
    const left: number = DateUtil.calendarDays(expiryDate, today);
    if (left < 0) {
      return ExpiryLevel.EXPIRED;
    }
    const remind: number = remindDays > 0 ? remindDays : 30;
    if (left <= remind) {
      return ExpiryLevel.SOON;
    }
    return ExpiryLevel.SAFE;
  }

  static formatDate(timestamp: number): string {
    if (timestamp <= 0) {
      return '未设置';
    }
    const d: Date = new Date(timestamp);
    const y: number = d.getFullYear();
    const m: number = d.getMonth() + 1;
    const day: number = d.getDate();
    return `${y}-${DateUtil.pad2(m)}-${DateUtil.pad2(day)}`;
  }

  static formatDateTime(timestamp: number): string {
    if (timestamp <= 0) {
      return '未知时间';
    }
    const d: Date = new Date(timestamp);
    const y: number = d.getFullYear();
    const m: number = d.getMonth() + 1;
    const day: number = d.getDate();
    const h: number = d.getHours();
    const min: number = d.getMinutes();
    return `${y}-${DateUtil.pad2(m)}-${DateUtil.pad2(day)} ${DateUtil.pad2(h)}:${DateUtil.pad2(min)}`;
  }

  static formatCompactDate(timestamp: number): string {
    const d: Date = new Date(timestamp);
    const y: number = d.getFullYear();
    const m: number = d.getMonth() + 1;
    const day: number = d.getDate();
    return `${y}${DateUtil.pad2(m)}${DateUtil.pad2(day)}`;
  }

  static pad2(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  static daysText(expiryDate: number): string {
    if (expiryDate <= 0) {
      return '长期';
    }
    const left: number = DateUtil.daysLeft(expiryDate);
    if (left < 0) {
      return `已过期 ${Math.abs(left)} 天`;
    }
    if (left === 0) {
      return '今天到期';
    }
    return `剩 ${left} 天`;
  }

  static addMonths(timestamp: number, months: number): number {
    return addMonthsClamped(timestamp || Date.now(), months);
  }

  static addYears(timestamp: number, years: number): number {
    return DateUtil.addMonths(timestamp, years * 12);
  }

  static validateYmd(year: number, month: number, day: number): number {
    if (year < 2020 || year > 2040) {
      return 0;
    }
    if (month < 1 || month > 12) {
      return 0;
    }
    if (day < 1 || day > 31) {
      return 0;
    }
    const date: Date = new Date(year, month - 1, day, 0, 0, 0, 0);
    if (date.getMonth() !== month - 1 || date.getDate() !== day) {
      return 0;
    }
    return date.getTime();
  }

  private static collectAllDates(text: string): Array<number> {
    const results: Array<number> = [];
    const pattern: RegExp = new RegExp('(20\\d{2})\\s*[-/.年]\\s*(\\d{1,2})\\s*[-/.月]\\s*(\\d{1,2})', 'g');
    let match: RegExpExecArray | null = pattern.exec(text);
    while (match !== null) {
      const ts: number = DateUtil.validateYmd(Number.parseInt(match[1], 10),
        Number.parseInt(match[2], 10), Number.parseInt(match[3], 10));
      if (ts > 0) {
        results.push(ts);
      }
      match = pattern.exec(text);
    }
    const compact: RegExp = new RegExp('(20\\d{2})(\\d{2})(\\d{2})', 'g');
    let cmatch: RegExpExecArray | null = compact.exec(text);
    while (cmatch !== null) {
      const ts: number = DateUtil.validateYmd(Number.parseInt(cmatch[1], 10),
        Number.parseInt(cmatch[2], 10), Number.parseInt(cmatch[3], 10));
      if (ts > 0) {
        results.push(ts);
      }
      cmatch = compact.exec(text);
    }
    return results;
  }

  private static findKeywordDate(text: string): number {
    const keywords: Array<string> = ['EXP', '有效期至', '失效期', '保质期至', '限期使用', '有效期', 'EXPIRY', 'exp'];
    let best: number = 0;
    for (let i = 0; i < keywords.length; i++) {
      const kw: string = keywords[i];
      const idx: number = text.indexOf(kw);
      if (idx >= 0) {
        const start: number = idx;
        const end: number = Math.min(text.length, idx + kw.length + 24);
        const window: string = text.substring(start, end);
        const dates: Array<number> = DateUtil.collectAllDates(window);
        for (let j = 0; j < dates.length; j++) {
          if (dates[j] > best) {
            best = dates[j];
          }
        }
      }
    }
    return best;
  }

  static extractExpiryTimestamp(rawText: string): number {
    if (rawText.length === 0) {
      return 0;
    }
    const keywordDate: number = DateUtil.findKeywordDate(rawText);
    if (keywordDate > 0) {
      return keywordDate;
    }
    const dates: Array<number> = DateUtil.collectAllDates(rawText);
    let latest: number = 0;
    for (let i = 0; i < dates.length; i++) {
      if (dates[i] > latest) {
        latest = dates[i];
      }
    }
    return latest;
  }
}
