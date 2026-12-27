import { describe, it, expect } from '@ohos/hypium';
import { DataChangeSignal, LastItemEdit } from '../main/ets/common/DataChangeSignal';
import {
  checkManifestText,
  ManifestCheckResult,
  planRestore,
  StickerPlan
} from '../main/ets/services/BackupRules';
import {
  computeItemDeleteSignature,
  decodeDeletedRecord
} from '../main/ets/services/DeletionRules';
import {
  BackupManifest,
  BoxEntity,
  DeleteKinds,
  DeletedRecordEntity,
  ItemEntity,
  SpaceEntity
} from '../main/ets/common/Types';

function sortManifestText(): string {
  return '{"schemaVersion":2,"appVersion":"1.2.0","exportedAt":1700000000000,' +
    '"spaces":[' +
    '{"id":"sp-b","name":"卧室","iconKey":"home","accentColor":"#111111","sortOrder":1,"createdAt":200,"updatedAt":200},' +
    '{"id":"sp-a","name":"厨房","iconKey":"home","accentColor":"#222222","sortOrder":0,"createdAt":300,"updatedAt":300},' +
    '{"id":"sp-c","name":"阳台","iconKey":"home","accentColor":"#333333","createdAt":50,"updatedAt":50}' +
    '],' +
    '"boxes":[' +
    '{"id":"b2","spaceId":"sp-a","name":"抽屉2","codeLabel":"A-02","colorTag":"#222222","locationNote":"","sortOrder":2,"createdAt":100,"updatedAt":100},' +
    '{"id":"b1","spaceId":"sp-a","name":"抽屉1","codeLabel":"A-01","colorTag":"#222222","locationNote":"","sortOrder":0,"createdAt":120,"updatedAt":120},' +
    '{"id":"b3","spaceId":"sp-a","name":"抽屉3","codeLabel":"A-03","colorTag":"#222222","locationNote":"","createdAt":10,"updatedAt":10},' +
    '{"id":"bx","spaceId":"sp-b","name":"衣柜","codeLabel":"B-01","colorTag":"#111111","locationNote":"","sortOrder":5,"createdAt":20,"updatedAt":20}' +
    '],' +
    '"items":[' +
    '{"id":"i3","boxId":"b1","name":"物品3","category":"药品","quantity":1,"stickerPath":"","isFallbackSticker":0,"expiryDate":0,"remindDays":30,"note":"","createdAt":20,"updatedAt":20},' +
    '{"id":"i2","boxId":"b1","name":"物品2","category":"药品","quantity":1,"stickerPath":"","isFallbackSticker":0,"expiryDate":0,"remindDays":30,"note":"","sortOrder":1,"createdAt":30,"updatedAt":30},' +
    '{"id":"i1","boxId":"b1","name":"物品1","category":"药品","quantity":1,"stickerPath":"","isFallbackSticker":0,"expiryDate":0,"remindDays":30,"note":"","sortOrder":3,"createdAt":40,"updatedAt":40}' +
    '],' +
    '"stickerFiles":[]}';
}

function findSpace(manifest: BackupManifest, id: string): SpaceEntity {
  for (let i = 0; i < manifest.spaces.length; i++) {
    if (manifest.spaces[i].id === id) {
      return manifest.spaces[i];
    }
  }
  throw new Error('space not found: ' + id);
}

function findBox(manifest: BackupManifest, id: string): BoxEntity {
  for (let i = 0; i < manifest.boxes.length; i++) {
    if (manifest.boxes[i].id === id) {
      return manifest.boxes[i];
    }
  }
  throw new Error('box not found: ' + id);
}

function findItemInList(items: Array<ItemEntity>, id: string): ItemEntity {
  for (let i = 0; i < items.length; i++) {
    if (items[i].id === id) {
      return items[i];
    }
  }
  throw new Error('item not found: ' + id);
}

function findItem(manifest: BackupManifest, id: string): ItemEntity {
  return findItemInList(manifest.items, id);
}

