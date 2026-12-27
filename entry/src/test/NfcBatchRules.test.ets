import { describe, it, expect } from '@ohos/hypium';
import { BoxSummary } from '../main/ets/common/Types';
import { buildNfcBatchQueue, isDuplicateSessionUid, findNextPendingIndex, applyBatchEntryResult,
  summarizeNfcBatch, canEnableReadOnlyLock } from '../main/ets/common/NfcBatchRules';

function box(id: string, space: string, uid: string = ''): BoxSummary {
  return {
    id: id, spaceId: space, spaceName: space, name: id, codeLabel: id, nfcUid: uid, nfcBoundAt: 0,
    colorTag: '', locationNote: '', sortOrder: 0, createdAt: 0, updatedAt: 0,
    itemCount: 0, alertCount: 0, previewStickers: []
  };
}

export default function nfcBatchRulesTest() {
  describe('NfcBatchRules', () => {
    const boxes = [box('1', 'a'), box('2', 'a', 'AB'), box('3', 'b')];
    it('boundByTimestampOnly', 0, () => {
      const item = box('4', 'a');
      item.nfcBoundAt = 123;
      expect(buildNfcBatchQueue([item], 'a', false).length).assertEqual(0);
      expect(buildNfcBatchQueue([item], 'a', true)[0].alreadyBound).assertTrue();
    });
    it('filterAndSession', 0, () => {
      expect(buildNfcBatchQueue(boxes, 'a', false).length).assertEqual(1);
      expect(buildNfcBatchQueue(boxes, 'a', true)[1].alreadyBound).assertTrue();
      expect(buildNfcBatchQueue(boxes, '', false).length).assertEqual(2);
      expect(isDuplicateSessionUid(' ab ', [' AB'])).assertTrue();
      expect(isDuplicateSessionUid(' ', [''])).assertFalse();
    });
    it('immutableProgressAndWrap', 0, () => {
      const q = buildNfcBatchQueue(boxes, '', true);
      expect(applyBatchEntryResult(q, 3, 'failed', '', false, '') !== q).assertTrue();
      const next = applyBatchEntryResult(q, 1, 'success', 'AB', true, 'ok');
      expect(q[1].status).assertEqual('pending');
      expect(findNextPendingIndex(next, 0)).assertEqual(2);
      expect(findNextPendingIndex(next, 2)).assertEqual(0);
      expect(summarizeNfcBatch(next).pending).assertEqual(2);
      const skipped = applyBatchEntryResult(next, 2, 'skipped', '', false, '');
      const done = applyBatchEntryResult(skipped, 0, 'failed', '', false, '');
      expect(findNextPendingIndex(done, -1)).assertEqual(-1);
      const s = summarizeNfcBatch(done);
      expect(s.completed).assertEqual(3);
      expect(s.success).assertEqual(1);
      expect(s.failed).assertEqual(1);
      expect(s.skipped).assertEqual(1);
      expect(s.lockedCount).assertEqual(1);
    });
    it('requiresConfirmation', 0, () => {
      expect(canEnableReadOnlyLock(true, true)).assertTrue();
      expect(canEnableReadOnlyLock(false, true)).assertFalse();
      expect(canEnableReadOnlyLock(true, false)).assertFalse();
      expect(canEnableReadOnlyLock(false, false)).assertFalse();
    });
  });
}
