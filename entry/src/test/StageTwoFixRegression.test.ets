import { describe, it, expect } from '@ohos/hypium';
import { SingleFlight } from '../main/ets/common/SingleFlight';
import { RdbSchemaRules } from '../main/ets/common/RdbSchemaRules';
import { SortOrderRules } from '../main/ets/common/SortOrderRules';
import { DateUtil } from '../main/ets/common/DateUtil';
import { DataChangeSignal, LastItemEdit } from '../main/ets/common/DataChangeSignal';
import { CardMenuLayout, CardMenuRules } from '../main/ets/common/CardMenuRules';
import { CardKinds, CardRect, DeleteKinds, DeletedRecordEntity } from '../main/ets/common/Types';
import { decodeDeletedRecord } from '../main/ets/services/DeletionRules';
import { AsyncCommitRules, AsyncRequestGuard } from '../main/ets/common/AsyncRequestRules';

function expectLayoutInside(layout: CardMenuLayout, screenW: number, screenH: number,
  safeTop: number, safeBottom: number): void {
  const margin: number = CardMenuRules.MENU_MARGIN;
  const minY: number = safeTop + margin;
  const maxBottom: number = screenH - safeBottom - margin;
  expect(layout.previewX >= margin - 0.001).assertTrue();
  expect(layout.previewX + layout.previewWidth <= screenW - margin + 0.001).assertTrue();
  expect(layout.previewY >= minY - 0.001).assertTrue();
  expect(layout.previewY + layout.previewHeight <= maxBottom + 0.001).assertTrue();
  expect(layout.menuX >= margin - 0.001).assertTrue();
  expect(layout.menuX + layout.menuWidth <= screenW - margin + 0.001).assertTrue();
  expect(layout.menuY >= minY - 0.001).assertTrue();
  expect(layout.menuY + layout.maxMenuHeight <= maxBottom + 0.001).assertTrue();
  expect(layout.maxMenuHeight >= 0).assertTrue();
  expect(layout.menuWidth > 0).assertTrue();
  expect(layout.previewWidth > 0).assertTrue();
  expect(layout.previewHeight > 0).assertTrue();
  const previewBottom: number = layout.previewY + layout.previewHeight;
  const menuBottom: number = layout.menuY + layout.maxMenuHeight;
  if (layout.placedBelow) {
    expect(layout.menuY >= previewBottom + CardMenuRules.MENU_GAP - 0.001).assertTrue();
  } else {
    expect(menuBottom <= layout.previewY - CardMenuRules.MENU_GAP + 0.001).assertTrue();
  }
}

