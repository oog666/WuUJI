import { describe, it, expect } from '@ohos/hypium';
import { BoxEntity, SpaceEntity, ItemEntity } from '../main/ets/common/Types';
import { buildShareSummary } from '../main/ets/common/ShareSummaryRules';

function box(id: string = 'b', parent: string = 's'): BoxEntity {
  return { id: id, spaceId: parent, name: '药箱', codeLabel: 'B-01', colorTag: '', locationNote: '书柜',
    nfcUid: '', nfcBoundAt: 0, sortOrder: 0, createdAt: 0, updatedAt: 0 };
}

function space(id: string = 's'): SpaceEntity {
  return { id: id, name: '卧室', iconKey: '', accentColor: '', nfcUid: '', nfcBoundAt: 0,
    sortOrder: 0, createdAt: 0, updatedAt: 0 };
}

function item(): ItemEntity {
  return { id: 'i', boxId: 'b', name: '碘伏', category: '', quantity: 2, stickerPath: '',
    isFallbackSticker: 0, expiryDate: 1, remindDays: 7, note: '不可分享', sortOrder: 0, createdAt: 0, updatedAt: 0 };
}

export default function shareSummaryRulesTest() {
  describe('ShareSummaryRules', () => {
    it('publicFields', 0, () => {
      const text = buildShareSummary(box(), space(), [item()]);
      for (const term of ['药箱', 'B-01', '书柜', '碘伏', '× 2', '已过期']) expect(text.includes(term)).assertTrue();
      expect(text.includes('不可分享')).assertFalse();
    });
    it('noExpiryAndSoon', 0, () => {
      const i = item();
      i.expiryDate = 0;
      expect(buildShareSummary(box(), space(), [i]).includes('长期')).assertTrue();
      i.expiryDate = Date.now() + 86400000;
      expect(buildShareSummary(box(), space(), [i]).includes('临期')).assertTrue();
    });
    it('lockedBox', 0, () => {
      const b = box();
      b.isLocked = 1;
      expect(buildShareSummary(b, space(), [item()])).assertEqual('');
    });
    it('lockedSpace', 0, () => {
      const s = space();
      s.isLocked = 1;
      expect(buildShareSummary(box(), s, [item()])).assertEqual('');
    });
    it('missingOrWrongParent', 0, () => {
      expect(buildShareSummary(box(), null, [item()])).assertEqual('');
      expect(buildShareSummary(null, space(), [item()])).assertEqual('');
      expect(buildShareSummary(box(), space('other'), [item()])).assertEqual('');
      expect(buildShareSummary(box('other'), space(), [item()]).includes('碘伏')).assertFalse();
    });
    it('safeTruncation', 0, () => {
      const b = box();
      b.name = '药📦';
      expect(buildShareSummary(b, space(), [], 3)).assertEqual('药…');
      expect(buildShareSummary(b, space(), [], 0)).assertEqual('');
      const rows: ItemEntity[] = [];
      for (let i = 0; i < 300; i++) rows.push(item());
      const text = buildShareSummary(b, space(), rows);
      expect(text.length <= 2000 && text.endsWith('…')).assertTrue();
    });
  });
}
