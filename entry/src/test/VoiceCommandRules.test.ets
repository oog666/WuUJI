import { describe, it, expect } from '@ohos/hypium';
import { DateUtil } from '../main/ets/common/DateUtil';
import { BoxEntity, CategoryEntity, ExpiryLevel, ItemEntity, SpaceEntity } from '../main/ets/common/Types';
import {
  computePcmVolumeLevel,
  evaluateVoiceCommand,
  filterPublicVoiceSnapshot,
  parseChineseQuantity,
  parseRelativeDateFromText,
  parseVoiceCommand,
  resolveLiveIntentBadge,
  sanitizeVoiceHotwords,
  utf8ByteLength,
  VoiceCommandEvaluation,
  VoiceExpiryScope,
  VoiceIntentKind,
  VoiceInventoryOp,
  VoicePublicSnapshot,
  VoiceWriteResolution
} from '../main/ets/common/VoiceCommandRules';

function makeSpace(id: string, name: string, locked: number = 0): SpaceEntity {
  return {
    id: id,
    name: name,
    iconKey: 'home',
    accentColor: '#5E8A6E',
    sortOrder: 0,
    nfcUid: '',
    nfcBoundAt: 0,
    isLocked: locked,
    createdAt: 1000,
    updatedAt: 1000
  };
}

function makeBox(id: string, spaceId: string, name: string, codeLabel: string = '',
  note: string = '', locked: number = 0): BoxEntity {
  return {
    id: id,
    spaceId: spaceId,
    name: name,
    codeLabel: codeLabel,
    colorTag: '#5E8A6E',
    locationNote: note,
    nfcUid: '',
    nfcBoundAt: 0,
    isLocked: locked,
    sortOrder: 0,
    createdAt: 1000,
    updatedAt: 1000
  };
}

function makeItem(
  id: string,
  boxId: string,
  name: string,
  qty: number = 1,
  expiryDate: number = 0,
  remindDays: number = 30,
  openedAt: number = 0,
  paoMonths: number = 0,
  loanStatus: number = 0,
  loanTo: string = '',
  loanDueAt: number = 0,
  tagsJson: string = '[]'
): ItemEntity {
  return {
    id: id,
    boxId: boxId,
    name: name,
    category: '其他',
    quantity: qty,
    stickerPath: '',
    isFallbackSticker: 1,
    expiryDate: expiryDate,
    openedAt: openedAt,
    paoMonths: paoMonths,
    remindDays: remindDays,
    loanStatus: loanStatus,
    loanTo: loanTo,
    loanDueAt: loanDueAt,
    tagsJson: tagsJson,
    note: '',
    sortOrder: 0,
    createdAt: 1000,
    updatedAt: 2000
  };
}

function makeCategory(id: string, name: string, defaultRemindDays: number): CategoryEntity {
  return {
    id: id,
    name: name,
    color: '#5E8A6E',
    iconKey: 'tag',
    defaultRemindDays: defaultRemindDays,
    isBuiltin: 1,
    sortOrder: 0,
    createdAt: 1000,
    updatedAt: 1000
  };
}

// 固定基准时间：2026-05-15（周五）10:00 本地时间
const NOW_MS: number = new Date(2026, 4, 15, 10, 0, 0, 0).getTime();
const TODAY_START: number = new Date(2026, 4, 15, 0, 0, 0, 0).getTime();

