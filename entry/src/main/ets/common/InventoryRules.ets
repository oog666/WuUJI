import { BackupLimits } from './Constants';
import { ExpiryInput, ItemEntity, SearchHitItem } from './Types';
export function addMonthsClamped(timestamp: number, months: number): number {
  const d = new Date(timestamp);
  const last = new Date(d.getFullYear(), d.getMonth() + months + 1, 0);
  return new Date(last.getFullYear(), last.getMonth(), Math.min(last.getDate(), d.getDate())).getTime();
}

export function computePaoExpiry(openedAt: number, paoMonths: number): number {
  return openedAt > 0 && paoMonths > 0 ? addMonthsClamped(openedAt, paoMonths) : 0;
}

export function effectiveExpiryDate(item: ExpiryInput): number {
  const pao = computePaoExpiry(item.openedAt ?? 0, item.paoMonths ?? 0);
  return pao && item.expiryDate ? Math.min(pao, item.expiryDate) : pao || item.expiryDate;
}

export function effectiveExpirySource(item: ExpiryInput): 'none' | 'package' | 'pao' {
  const date = effectiveExpiryDate(item);
  return !date ? 'none' : date === item.expiryDate ? 'package' : 'pao';
}

export function validInventoryFields(it: ItemEntity): boolean {
  const min = it.minQuantity ?? 0;
  const months = it.paoMonths ?? 0;
  const dates: number[] = [it.openedAt ?? 0, it.loanDueAt ?? 0, it.expiryDate ?? 0];
  return Number.isInteger(it.quantity) && it.quantity >= 0 && it.quantity <= BackupLimits.MAX_QUANTITY &&
    Number.isInteger(min) && min >= 0 && min <= BackupLimits.MAX_QUANTITY &&
    Number.isInteger(months) && months >= 0 && months <= 120 &&
    [0, 1, 2].includes(it.loanStatus ?? 0) && typeof (it.loanTo ?? '') === 'string' &&
    (it.loanTo ?? '').length <= 64 && dates.every((d: number) =>
      Number.isInteger(d) && d >= 0 && d <= BackupLimits.MAX_TIMESTAMP);
}

export function isLowStock(quantity: number, minQuantity: number): boolean {
  return minQuantity > 0 && quantity <= minQuantity;
}

export function suggestedRestockAmount(quantity: number, minQuantity: number): number {
  return Math.max(1, minQuantity - quantity + 1);
}

function deficit(item: ItemEntity): number {
  const threshold = item.minQuantity ?? 0;
  return threshold ? (threshold - item.quantity) / threshold : 0;
}

export function sortRestockItems(hits: SearchHitItem[]): SearchHitItem[] {
  return hits.slice().sort((a: SearchHitItem, b: SearchHitItem) =>
    Number(b.item.quantity === 0) - Number(a.item.quantity === 0) ||
    deficit(b.item) - deficit(a.item) || a.item.name.localeCompare(b.item.name));
}

export function isLoanActive(item: ItemEntity): boolean {
  return item.loanStatus === 1 || item.loanStatus === 2;
}

export function isLoanOverdue(item: ItemEntity, todayStartMs: number): boolean {
  return isLoanActive(item) && (item.loanDueAt ?? 0) > 0 && (item.loanDueAt ?? 0) < todayStartMs;
}

export function sortLoanItems(hits: SearchHitItem[], today: number = new Date().setHours(0, 0, 0, 0)): SearchHitItem[] {
  return hits.slice().sort((a: SearchHitItem, b: SearchHitItem) =>
    Number(isLoanOverdue(b.item, today)) - Number(isLoanOverdue(a.item, today)) ||
    (a.item.loanDueAt || Number.MAX_SAFE_INTEGER) - (b.item.loanDueAt || Number.MAX_SAFE_INTEGER) ||
    a.item.name.localeCompare(b.item.name));
}

export function inventoryBadge(item: ItemEntity, today: number): string {
  const labels: string[] = [];
  if (item.quantity === 0) labels.push('已用完');
  else if (isLowStock(item.quantity, item.minQuantity ?? 0)) labels.push('低库存');
  if (isLoanActive(item)) labels.push(isLoanOverdue(item, today) ? '逾期未还' : item.loanStatus === 2 ? '借出' : '取出');
  return labels.join(' · ');
}

export interface RestockUpdate {
  itemId: string;
  addQuantity: number;
}

export class InventoryChange {
  itemId: string;
  delta?: number;
  quantity?: number;
  targetBoxId?: string;
  category?: string;
  expiryDate?: number;
  remindDays?: number;
  loanStatus?: number;
  loanTo?: string;
  loanDueAt?: number;
  expectedTime?: number;
  sourceId?: string;
  deleteSignature?: string;
  publicOnly: boolean = false;

  constructor(id: string) {
    this.itemId = id;
  }
}

export class AuditDraft extends InventoryChange {
  originalQuantity: number;
  originalLoan: number;
  checked: boolean = false;

  constructor(item: ItemEntity) {
    super(item.id);
    this.quantity = item.quantity;
    this.originalQuantity = item.quantity;
    this.originalLoan = item.loanStatus ?? 0;
    this.expectedTime = item.updatedAt;
    this.sourceId = item.boxId;
  }
}

export function auditDrafts(items: ItemEntity[]): AuditDraft[] {
  return items.map((item: ItemEntity) => new AuditDraft(item));
}

export function auditChanges(rows: AuditDraft[]): InventoryChange[] {
  return rows.filter((r: AuditDraft) => r.quantity !== r.originalQuantity || !!r.targetBoxId ||
    (r.loanStatus === 0 && r.originalLoan > 0));
}

export function auditSummary(rows: AuditDraft[]): string {
  const moved = rows.filter((r: AuditDraft) => !!r.targetBoxId).length;
  const adjusted = rows.filter((r: AuditDraft) => r.quantity !== r.originalQuantity).length;
  const returned = rows.filter((r: AuditDraft) => r.originalLoan > 0 && r.loanStatus === 0).length;
  const checked = rows.filter((r: AuditDraft) => r.checked).length;
  return '已核对 ' + checked + ' / ' + rows.length + ' 件 · 调数量 ' + adjusted + ' · 移动 ' + moved + ' · 归还 ' + returned;
}

export function matchesInventoryVersion(item: ItemEntity, sourceId?: string, expectedTime?: number): boolean {
  return (sourceId === undefined || sourceId === item.boxId) &&
    (expectedTime === undefined || expectedTime === item.updatedAt);
}

export function publicInventoryAllowed(boxLock: number, spaceLock: number): boolean {
  return boxLock === 0 && spaceLock === 0;
}
