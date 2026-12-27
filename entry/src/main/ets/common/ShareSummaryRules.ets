import { effectiveExpiryDate } from '../common/InventoryRules';
import { BoxEntity, ItemEntity, SpaceEntity, ExpiryLevel } from './Types';
import { DateUtil } from './DateUtil';

function clipped(value: string, max: number): string {
  if (value.length <= max) return value;
  let end = max - 1;
  const last = value.charCodeAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--;
  return value.slice(0, end) + '…';
}

function field(text: string): string {
  return clipped(text.replace(/[\x00-\x1f\x7f\u2028\u2029]/g, ' ').trim(), 120);
}

export function buildShareSummary(box: BoxEntity | null, space: SpaceEntity | null,
  items: ItemEntity[], maxLength: number = 2000): string {
  if (!box || !space || space.id !== box.spaceId || box.isLocked === 1 || space.isLocked === 1) return '';
  if (!Number.isInteger(maxLength) || maxLength < 1) return '';
  const cap = Math.min(2000, maxLength);
  let summary = field(box.name) + ' · ' + field(box.codeLabel) + '\n位置：' + (field(box.locationNote) || '未填写');
  for (const item of items) {
    if (item.boxId !== box.id) continue;
    const soon = DateUtil.levelOf(effectiveExpiryDate(item), item.remindDays) === ExpiryLevel.SOON;
    summary += '\n• ' + field(item.name) + ' × ' + item.quantity + ' · ' +
      (soon ? '临期 ' : '') + DateUtil.daysText(effectiveExpiryDate(item));
    if (summary.length > cap) break;
  }
  return clipped(summary, cap);
}