function buildFixtureSnapshot(): VoicePublicSnapshot {
  const spaces: Array<SpaceEntity> = [
    makeSpace('sp_study', '书房', 0),
    makeSpace('sp_living', '客厅', 0),
    makeSpace('sp_balcony', '阳台', 0),
    makeSpace('sp_secret', '私密柜', 1)
  ];
  const boxes: Array<BoxEntity> = [
    makeBox('bx_study_blue', 'sp_study', '蓝盒子', 'S-01', '书架第二层', 0),
    makeBox('bx_living_blue', 'sp_living', '蓝盒子', 'L-01', '电视柜右侧', 0),
    makeBox('bx_med', 'sp_living', '家庭药箱', 'L-02', '茶几下层', 0),
    makeBox('bx_tool', 'sp_balcony', '工具箱', 'B-01', '阳台窗台旁', 0),
    makeBox('bx_locked_in_pub', 'sp_living', '私密铁盒', 'L-99', '床头', 1),
    makeBox('bx_in_secret_space', 'sp_secret', '日记箱', 'X-01', '', 0)
  ];
  const items: Array<ItemEntity> = [
    makeItem('it_passport', 'bx_study_blue', '护照', 1, 0, 30, 0, 0, 0, '', 0, '["证件","出差"]'),
    makeItem('it_scissors', 'bx_study_blue', '剪刀', 2, 0, 30),
    makeItem('it_ibuprofen', 'bx_med', '布洛芬', 3, TODAY_START + 20 * DateUtil.DAY_MS, 30),
    makeItem('it_milk', 'bx_living_blue', '牛奶', 2, TODAY_START - 3 * DateUtil.DAY_MS, 7),
    // PAO 早于包装日期：开封 2026-04-20，PAO 1个月 -> 2026-05-20（剩 5 天），包装 2027-01-01
    makeItem('it_cream', 'bx_med', '面霜', 1, new Date(2027, 0, 1).getTime(), 30,
      new Date(2026, 3, 20).getTime(), 1),
    makeItem('it_battery', 'bx_tool', '五号电池', 6, 0, 30),
    makeItem('it_drill', 'bx_tool', '电钻', 1, 0, 30, 0, 0, 2, '老王', TODAY_START - 2 * DateUtil.DAY_MS),
    makeItem('it_secret_gold', 'bx_locked_in_pub', '金条', 1, 0, 30),
    makeItem('it_secret_diary', 'bx_in_secret_space', '私密手账', 1, TODAY_START - 1 * DateUtil.DAY_MS, 30)
  ];
  const categories: Array<CategoryEntity> = [
    makeCategory('cat_med', '药品', 60),
    makeCategory('cat_food', '食品', 14)
  ];
  return filterPublicVoiceSnapshot(spaces, boxes, items, categories);
}

