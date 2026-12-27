import { DateUtil } from '../main/ets/common/DateUtil';
import { ExpiryInput } from '../main/ets/common/Types';
import { matchesInventoryVersion, isLowStock, suggestedRestockAmount, sortRestockItems, sortLoanItems, isLoanActive, isLoanOverdue,
  auditDrafts, auditChanges, auditSummary, publicInventoryAllowed } from '../main/ets/common/InventoryRules';
import { ExpiryLevel, SearchHitItem } from '../main/ets/common/Types';
import { describe, it, expect } from '@ohos/hypium';
import { addMonthsClamped, effectiveExpiryDate, effectiveExpirySource } from '../main/ets/common/InventoryRules';
import { inventoryColumns } from '../main/ets/common/RdbSchemaRules';
function at(day: number): number {
  return new Date(2030, 0, day, 9).getTime();
}

function hit(name: string = '茶', day: number = 20, days: number = 7): SearchHitItem {
  return {
    item: {
      id: name, boxId: 'box', name, category: '食品', quantity: 1, stickerPath: '', isFallbackSticker: 0,
      expiryDate: at(day), remindDays: days, note: '', sortOrder: 0, createdAt: 0, updatedAt: 0
    },
    boxId: 'box', boxName: '柜', boxCode: '', spaceId: 'home', spaceName: '家',
    expiryLevel: ExpiryLevel.SAFE, daysLeft: 0
  };
}

export default function runInventoryRules() {
  describe('InventoryRules', () => {
    it('alertBoundaryUsesLocalDaysAndLegacyDefault', 0, () => {
      const today = new Date(2030, 0, 1, 9).getTime();
      const item: ExpiryInput = { expiryDate: new Date(2030, 0, 31, 23, 59).getTime() };
      expect(DateUtil.isAlert(item, 0, today)).assertTrue();
      expect(DateUtil.isAlert(item, 29, today)).assertFalse();
      item.expiryDate = 0;
      expect(DateUtil.isAlert(item, 30, today)).assertFalse();
      item.openedAt = new Date(2029, 11, 31).getTime();
      item.paoMonths = 1;
      expect(DateUtil.isAlert(item, 30, today)).assertTrue();
      item.openedAt = 0;
      expect(DateUtil.isAlert(item, 30, today)).assertFalse();
    });
    it('leapPaoAndPackagePrecedence', 0, () => {
      const d: ExpiryInput = { expiryDate: 0, openedAt: new Date(2028, 0, 31, 20).getTime(), paoMonths: 1 };
      expect(effectiveExpiryDate(d)).assertEqual(new Date(2028, 1, 29).getTime());
      d.expiryDate = new Date(2028, 1, 28).getTime();
      expect(effectiveExpirySource(d)).assertEqual('package');
      expect(effectiveExpiryDate(d)).assertEqual(d.expiryDate);
      expect(inventoryColumns('items', ['min_quantity', 'opened_at', 'loan_to']).length).assertEqual(3);
      expect(inventoryColumns('boxes', []).length).assertEqual(0);
    });
    it('stock', 0, () => {
      expect(isLowStock(0, 0)).assertFalse();
      expect(isLowStock(3, 3)).assertTrue();
      expect(suggestedRestockAmount(3, 3)).assertEqual(1);
      expect(suggestedRestockAmount(0, 3)).assertEqual(4);
      const first = hit('A');
      const second = hit('B');
      second.item.quantity = 0;
      expect(sortRestockItems([first, second])[0].item.name).assertEqual('B');
    });
    it('loans', 0, () => {
      const a = hit('a');
      const b = hit('b');
      a.item.loanStatus = 1;
      b.item.loanStatus = 2;
      b.item.loanDueAt = at(1);
      expect(isLoanActive(a.item)).assertTrue();
      expect(isLoanOverdue(b.item, at(1))).assertFalse();
      expect(sortLoanItems([a, b], at(2))[0].item.name).assertEqual('b');
    });
    it('auditDoesNotMutate', 0, () => {
      const a = hit().item;
      const rows = auditDrafts([a]);
      rows[0].quantity = 0;
      rows[0].targetBoxId = 'b';
      expect(auditChanges(rows).length).assertEqual(1);
      expect(auditSummary(rows).includes('移动 1')).assertTrue();
      expect(a.quantity).assertEqual(1);
      expect(a.boxId).assertEqual('box');
    });
    it('staleEditAndAuditRejected', 0, () => {
      const item = hit().item;
      const draft = auditDrafts([item])[0];
      expect(matchesInventoryVersion(item, draft.sourceId, draft.expectedTime)).assertTrue();
      item.updatedAt++;
      expect(matchesInventoryVersion(item, draft.sourceId, draft.expectedTime)).assertFalse();
      item.updatedAt--;
      item.boxId = 'elsewhere';
      expect(matchesInventoryVersion(item, draft.sourceId, draft.expectedTime)).assertFalse();
    });
    it('privacy', 0, () => {
      expect(publicInventoryAllowed(1, 0)).assertFalse();
      expect(publicInventoryAllowed(0, 1)).assertFalse();
      expect(publicInventoryAllowed(0, 0)).assertTrue();
    });
    it('migration', 0, () => {
      const defs = inventoryColumns('items', []);
      expect(defs.length).assertEqual(6);
      expect(inventoryColumns('items', defs.map((d: string) => d.split(' ')[0])).length).assertEqual(0);
    });
    it('pao', 0, () => {
      const jan = new Date(2026, 0, 31).getTime();
      const feb = new Date(2026, 1, 28).getTime();
      expect(addMonthsClamped(jan, 1)).assertEqual(feb);
      const item: ExpiryInput = { openedAt: jan, paoMonths: 1, expiryDate: feb + 86400000 };
      expect(effectiveExpiryDate(item)).assertEqual(feb);
      expect(effectiveExpirySource(item)).assertEqual('pao');
      item.openedAt = 0;
      expect(effectiveExpiryDate(item)).assertEqual(item.expiryDate);
    });
  });
}
