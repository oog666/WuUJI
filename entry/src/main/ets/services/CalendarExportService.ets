import { effectiveExpiryDate } from '../common/InventoryRules';
import { Context } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { DateUtil } from '../common/DateUtil';
import { CalendarExportResult, ItemEntity } from '../common/Types';

export class CalendarExportService {
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Applications.CalendarData');
    } catch {
      return false;
    }
  }

  static async exportItemExpiry(context: Context, item: ItemEntity, spaceName: string, boxName: string,
    boxCode: string): Promise<CalendarExportResult> {
    const result: CalendarExportResult = {
      success: false, cancelled: false, eventId: 0, message: '当前设备不支持系统日历'
    };
    if (!CalendarExportService.isSupported()) {
      return result;
    }
    try {
      const start = DateUtil.startOfDay(effectiveExpiryDate(item));
      if (!(effectiveExpiryDate(item) > 0) || !Number.isFinite(start)) {
        result.message = '请先设置有效期';
        return result;
      }
      const box = (boxCode + ' ' + boxName).trim();
      const location = spaceName.trim() ? spaceName.trim() + ' · ' + box : box;
      const event: calendarManager.Event = {
        type: calendarManager.EventType.NORMAL,
        title: '【物迹】' + item.name + ' 到期提醒',
        isAllDay: true,
        startTime: start,
        endTime: start + DateUtil.DAY_MS,
        reminderTime: item.remindDays > 0 ? [item.remindDays * 1440, 0] : [0],
        description: `位置：${location.slice(0, 500)}\n分类：${item.category.slice(0, 100)}\n` +
          `数量：${item.quantity}\n备注：${item.note.slice(0, 1000)}`
      };
      result.eventId = await calendarManager.getCalendarManager(context).editEvent(event);
      result.success = result.eventId > 0;
      result.cancelled = result.eventId < 0;
      result.message = result.success ? '已添加到系统日历' : result.cancelled ? '已取消添加' : '日程未保存';
    } catch {
      result.message = '暂时无法创建日程，请检查系统日历后重试';
    }
    return result;
  }
}