export default function voiceCommandRulesTest() {
  describe('VoiceCommandRules', () => {
    it('filterPublicVoiceSnapshotEnforcesTwoLevelLock', 0, () => {
      const snap: VoicePublicSnapshot = buildFixtureSnapshot();
      expect(snap.spaces.some((s: SpaceEntity) => s.id === 'sp_secret')).assertFalse();
      expect(snap.boxes.some((b: BoxEntity) => b.id === 'bx_locked_in_pub')).assertFalse();
      expect(snap.boxes.some((b: BoxEntity) => b.id === 'bx_in_secret_space')).assertFalse();
      expect(snap.items.some((i: ItemEntity) => i.id === 'it_secret_gold')).assertFalse();
      expect(snap.items.some((i: ItemEntity) => i.id === 'it_secret_diary')).assertFalse();
      expect(snap.items.some((i: ItemEntity) => i.id === 'it_passport')).assertTrue();
    });

    it('parseChineseQuantityCoversArabicAndChineseNumbers', 0, () => {
      expect(parseChineseQuantity('12')).assertEqual(12);
      expect(parseChineseQuantity('一')).assertEqual(1);
      expect(parseChineseQuantity('两')).assertEqual(2);
      expect(parseChineseQuantity('二')).assertEqual(2);
      expect(parseChineseQuantity('九')).assertEqual(9);
      expect(parseChineseQuantity('十')).assertEqual(10);
      expect(parseChineseQuantity('十二')).assertEqual(12);
      expect(parseChineseQuantity('二十五')).assertEqual(25);
      expect(parseChineseQuantity('一百零三')).assertEqual(103);
      expect(parseChineseQuantity('0')).assertEqual(0);
      expect(parseChineseQuantity('零')).assertEqual(0);
      expect(parseChineseQuantity('abc')).assertEqual(0);
    });

    it('parseRelativeDateFromTextHandlesCommonExpressions', 0, () => {
      expect(parseRelativeDateFromText('明天', NOW_MS)).assertEqual(new Date(2026, 4, 16).getTime());
      expect(parseRelativeDateFromText('后天', NOW_MS)).assertEqual(new Date(2026, 4, 17).getTime());
      expect(parseRelativeDateFromText('大后天', NOW_MS)).assertEqual(new Date(2026, 4, 18).getTime());
      expect(parseRelativeDateFromText('5天后', NOW_MS)).assertEqual(new Date(2026, 4, 20).getTime());
      expect(parseRelativeDateFromText('两周后', NOW_MS)).assertEqual(new Date(2026, 4, 29).getTime());
      expect(parseRelativeDateFromText('3个月后', NOW_MS)).assertEqual(new Date(2026, 7, 15).getTime());
      expect(parseRelativeDateFromText('半年后', NOW_MS)).assertEqual(new Date(2026, 10, 15).getTime());
      expect(parseRelativeDateFromText('1年后', NOW_MS)).assertEqual(new Date(2027, 4, 15).getTime());
      expect(parseRelativeDateFromText('明年 8 月过期', NOW_MS)).assertEqual(new Date(2027, 7, 1).getTime());
      expect(parseRelativeDateFromText('2028年2月29日', NOW_MS)).assertEqual(new Date(2028, 1, 29).getTime());
      expect(parseRelativeDateFromText('2027-03-09', NOW_MS)).assertEqual(new Date(2027, 2, 9).getTime());
      // 2026-05-15 是周五，下周五是 2026-05-22
      expect(parseRelativeDateFromText('下周五还', NOW_MS)).assertEqual(new Date(2026, 4, 22).getTime());
      expect(parseRelativeDateFromText('月底到期', NOW_MS)).assertEqual(new Date(2026, 4, 31).getTime());
      expect(parseRelativeDateFromText('没有日期', NOW_MS)).assertEqual(0);
    });

    it('parseRelativeDateClampsEndOfMonthCrossings', 0, () => {
      const jan31: number = new Date(2026, 0, 31, 14, 0, 0, 0).getTime();
      expect(parseRelativeDateFromText('一个月后', jan31)).assertEqual(new Date(2026, 1, 28).getTime());
    });

    it('distinguishesStatementVsQuestionForPutWhere', 0, () => {
      const q1 = parseVoiceCommand('我把护照放到哪里了', NOW_MS);
      expect(q1.intent).assertEqual(VoiceIntentKind.LOCATE);
      expect(q1.itemQuery).assertEqual('护照');

      const q2 = parseVoiceCommand('把护照放哪了？', NOW_MS);
      expect(q2.intent).assertEqual(VoiceIntentKind.LOCATE);
      expect(q2.itemQuery).assertEqual('护照');

      const q3 = parseVoiceCommand('护照放在哪儿', NOW_MS);
      expect(q3.intent).assertEqual(VoiceIntentKind.LOCATE);
      expect(q3.itemQuery).assertEqual('护照');

      const s1 = parseVoiceCommand('把护照放到书房蓝盒子里', NOW_MS);
      expect(s1.intent).assertEqual(VoiceIntentKind.PLACE_OR_MOVE);
      expect(s1.itemQuery).assertEqual('护照');
      expect(s1.locationQuery).assertEqual('书房蓝盒子');

      const s2 = parseVoiceCommand('把剪刀挪到阳台工具箱', NOW_MS);
      expect(s2.intent).assertEqual(VoiceIntentKind.PLACE_OR_MOVE);
      expect(s2.actionHint).assertEqual('move');
      expect(s2.itemQuery).assertEqual('剪刀');
      expect(s2.locationQuery).assertEqual('阳台工具箱');
    });

    it('parsesNewItemWithQuantityAndExpiryDate', 0, () => {
      const p = parseVoiceCommand('买两盒布洛芬放客厅药箱，明年 8 月过期', NOW_MS);
      expect(p.intent).assertEqual(VoiceIntentKind.PLACE_OR_MOVE);
      expect(p.itemQuery).assertEqual('布洛芬');
      expect(p.quantity).assertEqual(2);
      expect(p.locationQuery).assertEqual('客厅药箱');
      expect(p.expiryDate).assertEqual(new Date(2027, 7, 1).getTime());

      const extTs: number = new Date(2028, 5, 1).getTime();
      const pExt = parseVoiceCommand('买3盒钙片放客厅药箱', NOW_MS, extTs);
      expect(pExt.expiryDate).assertEqual(extTs);
      expect(pExt.quantity).assertEqual(3);
    });

    it('preservesNumericItemNamesLikeAABattery', 0, () => {
      const p = parseVoiceCommand('把五号电池放到客厅蓝盒子', NOW_MS);
      expect(p.intent).assertEqual(VoiceIntentKind.PLACE_OR_MOVE);
      expect(p.itemQuery).assertEqual('五号电池');
      expect(p.quantity).assertEqual(1);
    });

    it('parsesLocateBoxListingAndExpiryQueries', 0, () => {
      const boxQ = parseVoiceCommand('书房蓝盒子里有什么', NOW_MS);
      expect(boxQ.intent).assertEqual(VoiceIntentKind.LOCATE);
      expect(boxQ.actionHint).assertEqual('locate_box');
      expect(boxQ.locationQuery).assertEqual('书房蓝盒子');

      const expItem = parseVoiceCommand('布洛芬还有多久过期', NOW_MS);
      expect(expItem.intent).assertEqual(VoiceIntentKind.QUERY_EXPIRY);
      expect(expItem.expiryScope).assertEqual(VoiceExpiryScope.ITEM);
      expect(expItem.itemQuery).assertEqual('布洛芬');

      const expAll = parseVoiceCommand('最近有什么快过期了', NOW_MS);
      expect(expAll.intent).assertEqual(VoiceIntentKind.QUERY_EXPIRY);
      expect(expAll.expiryScope).assertEqual(VoiceExpiryScope.SOON);

      const expBox = parseVoiceCommand('药箱里有没有过期的', NOW_MS);
      expect(expBox.intent).assertEqual(VoiceIntentKind.QUERY_EXPIRY);
      expect(expBox.expiryScope).assertEqual(VoiceExpiryScope.EXPIRED);
      expect(expBox.locationQuery).assertEqual('药箱');
    });

    it('parsesInventoryAndLoanCommands', 0, () => {
      const zero = parseVoiceCommand('布洛芬吃完了', NOW_MS);
      expect(zero.intent).assertEqual(VoiceIntentKind.UPDATE_INVENTORY);
      expect(zero.inventoryOp).assertEqual(VoiceInventoryOp.SET_ZERO);
      expect(zero.itemQuery).assertEqual('布洛芬');

      const minus = parseVoiceCommand('五号电池用掉两节', NOW_MS);
      expect(minus.intent).assertEqual(VoiceIntentKind.UPDATE_INVENTORY);
      expect(minus.inventoryOp).assertEqual(VoiceInventoryOp.DELTA);
      expect(minus.quantity).assertEqual(-2);

      const plus = parseVoiceCommand('布洛芬补了3盒', NOW_MS);
      expect(plus.intent).assertEqual(VoiceIntentKind.UPDATE_INVENTORY);
      expect(plus.inventoryOp).assertEqual(VoiceInventoryOp.DELTA);
      expect(plus.quantity).assertEqual(3);

      const lend = parseVoiceCommand('电钻借给老王了，下周五还', NOW_MS);
      expect(lend.intent).assertEqual(VoiceIntentKind.UPDATE_INVENTORY);
      expect(lend.inventoryOp).assertEqual(VoiceInventoryOp.LEND);
      expect(lend.itemQuery).assertEqual('电钻');
      expect(lend.loanTo).assertEqual('老王');
      expect(lend.loanDueAt).assertEqual(new Date(2026, 4, 22).getTime());

      const ret = parseVoiceCommand('电钻还回来了', NOW_MS);
      expect(ret.intent).assertEqual(VoiceIntentKind.UPDATE_INVENTORY);
      expect(ret.inventoryOp).assertEqual(VoiceInventoryOp.RETURN);
      expect(ret.itemQuery).assertEqual('电钻');

      const retPerson = parseVoiceCommand('老王把电钻还了', NOW_MS);
      expect(retPerson.intent).assertEqual(VoiceIntentKind.UPDATE_INVENTORY);
      expect(retPerson.inventoryOp).assertEqual(VoiceInventoryOp.RETURN);
      expect(retPerson.itemQuery).assertEqual('电钻');
    });

    it('evaluatesLocateAndBoxListingAndHomophone', 0, () => {
      const snap: VoicePublicSnapshot = buildFixtureSnapshot();
      const ev1: VoiceCommandEvaluation = evaluateVoiceCommand(parseVoiceCommand('我把护照放到哪里了', NOW_MS), snap, NOW_MS);
      expect(ev1.isReadOnly).assertTrue();
      expect(ev1.readResult !== null && ev1.readResult.hits.length === 1).assertTrue();
      expect(ev1.readResult?.hits[0].boxId).assertEqual('bx_study_blue');
      expect(ev1.speakText.includes('书房蓝盒子')).assertTrue();
      expect(ev1.speakText.length <= 60).assertTrue();

      // 同音字查物：电吃 -> 电池? 改测“电钻”带借出信息
      const evLoan: VoiceCommandEvaluation = evaluateVoiceCommand(parseVoiceCommand('电钻在哪', NOW_MS), snap, NOW_MS);
      expect(evLoan.readResult?.hits[0].loanStatus).assertEqual(2);
      expect(evLoan.readResult?.hits[0].loanTo).assertEqual('老王');
      expect(evLoan.speakText.includes('老王')).assertTrue();

      // 按标签找物
      const evTag: VoiceCommandEvaluation = evaluateVoiceCommand(parseVoiceCommand('找一下证件', NOW_MS), snap, NOW_MS);
      expect(evTag.readResult?.hits[0].itemId).assertEqual('it_passport');

      // 查盒内清单
      const evBox: VoiceCommandEvaluation = evaluateVoiceCommand(parseVoiceCommand('书房蓝盒子里有什么', NOW_MS), snap, NOW_MS);
      expect(evBox.readResult?.isBoxListing).assertTrue();
      expect(evBox.readResult?.hits.length).assertEqual(2);
    });

    it('blocksPrivacySideChannelOnLockedItemsAndBoxes', 0, () => {
      const snap: VoicePublicSnapshot = buildFixtureSnapshot();
      const evGold = evaluateVoiceCommand(parseVoiceCommand('金条放在哪里了', NOW_MS), snap, NOW_MS);
      expect(evGold.readResult?.hits.length).assertEqual(0);
      expect(evGold.readResult?.summary).assertEqual('未找到公开收纳记录');
      expect(evGold.speakText).assertEqual('未找到公开收纳记录');
      expect(evGold.speakText.includes('私密')).assertFalse();

      const evDiary = evaluateVoiceCommand(parseVoiceCommand('私密手账还有多久过期', NOW_MS), snap, NOW_MS);
      expect(evDiary.readResult?.hits.length).assertEqual(0);
      expect(evDiary.speakText).assertEqual('未找到公开收纳记录');

      const evLockedBox = evaluateVoiceCommand(parseVoiceCommand('私密铁盒里有什么', NOW_MS), snap, NOW_MS);
      expect(evLockedBox.readResult?.hits.length).assertEqual(0);
      expect(evLockedBox.speakText).assertEqual('未找到公开收纳记录');
    });

    it('evaluatesExpiryUsingPaoPrecedenceAndScope', 0, () => {
      const snap: VoicePublicSnapshot = buildFixtureSnapshot();
      // 面霜 PAO 到期 2026-05-20（剩 5 天），早于包装 2027-01-01
      const evCream = evaluateVoiceCommand(parseVoiceCommand('面霜还有多久过期', NOW_MS), snap, NOW_MS);
      expect(evCream.readResult?.hits[0].daysLeft).assertEqual(5);
      expect(evCream.readResult?.hits[0].expiryLevel).assertEqual(ExpiryLevel.SOON);
      expect(evCream.speakText.includes('剩余 5 天')).assertTrue();

      // 全局临期与已过期不含私密手账
      const evSoon = evaluateVoiceCommand(parseVoiceCommand('最近有什么快过期了', NOW_MS), snap, NOW_MS);
      expect(evSoon.readResult?.hits.length).assertEqual(3); // 牛奶(-3), 面霜(5), 布洛芬(20)
      expect(evSoon.readResult?.hits[0].itemId).assertEqual('it_milk');

      // 药箱里有没有过期的（药箱内只有面霜和布洛芬临期，没有已过期）
      const evMedExp = evaluateVoiceCommand(parseVoiceCommand('药箱里有没有过期的', NOW_MS), snap, NOW_MS);
      expect(evMedExp.readResult?.hits.length).assertEqual(0);
    });

    it('evaluatesPlaceOrMoveFourStatesAccurately', 0, () => {
      const snap: VoicePublicSnapshot = buildFixtureSnapshot();

      // 状态 A：MOVE_READY（剪刀 -> 阳台工具箱）
      const evMove = evaluateVoiceCommand(parseVoiceCommand('把剪刀挪到阳台工具箱', NOW_MS), snap, NOW_MS);
      expect(evMove.isReadOnly).assertFalse();
      expect(evMove.writePlan?.resolution).assertEqual(VoiceWriteResolution.MOVE_READY);
      expect(evMove.writePlan?.selectedItem?.item.id).assertEqual('it_scissors');
      expect(evMove.writePlan?.selectedBox?.box.id).assertEqual('bx_tool');

      // 同盒防重复：ALREADY_IN_BOX（护照 -> 书房蓝盒子）
      const evSame = evaluateVoiceCommand(parseVoiceCommand('把护照放到书房蓝盒子', NOW_MS), snap, NOW_MS);
      expect(evSame.writePlan?.resolution).assertEqual(VoiceWriteResolution.ALREADY_IN_BOX);

      // 状态 B：CREATE_READY（新买物品 + 唯一盒 + 默认分类提醒天数）
      const evCreate = evaluateVoiceCommand(parseVoiceCommand('买两盒创可贴放客厅药箱，明年8月过期', NOW_MS), snap, NOW_MS);
      expect(evCreate.writePlan?.resolution).assertEqual(VoiceWriteResolution.CREATE_READY);
      expect(evCreate.writePlan?.itemName).assertEqual('创可贴');
      expect(evCreate.writePlan?.quantity).assertEqual(2);
      expect(evCreate.writePlan?.category).assertEqual('药品');
      expect(evCreate.writePlan?.remindDays).assertEqual(60);

      // 不带“买/放到”的“把...放...，N天后过期”不应误判为查效期
      const evPlaceExp = evaluateVoiceCommand(parseVoiceCommand('把退烧贴放客厅药箱，30天后过期', NOW_MS), snap, NOW_MS);
      expect(evPlaceExp.parsed.intent).assertEqual(VoiceIntentKind.PLACE_OR_MOVE);
      expect(evPlaceExp.writePlan?.resolution).assertEqual(VoiceWriteResolution.CREATE_READY);
      expect(evPlaceExp.writePlan?.itemName).assertEqual('退烧贴');
      expect((evPlaceExp.writePlan?.expiryDate ?? 0) > 0).assertTrue();

      // 状态 C：AMBIGUOUS_BOX（“蓝盒子”命中书房与客厅两个盒）
      const evAmb = evaluateVoiceCommand(parseVoiceCommand('把剪刀放到蓝盒子', NOW_MS), snap, NOW_MS);
      expect(evAmb.writePlan?.resolution).assertEqual(VoiceWriteResolution.AMBIGUOUS_BOX);
      expect(evAmb.writePlan?.candidateBoxes.length).assertEqual(2);

      // 复合位置消歧：“书房蓝盒子”直接唯一命中
      const evComp = evaluateVoiceCommand(parseVoiceCommand('把电池放到书房蓝盒子', NOW_MS), snap, NOW_MS);
      expect(evComp.writePlan?.resolution).assertEqual(VoiceWriteResolution.MOVE_READY);
      expect(evComp.writePlan?.selectedBox?.box.id).assertEqual('bx_study_blue');

      // 仅命中收纳处：“放到客厅”触发 AMBIGUOUS_BOX 供点选
      const evSpaceOnly = evaluateVoiceCommand(parseVoiceCommand('把剪刀放到客厅', NOW_MS), snap, NOW_MS);
      expect(evSpaceOnly.writePlan?.resolution).assertEqual(VoiceWriteResolution.AMBIGUOUS_BOX);

      // 状态 D：MISSING_BOX（不存在的盒给出 availableSpaces 与推荐盒）
      const evMiss = evaluateVoiceCommand(parseVoiceCommand('把剪刀放到火星箱', NOW_MS), snap, NOW_MS);
      expect(evMiss.writePlan?.resolution).assertEqual(VoiceWriteResolution.MISSING_BOX);
      expect((evMiss.writePlan?.availableSpaces.length ?? 0) > 0).assertTrue();
      expect((evMiss.writePlan?.candidateBoxes.length ?? 0) <= 6).assertTrue();
    });

    it('evaluatesUpdateInventoryOperations', 0, () => {
      const snap: VoicePublicSnapshot = buildFixtureSnapshot();
      const evZero = evaluateVoiceCommand(parseVoiceCommand('布洛芬吃完了', NOW_MS), snap, NOW_MS);
      expect(evZero.writePlan?.resolution).assertEqual(VoiceWriteResolution.UPDATE_READY);
      expect(evZero.writePlan?.targetQuantity).assertEqual(0);

      const evMinus = evaluateVoiceCommand(parseVoiceCommand('五号电池用掉两节', NOW_MS), snap, NOW_MS);
      expect(evMinus.writePlan?.resolution).assertEqual(VoiceWriteResolution.UPDATE_READY);
      expect(evMinus.writePlan?.delta).assertEqual(-2);
      expect(evMinus.writePlan?.targetQuantity).assertEqual(4);

      const evClamp = evaluateVoiceCommand(parseVoiceCommand('布洛芬用了十盒', NOW_MS), snap, NOW_MS);
      expect(evClamp.writePlan?.targetQuantity).assertEqual(0);

      const evLend = evaluateVoiceCommand(parseVoiceCommand('剪刀借给张三了，明天还', NOW_MS), snap, NOW_MS);
      expect(evLend.writePlan?.resolution).assertEqual(VoiceWriteResolution.UPDATE_READY);
      expect(evLend.writePlan?.loanStatus).assertEqual(2);
      expect(evLend.writePlan?.loanTo).assertEqual('张三');

      const evRet = evaluateVoiceCommand(parseVoiceCommand('电钻还回来了', NOW_MS), snap, NOW_MS);
      expect(evRet.writePlan?.resolution).assertEqual(VoiceWriteResolution.UPDATE_READY);
      expect(evRet.writePlan?.loanStatus).assertEqual(0);
      expect(evRet.writePlan?.description.includes('逾期')).assertTrue();
    });

    it('handlesUnknownNoiseAndEmptyInputWithExamples', 0, () => {
      const snap: VoicePublicSnapshot = buildFixtureSnapshot();
      const evEmpty = evaluateVoiceCommand(parseVoiceCommand('', NOW_MS), snap, NOW_MS);
      expect(evEmpty.parsed.intent).assertEqual(VoiceIntentKind.UNRECOGNIZED);
      expect(evEmpty.examples.length).assertEqual(4);
      expect(evEmpty.speakText.length <= 60).assertTrue();

      const evNoise = evaluateVoiceCommand(parseVoiceCommand('今天天气怎么样啊', NOW_MS), snap, NOW_MS);
      expect(evNoise.parsed.intent).assertEqual(VoiceIntentKind.UNRECOGNIZED);
      expect(evNoise.isReadOnly).assertTrue();
      expect(evNoise.writePlan).assertNull();
      expect(evNoise.examples.length).assertEqual(4);
    });

    it('sanitizesHotwordsWithinUtf8ByteLimit', 0, () => {
      expect(utf8ByteLength('布洛芬')).assertEqual(9);
      expect(utf8ByteLength('布洛芬缓释胶囊')).assertEqual(21);
      expect(utf8ByteLength('65W')).assertEqual(3);
      expect(utf8ByteLength('氮化镓充电头')).assertEqual(18);

      const cleaned: Array<string> = sanitizeVoiceHotwords([
        '客厅玄关柜',
        '家庭急救药箱',
        '布洛芬缓释胶囊', // 21 UTF-8 字节，必须过滤避免触发 CheckLexicons 1002200001
        '医用碘伏消毒棉签', // 24 UTF-8 字节，过滤
        '65W 氮化镓充电头', // 拆分为 65W + 氮化镓充电头（18 字节）
        '换季冬装 2 号箱', // 拆分为 换季冬装 + 号箱（忽略单字符 2）
        'M-01', // 忽略单字符 M，保留 01
        '客厅玄关柜', // 去重
        '  ',
        '药'
      ]);
      expect(cleaned.includes('客厅玄关柜')).assertTrue();
      expect(cleaned.includes('家庭急救药箱')).assertTrue();
      expect(cleaned.includes('65W')).assertTrue();
      expect(cleaned.includes('氮化镓充电头')).assertTrue();
      expect(cleaned.includes('换季冬装')).assertTrue();
      expect(cleaned.includes('布洛芬缓释胶囊')).assertFalse();
      expect(cleaned.includes('医用碘伏消毒棉签')).assertFalse();
      for (let i = 0; i < cleaned.length; i++) {
        expect(utf8ByteLength(cleaned[i]) <= 18).assertTrue();
        expect(cleaned[i].length >= 2).assertTrue();
      }

      const many: Array<string> = [];
      for (let i = 0; i < 250; i++) {
        many.push(`物品${i}`);
      }
      expect(sanitizeVoiceHotwords(many).length).assertEqual(200);
    });

    it('computesPcmVolumeLevelAndLiveIntentBadge', 0, () => {
      // 静音与过短缓冲归零
      expect(computePcmVolumeLevel(new Uint8Array(0))).assertEqual(0);
      expect(computePcmVolumeLevel(new Uint8Array(1))).assertEqual(0);
      expect(computePcmVolumeLevel(new Uint8Array(64))).assertEqual(0);

      // 构造中等幅度 16-bit LE PCM 样本（幅度 4000）
      const midPcm: Uint8Array = new Uint8Array(64);
      for (let i = 0; i < midPcm.length; i += 2) {
        const val: number = (i % 4 === 0) ? 4000 : -4000;
        const u16: number = val < 0 ? (0x10000 + val) : val;
        midPcm[i] = u16 & 0xFF;
        midPcm[i + 1] = (u16 >> 8) & 0xFF;
      }
      const midLevel: number = computePcmVolumeLevel(midPcm);
      expect(midLevel > 0.3 && midLevel < 0.95).assertTrue();

      // 满幅信号（幅度 30000）安全封顶为 1
      const loudPcm: Uint8Array = new Uint8Array(64);
      for (let i = 0; i < loudPcm.length; i += 2) {
        loudPcm[i] = 0x30;
        loudPcm[i + 1] = 0x75; // 0x7530 = 30000
      }
      expect(computePcmVolumeLevel(loudPcm)).assertEqual(1);

      // 实时意图预览标签
      expect(resolveLiveIntentBadge('')).assertEqual('');
      expect(resolveLiveIntentBadge('药')).assertEqual('');
      expect(resolveLiveIntentBadge('护照放在哪里了', NOW_MS)).assertEqual('找物品');
      expect(resolveLiveIntentBadge('布洛芬还有多久过期', NOW_MS)).assertEqual('查效期');
      expect(resolveLiveIntentBadge('把剪刀挪到工具箱', NOW_MS)).assertEqual('放物 / 移物');
      expect(resolveLiveIntentBadge('电池用掉两节', NOW_MS)).assertEqual('库存 / 借还');
      expect(resolveLiveIntentBadge('充电头', NOW_MS)).assertEqual('关键词搜索');
    });
  });
}
