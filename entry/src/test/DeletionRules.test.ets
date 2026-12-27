import { describe, it, expect } from '@ohos/hypium';
import {
  buildBoxDeletePreview,
  buildDeletedRecordData,
  buildItemDeletePreview,
  buildSpaceDeletePreview,
  collectPendingRestoreStickerPaths,
  decodeDeletedRecord,
  deleteKindLabel,
  filterDeletableStickerPaths,
  findPermanentDeleteDependents,
  isEntityInDeletedRecord,
  isStickerProtected,
  undoAfterRestoreAction,
  validateDeletedRestore
} from '../main/ets/services/DeletionRules';
import { decideRecovery, RecoveryDecision } from '../main/ets/services/BackupRules';
import {
  BoxEntity,
  DeleteKinds,
  DeletePreview,
  DeletedPayload,
  DeletedRecordEntity,
  ItemEntity,
  PermanentDeleteDependent,
  RestoreJobEntity,
  RestoreProgress,
  RestoreValidation,
  SpaceEntity
} from '../main/ets/common/Types';

function space(id: string, name: string, nfcUid: string): SpaceEntity {
  const s: SpaceEntity = {
    id: id, name: name, iconKey: 'home', accentColor: '#D97742', sortOrder: 0,
    nfcUid: nfcUid, nfcBoundAt: nfcUid.length > 0 ? 1000 : 0, createdAt: 100, updatedAt: 200
  };
  return s;
}

function box(id: string, spaceId: string, name: string, nfcUid: string): BoxEntity {
  const b: BoxEntity = {
    id: id, spaceId: spaceId, name: name, codeLabel: 'B-01', colorTag: '#D97742',
    locationNote: '上层抽屉', nfcUid: nfcUid, nfcBoundAt: nfcUid.length > 0 ? 1000 : 0,
    sortOrder: 0, createdAt: 110, updatedAt: 210
  };
  return b;
}

function item(id: string, boxId: string, name: string, quantity: number, stickerPath: string): ItemEntity {
  const it: ItemEntity = {
    id: id, boxId: boxId, name: name, category: '药品', quantity: quantity,
    stickerPath: stickerPath, isFallbackSticker: 0, expiryDate: 0, remindDays: 30,
    note: '备注', sortOrder: 0, createdAt: 120, updatedAt: 220
  };
  return it;
}

function job(taskId: string, progress: number, newPaths: Array<string>,
  cleanup: Array<string>): RestoreJobEntity {
  const j: RestoreJobEntity = {
    taskId: taskId, createdAt: 1, updatedAt: 1, snapshotDir: '', sourceLabel: '',
    newStickerPaths: newPaths, cleanupCandidates: cleanup, progress: progress, errorMessage: ''
  };
  return j;
}

interface Fixture {
  spaces: Array<SpaceEntity>;
  boxes: Array<BoxEntity>;
  items: Array<ItemEntity>;
}

function makeFixture(): Fixture {
  const spaces: Array<SpaceEntity> = [space('sp1', '卧室', 'NFC-SP1')];
  const boxes: Array<BoxEntity> = [
    box('b1', 'sp1', '家庭药箱', 'NFC-B1'),
    box('b2', 'sp1', '换季衣物', ''),
    box('b3', 'sp1', '旅行用品', '')
  ];
  const items: Array<ItemEntity> = [];
  for (let i = 0; i < 18; i++) {
    const targetBox: string = i < 6 ? 'b1' : (i < 12 ? 'b2' : 'b3');
    const qty: number = i < 6 ? 3 : (i < 12 ? 2 : 1);
    items.push(item(`i${i}`, targetBox, `物品${i}`, qty, i === 0 || i === 1 ? 'stickers/shared.png' : `stickers/item_${i}.png`));
  }
  // 6*3 + 6*2 + 6*1 = 36；再给最后一件 +6 => 42 件
  items[17].quantity = 7;
  const fx: Fixture = { spaces: spaces, boxes: boxes, items: items };
  return fx;
}