export default function stageTwoDataCompatTest() {
  describe('StageTwoDataCompat', () => {
    it('backupManifestNormalizesSortOrderPerParentAndLegacyMissingLast', 0, () => {
      const check: ManifestCheckResult = checkManifestText(sortManifestText(), 1800000000000);
      expect(check.ok).assertTrue();
      expect(check.issues.length).assertEqual(0);
      const manifest: BackupManifest = check.manifest as BackupManifest;

      // 收纳处：显式 sortOrder 0,1 在前；缺失 sortOrder 的旧数据排在同级末尾
      expect(findSpace(manifest, 'sp-a').sortOrder).assertEqual(0);
      expect(findSpace(manifest, 'sp-b').sortOrder).assertEqual(1);
      expect(findSpace(manifest, 'sp-c').sortOrder).assertEqual(2);
      expect(manifest.spaces[0].id).assertEqual('sp-a');
      expect(manifest.spaces[1].id).assertEqual('sp-b');
      expect(manifest.spaces[2].id).assertEqual('sp-c');

      // 收纳盒按所属收纳处分别归一为 0..n-1，互不干扰
      expect(findBox(manifest, 'b1').sortOrder).assertEqual(0);
      expect(findBox(manifest, 'b2').sortOrder).assertEqual(1);
      expect(findBox(manifest, 'b3').sortOrder).assertEqual(2);
      expect(findBox(manifest, 'bx').sortOrder).assertEqual(0);

      // 物品：已有 sortOrder 1,3 按序在前，缺失序号的按创建时间补到末尾
      expect(findItem(manifest, 'i2').sortOrder).assertEqual(0);
      expect(findItem(manifest, 'i1').sortOrder).assertEqual(1);
      expect(findItem(manifest, 'i3').sortOrder).assertEqual(2);
    });

    it('backupPlanRestorePreservesItemSortOrder', 0, () => {
      const check: ManifestCheckResult = checkManifestText(sortManifestText(), 1800000000000);
      const manifest: BackupManifest = check.manifest as BackupManifest;
      let counter: number = 0;
      const plan: StickerPlan = planRestore(manifest, [], (): string => {
        counter++;
        return `id${counter}`;
      });
      expect(plan.items.length).assertEqual(3);
      expect(findItemInList(plan.items, 'i2').sortOrder).assertEqual(0);
      expect(findItemInList(plan.items, 'i1').sortOrder).assertEqual(1);
      expect(findItemInList(plan.items, 'i3').sortOrder).assertEqual(2);
    });

    it('oldDeletedPayloadBackfillsSortOrderWithoutOverwritingExisting', 0, () => {
      // 升级前的最近删除记录：payload 中完全没有 sortOrder 字段
      const oldPayload: string = '{"spaces":[],"boxes":[' +
        '{"id":"b1","spaceId":"sp1","name":"药箱","codeLabel":"B-01","colorTag":"#D97742","locationNote":"",' +
        '"nfcUid":"","nfcBoundAt":0,"createdAt":100,"updatedAt":100}],' +
        '"items":[' +
        '{"id":"i-late","boxId":"b1","name":"晚","category":"药品","quantity":1,"stickerPath":"",' +
        '"isFallbackSticker":0,"expiryDate":0,"remindDays":30,"note":"","createdAt":300,"updatedAt":300},' +
        '{"id":"i-kept","boxId":"b1","name":"保留","category":"药品","quantity":1,"stickerPath":"",' +
        '"isFallbackSticker":0,"expiryDate":0,"remindDays":30,"note":"","sortOrder":5,"createdAt":50,"updatedAt":50},' +
        '{"id":"i-early","boxId":"b1","name":"早","category":"药品","quantity":1,"stickerPath":"",' +
        '"isFallbackSticker":0,"expiryDate":0,"remindDays":30,"note":"","createdAt":100,"updatedAt":100}' +
        ']}';
      const record: DeletedRecordEntity | null = decodeDeletedRecord(
        oldPayload, 'rec-old', DeleteKinds.BOX, 'b1', '药箱', 'sp1', '', 5000, 1, 3, 3, []);
      expect(record !== null).assertTrue();
      const decoded: DeletedRecordEntity = record as DeletedRecordEntity;
      // 收纳盒缺失 sortOrder → 0
      expect(decoded.payload.boxes[0].sortOrder).assertEqual(0);
      // 已有 sortOrder=5 保持不变；缺失项按创建时间依次补到 maxExisting+1 之后
      let lateOrder: number = -1;
      let keptOrder: number = -1;
      let earlyOrder: number = -1;
      for (let i = 0; i < decoded.payload.items.length; i++) {
        const it: ItemEntity = decoded.payload.items[i];
        if (it.id === 'i-late') {
          lateOrder = it.sortOrder;
        } else if (it.id === 'i-kept') {
          keptOrder = it.sortOrder;
        } else if (it.id === 'i-early') {
          earlyOrder = it.sortOrder;
        }
      }
      expect(keptOrder).assertEqual(5);
      expect(earlyOrder).assertEqual(6);
      expect(lateOrder).assertEqual(7);
    });

    it('deletedRecordRoundTripPreservesSortOrderAndSignatureCoversOrder', 0, () => {
      const space: SpaceEntity = {
        id: 'sp1', name: '卧室', iconKey: 'home', accentColor: '#D97742', sortOrder: 1,
        nfcUid: '', nfcBoundAt: 0, createdAt: 10, updatedAt: 10
      };
      const box: BoxEntity = {
        id: 'b1', spaceId: 'sp1', name: '药箱', codeLabel: 'B-01', colorTag: '#D97742',
        locationNote: '', nfcUid: '', nfcBoundAt: 0, sortOrder: 7, createdAt: 20, updatedAt: 20
      };
      const item: ItemEntity = {
        id: 'i1', boxId: 'b1', name: '布洛芬', category: '药品', quantity: 2, stickerPath: '',
        isFallbackSticker: 0, expiryDate: 0, remindDays: 30, note: '', sortOrder: 4,
        createdAt: 30, updatedAt: 30
      };
      const beforeSig: string = computeItemDeleteSignature(item, box, space);
      item.sortOrder = 5;
      const afterSig: string = computeItemDeleteSignature(item, box, space);
      expect(beforeSig === afterSig).assertFalse();

      // JSON 往返：已存在的 sortOrder 原样保留
      const payload: string = JSON.stringify({
        spaces: [space],
        boxes: [box],
        items: [item]
      });
      const decoded: DeletedRecordEntity | null = decodeDeletedRecord(
        payload, 'rec-1', DeleteKinds.BOX, 'b1', '药箱', 'sp1', '', 6000, 1, 1, 2, []);
      expect(decoded !== null).assertTrue();
      const rec: DeletedRecordEntity = decoded as DeletedRecordEntity;
      expect(rec.payload.spaces[0].sortOrder).assertEqual(1);
      expect(rec.payload.boxes[0].sortOrder).assertEqual(7);
      expect(rec.payload.items[0].sortOrder).assertEqual(5);
      // 持久化层存的是 record.payload（与 SpotBoxRepository 写库格式一致）
      const reDecoded: DeletedRecordEntity | null = decodeDeletedRecord(
        JSON.stringify(rec.payload), rec.id, rec.deleteType, rec.targetId, rec.targetName,
        rec.parentSpaceId, rec.parentBoxId, rec.deletedAt, rec.boxCount, rec.itemCount,
        rec.quantityTotal, rec.stickerPaths);
      expect(reDecoded !== null).assertTrue();
      expect((reDecoded as DeletedRecordEntity).payload.boxes[0].sortOrder).assertEqual(7);
      expect((reDecoded as DeletedRecordEntity).payload.items[0].sortOrder).assertEqual(5);
    });

    it('dataChangeSignalItemSavedAndDeletedDriveTargetedRefresh', 0, () => {
      DataChangeSignal.resetForTest();
      expect(DataChangeSignal.homeVersion()).assertEqual(0);
      expect(DataChangeSignal.itemGlobalVersion()).assertEqual(0);
      expect(DataChangeSignal.boxItemsVersion('b1')).assertEqual(0);
      expect(DataChangeSignal.lastItemEditInfo() === null).assertTrue();

      DataChangeSignal.markItemSaved('b1', 'i1');
      expect(DataChangeSignal.homeVersion()).assertEqual(1);
      expect(DataChangeSignal.itemGlobalVersion()).assertEqual(1);
      expect(DataChangeSignal.boxItemsVersion('b1')).assertEqual(1);
      expect(DataChangeSignal.boxItemsVersion('b2')).assertEqual(0);
      const edit: LastItemEdit | null = DataChangeSignal.lastItemEditInfo();
      expect(edit !== null).assertTrue();
      expect((edit as LastItemEdit).boxId).assertEqual('b1');
      expect((edit as LastItemEdit).itemId).assertEqual('i1');
      expect((edit as LastItemEdit).rev).assertEqual(1);

      DataChangeSignal.markItemDeleted('b1', 'i1');
      expect(DataChangeSignal.boxItemsVersion('b1')).assertEqual(2);
      expect(DataChangeSignal.deletedVersion()).assertEqual(1);
      expect((DataChangeSignal.lastItemEditInfo() as LastItemEdit).itemId).assertEqual('i1');
    });

    it('dataChangeSignalMoveOrderNfcRestoreScopes', 0, () => {
      DataChangeSignal.resetForTest();
      DataChangeSignal.markItemSaved('b1', 'i1');
      const headerBefore: number = DataChangeSignal.boxHeaderVersion();
      DataChangeSignal.markItemMoved('b1', 'b2');
      expect(DataChangeSignal.boxItemsVersion('b1')).assertEqual(2);
      expect(DataChangeSignal.boxItemsVersion('b2')).assertEqual(1);
      expect(DataChangeSignal.boxItemsVersion('b3')).assertEqual(0);
      expect(DataChangeSignal.boxHeaderVersion()).assertEqual(headerBefore + 1);
      expect(DataChangeSignal.lastItemEditInfo() === null).assertTrue();

      DataChangeSignal.markOrderSaved('item', 'b2');
      expect(DataChangeSignal.boxItemsVersion('b2')).assertEqual(2);
      expect(DataChangeSignal.boxItemsVersion('b1')).assertEqual(2);
      expect(DataChangeSignal.homeVersion()).assertEqual(3);

      const homeBefore: number = DataChangeSignal.homeVersion();
      DataChangeSignal.markOrderSaved('box', 'sp1');
      expect(DataChangeSignal.homeVersion()).assertEqual(homeBefore + 1);
      expect(DataChangeSignal.boxHeaderVersion()).assertEqual(headerBefore + 2);

      const h2: number = DataChangeSignal.homeVersion();
      const b2: number = DataChangeSignal.boxHeaderVersion();
      DataChangeSignal.markNfcChanged();
      expect(DataChangeSignal.homeVersion()).assertEqual(h2 + 1);
      expect(DataChangeSignal.boxHeaderVersion()).assertEqual(b2 + 1);

      DataChangeSignal.markDeletedChanged();
      expect(DataChangeSignal.deletedVersion()).assertEqual(1);
      expect(DataChangeSignal.lastItemEditInfo() === null).assertTrue();

      DataChangeSignal.markItemSaved('b2', 'i9');
      expect(DataChangeSignal.lastItemEditInfo() !== null).assertTrue();
      const itemsBefore: number = DataChangeSignal.itemGlobalVersion();
      const deletedBefore: number = DataChangeSignal.deletedVersion();
      const snapBefore: number = DataChangeSignal.snapshotVersion();
      DataChangeSignal.markDataRestored();
      expect(DataChangeSignal.itemGlobalVersion() > itemsBefore).assertTrue();
      expect(DataChangeSignal.deletedVersion()).assertEqual(deletedBefore + 1);
      expect(DataChangeSignal.snapshotVersion()).assertEqual(snapBefore + 1);
      expect(DataChangeSignal.boxItemsVersion('b2')).assertEqual(0);
      expect(DataChangeSignal.lastItemEditInfo() === null).assertTrue();
      DataChangeSignal.markSnapshotChanged();
      expect(DataChangeSignal.snapshotVersion()).assertEqual(snapBefore + 2);

      DataChangeSignal.markBoxSaved();
      DataChangeSignal.markBoxMoved();
      DataChangeSignal.markBoxDeleted();
      DataChangeSignal.markSpaceSaved();
      DataChangeSignal.markSpaceDeleted();
      // markBoxDeleted / markSpaceDeleted 各自递增 deletedRev（markDataRestored 已 +1）
      expect(DataChangeSignal.deletedVersion()).assertEqual(deletedBefore + 3);
      expect(DataChangeSignal.homeVersion() > 0).assertTrue();
    });
  });
}