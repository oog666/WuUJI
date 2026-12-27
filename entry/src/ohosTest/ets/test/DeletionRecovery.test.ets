import { IntakeDraft } from '../../../main/ets/common/BatchIntakeRules';
import { IdUtil } from '../../../main/ets/common/IdUtil';
import { StickerPipelineService } from '../../../main/ets/services/StickerPipelineService';
import { afterEach, beforeAll, describe, expect, it } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { Context } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { SpotBoxRepository } from '../../../main/ets/data/SpotBoxRepository';
import { RdbHelper } from '../../../main/ets/data/RdbHelper';
import {
  BoxEntity,
  DeletePreview,
  DeleteAttemptResult,
  DeleteKinds,
  DeletedRecordEntity,
  DeletedRestoreOutcome,
  ItemEntity,
  PermanentDeleteOutcome,
  PermanentDeleteDependent,
  SpaceEntity,
  StickerCleanupResult,
  TagTargetType
} from '../../../main/ets/common/Types';

const TINY_PNG_BASE64: string =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

function ensureStickerFile(context: Context, relPath: string): void {
  const dir: string = `${context.filesDir}/stickers`;
  try {
    if (!fileIo.accessSync(dir)) {
      fileIo.mkdirSync(dir, true);
    }
  } catch (err) {
    // ignore
  }
  const full: string = `${context.filesDir}/${relPath}`;
  const file: fileIo.File = fileIo.openSync(full,
    fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
  try {
    const bytes: Uint8Array = new util.Base64Helper().decodeSync(TINY_PNG_BASE64);
    const buffer: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
    fileIo.writeSync(file.fd, buffer);
  } finally {
    fileIo.closeSync(file);
  }
}

function fileExists(context: Context, relPath: string): boolean {
  try {
    return fileIo.accessSync(`${context.filesDir}/${relPath}`);
  } catch (err) {
    return false;
  }
}

function removeFileQuietly(context: Context, relPath: string): void {
  try {
    if (fileExists(context, relPath)) {
      fileIo.unlinkSync(`${context.filesDir}/${relPath}`);
    }
  } catch (err) {
    // ignore
  }
}

function makeSpace(id: string, name: string, nfcUid: string, ts: number): SpaceEntity {
  const s: SpaceEntity = {
    id: id, name: name, iconKey: 'home', accentColor: '#D97742', sortOrder: 0,
    nfcUid: nfcUid, nfcBoundAt: nfcUid.length > 0 ? ts : 0, createdAt: ts, updatedAt: ts
  };
  return s;
}

function makeBox(id: string, spaceId: string, name: string, nfcUid: string, ts: number): BoxEntity {
  const b: BoxEntity = {
    id: id, spaceId: spaceId, name: name, codeLabel: 'B-01', colorTag: '#D97742',
    locationNote: '位置说明', nfcUid: nfcUid, nfcBoundAt: nfcUid.length > 0 ? ts : 0,
    sortOrder: 0, createdAt: ts, updatedAt: ts
  };
  return b;
}

function makeItem(id: string, boxId: string, name: string, quantity: number, stickerPath: string,
  ts: number): ItemEntity {
  const it: ItemEntity = {
    id: id, boxId: boxId, name: name, category: '药品', quantity: quantity,
    stickerPath: stickerPath, isFallbackSticker: 0, expiryDate: 0, remindDays: 30,
    note: '备注', sortOrder: 0, createdAt: ts, updatedAt: ts
  };
  return it;
}

async function deleteSpaceConfirmed(context: Context, id: string): Promise<DeletedRecordEntity> {
    const preview: DeletePreview | null = await SpotBoxRepository.getSpaceDeletePreview(context, id);
    expect(preview !== null).assertTrue();
    const attempt: DeleteAttemptResult = await SpotBoxRepository.deleteSpaceCascade(context, id,
      preview !== null ? preview.signature : '');
    expect(attempt.success).assertTrue();
    if (attempt.record === null) {
      throw new Error('delete space record missing');
    }
    return attempt.record;
  }

  async function deleteBoxConfirmed(context: Context, id: string): Promise<DeletedRecordEntity> {
    const preview: DeletePreview | null = await SpotBoxRepository.getBoxDeletePreview(context, id);
    expect(preview !== null).assertTrue();
    const attempt: DeleteAttemptResult = await SpotBoxRepository.deleteBoxCascade(context, id,
      preview !== null ? preview.signature : '');
    expect(attempt.success).assertTrue();
    if (attempt.record === null) {
      throw new Error('delete box record missing');
    }
    return attempt.record;
  }

  async function deleteItemConfirmed(context: Context, id: string): Promise<DeletedRecordEntity> {
    const preview: DeletePreview | null = await SpotBoxRepository.getItemDeletePreview(context, id);
    expect(preview !== null).assertTrue();
    const attempt: DeleteAttemptResult = await SpotBoxRepository.deleteItem(context, id,
      preview !== null ? preview.signature : '');
    expect(attempt.success).assertTrue();
    if (attempt.record === null) {
      throw new Error('delete item record missing');
    }
    return attempt.record;
  }

function saveStage(path: string, bytes: Uint8Array): void {
  const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
  try {
    fileIo.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer);
  } finally { fileIo.closeSync(file); }
}