function spaceRecord(fx: Fixture): DeletedRecordEntity {
  const payload: DeletedPayload = { spaces: fx.spaces, boxes: fx.boxes, items: fx.items };
  const record: DeletedRecordEntity | null = buildDeletedRecordData('rec-sp1', DeleteKinds.SPACE, payload, 5000);
  if (record === null) {
    throw new Error('fixture build failed');
  }
  return record;
}

export default function deletionRulesTest() {
  describe('DeletionRules', () => {
  it('space_delete_preview_counts_and_warning', 0, () => {
    const fx: Fixture = makeFixture();
    const preview: DeletePreview = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items);
    expect(preview.title).assertEqual('删除收纳处');
    expect(preview.targetName).assertEqual('卧室');
    expect(preview.lines[1]).assertEqual('· 3 个收纳盒');
    expect(preview.lines[2]).assertEqual('· 18 种物品，共 42 件');
  });

  it('box_delete_preview_shows_parent_and_counts', 0, () => {
    const fx: Fixture = makeFixture();
    const boxItems: Array<ItemEntity> = fx.items.filter((it: ItemEntity): boolean => it.boxId === 'b1');
    const preview: DeletePreview = buildBoxDeletePreview(fx.boxes[0], fx.spaces[0], boxItems);
    expect(preview.title).assertEqual('删除收纳盒');
    expect(preview.targetName).assertEqual('家庭药箱');
    expect(preview.lines[0]).assertEqual('所属收纳处：卧室');
    expect(preview.lines[1]).assertEqual('包含 6 种物品，共 18 件');
  });

  it('item_delete_preview_shows_quantity_and_location', 0, () => {
    const preview: DeletePreview = buildItemDeletePreview(item('ix', 'b1', '布洛芬', 2, ''),
      box('b1', 'sp1', '家庭药箱', ''), space('sp1', '卧室', ''));
    expect(preview.title).assertEqual('删除物品');
    expect(preview.targetName).assertEqual('布洛芬');
    expect(preview.lines[0]).assertEqual('数量：×2');
    expect(preview.lines[1]).assertEqual('所属收纳处：卧室');
    expect(preview.lines[2]).assertEqual('所属收纳盒：家庭药箱');
  });

  it('preview_signature_changes_when_data_changes_during_confirm', 0, () => {
    const fx: Fixture = makeFixture();
    const before: DeletePreview = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items);
    fx.items[0].quantity = 4;
    const after: DeletePreview = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items);
    expect(before.signature === after.signature).assertFalse();
    expect(after.lines[2]).assertEqual('· 18 种物品，共 43 件');
  });

  it('delete_snapshot_keeps_original_ids_fields_and_nfc', 0, () => {
    const fx: Fixture = makeFixture();
    const record: DeletedRecordEntity = spaceRecord(fx);
    expect(record.deleteType).assertEqual(DeleteKinds.SPACE);
    expect(record.targetId).assertEqual('sp1');
    expect(record.boxCount).assertEqual(3);
    expect(record.itemCount).assertEqual(18);
    expect(record.quantityTotal).assertEqual(42);
    expect(record.payload.spaces[0].nfcUid).assertEqual('NFC-SP1');
    expect(record.payload.boxes[0].nfcUid).assertEqual('NFC-B1');
    expect(record.payload.boxes[0].locationNote).assertEqual('上层抽屉');
    expect(record.stickerPaths.length).assertEqual(17);
    expect(record.stickerPaths[0]).assertEqual('stickers/shared.png');
    expect(record.stickerPaths[1]).assertEqual('stickers/item_2.png');
  });

  it('deleteRechecksParentLocks', 0, () => {
    const fx = makeFixture();
    const a = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    fx.spaces[0].isLocked = 1;
    const b = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    expect(a === b).assertFalse();
    fx.boxes[0].isLocked = 1;
    expect(b === buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature).assertFalse();
  });
  it('legacyInventoryAndDeleteSignature', 0, () => {
    const fx = makeFixture();
    const source = spaceRecord(fx);
    const decoded = decodeDeletedRecord(JSON.stringify(source.payload), source.id, source.deleteType,
      source.targetId, source.targetName, source.parentSpaceId, source.parentBoxId, source.deletedAt,
      source.boxCount, source.itemCount, source.quantityTotal, source.stickerPaths);
    expect(decoded?.payload.items[0].minQuantity).assertEqual(0);
    expect(decoded?.payload.items[0].paoMonths).assertEqual(0);
    expect(decoded?.payload.items[0].openedAt).assertEqual(0);
    expect(decoded?.payload.items[0].loanStatus).assertEqual(0);
    expect(decoded?.payload.items[0].loanTo).assertEqual('');
    expect(decoded?.payload.items[0].loanDueAt).assertEqual(0);
    let signature = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    fx.items[0].minQuantity = 1;
    expect(buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature === signature).assertFalse();
    signature = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    fx.items[0].paoMonths = 1;
    expect(buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature === signature).assertFalse();
    signature = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    fx.items[0].openedAt = 1;
    expect(buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature === signature).assertFalse();
    signature = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    fx.items[0].loanStatus = 1;
    expect(buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature === signature).assertFalse();
    signature = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    fx.items[0].loanTo = '朋友';
    expect(buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature === signature).assertFalse();
    signature = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
    fx.items[0].loanDueAt = 1;
    expect(buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature === signature).assertFalse();
    signature = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items).signature;
  });

  it('deleted_record_json_roundtrip_and_malformed_decode', 0, () => {
    const fx: Fixture = makeFixture();
    fx.items[0].minQuantity = 4;
    fx.items[0].paoMonths = 6;
    fx.items[0].openedAt = 1700000000000;
    fx.items[0].loanStatus = 2;
    fx.items[0].loanTo = '朋友';
    fx.items[0].loanDueAt = 1800000000000;
    const source: DeletedRecordEntity = spaceRecord(fx);
    const json: string = JSON.stringify(source.payload);
    const decoded: DeletedRecordEntity | null = decodeDeletedRecord(json, source.id, source.deleteType,
      source.targetId, source.targetName, source.parentSpaceId, source.parentBoxId, source.deletedAt,
      source.boxCount, source.itemCount, source.quantityTotal, source.stickerPaths);
    expect(decoded !== null).assertTrue();
    if (decoded !== null) {
      expect(decoded.payload.items[17].quantity).assertEqual(7);
      expect(decoded.payload.spaces[0].nfcUid).assertEqual('NFC-SP1');
      expect(decoded.payload.items[0].minQuantity).assertEqual(4);
      expect(decoded.payload.items[0].paoMonths).assertEqual(6);
      expect(decoded.payload.items[0].openedAt).assertEqual(1700000000000);
      expect(decoded.payload.items[0].loanStatus).assertEqual(2);
      expect(decoded.payload.items[0].loanTo).assertEqual('朋友');
      expect(decoded.payload.items[0].loanDueAt).assertEqual(1800000000000);
      expect(decoded.payload.items[0].createdAt).assertEqual(120);
    }
    const bad: DeletedRecordEntity | null = decodeDeletedRecord('not-json', 'r', 'space', 'x', 'x',
      '', '', 1, 0, 0, 0, []);
    expect(bad === null).assertTrue();
  });

  it('restore_space_validation_passes_when_active_is_empty', 0, () => {
    const fx: Fixture = makeFixture();
    const record: DeletedRecordEntity = spaceRecord(fx);
    const res: RestoreValidation = validateDeletedRestore(record, [], [], [], []);
    expect(res.ok).assertTrue();
    expect(res.code).assertEqual('ok');
  });

  it('restore_box_blocked_when_parent_space_missing', 0, () => {
    const payload: DeletedPayload = {
      spaces: [],
      boxes: [box('b1', 'sp-missing', '家庭药箱', 'NFC-B1')],
      items: []
    };
    const record: DeletedRecordEntity | null = buildDeletedRecordData('rec-b1', DeleteKinds.BOX, payload, 5000);
    expect(record !== null).assertTrue();
    if (record !== null) {
      const res: RestoreValidation = validateDeletedRestore(record, [], [], [], []);
      expect(res.ok).assertFalse();
      expect(res.code).assertEqual('parent_missing');
      expect(res.message.indexOf('请先恢复原收纳处') >= 0).assertTrue();
    }
  });

  it('restore_item_blocked_when_parent_box_missing', 0, () => {
    const payload: DeletedPayload = {
      spaces: [],
      boxes: [],
      items: [item('i1', 'b-missing', '布洛芬', 2, 'stickers/a.png')]
    };
    const record: DeletedRecordEntity | null = buildDeletedRecordData('rec-i1', DeleteKinds.ITEM, payload, 5000);
    expect(record !== null).assertTrue();
    if (record !== null) {
      const res: RestoreValidation = validateDeletedRestore(record, [space('sp1', '卧室', '')], [], [], []);
      expect(res.ok).assertFalse();
      expect(res.code).assertEqual('parent_missing');
      expect(res.message.indexOf('请先恢复原收纳盒') >= 0).assertTrue();
    }
  });

  it('restore_blocked_by_business_id_conflict', 0, () => {
    const payload: DeletedPayload = {
      spaces: [],
      boxes: [],
      items: [item('i1', 'b1', '布洛芬', 2, 'stickers/a.png')]
    };
    const record: DeletedRecordEntity | null = buildDeletedRecordData('rec-i1', DeleteKinds.ITEM, payload, 5000);
    expect(record !== null).assertTrue();
    if (record !== null) {
      const res: RestoreValidation = validateDeletedRestore(record, [space('sp1', '卧室', '')],
        [box('b1', 'sp1', '药箱', '')], [item('i1', 'b1', '新建同名物品', 1, '')], []);
      expect(res.ok).assertFalse();
      expect(res.code).assertEqual('id_conflict');
    }
  });

  it('restore_blocked_by_nfc_uid_conflict', 0, () => {
    const payload: DeletedPayload = {
      spaces: [],
      boxes: [box('b1', 'sp1', '家庭药箱', 'NFC-B1')],
      items: []
    };
    const record: DeletedRecordEntity | null = buildDeletedRecordData('rec-b1', DeleteKinds.BOX, payload, 5000);
    expect(record !== null).assertTrue();
    if (record !== null) {
      const res: RestoreValidation = validateDeletedRestore(record, [space('sp1', '卧室', '')],
        [box('b2', 'sp1', '新盒子', 'NFC-B1')], [], []);
      expect(res.ok).assertFalse();
      expect(res.code).assertEqual('nfc_conflict');
      expect(res.message.indexOf('新盒子') >= 0).assertTrue();
    }
  });

  it('restore_blocked_when_required_sticker_unreadable_and_passes_when_readable', 0, () => {
    const fx: Fixture = makeFixture();
    const record: DeletedRecordEntity = spaceRecord(fx);
    const bad: RestoreValidation = validateDeletedRestore(record, [], [], [], ['stickers/item_5.png']);
    expect(bad.ok).assertFalse();
    expect(bad.code).assertEqual('sticker_missing');
    const good: RestoreValidation = validateDeletedRestore(record, [], [], [], []);
    expect(good.ok).assertTrue();
  });

  it('restore_box_passes_after_parent_space_restored', 0, () => {
    const payload: DeletedPayload = {
      spaces: [],
      boxes: [box('b1', 'sp1', '家庭药箱', 'NFC-B1')],
      items: [item('i1', 'b1', '布洛芬', 2, 'stickers/item_1.png')]
    };
    const record: DeletedRecordEntity | null = buildDeletedRecordData('rec-b1', DeleteKinds.BOX, payload, 5000);
    expect(record !== null).assertTrue();
    if (record !== null) {
      expect(record.parentSpaceId).assertEqual('sp1');
      expect(record.itemCount).assertEqual(1);
      expect(record.quantityTotal).assertEqual(2);
      const res: RestoreValidation = validateDeletedRestore(record, [space('sp1', '卧室', 'NFC-SP1')],
        [], [item('other', 'b2', '其他物品', 1, '')], []);
      expect(res.ok).assertTrue();
    }
  });

  it('restore_rejects_corrupted_payload_structure', 0, () => {
    const fx: Fixture = makeFixture();
    const record: DeletedRecordEntity = spaceRecord(fx);
    record.payload.boxes[0].spaceId = 'sp-other';
    const res: RestoreValidation = validateDeletedRestore(record, [], [], [], []);
    expect(res.ok).assertFalse();
    expect(res.code).assertEqual('invalid_record');
  });

  it('sticker_protection_checks_active_deleted_pending_and_shared_references', 0, () => {
    const active: Array<string> = ['stickers/active.png', 'stickers/shared.png'];
    const deleted: Array<string> = ['stickers/deleted.png', 'stickers/shared.png'];
    const pending: Array<string> = ['stickers/pending.png'];
    expect(isStickerProtected('stickers/active.png', active, deleted, pending)).assertTrue();
    expect(isStickerProtected('stickers/deleted.png', active, deleted, pending)).assertTrue();
    expect(isStickerProtected('stickers/pending.png', active, deleted, pending)).assertTrue();
    expect(isStickerProtected('stickers/orphan.png', active, deleted, pending)).assertFalse();
    const deletable: Array<string> = filterDeletableStickerPaths(
      ['stickers/shared.png', 'stickers/orphan.png', 'stickers/orphan.png', 'stickers/pending.png', ''],
      active, deleted, pending);
    expect(deletable.length).assertEqual(1);
    expect(deletable[0]).assertEqual('stickers/orphan.png');
  });

  it('permanent_delete_keeps_shared_path_referenced_by_remaining_deleted_record', 0, () => {
    // 删除记录 A 与 B 共享同一贴纸；永久删除 A 后，B 仍引用该路径，不得清理
    const remainingDeleted: Array<string> = ['stickers/shared.png'];
    const deletable: Array<string> = filterDeletableStickerPaths(
      ['stickers/shared.png', 'stickers/only_a.png'], [], remainingDeleted, []);
    expect(deletable.length).assertEqual(1);
    expect(deletable[0]).assertEqual('stickers/only_a.png');
    const afterPermanent: Array<string> = filterDeletableStickerPaths(['stickers/shared.png'], [], [], []);
    expect(afterPermanent.length).assertEqual(1);
  });

  it('pending_restore_jobs_only_protect_unfinished_tasks', 0, () => {
    const jobs: Array<RestoreJobEntity> = [
      job('j1', RestoreProgress.PREPARING, ['stickers/new_prep.png'], ['stickers/old_prep.png']),
      job('j2', RestoreProgress.STICKERS_READY, ['stickers/new_ready.png'], []),
      job('j3', RestoreProgress.DB_COMMITTED, ['stickers/new_committed.png'], ['stickers/old_committed.png']),
      job('j4', RestoreProgress.COMPLETED, ['stickers/done.png'], ['stickers/old_done.png']),
      job('j5', RestoreProgress.ABORTED, ['stickers/aborted.png'], [])
    ];
    const protectedPaths: Array<string> = collectPendingRestoreStickerPaths(jobs);
    expect(protectedPaths.indexOf('stickers/new_prep.png') >= 0).assertTrue();
    expect(protectedPaths.indexOf('stickers/new_ready.png') >= 0).assertTrue();
    expect(protectedPaths.indexOf('stickers/new_committed.png') >= 0).assertTrue();
    expect(protectedPaths.indexOf('stickers/done.png') >= 0).assertFalse();
    expect(protectedPaths.indexOf('stickers/aborted.png') >= 0).assertFalse();
    const deletable: Array<string> = filterDeletableStickerPaths(
      ['stickers/new_ready.png', 'stickers/done.png', 'stickers/aborted.png', 'stickers/free.png'], [], [], protectedPaths);
    expect(deletable.length).assertEqual(3);
    expect(deletable.indexOf('stickers/new_ready.png')).assertEqual(-1);
  });

  it('backup_recovery_cleanup_protects_recent_deleted_references', 0, () => {
    // 模拟备份恢复提交后清理旧贴纸：referenced = 活跃数据 + 最近删除记录引用
    const jobAfter: RestoreJobEntity = job('restore-1', RestoreProgress.DB_COMMITTED,
      ['stickers/item_new.png'], ['stickers/item_old1.png', 'stickers/item_old2.png']);
    const activeOnly: Array<string> = ['stickers/item_new.png'];
    const deletedRefs: Array<string> = ['stickers/item_old1.png'];
    const referenced: Array<string> = activeOnly.concat(deletedRefs);
    const decision: RecoveryDecision = decideRecovery(jobAfter, referenced);
    expect(decision.deletePaths.length).assertEqual(1);
    expect(decision.deletePaths[0]).assertEqual('stickers/item_old2.png');
    expect(decision.nextProgress).assertEqual(RestoreProgress.COMPLETED);
    const abortJob: RestoreJobEntity = job('restore-2', RestoreProgress.STICKERS_READY,
      ['stickers/new_keep.png', 'stickers/new_drop.png'], []);
    const abortDecision: RecoveryDecision = decideRecovery(abortJob,
      ['stickers/item_new.png', 'stickers/new_keep.png']);
    expect(abortDecision.deletePaths.length).assertEqual(1);
    expect(abortDecision.deletePaths[0]).assertEqual('stickers/new_drop.png');
  });

  it('kind_labels_and_record_validation', 0, () => {
    expect(deleteKindLabel(DeleteKinds.SPACE)).assertEqual('收纳处');
    expect(deleteKindLabel(DeleteKinds.BOX)).assertEqual('收纳盒');
    expect(deleteKindLabel(DeleteKinds.ITEM)).assertEqual('物品');
    const badSpace: DeletedPayload = { spaces: [], boxes: [], items: [] };
    expect(buildDeletedRecordData('r', DeleteKinds.SPACE, badSpace, 1) === null).assertTrue();
    const badBox: DeletedPayload = {
      spaces: [], boxes: [box('b1', 'sp1', '盒', '')],
      items: [item('i1', 'b-other', '错位物品', 1, '')]
    };
    expect(buildDeletedRecordData('r', DeleteKinds.BOX, badBox, 1) === null).assertTrue();
  });

  it('delete_signature_changes_when_same_count_entities_replaced', 0, () => {
    const fx: Fixture = makeFixture();
    const before: DeletePreview = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items);
    // 物品数量总数相同但替换了一件物品的 ID/内容
    fx.items[0] = item('i0-replaced', 'b1', '替换物品', 3, 'stickers/item_0.png');
    const after: DeletePreview = buildSpaceDeletePreview(fx.spaces[0], fx.boxes, fx.items);
    expect(before.lines[2]).assertEqual(after.lines[2]);
    expect(before.signature === after.signature).assertFalse();

    const boxPreviewBefore: DeletePreview = buildBoxDeletePreview(fx.boxes[0], fx.spaces[0],
      fx.items.filter((it: ItemEntity): boolean => it.boxId === 'b1'));
    fx.items[0].updatedAt = 9999;
    const boxPreviewAfter: DeletePreview = buildBoxDeletePreview(fx.boxes[0], fx.spaces[0],
      fx.items.filter((it: ItemEntity): boolean => it.boxId === 'b1'));
    expect(boxPreviewBefore.signature === boxPreviewAfter.signature).assertFalse();
  });

  it('permanent_delete_dependency_blocks_parent_and_allows_child_first', 0, () => {
    const fx: Fixture = makeFixture();
    const spacePayload: DeletedPayload = { spaces: [fx.spaces[0]], boxes: [], items: [] };
    const boxPayload: DeletedPayload = { spaces: [], boxes: [fx.boxes[0]], items: [] };
    const itemPayload: DeletedPayload = { spaces: [], boxes: [], items: [fx.items[0]] };
    // 按真实删除顺序构造：先删物品，再删已空的盒，最后删已空的收纳处
    const spaceRec: DeletedRecordEntity | null = buildDeletedRecordData('rec-sp1', DeleteKinds.SPACE, spacePayload, 5000);
    const boxRec: DeletedRecordEntity | null = buildDeletedRecordData('rec-b1', DeleteKinds.BOX, boxPayload, 5001);
    const itemRec: DeletedRecordEntity | null = buildDeletedRecordData('rec-i0', DeleteKinds.ITEM, itemPayload, 5002);
    expect(spaceRec !== null && boxRec !== null && itemRec !== null).assertTrue();
    if (spaceRec !== null && boxRec !== null && itemRec !== null) {
      const all: Array<DeletedRecordEntity> = [spaceRec, boxRec, itemRec];
      const depsOfSpace: Array<PermanentDeleteDependent> = findPermanentDeleteDependents(spaceRec, all);
      expect(depsOfSpace.length).assertEqual(2);
      let hasBox: boolean = false;
      let hasItem: boolean = false;
      for (let i = 0; i < depsOfSpace.length; i++) {
        if (depsOfSpace[i].recordId === 'rec-b1') {
          hasBox = true;
        }
        if (depsOfSpace[i].recordId === 'rec-i0') {
          hasItem = true;
        }
      }
      expect(hasBox).assertTrue();
      expect(hasItem).assertTrue();
      const depsOfBox: Array<PermanentDeleteDependent> = findPermanentDeleteDependents(boxRec, all);
      expect(depsOfBox.length).assertEqual(1);
      expect(depsOfBox[0].recordId).assertEqual('rec-i0');
      // 先永久删除物品子级后，盒不再被阻止；先永久删除盒后，空间不再被阻止
      const afterItem: Array<PermanentDeleteDependent> =
        findPermanentDeleteDependents(boxRec, [spaceRec, boxRec]);
      expect(afterItem.length).assertEqual(0);
      const afterBox: Array<PermanentDeleteDependent> =
        findPermanentDeleteDependents(spaceRec, [spaceRec, itemRec]);
      expect(afterBox.length).assertEqual(0);
    }
  });

  it('cascade_deleted_box_recognized_as_recently_deleted', 0, () => {
    const fx: Fixture = makeFixture();
    const spaceRec: DeletedRecordEntity = spaceRecord(fx);
    expect(isEntityInDeletedRecord(spaceRec, DeleteKinds.SPACE, 'sp1')).assertTrue();
    expect(isEntityInDeletedRecord(spaceRec, DeleteKinds.BOX, 'b2')).assertTrue();
    expect(isEntityInDeletedRecord(spaceRec, DeleteKinds.ITEM, 'i7')).assertTrue();
    expect(isEntityInDeletedRecord(spaceRec, DeleteKinds.BOX, 'b-other')).assertFalse();
  });

  it('undo_after_restore_does_not_clear_newer_record', 0, () => {
    expect(undoAfterRestoreAction(true, 'rec-A', 'rec-A')).assertEqual('clear');
    expect(undoAfterRestoreAction(true, 'rec-B', 'rec-A')).assertEqual('keep');
    expect(undoAfterRestoreAction(false, 'rec-A', 'rec-A')).assertEqual('keep');
  });
  });
}