export default function stageTwoFixRegressionTest() {
  describe('StageTwoFixRegression', () => {
    it('singleFlightSharesConcurrentInitAndRecoversAfterFailure', 0, async () => {
      const gate: SingleFlight<number> = new SingleFlight<number>();
      let calls: number = 0;
      let release: (value: number) => void = (value: number): void => {
        value;
      };
      const blocker: Promise<number> = new Promise<number>((resolve: (value: number) => void) => {
        release = resolve;
      });
      const first: Promise<number> = gate.run(async (): Promise<number> => {
        calls++;
        await blocker;
        return 42;
      });
      const second: Promise<number> = gate.run(async (): Promise<number> => {
        calls++;
        return 99;
      });
      expect(calls).assertEqual(1);
      expect(gate.hasPending()).assertTrue();
      release(42);
      expect(await first).assertEqual(42);
      expect(await second).assertEqual(42);
      expect(gate.hasPending()).assertFalse();

      let failureMessage: string = '';
      try {
        await gate.run(async (): Promise<number> => {
          throw new Error('migrate failed');
        });
      } catch (err) {
        failureMessage = (err as Error).message;
      }
      expect(failureMessage).assertEqual('migrate failed');
      // 失败后清理任务状态，后续初始化可安全重试
      expect(gate.hasPending()).assertFalse();
      const retried: number = await gate.run(async (): Promise<number> => {
        return 7;
      });
      expect(retried).assertEqual(7);
      expect(gate.hasPending()).assertFalse();
    });

    it('rdbSchemaMigrationRulesDetectLegacyColumnsAndAreIdempotent', 0, () => {
      const legacySpaces: Array<string> = ['id', 'name', 'icon_key', 'accent_color', 'created_at', 'updated_at'];
      const requiredSpaces: Array<string> = ['id', 'name', 'nfc_uid', 'nfc_bound_at', 'sort_order'];
      const missingLegacy: Array<string> = RdbSchemaRules.missingColumns(legacySpaces, requiredSpaces);
      expect(missingLegacy.length).assertEqual(3);
      expect(missingLegacy[0]).assertEqual('nfc_uid');
      expect(missingLegacy[1]).assertEqual('nfc_bound_at');
      expect(missingLegacy[2]).assertEqual('sort_order');
      expect(RdbSchemaRules.needsSortOrderMigration(legacySpaces)).assertTrue();

      // 已迁移/全新安装：不重复 ALTER，也不回填覆盖用户排序
      const migratedSpaces: Array<string> = legacySpaces.concat(['nfc_uid', 'nfc_bound_at', 'sort_order']);
      expect(RdbSchemaRules.missingColumns(migratedSpaces, requiredSpaces).length).assertEqual(0);
      expect(RdbSchemaRules.needsSortOrderMigration(migratedSpaces)).assertFalse();

      const localSql: string = RdbSchemaRules.sortOrderBackfillSql('spaces', '');
      expect(localSql.indexOf('UPDATE spaces') >= 0).assertTrue();
      expect(localSql.indexOf('created_at <') >= 0).assertTrue();
      expect(localSql.indexOf('.id <') >= 0).assertTrue();
      const boxSql: string = RdbSchemaRules.sortOrderBackfillSql('boxes', 'space_id');
      expect(boxSql.indexOf('boxes_peer.space_id = boxes_self.space_id') >= 0).assertTrue();
      const itemSql: string = RdbSchemaRules.sortOrderBackfillSql('items', 'box_id');
      expect(itemSql.indexOf('items_peer.box_id = items_self.box_id') >= 0).assertTrue();
    });

    it('restoreDeletedOrderInsertsAtOriginalPositionForAllLevels', 0, () => {
      // 物品：A → B → C → D 删除 B 后 A → C → D，恢复 B 回到原位置
      expect(SortOrderRules.restoreInsertIndex(1, 3)).assertEqual(1);
      const restoredItems: Array<string> = SortOrderRules.mergeRestoredOrder(['i-a', 'i-c', 'i-d'], 'i-b', 1);
      expect(restoredItems.join(',')).assertEqual('i-a,i-b,i-c,i-d');
      // 收纳盒与收纳处复用同一插入规则
      const restoredBoxes: Array<string> = SortOrderRules.mergeRestoredOrder(['b1', 'b3', 'b4'], 'b2', 1);
      expect(restoredBoxes.join(',')).assertEqual('b1,b2,b3,b4');
      const restoredSpaces: Array<string> = SortOrderRules.mergeRestoredOrder(['sp1', 'sp3'], 'sp2', 1);
      expect(restoredSpaces.join(',')).assertEqual('sp1,sp2,sp3');
      // 越界/非法/缺失序号安全夹紧或追加到末尾；重复 ID 去重
      expect(SortOrderRules.restoreInsertIndex(99, 3)).assertEqual(3);
      expect(SortOrderRules.restoreInsertIndex(-1, 3)).assertEqual(3);
      expect(SortOrderRules.restoreInsertIndex(Number.NaN, 3)).assertEqual(3);
      expect(SortOrderRules.restoreInsertIndex(1.8, 3)).assertEqual(1);
      expect(SortOrderRules.restoreInsertIndex(0, 0)).assertEqual(0);
      const duplicateActive: Array<string> = SortOrderRules.mergeRestoredOrder(['i-a', 'i-b', 'i-c'], 'i-b', 1);
      expect(duplicateActive.join(',')).assertEqual('i-a,i-b,i-c');
    });

    it('legacyDeletedRecordWithoutSortOrderKeepsNfcStickerAndRestoresOrder', 0, () => {
      const oldPayload: string = '{"spaces":[],"boxes":[' +
        '{"id":"b1","spaceId":"sp1","name":"药箱","codeLabel":"B-01","colorTag":"#D97742",' +
        '"locationNote":"","nfcUid":"04A1B2C3","nfcBoundAt":123456,"createdAt":100,"updatedAt":100}],' +
        '"items":[' +
        '{"id":"i-b","boxId":"b1","name":"B","category":"药品","quantity":2,' +
        '"stickerPath":"stickers/i-b.png","isFallbackSticker":0,"expiryDate":0,"remindDays":30,"note":"",' +
        '"sortOrder":1,"createdAt":200,"updatedAt":200}]}';
      const decoded: DeletedRecordEntity | null = decodeDeletedRecord(
        oldPayload, 'rec-legacy', DeleteKinds.BOX, 'b1', '药箱', 'sp1', '', 9000, 1, 1, 2, ['stickers/i-b.png']);
      expect(decoded !== null).assertTrue();
      const rec: DeletedRecordEntity = decoded as DeletedRecordEntity;
      // 缺少 sortOrder 的旧删除记录仍保留 NFC 绑定与贴纸关联属性，并补全排序字段
      expect(rec.payload.boxes[0].sortOrder >= 0).assertTrue();
      expect(rec.payload.boxes[0].nfcUid).assertEqual('04A1B2C3');
      expect(rec.payload.boxes[0].nfcBoundAt).assertEqual(123456);
      expect(rec.payload.items[0].stickerPath).assertEqual('stickers/i-b.png');
      expect(rec.payload.items[0].isFallbackSticker).assertEqual(0);
      expect(rec.stickerPaths.length).assertEqual(1);
      const merged: Array<string> = SortOrderRules.mergeRestoredOrder(
        ['i-a', 'i-c', 'i-d'], rec.payload.items[0].id, rec.payload.items[0].sortOrder);
      expect(merged.join(',')).assertEqual('i-a,i-b,i-c,i-d');
    });

    it('localDayKeyAndMidnightTimerRolloverExpiryCache', 0, () => {
      const lateNight: number = new Date(2026, 4, 10, 23, 59, 30, 0).getTime();
      const afterMidnight: number = new Date(2026, 4, 11, 0, 0, 5, 0).getTime();
      const beforeMidnight: number = new Date(2026, 4, 10, 0, 0, 5, 0).getTime();
      expect(DateUtil.localDayKey(beforeMidnight)).assertEqual('2026-05-10');
      expect(DateUtil.localDayKey(lateNight)).assertEqual('2026-05-10');
      expect(DateUtil.localDayKey(afterMidnight)).assertEqual('2026-05-11');
      expect(DateUtil.hasLocalDayChanged('2026-05-10', lateNight)).assertFalse();
      expect(DateUtil.hasLocalDayChanged('2026-05-10', afterMidnight)).assertTrue();
      expect(DateUtil.hasLocalDayChanged('', afterMidnight)).assertTrue();
      const delay: number = DateUtil.nextLocalMidnightDelayMs(lateNight);
      // 23:59:30 到次日 00:00:00.080 约 30.08 秒
      expect(delay > 29000).assertTrue();
      expect(delay <= 31000).assertTrue();
      expect(DateUtil.nextLocalMidnightDelayMs(afterMidnight) > 80000000).assertTrue();
    });

    it('dataChangeSignalRestoreInvalidatesCacheAndSingleItemGuardIsStrict', 0, () => {
      DataChangeSignal.resetForTest();
      DataChangeSignal.markItemSaved('b1', 'i1');
      const firstEdit: LastItemEdit | null = DataChangeSignal.singleItemSaveSince('b1', 0, 0, 0, 0);
      expect(firstEdit !== null).assertTrue();
      expect((firstEdit as LastItemEdit).itemId).assertEqual('i1');

      // 同一页面上次版本为 1/0/0/1，再来一次保存：自 v1 起只新增一次保存，可定向刷新 i2
      DataChangeSignal.markItemSaved('b1', 'i2');
      const secondEdit: LastItemEdit | null = DataChangeSignal.singleItemSaveSince('b1', 1, 0, 0, 1);
      expect(secondEdit !== null).assertTrue();
      expect((secondEdit as LastItemEdit).itemId).assertEqual('i2');
      // 从 v0 视角看已发生两次保存，必须全量重载而非只刷最近一条
      expect(DataChangeSignal.singleItemSaveSince('b1', 0, 0, 0, 0) === null).assertTrue();

      // 再次保存后再叠加排序/删除/移动：任一多变更都必须返回 null
      DataChangeSignal.markItemSaved('b1', 'i3');
      expect(DataChangeSignal.singleItemSaveSince('b1', 1, 0, 0, 1) === null).assertTrue();
      DataChangeSignal.markOrderSaved('item', 'b1');
      expect(DataChangeSignal.singleItemSaveSince('b1', 3, 0, 0, 3) === null).assertTrue();
      DataChangeSignal.markItemSaved('b1', 'i4');
      DataChangeSignal.markItemDeleted('b1', 'i4');
      expect(DataChangeSignal.singleItemSaveSince('b1', 4, 0, 0, 4) === null).assertTrue();
      DataChangeSignal.markItemSaved('b1', 'i5');
      DataChangeSignal.markItemMoved('b1', 'b2');
      expect(DataChangeSignal.singleItemSaveSince('b1', 6, 0, 0, 5) === null).assertTrue();

      // 删除恢复/备份恢复：跨盒广播与全量恢复代际递增，旧缓存版本判定失效
      const boxGlobalBefore: number = DataChangeSignal.boxGlobalVersion();
      const restoreBefore: number = DataChangeSignal.dataRestoreVersion();
      DataChangeSignal.markItemSaved('b1', 'i6');
      DataChangeSignal.markDeletedChanged();
      expect(DataChangeSignal.boxGlobalVersion()).assertEqual(boxGlobalBefore + 1);
      expect(DataChangeSignal.singleItemSaveSince('b1', 7, boxGlobalBefore, restoreBefore, 5) === null).assertTrue();
      DataChangeSignal.markDataRestored();
      expect(DataChangeSignal.dataRestoreVersion()).assertEqual(restoreBefore + 1);
      expect(DataChangeSignal.boxGlobalVersion() > boxGlobalBefore + 1).assertTrue();
      expect(DataChangeSignal.boxItemsVersion('b1')).assertEqual(0);
      expect(DataChangeSignal.singleItemSaveSince('b1', 0, boxGlobalBefore + 1, restoreBefore, 8) === null).assertTrue();

      // 收纳处改名/删除同步递增头部版本，使详情页所属位置名称刷新
      const headerBefore: number = DataChangeSignal.boxHeaderVersion();
      DataChangeSignal.markSpaceSaved();
      expect(DataChangeSignal.boxHeaderVersion()).assertEqual(headerBefore + 1);
    });

    it('asyncRequestGuardsPreventSearchAndExpiryRace', 0, () => {
      const searchGuard: AsyncRequestGuard = new AsyncRequestGuard();
      const first: number = searchGuard.begin();
      const second: number = searchGuard.begin();
      expect(searchGuard.isCurrent(first)).assertFalse();
      expect(searchGuard.isCurrent(second)).assertTrue();
      searchGuard.invalidate();
      expect(searchGuard.isCurrent(second)).assertFalse();
      const third: number = searchGuard.begin();
      expect(third > second).assertTrue();
      expect(searchGuard.isCurrent(third)).assertTrue();

      const day: string = '2026-12-18';
      // 新请求令牌、同关键词、同搜索页、数据版本与自然日均匹配才允许提交
      expect(AsyncCommitRules.canCommitSearch(true, '维C', '维C', 3, 3, day, day, true)).assertTrue();
      // 旧令牌/切换页面/清空关键词/新关键词/数据变更/跨日全部拒绝
      expect(AsyncCommitRules.canCommitSearch(false, '维C', '维C', 3, 3, day, day, true)).assertFalse();
      expect(AsyncCommitRules.canCommitSearch(true, '维C', '维C', 3, 3, day, day, false)).assertFalse();
      expect(AsyncCommitRules.canCommitSearch(true, '维C', '', 3, 3, day, day, true)).assertFalse();
      expect(AsyncCommitRules.canCommitSearch(true, '维C', '维D', 3, 3, day, day, true)).assertFalse();
      expect(AsyncCommitRules.canCommitSearch(true, '维C', '维C', 3, 4, day, day, true)).assertFalse();
      expect(AsyncCommitRules.canCommitSearch(true, '维C', '维C', 3, 3, '2026-12-17', day, true)).assertFalse();

      // 临期列表多刷新入口同样检查令牌、数据版本与自然日
      expect(AsyncCommitRules.canCommitExpiry(true, 5, 5, day, day)).assertTrue();
      expect(AsyncCommitRules.canCommitExpiry(false, 5, 5, day, day)).assertFalse();
      expect(AsyncCommitRules.canCommitExpiry(true, 5, 6, day, day)).assertFalse();
      expect(AsyncCommitRules.canCommitExpiry(true, 5, 5, '2026-12-17', day)).assertFalse();

      // 单卡片刷新只在恰好一次保存且无跨盒/恢复/其它操作时成立
      expect(AsyncCommitRules.canSingleItemRefresh(1, true, true, true, true)).assertTrue();
      expect(AsyncCommitRules.canSingleItemRefresh(2, true, true, true, true)).assertFalse();
      expect(AsyncCommitRules.canSingleItemRefresh(1, false, true, true, true)).assertFalse();
      expect(AsyncCommitRules.canSingleItemRefresh(1, true, false, true, true)).assertFalse();
    });

    it('cardMenuLayoutShrinksPreviewAndStaysInsideSmallOrLandscapeWindow', 0, () => {
      // 横屏小窗：高度 320，8 项菜单放不下完整预览，需缩小预览并为菜单留空间
      const landscapeRect: CardRect = { x: 20, y: 30, width: 200, height: 220 };
      const landscape: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, landscapeRect, 640, 320, 0, 12, 236, 8);
      expectLayoutInside(landscape, 640, 320, 0, 12);
      expect(landscape.previewHeight < 220).assertTrue();
      expect(landscape.previewWidth < 200.001).assertTrue();
      expect(landscape.maxMenuHeight > 0).assertTrue();
      expect(landscape.maxMenuHeight <= CardMenuRules.estimateMenuHeight(8)).assertTrue();
      // 等比缩小：宽高比与原卡片一致
      const ratioDiff: number = Math.abs(landscape.previewWidth / landscape.previewHeight - 200 / 220);
      expect(ratioDiff < 0.02).assertTrue();

      // 极小窗口：菜单最大高度严格受实际可用高度约束，且与预览不重叠
      const tinyRect: CardRect = { x: 8, y: 44, width: 120, height: 120 };
      const tiny: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, tinyRect, 200, 180, 20, 10, 236, 8);
      expectLayoutInside(tiny, 200, 180, 20, 10);
      expect(tiny.menuWidth <= 200 - 24).assertTrue();
      expect(tiny.previewWidth <= 200 - 24).assertTrue();
      expect(tiny.maxMenuHeight <= 180 - 20 - 10 - 24).assertTrue();
    });

    it('cardMenuLayoutHandlesEdgesAndLargeCardsInSafeArea', 0, () => {
      const screenW: number = 390;
      const screenH: number = 844;
      const safeTop: number = 44;
      const safeBottom: number = 24;
      // 靠近顶部：优先展示在空间充足的下方
      const topCard: CardRect = { x: 120, y: 52, width: 150, height: 120 };
      const topLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.SPACE, topCard, screenW, screenH, safeTop, safeBottom, 236, 6);
      expectLayoutInside(topLayout, screenW, screenH, safeTop, safeBottom);
      expect(topLayout.placedBelow).assertTrue();

      // 靠近底部：优先展示在上方
      const bottomCard: CardRect = { x: 110, y: 690, width: 170, height: 120 };
      const bottomLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, bottomCard, screenW, screenH, safeTop, safeBottom, 236, 8);
      expectLayoutInside(bottomLayout, screenW, screenH, safeTop, safeBottom);
      expect(bottomLayout.placedBelow).assertFalse();

      // 左右边缘卡片：菜单水平居中并夹紧到安全边距内
      const leftCard: CardRect = { x: 0, y: 300, width: 140, height: 150 };
      const leftLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, leftCard, screenW, screenH, safeTop, safeBottom, 236, 7);
      expectLayoutInside(leftLayout, screenW, screenH, safeTop, safeBottom);
      const rightCard: CardRect = { x: 270, y: 300, width: 120, height: 150 };
      const rightLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, rightCard, screenW, screenH, safeTop, safeBottom, 236, 7);
      expectLayoutInside(rightLayout, screenW, screenH, safeTop, safeBottom);

      // 超大卡片（尺寸超出可用区域）：预览被约束在安全区内部，菜单仍完整可用且可内部滚动
      const hugeCard: CardRect = { x: 0, y: 80, width: 420, height: 620 };
      const hugeLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, hugeCard, 360, 640, 40, 20, 236, 8);
      expectLayoutInside(hugeLayout, 360, 640, 40, 20);
      expect(hugeLayout.previewWidth <= 360 - 24).assertTrue();
      expect(hugeLayout.maxMenuHeight > 0).assertTrue();
      expect(hugeLayout.maxMenuHeight < CardMenuRules.estimateMenuHeight(8)).assertTrue();
    });

    it('edgeAutoScrollDeltaVariesSmoothlyWithFingerDepthAndInsets', 0, () => {
      const viewportH: number = 500;
      const topInset: number = 4;
      const bottomInset: number = 12;
      const maxSpeed: number = 26;
      // 中间区域不自动滚动
      expect(SortOrderRules.edgeAutoScrollDelta(250, viewportH, topInset, bottomInset, maxSpeed)).assertEqual(0);
      // 顶部热区内：越靠近顶部速度越大，方向为负（向上滚动）
      const topEdgeValue: number = SortOrderRules.edgeAutoScrollDelta(60, viewportH, topInset, bottomInset, maxSpeed);
      const topDeepValue: number = SortOrderRules.edgeAutoScrollDelta(20, viewportH, topInset, bottomInset, maxSpeed);
      expect(topEdgeValue < 0).assertTrue();
      expect(topDeepValue < topEdgeValue).assertTrue();
      expect(topDeepValue >= -maxSpeed).assertTrue();
      // 底部热区内：越靠近底部速度越大，方向为正（向下滚动）
      const bottomEdgeValue: number = SortOrderRules.edgeAutoScrollDelta(460, viewportH, topInset, bottomInset, maxSpeed);
      const bottomDeepValue: number = SortOrderRules.edgeAutoScrollDelta(495, viewportH, topInset, bottomInset, maxSpeed);
      expect(bottomEdgeValue > 0).assertTrue();
      expect(bottomDeepValue > bottomEdgeValue).assertTrue();
      expect(bottomDeepValue <= maxSpeed).assertTrue();
      // 超出列表显示区的手指位置速度被夹紧在 maxSpeed，不继续无限增大
      expect(SortOrderRules.edgeAutoScrollDelta(-40, viewportH, topInset, bottomInset, maxSpeed)).assertEqual(-maxSpeed);
      expect(SortOrderRules.edgeAutoScrollDelta(620, viewportH, topInset, bottomInset, maxSpeed)).assertEqual(maxSpeed);
      // 无可用高度/非法参数安全返回 0
      expect(SortOrderRules.edgeAutoScrollDelta(10, 10, 6, 6, maxSpeed)).assertEqual(0);
      expect(SortOrderRules.edgeAutoScrollDelta(10, viewportH, topInset, bottomInset, 0)).assertEqual(0);
    });

    it('dragCancelRestoresDraftAndCommitProducesReorderedCopy', 0, () => {
      const draft: Array<string> = ['a', 'b', 'c', 'd'];
      // 正常松手：从位置 0 拖到位置 2，仅返回新副本，不修改原草稿
      const committed: Array<string> = SortOrderRules.applyDragEnd(draft, 0, 2, true);
      expect(committed.join(',')).assertEqual('b,c,a,d');
      expect(draft.join(',')).assertEqual('a,b,c,d');
      // 系统手势取消/中断：恢复拖拽前顺序
      const cancelled: Array<string> = SortOrderRules.applyDragEnd(committed, 1, 3, false);
      expect(cancelled.join(',')).assertEqual('b,c,a,d');
      expect(cancelled === committed).assertFalse();
      // 无效拖拽/原位置松手保持原顺序
      expect(SortOrderRules.applyDragEnd(draft, 2, 2, true).join(',')).assertEqual('a,b,c,d');
      expect(SortOrderRules.applyDragEnd(draft, -1, 3, true).join(',')).assertEqual('a,b,c,d');
    });
  });
}