function mediaFiles(ctx: Context): string {
  const paths: string[] = [];
  for (const dir of ['stickers', 'sticker_sources']) {
    const root = ctx.filesDir + '/' + dir;
    if (fileIo.accessSync(root)) {
      for (const file of fileIo.listFileSync(root)) paths.push(dir + '/' + file);
    }
  }
  return paths.sort().join('|');
}

async function resetDatabase(context: Context): Promise<void> {
    await RdbHelper.getStore(context);
    await SpotBoxRepository.clearAll(context);
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    await store.executeSql('DELETE FROM deleted_records');
    await store.executeSql('DELETE FROM sticker_cleanup_queue');
    await store.executeSql('DELETE FROM restore_jobs');
  }

export default function deletionRecoveryTest() {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  let context: Context = delegator.getAppContext();

  describe('deletionRecoveryTest', () => {
    beforeAll(async () => {
      const ability = await delegator.getCurrentTopAbility();
      context = ability.context;
      await resetDatabase(context);
    });

    afterEach(async () => {
      await resetDatabase(context);
    });

    it('partialBatchCopyRollsBackAndRetries', 0, async () => {
      const now = Date.now();
      await SpotBoxRepository.insertSpace(context, makeSpace('batch-space', '测试', '', now));
      await SpotBoxRepository.insertBox(context, makeBox('batch-box', 'batch-space', '盒', '', now));
      const before = mediaFiles(context);
      const first = new IntakeDraft();
      const second = new IntakeDraft();
      const rows = [first, second];
      const staged: string[] = [];
      try {
        for (const row of rows) {
          row.id = IdUtil.uuid();
          row.status = '就绪';
          row.jpeg = StickerPipelineService.createCameraTarget(context);
          row.png = context.cacheDir + '/sticker_stage/' + IdUtil.uuid() + '.png';
          staged.push(row.png, row.jpeg);
          saveStage(row.png, new util.Base64Helper().decodeSync(TINY_PNG_BASE64));
        }
        // 只测复制、魔数校验与事务，不触发图像解码。第二张底图先保持空文件。
        const header = new Uint8Array([255, 216, 255, 224, 0, 16, 74, 70, 73, 70, 255, 217]);
        saveStage(first.jpeg, header);
        let failed = false;
        try { await SpotBoxRepository.insertItemsBatch(context, 'batch-box', rows); } catch { failed = true; }
        expect(failed).assertTrue();
        expect((await SpotBoxRepository.listItemsByBox(context, 'batch-box')).length).assertEqual(0);
        expect(mediaFiles(context)).assertEqual(before);
        for (const path of staged) expect(fileIo.accessSync(path)).assertTrue();
        saveStage(second.jpeg, header);
        await SpotBoxRepository.insertItemsBatch(context, 'batch-box', rows);
        const saved = await SpotBoxRepository.listItemsByBox(context, 'batch-box');
        expect(saved.length).assertEqual(2);
        expect(saved[1].sortOrder).assertEqual(saved[0].sortOrder + 1);
        await SpotBoxRepository.processStickerCleanupQueue(context);
        for (const item of saved) {
          expect(fileExists(context, item.stickerPath)).assertTrue();
          expect(fileExists(context, item.stickerSourcePath ?? '')).assertTrue();
        }
      } finally {
        StickerPipelineService.discardStagedFiles(staged);
        const record = await deleteSpaceConfirmed(context, 'batch-space');
        await SpotBoxRepository.permanentlyDeleteRecord(context, record.id);
      }
      expect(mediaFiles(context)).assertEqual(before);
    });

    it('privateInventoryAndPaoQueries', 0, async () => {
      const now = Date.now();
      const space = makeSpace('inv-space', '测试', '', now);
      const box = makeBox('inv-box', space.id, '盒', '', now);
      await SpotBoxRepository.insertSpace(context, space);
      await SpotBoxRepository.insertBox(context, box);
      const item = makeItem('inv-item', box.id, '库存测试', 0, '', now);
      item.paoMonths = 1;
      item.openedAt = new Date(2020, 0, 31).getTime();
      item.loanStatus = 2;
      await SpotBoxRepository.insertItem(context, item);
      expect(await SpotBoxRepository.countAlerts(context, box.id)).assertEqual(1);
      expect((await SpotBoxRepository.listExpiryItems(context)).length).assertEqual(1);
      expect((await SpotBoxRepository.listPublicRestockItems(context)).length).assertEqual(1);
      expect((await SpotBoxRepository.listPublicLoanItems(context)).length).assertEqual(1);
      for (const flag of [1, 0]) {
        space.isLocked = flag;
        box.isLocked = 1 - flag;
        await SpotBoxRepository.updateSpace(context, space);
        await SpotBoxRepository.updateBox(context, box);
        expect((await SpotBoxRepository.listExpiryItems(context)).length).assertEqual(0);
        expect((await SpotBoxRepository.listPublicRestockItems(context)).length).assertEqual(0);
        expect((await SpotBoxRepository.listPublicLoanItems(context)).length).assertEqual(0);
        expect((await SpotBoxRepository.searchItems(context, '库存测试')).length).assertEqual(0);
        expect((await SpotBoxRepository.boxPeek(context, box.id)).isLocked).assertTrue();
      }
    });

    it('deleteSpaceCreatesRecordKeepsStickerAndRestorePreservesIdsAndNfc', 0, async () => {
      const rel: string = 'stickers/item_del_space_1.png';
      ensureStickerFile(context, rel);
      const ts: number = 1700000000000;
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-1', '卧室', 'NFC-DEL-SP', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-1', 'sp-del-1', '家庭药箱', 'NFC-DEL-BX', ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-1', 'bx-del-1', '布洛芬', 7, rel, ts));

      const record: DeletedRecordEntity = await deleteSpaceConfirmed(context, 'sp-del-1');
      expect(record.targetId).assertEqual('sp-del-1');
      expect(record.targetName).assertEqual('卧室');
      expect(record.boxCount).assertEqual(1);
      expect(record.itemCount).assertEqual(1);
      expect(record.quantityTotal).assertEqual(7);
      expect(record.stickerPaths.length).assertEqual(1);
      expect(await SpotBoxRepository.getSpace(context, 'sp-del-1') === null).assertTrue();
      expect(await SpotBoxRepository.getBox(context, 'bx-del-1') === null).assertTrue();
      expect(await SpotBoxRepository.getItem(context, 'it-del-1') === null).assertTrue();
      expect(fileExists(context, rel)).assertTrue();

      const outcome: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, record.id);
      expect(outcome.success).assertTrue();
      const restoredSpace: SpaceEntity | null = await SpotBoxRepository.getSpace(context, 'sp-del-1');
      expect(restoredSpace !== null).assertTrue();
      if (restoredSpace !== null) {
        expect(restoredSpace.name).assertEqual('卧室');
        expect(restoredSpace.nfcUid).assertEqual('NFC-DEL-SP');
        expect(restoredSpace.nfcBoundAt).assertEqual(ts);
        expect(restoredSpace.createdAt).assertEqual(ts);
      }
      const restoredBox: BoxEntity | null = await SpotBoxRepository.getBox(context, 'bx-del-1');
      expect(restoredBox !== null).assertTrue();
      if (restoredBox !== null) {
        expect(restoredBox.nfcUid).assertEqual('NFC-DEL-BX');
        expect(restoredBox.locationNote).assertEqual('位置说明');
      }
      const restoredItem: ItemEntity | null = await SpotBoxRepository.getItem(context, 'it-del-1');
      expect(restoredItem !== null).assertTrue();
      if (restoredItem !== null) {
        expect(restoredItem.name).assertEqual('布洛芬');
        expect(restoredItem.quantity).assertEqual(7);
        expect(restoredItem.stickerPath).assertEqual(rel);
        expect(restoredItem.createdAt).assertEqual(ts);
        expect(restoredItem.note).assertEqual('备注');
      }
      expect(await SpotBoxRepository.getDeletedRecord(context, record.id) === null).assertTrue();
      expect(fileExists(context, rel)).assertTrue();
    });

    it('restoreBoxAndItemBlockedUntilParentRestoredThenSucceed', 0, async () => {
      const rel: string = 'stickers/item_del_parent_1.png';
      ensureStickerFile(context, rel);
      const ts: number = 1700000001000;
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-2', '书房', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-2', 'sp-del-2', '抽屉盒', 'NFC-DEL-BX2', ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-2', 'bx-del-2', '数据线', 2, rel, ts));

      // 先删盒（级联包含物品），再删收纳处
      const boxRecord: DeletedRecordEntity = await deleteBoxConfirmed(context, 'bx-del-2');
      const spaceRecord: DeletedRecordEntity = await deleteSpaceConfirmed(context, 'sp-del-2');

      // 父级收纳处缺失时恢复盒被阻止，记录保留
      const blockedBox: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, boxRecord.id);
      expect(blockedBox.success).assertFalse();
      expect(blockedBox.code).assertEqual('parent_missing');
      expect(blockedBox.message.indexOf('请先恢复原收纳处') >= 0).assertTrue();
      expect(await SpotBoxRepository.getDeletedRecord(context, boxRecord.id) !== null).assertTrue();

      // 恢复收纳处后，盒与其下物品保持原 ID 与 NFC 一起恢复
      const restoredSpace: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, spaceRecord.id);
      expect(restoredSpace.success).assertTrue();
      const restoredBox: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, boxRecord.id);
      expect(restoredBox.success).assertTrue();
      const boxAfter: BoxEntity | null = await SpotBoxRepository.getBox(context, 'bx-del-2');
      expect(boxAfter !== null).assertTrue();
      if (boxAfter !== null) {
        expect(boxAfter.nfcUid).assertEqual('NFC-DEL-BX2');
      }
      const itemAfter: ItemEntity | null = await SpotBoxRepository.getItem(context, 'it-del-2');
      expect(itemAfter !== null).assertTrue();
      if (itemAfter !== null) {
        expect(itemAfter.quantity).assertEqual(2);
        expect(itemAfter.stickerPath).assertEqual(rel);
      }

      // 物品恢复的父级校验：另建盒与物品，先删物品（保留父级），再删盒
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-3', 'sp-del-2', '父级盒', '', ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-3', 'bx-del-3', '电池', 4, rel, ts));
      const itemRecord: DeletedRecordEntity = await deleteItemConfirmed(context, 'it-del-3');
      const parentBoxRecord: DeletedRecordEntity = await deleteBoxConfirmed(context, 'bx-del-3');
      const blockedItem: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, itemRecord.id);
      expect(blockedItem.success).assertFalse();
      expect(blockedItem.code).assertEqual('parent_missing');
      expect(blockedItem.message.indexOf('请先恢复原收纳盒') >= 0).assertTrue();
      const restoredParent: DeletedRestoreOutcome =
        await SpotBoxRepository.restoreDeletedRecord(context, parentBoxRecord.id);
      expect(restoredParent.success).assertTrue();
      const restoredItem: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, itemRecord.id);
      expect(restoredItem.success).assertTrue();
      expect(await SpotBoxRepository.getItem(context, 'it-del-3') !== null).assertTrue();
    });

    it('restoreBlockedByIdConflictNfcConflictAndMissingSticker', 0, async () => {
      const ts: number = 1700000002000;
      const rel: string = 'stickers/item_del_conflict_1.png';
      ensureStickerFile(context, rel);
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-3', '客厅', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-3', 'sp-del-3', '原盒子', 'NFC-DEL-CONFLICT', ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-3', 'bx-del-3', '体温计', 1, rel, ts));

      const itemRecord: DeletedRecordEntity = await deleteItemConfirmed(context, 'it-del-3');
      const boxRecord: DeletedRecordEntity = await deleteBoxConfirmed(context, 'bx-del-3');

      // NFC 冲突：新盒子占用了同一 UID
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-new', 'sp-del-3', '新盒子占用', 'NFC-DEL-CONFLICT', ts));
      const nfcBlocked: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, boxRecord.id);
      expect(nfcBlocked.success).assertFalse();
      expect(nfcBlocked.code).assertEqual('nfc_conflict');
      expect(await SpotBoxRepository.getDeletedRecord(context, boxRecord.id) !== null).assertTrue();

      // ID 冲突：不同 NFC 但同 ID 的活跃盒子
      await SpotBoxRepository.unbindTargetNfc(context, TagTargetType.BOX, 'bx-del-new');
      await SpotBoxRepository.updateBox(context, makeBox('bx-del-new', 'sp-del-3', '新盒子', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-3', 'sp-del-3', '重建同ID', '', ts));
      const idBlocked: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, boxRecord.id);
      expect(idBlocked.success).assertFalse();
      expect(idBlocked.code).assertEqual('id_conflict');

      // 贴纸缺失：删除物品记录对应贴纸文件后恢复被阻止且记录保留（父级盒 ID 此时仍存在）
      removeFileQuietly(context, rel);
      const stickerOnly: DeletedRestoreOutcome = await SpotBoxRepository.restoreDeletedRecord(context, itemRecord.id);
      expect(stickerOnly.success).assertFalse();
      expect(stickerOnly.code).assertEqual('sticker_missing');
      expect(await SpotBoxRepository.getDeletedRecord(context, itemRecord.id) !== null).assertTrue();
      expect(await SpotBoxRepository.getItem(context, 'it-del-3') === null).assertTrue();
    });

    it('permanentDeleteProtectsSharedStickerThenCleansOrphanAndIsIdempotent', 0, async () => {
      const ts: number = 1700000003000;
      const shared: string = 'stickers/item_del_shared.png';
      ensureStickerFile(context, shared);
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-4', '储物间', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-4', 'sp-del-4', '共享贴纸盒', '', ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-4a', 'bx-del-4', '物品A', 1, shared, ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-4b', 'bx-del-4', '物品B', 1, shared, ts));

      const recA: DeletedRecordEntity = await deleteItemConfirmed(context, 'it-del-4a');
      const recB: DeletedRecordEntity = await deleteItemConfirmed(context, 'it-del-4b');
      const purgeA: PermanentDeleteOutcome = await SpotBoxRepository.permanentlyDeleteRecord(context, recA.id);
      expect(purgeA.success).assertTrue();
      expect(purgeA.deletedRecord).assertTrue();
      expect(fileExists(context, shared)).assertTrue();
      expect(await SpotBoxRepository.getDeletedRecord(context, recA.id) === null).assertTrue();

      const purgeB: PermanentDeleteOutcome = await SpotBoxRepository.permanentlyDeleteRecord(context, recB.id);
      expect(purgeB.success).assertTrue();
      expect(purgeB.cleanedFiles).assertEqual(1);
      expect(fileExists(context, shared)).assertFalse();

      // 重复永久删除同一记录：幂等成功，不影响其他文件
      const other: string = 'stickers/item_del_other.png';
      ensureStickerFile(context, other);
      const repeated: PermanentDeleteOutcome = await SpotBoxRepository.permanentlyDeleteRecord(context, recB.id);
      expect(repeated.success).assertTrue();
      expect(repeated.recordExisted).assertFalse();
      expect(repeated.cleanedFiles).assertEqual(0);
      expect(fileExists(context, other)).assertTrue();
    });

    it('stickerReleaseChecksActiveRestoreAndRecentlyDeletedReferences', 0, async () => {
      const ts: number = 1700000004000;
      const oldRel: string = 'stickers/item_del_release_old.png';
      ensureStickerFile(context, oldRel);
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-5', '阳台', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-5', 'sp-del-5', '清洁盒', '', ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-5', 'bx-del-5', '清洁剂', 1, oldRel, ts));

      // 活跃引用：释放不存在的路径或仍被引用的路径都不会删除文件
      const activeKeep: StickerCleanupResult = await SpotBoxRepository.releaseStickerIfUnreferenced(context, oldRel);
      expect(activeKeep.cleaned).assertEqual(0);
      expect(activeKeep.keptReferenced).assertEqual(1);
      expect(fileExists(context, oldRel)).assertTrue();

      // 最近删除引用：删除物品后文件仍受最近删除记录保护
      const record: DeletedRecordEntity = await deleteItemConfirmed(context, 'it-del-5');
      const deletedKeep: StickerCleanupResult = await SpotBoxRepository.releaseStickerIfUnreferenced(context, oldRel);
      expect(deletedKeep.cleaned).assertEqual(0);
      expect(fileExists(context, oldRel)).assertTrue();

      // 永久删除记录后，统一引用检查发现无引用，清理文件
      const purge: PermanentDeleteOutcome = await SpotBoxRepository.permanentlyDeleteRecord(context, record.id);
      expect(purge.success).assertTrue();
      expect(fileExists(context, oldRel)).assertFalse();
    });

    it('permanentDeleteParentBlockedByChildRecordsIncludingCascadeChildren', 0, async () => {
      const ts: number = 1700000005000;
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-6', '车库', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-6', 'sp-del-6', '工具盒', '', ts));
      await SpotBoxRepository.insertItem(context, makeItem('it-del-6', 'bx-del-6', '扳手', 1, 'stickers/none_del6.png', ts));

      // 先删除物品，再删除盒，最后删除收纳处，形成三条近期删除记录
      const itemRec: DeletedRecordEntity = await deleteItemConfirmed(context, 'it-del-6');
      const boxRec: DeletedRecordEntity = await deleteBoxConfirmed(context, 'bx-del-6');
      const spaceRec: DeletedRecordEntity = await deleteSpaceConfirmed(context, 'sp-del-6');

      const blockedBox: PermanentDeleteOutcome = await SpotBoxRepository.permanentlyDeleteRecord(context, boxRec.id);
      expect(blockedBox.success).assertFalse();
      expect(blockedBox.blocked).assertTrue();
      expect(blockedBox.dependents.length).assertEqual(1);
      expect(blockedBox.dependents[0].recordId).assertEqual(itemRec.id);
      expect(await SpotBoxRepository.getDeletedRecord(context, boxRec.id) !== null).assertTrue();

      const blockedSpace: PermanentDeleteOutcome =
        await SpotBoxRepository.permanentlyDeleteRecord(context, spaceRec.id);
      expect(blockedSpace.success).assertFalse();
      expect(blockedSpace.blocked).assertTrue();
      const deps: Array<PermanentDeleteDependent> = blockedSpace.dependents;
      expect(deps.length >= 1).assertTrue();

      // 先永久删除最底层物品，再删盒，最后删收纳处才允许
      const purgeItem: PermanentDeleteOutcome = await SpotBoxRepository.permanentlyDeleteRecord(context, itemRec.id);
      expect(purgeItem.success).assertTrue();
      expect(purgeItem.blocked).assertFalse();
      const purgeBox: PermanentDeleteOutcome = await SpotBoxRepository.permanentlyDeleteRecord(context, boxRec.id);
      expect(purgeBox.success).assertTrue();
      expect(purgeBox.blocked).assertFalse();
      const purgeSpace: PermanentDeleteOutcome =
        await SpotBoxRepository.permanentlyDeleteRecord(context, spaceRec.id);
      expect(purgeSpace.success).assertTrue();
      expect(purgeSpace.blocked).assertFalse();
    });

    it('deleteSignatureMismatchRejectsStaleDeleteAndReportsNotFound', 0, async () => {
      const ts: number = 1700000006000;
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-7', '玄关', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-7', 'sp-del-7', '鞋盒', '', ts));
      const stalePreview: DeletePreview | null = await SpotBoxRepository.getBoxDeletePreview(context, 'bx-del-7');
      expect(stalePreview !== null).assertTrue();
      // 预览后实体被修改，确认的旧签名不得删除已变化的数据
      const changed: BoxEntity = makeBox('bx-del-7', 'sp-del-7', '鞋盒改名', '', ts + 1000);
      await SpotBoxRepository.updateBox(context, changed);
      const mismatch: DeleteAttemptResult = await SpotBoxRepository.deleteBoxCascade(context, 'bx-del-7',
        stalePreview !== null ? stalePreview.signature : '');
      expect(mismatch.success).assertFalse();
      expect(mismatch.reason).assertEqual('signature_mismatch');
      expect(mismatch.preview !== null).assertTrue();
      expect(mismatch.preview !== null && mismatch.preview.signature !== (stalePreview !== null ? stalePreview.signature : ''))
        .assertTrue();
      expect(await SpotBoxRepository.getBox(context, 'bx-del-7') !== null).assertTrue();

      const missing: DeleteAttemptResult = await SpotBoxRepository.deleteBoxCascade(context, 'bx-not-exist',
        'unused-signature');
      expect(missing.success).assertFalse();
      expect(missing.reason).assertEqual('not_found');
    });

    it('insertUnderDeletedParentRejectedAndCascadeChildRecognizedAsDeleted', 0, async () => {
      const ts: number = 1700000007000;
      await SpotBoxRepository.insertSpace(context, makeSpace('sp-del-8', '儿童房', '', ts));
      await SpotBoxRepository.insertBox(context, makeBox('bx-del-8', 'sp-del-8', '玩具箱', '', ts));
      const cascaded: DeletedRecordEntity = await deleteSpaceConfirmed(context, 'sp-del-8');
      expect(cascaded.targetId).assertEqual('sp-del-8');
      // 已删除父级不能新增孤儿收纳盒/物品
      let boxRejected: boolean = false;
      try {
        await SpotBoxRepository.insertBox(context, makeBox('bx-orphan', 'sp-del-8', '孤儿盒', '', ts));
      } catch (err) {
        boxRejected = true;
      }
      expect(boxRejected).assertTrue();
      let itemRejected: boolean = false;
      try {
        await SpotBoxRepository.insertItem(context, makeItem('it-orphan', 'bx-del-8', '孤儿物品', 1, '', ts));
      } catch (err) {
        itemRejected = true;
      }
      expect(itemRejected).assertTrue();
      // 级联删除的子盒也能被识别为“最近删除”，用于 UI 引导恢复
      expect(await SpotBoxRepository.isTargetRecentlyDeleted(context, DeleteKinds.BOX, 'bx-del-8')).assertTrue();
    });
  });
}
