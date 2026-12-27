import { describe, it, expect } from '@ohos/hypium';
import { IntakeSession, intakeRenderKey, validBatch, IntakeDraft, remainingQuota, draftName, summarizeDrafts, SubjectRect,
  selectValidSubjectIndices, expandSubjectCropRect } from '../main/ets/common/BatchIntakeRules';
export default function runBatchIntakeRules() {
  describe('BatchIntakeRules', () => {
    it('cancelQueuedAndInflight', 0, async () => {
      const old = new IntakeSession();
      const next = new IntakeSession();
      const writes: number[] = [];
      const queued = Promise.resolve().then(() => {
        old.check();
        writes.push(1);
      }).catch(() => {});
      old.cancel();
      await queued;
      expect(writes.length).assertEqual(0);
      expect(old.active()).assertFalse();
      expect(next.active()).assertTrue();
    });
    it('uncertainCommitPreventsRetry', 0, () => {
      const session = new IntakeSession();
      expect(session.needsReview()).assertFalse();
      session.markUncertain();
      expect(session.active()).assertFalse();
      let accepted = false;
      try { session.check(); accepted = true; } catch {}
      expect(accepted).assertFalse();
      session.cancel();
      expect(session.needsReview()).assertTrue();
    });
    it('retryAndDuplicateGuard', 0, () => {
      const row = new IntakeDraft();
      row.id = 'row';
      row.png = 'png';
      row.jpeg = 'jpg';
      row.status = '就绪';
      expect(validBatch([])).assertFalse();
      expect(validBatch([row, row])).assertFalse();
      expect(validBatch([row])).assertTrue();
      row.jpeg = '';
      expect(validBatch([row])).assertFalse();
      row.jpeg = 'jpg';
      expect(validBatch([row])).assertTrue();
      expect(row.png).assertEqual('png');
    });
    it('keepFocusDuringQueueRefresh', 0, () => {
      const row = new IntakeDraft();
      const key = intakeRenderKey(row, 0, 1);
      row.name = '编辑中';
      expect(intakeRenderKey(row, 0, 1)).assertEqual(key);
      row.nameRevision++;
      const updated = intakeRenderKey(row, 0, 1);
      expect(updated === key).assertFalse();
      expect(intakeRenderKey(row, 0, 2) === updated).assertFalse();
      row.status = '就绪';
      expect(intakeRenderKey(row, 0, 1) === updated).assertFalse();
    });
    it('quota', 0, () => {
      expect(remainingQuota(21)).assertEqual(0);
      expect(remainingQuota(1)).assertEqual(19);
    });
    it('subjects', 0, () => {
      const rects: SubjectRect[] = [{ left: 0, top: 0, width: 23, height: 300 },
        { left: 0, top: 0, width: 30, height: 30 }, { left: 20, top: 20, width: 150, height: 80 },
        { left: 0, top: 0, width: 200, height: 100 }];
      expect(selectValidSubjectIndices(rects, 500, 500).join()).assertEqual('3,2');
      const crop = expandSubjectCropRect(rects[3], 210, 110, 0.5);
      expect(crop.left + crop.top).assertEqual(0);
      expect(crop.width + crop.height).assertEqual(320);
    });
    it('drafts', 0, () => {
      const r = new IntakeDraft();
      expect(draftName(r, 0)).assertEqual('物品 1');
      expect(summarizeDrafts([r]).pending).assertEqual(1);
      r.png = 'a';
      r.jpeg = 'b';
      r.status = '就绪';
      expect(summarizeDrafts([r]).ready).assertEqual(1);
      r.selected = false;
      expect(summarizeDrafts([r]).ready).assertEqual(0);
    });
  });
}
