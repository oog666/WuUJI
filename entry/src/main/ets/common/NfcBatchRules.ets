import { BoxSummary, TagTargetType } from './Types';

export type NfcBatchItemStatus = 'pending' | 'success' | 'skipped' | 'failed';

export interface NfcBatchEntry {
  targetType: TagTargetType;
  id: string;
  spaceId: string;
  spaceName: string;
  codeLabel: string;
  name: string;
  alreadyBound: boolean;
  status: NfcBatchItemStatus;
  uidHex: string;
  locked: boolean;
  message: string;
}

export interface NfcBatchSummary {
  total: number;
  pending: number;
  success: number;
  lockedCount: number;
  skipped: number;
  failed: number;
  completed: number;
}

export function buildNfcBatchQueue(boxes: Array<BoxSummary>, spaceIdFilter: string,
  includeAlreadyBound: boolean): Array<NfcBatchEntry> {
  const queue: Array<NfcBatchEntry> = [];
  for (const box of boxes) {
    const bound = box.nfcBoundAt > 0 || box.nfcUid.trim().length > 0;
    if ((spaceIdFilter !== '' && spaceIdFilter !== box.spaceId) || (bound && !includeAlreadyBound)) {
      continue;
    }
    queue.push({
      targetType: TagTargetType.BOX, id: box.id, spaceId: box.spaceId, spaceName: box.spaceName,
      codeLabel: box.codeLabel, name: box.name, alreadyBound: bound, status: 'pending',
      uidHex: '', locked: false, message: ''
    });
  }
  return queue;
}

export function isDuplicateSessionUid(uidHex: string, writtenUids: Array<string>): boolean {
  const uid = uidHex.trim().toUpperCase();
  return uid.length > 0 && writtenUids.some((value: string): boolean => value.trim().toUpperCase() === uid);
}

export function findNextPendingIndex(queue: Array<NfcBatchEntry>, afterIndex: number): number {
  const start = Number.isInteger(afterIndex) && afterIndex >= 0 && afterIndex < queue.length ? afterIndex + 1 : 0;
  for (let offset = 0; offset < queue.length; offset++) {
    const index = (start + offset) % queue.length;
    if (queue[index].status === 'pending') {
      return index;
    }
  }
  return -1;
}

export function applyBatchEntryResult(queue: Array<NfcBatchEntry>, index: number, status: NfcBatchItemStatus,
  uidHex: string, locked: boolean, message: string): Array<NfcBatchEntry> {
  const copy = queue.slice();
  if (Number.isInteger(index) && index >= 0 && index < queue.length) {
    const item = queue[index];
    copy[index] = {
      targetType: item.targetType, id: item.id, spaceId: item.spaceId, spaceName: item.spaceName,
      codeLabel: item.codeLabel, name: item.name, alreadyBound: item.alreadyBound,
      status: status, uidHex: uidHex, locked: locked, message: message
    };
  }
  return copy;
}

export function summarizeNfcBatch(queue: Array<NfcBatchEntry>): NfcBatchSummary {
  const summary: NfcBatchSummary = {
    total: queue.length, pending: 0, success: 0, lockedCount: 0, skipped: 0, failed: 0, completed: 0
  };
  for (const item of queue) {
    switch (item.status) {
      case 'pending': summary.pending++; break;
      case 'success':
        summary.success++;
        if (item.locked) {
          summary.lockedCount++;
        }
        break;
      case 'skipped': summary.skipped++; break;
      case 'failed': summary.failed++; break;
    }
  }
  summary.completed = summary.total - summary.pending;
  return summary;
}

export function canEnableReadOnlyLock(requested: boolean, confirmed: boolean): boolean {
  return requested && confirmed;
}
