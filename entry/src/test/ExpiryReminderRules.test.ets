import { describe, it, expect } from '@ohos/hypium';
import { ExpiryReminderRules as R } from '../main/ets/services/ExpiryReminderRules';
import { ExpiryLevel, ReminderNodePolicy as P, ReminderScheduleSlot, SearchHitItem } from '../main/ets/common/Types';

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

function plan(items: SearchHitItem[], policy: P = P.SOON_AND_DUE, now: number = at(1)): ReminderScheduleSlot[] {
  const settings = R.defaultSettings();
  settings.enabled = true;
  settings.nodePolicy = policy;
  return R.buildDailyPlan(items, settings, now);
}

function digest(): ReminderScheduleSlot {
  return plan([hit(), hit('盐', 16), hit('米', 13)], P.THREE_STAGE).filter(
    (slot: ReminderScheduleSlot) => slot.notificationId === 20300113)[0];
}

export default function expiryReminderRulesTest() {
  describe('ExpiryReminderRules', () => {
    it('paoWithoutPackage', 0, () => {
      const h = hit();
      h.item.expiryDate = 0;
      h.item.openedAt = new Date(2029, 11, 20).getTime();
      h.item.paoMonths = 1;
      expect(JSON.stringify(plan([h]))).assertEqual(JSON.stringify(plan([hit()])));
    });
    it('food', 0, () => {
      expect(R.defaultSettings().categoryDefaults['食品']).assertEqual(7);
    });
    it('medicine', 0, () => {
      expect(R.defaultRemindDaysForCategory(R.defaultSettings(), '药品')).assertEqual(60);
    });
    it('other', 0, () => {
      expect(R.defaultRemindDaysForCategory(R.defaultSettings(), '自定义')).assertEqual(30);
    });
    it('minimum', 0, () => {
      expect(R.clampRemindDays(-1)).assertEqual(1);
    });
    it('maximum', 0, () => {
      expect(R.clampRemindDays(400)).assertEqual(365);
    });
    it('defaultPolicy', 0, () => {
      expect(R.defaultSettings().nodePolicy).assertEqual(1);
    });
    it('soonOnly', 0, () => {
      expect(plan([hit()], P.SOON_ONLY).length).assertEqual(1);
    });
    it('twoNodes', 0, () => {
      expect(plan([hit()]).length).assertEqual(2);
    });
    it('threeNodes', 0, () => {
      expect(plan([hit()], P.THREE_STAGE)[1].dayKey).assertEqual('2030-01-17');
    });
    it('threeDays', 0, () => {
      expect(plan([hit('茶', 20, 3)], P.THREE_STAGE).length).assertEqual(2);
    });
    it('twoDays', 0, () => {
      expect(plan([hit('茶', 20, 2)], P.THREE_STAGE).length).assertEqual(2);
    });
    it('duplicate', 0, () => {
      expect(plan([hit(), hit()])[0].itemCount).assertEqual(1);
    });
    it('soonTitle', 0, () => {
      expect(plan([hit()])[0].title).assertEqual('临期提醒：茶');
    });
    it('dueTitle', 0, () => {
      expect(plan([hit()])[1].title).assertEqual('今天到期：茶');
    });
    it('content', 0, () => {
      expect(plan([hit()])[0].content).assertEqual('家 · 柜，剩余 7 天');
    });
    it('box', 0, () => {
      expect(plan([hit()])[0].targetBoxId).assertEqual('box');
    });
    it('uri', 0, () => {
      expect(plan([hit()])[0].targetUri).assertEqual('spotbox://open?boxId=box');
    });
    it('dueContentPromptsAction', 0, () => {
      const due = plan([hit()])[1];
      expect(due.content).assertEqual('家 · 柜，请及时检查或处理');
      expect(due.content.includes('剩余 0 天')).assertFalse();
    });
    it('noSpaceNameUsesBoxOnly', 0, () => {
      const row = hit();
      row.spaceName = '';
      const slots = plan([row]);
      expect(slots[0].content).assertEqual('柜，剩余 7 天');
      expect(slots[1].content).assertEqual('柜，请及时检查或处理');
    });
    it('legacyZeroDaysUsesThirty', 0, () => {
      const slots = plan([hit('茶', 40, 0)], P.THREE_STAGE);
      expect(slots.length).assertEqual(3);
      expect(slots[0].triggerAt).assertEqual(at(10));
      expect(slots[0].content).assertEqual('家 · 柜，剩余 30 天');
      expect(slots[1].triggerAt).assertEqual(at(37));
      expect(slots[2].triggerAt).assertEqual(at(40));
    });
    it('multiTitle', 0, () => {
      expect(digest().title).assertEqual('今日有 3 件物品需关注有效期');
    });
    it('multiContent', 0, () => {
      expect(digest().content).assertEqual('米、盐，共 3 件');
    });
    it('multiTarget', 0, () => {
      expect(digest().targetBoxId + digest().targetUri).assertEqual('');
    });
    it('stableId', 0, () => {
      expect(plan([hit()])[0].notificationId).assertEqual(20300113);
    });
    it('empty', 0, () => {
      expect(plan([]).length).assertEqual(0);
    });
    it('boundary', 0, () => {
      expect(plan([hit()], P.SOON_AND_DUE, at(13) - 60000).length).assertEqual(1);
    });
    it('beforeBoundary', 0, () => {
      expect(plan([hit()], P.SOON_AND_DUE, at(13) - 60001).length).assertEqual(2);
    });
    it('past', 0, () => {
      expect(plan([hit()], P.SOON_AND_DUE, at(21)).length).assertEqual(0);
    });
    it('orderIndependent', 0, () => {
      expect(R.computePlanSignature(plan([hit(), hit('米')])) === R.computePlanSignature(plan([hit('米'), hit()]))).assertEqual(true);
    });
    it('changed', 0, () => {
      expect(R.computePlanSignature(plan([hit()])) !== R.computePlanSignature(plan([hit('米')]))).assertEqual(true);
    });
    it('missingExpiry', 0, () => {
      const row = hit();
      row.item.expiryDate = 0;
      expect(plan([row]).length).assertEqual(0);
    });
    it('urgentDuplicateWins', 0, () => {
      const slot = plan([hit(), hit('茶', 13)])[1];
      expect(slot.itemCount).assertEqual(1);
      expect(slot.title).assertEqual('今天到期：茶');
    });
    it('earliest24', 0, () => {
      const rows: SearchHitItem[] = [];
      for (let day = 50; day >= 10; day--) {
        rows.push(hit(String(day), day));
      }
      const slots = plan(rows, P.SOON_ONLY);
      expect(slots.length).assertEqual(24);
      expect(slots[0].triggerAt).assertEqual(at(3));
      expect(slots[23].triggerAt).assertEqual(at(26));
    });
    it('normalizeAndSetTime', 0, () => {
      const settings = R.defaultSettings();
      settings.notifyHour = 18;
      settings.notifyMinute = 15;
      settings.categoryDefaults['食品'] = 600;
      expect(R.normalizeSettings(settings).categoryDefaults['食品']).assertEqual(365);
      expect(R.buildDailyPlan([hit()], settings, at(1))[0].triggerAt).assertEqual(new Date(2030, 0, 13, 18, 15).getTime());
    });
  });
}
