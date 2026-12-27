import { describe, it, expect } from '@ohos/hypium';
import { BoxEntity, SpaceEntity, SearchHitItem, ExpiryLevel } from '../main/ets/common/Types';
import { parseIntentRequest, filterIntentHits, isIntentUnavailableError } from '../main/ets/common/IntentRules';

function field(key: string, value: Object): Record<string, Object> {
  const params: Record<string, Object> = {};
  params[key] = value;
  return params;
}

function sampleBox(): BoxEntity {
  return { id: 'b', name: '药箱', spaceId: 's', codeLabel: 'A', colorTag: '', locationNote: '',
    nfcUid: '', nfcBoundAt: 0, sortOrder: 0, createdAt: 0, updatedAt: 0 };
}

export default function intentRulesTest() {
  describe('IntentRules', () => {
    it('safeSearch', 0, () => {
      expect(parseIntentRequest('SearchSpotBoxItem', field('keyword', '  口罩  '))?.searchKeyword).assertEqual('口罩');
      expect(parseIntentRequest('SearchSpotBoxItem', field('searchKeyword', 'a'.repeat(120)))?.searchKeyword.length).assertEqual(100);
      expect(parseIntentRequest('SearchSpotBoxItem', field('keyword', 8)) === null).assertTrue();
    });
    it('foregroundActions', 0, () => {
      expect(parseIntentRequest('ViewExpiringItems', {})?.quickAction).assertEqual('expiry');
      expect(parseIntentRequest('OpenSpotBox', field('boxId', 'bx-12'))?.boxId).assertEqual('bx-12');
    });
    it('rejectInvalid', 0, () => {
      expect(parseIntentRequest('OpenSpotBox', {}) === null).assertTrue();
      expect(parseIntentRequest('OpenSpotBox', field('boxId', '../box')) === null).assertTrue();
      expect(parseIntentRequest('OpenSpotBox', field('boxId', 3)) === null).assertTrue();
      expect(parseIntentRequest('Other', {}) === null).assertTrue();
    });
    it('filterPrivateAndOrphan', 0, () => {
      const b = sampleBox();
      const s: SpaceEntity = { id: 's', name: '家', iconKey: '', accentColor: '', nfcUid: '', nfcBoundAt: 0,
        sortOrder: 0, createdAt: 0, updatedAt: 0 };
      const hit: SearchHitItem = { boxId: 'b', boxName: b.name, boxCode: '', spaceId: 's', spaceName: s.name,
        expiryLevel: ExpiryLevel.NONE, daysLeft: 0, item: { id: 'i', boxId: 'b', name: '药', category: '',
          quantity: 1, stickerPath: '', isFallbackSticker: 0, expiryDate: 0, remindDays: 0, note: '', sortOrder: 0,
          createdAt: 0, updatedAt: 0 } };
      expect(filterIntentHits([hit], [s], [b]).length).assertEqual(1);
      expect(filterIntentHits([hit], [], [b]).length).assertEqual(0);
      expect(filterIntentHits([hit], [s], []).length).assertEqual(0);
      s.isLocked = 1;
      expect(filterIntentHits([hit], [s], [b]).length).assertEqual(0);
      s.isLocked = 0;
      b.isLocked = 1;
      expect(filterIntentHits([hit], [s], [b]).length).assertEqual(0);
    });
    it('unavailable', 0, () => {
      expect(isIntentUnavailableError(1000101101)).assertTrue();
      expect(isIntentUnavailableError(1000101201)).assertTrue();
      expect(isIntentUnavailableError(401)).assertFalse();
    });
  });
}
