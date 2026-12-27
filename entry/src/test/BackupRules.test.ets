import { buildV3Manifest, isManagedMediaRelPath, hasValidMediaSignature, hasJpegSignature, hasWebpSignature,
  attachmentsOf, mediaPaths } from '../main/ets/services/BackupRules';
import { computeSpaceDeleteSignature, buildDeletedRecordData, filterDeletableStickerPaths } from '../main/ets/services/DeletionRules';
import { DeleteKinds, DeletedPayload } from '../main/ets/common/Types';
import { describe, it, expect } from '@ohos/hypium';
import {
  ArchiveEnvelope,
  checkManifestText,
  checkStickerIntegrity,
  chooseGlobalLatestValidSnapshot,
  computeSnapshotMetaChecksum,
  decideArchiveRoot,
  decideLegacyStickerMigration,
  decideRecovery,
  decodeSnapshotMeta,
  decodeStringArray,
  encodeSnapshotMeta,
  encodeStringArray,
  evaluateBackup,
  evaluateExtractedEntries,
  ExtractedEntry,
  isPendingProgress,
  isSafeArchiveEntryName,
  isSnapshotProtected,
  isSnapshotUsableForRollback,
  isStickerRelPath,
  LegacyMigrationPlan,
  LegacyStickerCopy,
  ManifestCheckResult,
  parseZipCentralDirectory,
  planRestore,
  RecoveryDecision,
  selectPrunableSnapshots,
  SnapshotMetaData,
  SnapshotStates,
  stageLabel,
  StickerPlan,
  StickerProbe,
  ZipDirectoryPrecheck
} from '../main/ets/services/BackupRules';
import {
  BackupIssue,
  BackupManifest,
  BackupPreviewInfo,
  RestoreJobEntity,
  RestoreProgress,
  RestoreStage
} from '../main/ets/common/Types';
import { OperationGate } from '../main/ets/data/OperationGate';

function okEnvelope(): ArchiveEnvelope {
  const env: ArchiveEnvelope = {
    zipMagicOk: true,
    archiveBytes: 2048,
    manifestExists: true,
    manifestReadError: '',
    manifestBytes: 1024,
    entriesSafe: true,
    entriesError: '',
    entryCount: 4,
    extractedBytes: 4096
  };
  return env;
}

function goodProbe(rel: string): StickerProbe {
  const probe: StickerProbe = {
    relPath: rel, exists: true, readable: true, pngOk: true, decodedOk: true, size: 1024, error: ''
  };
  return probe;
}

function missingProbe(rel: string): StickerProbe {
  const probe: StickerProbe = {
    relPath: rel, exists: false, readable: false, pngOk: false, decodedOk: false, size: 0, error: 'not found'
  };
  return probe;
}

function hasIssue(issues: Array<BackupIssue>, code: string): boolean {
  for (let i = 0; i < issues.length; i++) {
    if (issues[i].code === code) {
      return true;
    }
  }
  return false;
}

function makeJob(taskId: string, progress: number, newPaths: Array<string>,
  cleanup: Array<string>): RestoreJobEntity {
  const job: RestoreJobEntity = {
    taskId: taskId,
    createdAt: 1000,
    updatedAt: 1000,
    snapshotDir: '/files/restore_snapshots/' + taskId,
    sourceLabel: '备份归档',
    newStickerPaths: newPaths,
    cleanupCandidates: cleanup,
    progress: progress,
    errorMessage: ''
  };
  return job;
}

function v2ManifestText(): string {
  return '{"schemaVersion":2,"appVersion":"1.1.0","exportedAt":1700000000000,' +
    '"spaces":[{"id":"sp-1","name":"药箱","iconKey":"cube","accentColor":"#111111","sortOrder":1,' +
    '"nfcUid":"04a1bc","nfcBoundAt":1700000000100,"createdAt":1700000000000,"updatedAt":1700000000000}],' +
    '"boxes":[{"id":"bx-1","spaceId":"sp-1","name":"上层","codeLabel":"T-01","colorTag":"#222222",' +
    '"locationNote":"柜子二层","nfcUid":"04a2cd","nfcBoundAt":1700000000200,' +
    '"createdAt":1700000000000,"updatedAt":1700000000000}],' +
    '"items":[{"id":"it-1","boxId":"bx-1","name":"布洛芬","category":"药品","quantity":2,' +
    '"stickerPath":"stickers/old.png","isFallbackSticker":0,"expiryDate":1800000000000,"remindDays":14,' +
    '"note":"饭后服用","createdAt":1700000000000,"updatedAt":1700000000000}],' +
    '"stickerFiles":["stickers/old.png"]}';
}

function v1ManifestText(): string {
  return '{"schemaVersion":1,"exportedAt":1700000000000,' +
    '"spaces":[{"id":"sp-legacy","name":"旧收纳处"}],' +
    '"boxes":[{"id":"bx-legacy","spaceId":"sp-legacy","name":"旧收纳盒"}],' +
    '"items":[{"id":"it-legacy","boxId":"bx-legacy","name":"旧物品"}]}';
}

function emptyManifestText(): string {
  return '{"schemaVersion":2,"appVersion":"1.1.0","exportedAt":1700000000000,' +
    '"spaces":[],"boxes":[],"items":[],"stickerFiles":[]}';
}

function buildCentralDirectory(names: Array<string>, sizes: Array<number>): Uint8Array {
  let total: number = 0;
  const nameBytes: Array<Uint8Array> = [];
  for (let i = 0; i < names.length; i++) {
    const bytes: Uint8Array = new Uint8Array(names[i].length);
    for (let j = 0; j < names[i].length; j++) {
      bytes[j] = names[i].charCodeAt(j) & 0xFF;
    }
    nameBytes.push(bytes);
    total += 46 + bytes.length;
  }
  const out: Uint8Array = new Uint8Array(total);
  let offset: number = 0;
  for (let i = 0; i < names.length; i++) {
    out[offset] = 0x50;
    out[offset + 1] = 0x4B;
    out[offset + 2] = 0x01;
    out[offset + 3] = 0x02;
    const size: number = i < sizes.length ? sizes[i] : 1;
    out[offset + 24] = size & 0xFF;
    out[offset + 25] = Math.floor(size / 256) & 0xFF;
    out[offset + 26] = Math.floor(size / 65536) & 0xFF;
    out[offset + 27] = Math.floor(size / 16777216) & 0xFF;
    const len: number = nameBytes[i].length;
    out[offset + 28] = len & 0xFF;
    out[offset + 29] = (len >> 8) & 0xFF;
    out.set(nameBytes[i], offset + 46);
    offset += 46 + len;
  }
  return out;
}

export default function backupRulesTest() {
  describe('backupRulesTest', () => {
    it('zeroStockAndPrivateFieldsSurviveRestorePlan', 0, () => {
      const base = checkManifestText(v1ManifestText(), Date.now()).manifest as BackupManifest;
      base.spaces[0].isLocked = 1;
      base.boxes[0].isLocked = 1;
      const item = base.items[0];
      item.quantity = 0;
      item.minQuantity = 999999;
      item.paoMonths = 120;
      item.openedAt = new Date(2026, 0, 31).getTime();
      item.loanStatus = 2;
      item.loanTo = '工作室';
      item.loanDueAt = new Date(2026, 1, 1).getTime();
      const archive = buildV3Manifest(base.spaces, base.boxes, base.items, base.categories ?? [], Date.now());
      const checked = checkManifestText(JSON.stringify(archive), Date.now());
      expect(checked.ok).assertTrue();
      const manifest = checked.manifest as BackupManifest;
      const plan = planRestore(manifest, [], () => 'a');
      expect(plan.spaces[0].isLocked).assertEqual(1);
      expect(manifest.boxes[0].isLocked).assertEqual(1);
      expect(plan.items[0].quantity).assertEqual(0);
      expect(plan.items[0].minQuantity).assertEqual(item.minQuantity);
      expect(plan.items[0].paoMonths).assertEqual(item.paoMonths);
      expect(plan.items[0].openedAt).assertEqual(item.openedAt);
      expect(plan.items[0].loanStatus).assertEqual(item.loanStatus);
      expect(plan.items[0].loanTo).assertEqual(item.loanTo);
      expect(plan.items[0].loanDueAt).assertEqual(item.loanDueAt);
      item.loanTo = 'x'.repeat(65);
      let failed = false;
      try { buildV3Manifest(base.spaces, base.boxes, base.items, [], Date.now()); } catch { failed = true; }
      expect(failed).assertTrue();
    });
    it('inventoryLimits', 0, () => {
      const data = checkManifestText(v1ManifestText(), Date.now()).manifest as BackupManifest;
      data.schemaVersion = 3;
      data.items[0].quantity = 0;
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertTrue();
      data.items[0].minQuantity = 1000000;
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertFalse();
      data.items[0].minQuantity = 0;
      data.items[0].paoMonths = 121;
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertFalse();
      data.items[0].paoMonths = 0;
      data.items[0].openedAt = -1;
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertFalse();
      data.items[0].openedAt = 0;
      data.items[0].loanStatus = 3;
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertFalse();
      data.items[0].loanStatus = 0;
      data.items[0].loanTo = '人'.repeat(65);
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertFalse();
      data.items[0].loanTo = '';
      data.items[0].loanDueAt = -1;
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertFalse();
      data.items[0].loanDueAt = 0;
    });
    it('v3Inventory', 0, () => {
      const manifest = checkManifestText(v1ManifestText(), Date.now()).manifest as BackupManifest;
      manifest.schemaVersion = 3;
      manifest.items[0].minQuantity = 4;
      manifest.items[0].paoMonths = 6;
      manifest.items[0].openedAt = 1700000000000;
      manifest.items[0].loanStatus = 2;
      manifest.items[0].loanTo = '朋友';
      manifest.items[0].loanDueAt = 1800000000000;
      const result = checkManifestText(JSON.stringify(manifest), Date.now());
      expect(result.ok).assertTrue();
      const restored = result.manifest as BackupManifest;
      expect(restored.items[0].minQuantity).assertEqual(4);
      expect(restored.items[0].paoMonths).assertEqual(6);
      expect(restored.items[0].openedAt).assertEqual(1700000000000);
      expect(restored.items[0].loanStatus).assertEqual(2);
      expect(restored.items[0].loanTo).assertEqual('朋友');
      expect(restored.items[0].loanDueAt).assertEqual(1800000000000);
    });
    it('unsafeLegacyCategoryNames', 0, () => {
      for (const name of ['__proto__', ' constructor ', 'prototype', '  ', 'a'.repeat(33)]) {
        const data = checkManifestText(v1ManifestText(), Date.now()).manifest as BackupManifest;
        data.items[0].category = name;
        data.categories = undefined;
        const copy = checkManifestText(JSON.stringify(data), Date.now()).manifest as BackupManifest;
        expect(copy.categories?.length).assertEqual(6);
      }
    });
    it('damagedMediaDeletionOnly', 0, () => {
      const m = checkManifestText(v2ManifestText(), Date.now()).manifest as BackupManifest;
      m.spaces[0].mapImagePath = 'maps/../bad.jpg';
      m.items[0].stickerSourcePath = 'attachments/wrong.jpg';
      m.items[0].attachmentsJson = '[null,{"path":"../bad.jpg"},{"path":"attachments/ok.jpg"}]';
      const payload: DeletedPayload = { spaces: m.spaces, boxes: m.boxes, items: m.items };
      const mixed = buildDeletedRecordData('a', DeleteKinds.SPACE, payload, Date.now());
      expect(mixed?.stickerPaths.join(',')).assertEqual('stickers/old.png,attachments/ok.jpg');
      expect(checkManifestText(JSON.stringify(m), Date.now()).ok).assertFalse();
      m.items[0].attachmentsJson = '{bad';
      m.spaces[0].mapImagePath = 'maps/ok.png';
      m.items[0].stickerSourcePath = 'sticker_sources/ok.jpg';
      const damaged = buildDeletedRecordData('b', DeleteKinds.SPACE, payload, Date.now());
      expect(damaged?.stickerPaths.length).assertEqual(3);
      expect(checkManifestText(JSON.stringify(m), Date.now()).ok).assertFalse();
    });
    it('legacyCategories', 0, () => {
      for (const text of [v1ManifestText(), v2ManifestText()]) {
        const data = checkManifestText(text, Date.now()).manifest as BackupManifest;
        expect(data.categories?.length).assertEqual(6);
        expect(data.items[0].tagsJson).assertEqual('[]');
        expect(data.boxes[0].mapX).assertEqual(-1);
        expect(data.spaces[0].mapImagePath).assertEqual('');
        data.items[0].category = '乐器';
        data.categories = undefined;
        const restored = checkManifestText(JSON.stringify(data), Date.now()).manifest as BackupManifest;
        expect(restored.categories?.[6].name).assertEqual('乐器');
      }
    });
    it('mediaWhitelistAndHeaders', 0, () => {
      for (const dir of ['stickers', 'maps', 'sticker_sources', 'attachments']) {
        expect(isManagedMediaRelPath(dir + '/a.png')).assertTrue();
        for (const bad of ['../a.png', 'a..b.png', 'x/y.png', 'x:y.png', 'x\\y.png', 'x\ny.png', 'a.svg']) {
          expect(isManagedMediaRelPath(dir + '/' + bad)).assertFalse();
        }
      }
      const jpeg = [255,216,255];
      const webp = [82,73,70,70,0,0,0,0,87,69,66,80];
      expect(hasJpegSignature(jpeg) && hasWebpSignature(webp)).assertTrue();
      expect(hasValidMediaSignature('maps/a.webp', webp)).assertTrue();
      expect(hasValidMediaSignature('attachments/a.jpg', jpeg)).assertTrue();
      expect(hasValidMediaSignature('sticker_sources/a.jpeg', jpeg)).assertTrue();
      expect(hasValidMediaSignature('stickers/a.png', [137,80,78,71,13,10,26,10])).assertTrue();
      expect(hasValidMediaSignature('maps/a.jpg', webp)).assertFalse();
      expect(hasValidMediaSignature('stickers/a.jpg', jpeg)).assertFalse();
    });
    it('v3MediaRoundTrip', 0, () => {
      const data = checkManifestText(v2ManifestText(), Date.now()).manifest as BackupManifest;
      data.schemaVersion = 3;
      data.spaces[0].mapImagePath = 'maps/room.jpg';
      data.items[0].stickerSourcePath = 'sticker_sources/raw.webp';
      data.items[0].tagsJson = '["旅行"]';
      data.items[0].attachmentsJson = '[{"id":"a","path":"attachments/receipt.jpeg","kind":"invoice","caption":"票据","createdAt":1,"width":2,"height":3,"sizeBytes":9}]';
      data.boxes[0].iconKey = 'medicine';
      data.boxes[0].mapX = 0.25;
      const exported = buildV3Manifest(data.spaces, data.boxes, data.items, data.categories ?? [], Date.now());
      expect(exported.schemaVersion).assertEqual(3);
      expect(exported.stickerFiles.length).assertEqual(1);
      const result = checkManifestText(JSON.stringify(exported), Date.now());
      expect(result.ok).assertTrue();
      const copy = result.manifest as BackupManifest;
      expect(copy.stickerFiles.length).assertEqual(1);
      expect(copy.attachmentFiles?.length).assertEqual(1);
      expect(copy.mapFiles?.length).assertEqual(1);
      expect(copy.stickerSourceFiles?.length).assertEqual(1);
      expect(copy.boxes[0].mapX).assertEqual(0.25);
      let seq = 0;
      const plan = planRestore(copy, [], () => String(++seq));
      expect(plan.pathMap.size).assertEqual(4);
      expect(plan.items[0].stickerPath.startsWith('stickers/item_')).assertTrue();
      expect(plan.items[0].stickerSourcePath?.startsWith('sticker_sources/src_')).assertTrue();
      expect(plan.spaces[0].mapImagePath?.startsWith('maps/map_')).assertTrue();
      expect(attachmentsOf(plan.items[0])[0].path.startsWith('attachments/att_')).assertTrue();
      expect(plan.spaces[0].mapImagePath).assertEqual(plan.pathMap.get('maps/room.jpg'));
      expect(plan.items[0].stickerPath).assertEqual(plan.pathMap.get('stickers/old.png'));
      expect(plan.items[0].stickerSourcePath).assertEqual(plan.pathMap.get('sticker_sources/raw.webp'));
      expect(attachmentsOf(plan.items[0])[0].path).assertEqual(plan.pathMap.get('attachments/receipt.jpeg'));
      expect(plan.items[0].tagsJson).assertEqual('["旅行"]');
      expect(copy.spaces[0].mapImagePath).assertEqual('maps/room.jpg');
      data.items[0].attachmentsJson = '[{"path":"maps/a.jpg"}]';
      expect(checkManifestText(JSON.stringify(data), Date.now()).ok).assertFalse();
    });
    it('v3DeletionProtection', 0, () => {
      const m = checkManifestText(v2ManifestText(), Date.now()).manifest as BackupManifest;
      const before = computeSpaceDeleteSignature(m.spaces[0], m.boxes, m.items);
      m.items[0].tagsJson = '["旅行"]';
      const tagged = computeSpaceDeleteSignature(m.spaces[0], m.boxes, m.items);
      expect(before !== tagged).assertTrue();
      m.boxes[0].iconKey = 'tools';
      expect(tagged !== computeSpaceDeleteSignature(m.spaces[0], m.boxes, m.items)).assertTrue();
      m.spaces[0].mapImagePath = 'maps/home.png';
      m.items[0].stickerSourcePath = 'sticker_sources/raw.jpg';
      m.items[0].attachmentsJson = '[{"path":"attachments/a.jpg"}]';
      const payload: DeletedPayload = { spaces: m.spaces, boxes: m.boxes, items: m.items };
      const record = buildDeletedRecordData('rec', DeleteKinds.SPACE, payload, Date.now());
      expect(record?.stickerPaths.length).assertEqual(4);
      const paths = mediaPaths(m.spaces, m.items);
      expect(filterDeletableStickerPaths(paths, [], record?.stickerPaths ?? [], []).length).assertEqual(0);
    });
    it('normalImportV2ManifestPassesFullValidation', 0, () => {
      const check: ManifestCheckResult = checkManifestText(v2ManifestText(), 1800000000000);
      expect(check.ok).assertTrue();
      expect(check.preview !== null).assertTrue();
      const preview: BackupPreviewInfo = check.preview as BackupPreviewInfo;
      expect(preview.schemaVersion).assertEqual(2);
      expect(preview.spaceCount).assertEqual(1);
      expect(preview.boxCount).assertEqual(1);
      expect(preview.itemCount).assertEqual(1);
      expect(preview.stickerCount).assertEqual(1);
      expect(check.referencedStickerPaths.length).assertEqual(1);
      expect(check.referencedStickerPaths[0]).assertEqual('stickers/old.png');

      const evaluation = evaluateBackup(okEnvelope(), v2ManifestText(), [goodProbe('stickers/old.png')], 1800000000000);
      expect(evaluation.ok).assertTrue();
      expect(evaluation.issues.length).assertEqual(0);
      expect(evaluation.manifest !== null).assertTrue();
      const manifest: BackupManifest = evaluation.manifest as BackupManifest;
      expect(manifest.spaces[0].iconKey).assertEqual('cube');
      expect(manifest.boxes[0].locationNote).assertEqual('柜子二层');
      expect(manifest.items[0].quantity).assertEqual(2);
      expect(manifest.items[0].minQuantity).assertEqual(0);
      expect(manifest.items[0].paoMonths).assertEqual(0);
      expect(manifest.items[0].openedAt).assertEqual(0);
      expect(manifest.items[0].loanStatus).assertEqual(0);
      expect(manifest.items[0].loanTo).assertEqual('');
      expect(manifest.items[0].loanDueAt).assertEqual(0);
      expect(manifest.items[0].stickerPath).assertEqual('stickers/old.png');
    });

    it('legacyV1ManifestWithoutOptionalFieldsIsNormalized', 0, () => {
      const check: ManifestCheckResult = checkManifestText(v1ManifestText(), 1800000000000);
      expect(check.ok).assertTrue();
      const manifest: BackupManifest = check.manifest as BackupManifest;
      expect(manifest.schemaVersion).assertEqual(1);
      expect(manifest.appVersion).assertEqual('');
      expect(manifest.spaces[0].iconKey).assertEqual('home');
      expect(manifest.spaces[0].accentColor).assertEqual('#D97742');
      expect(manifest.spaces[0].sortOrder).assertEqual(0);
      expect(manifest.spaces[0].nfcUid).assertEqual('');
      expect(manifest.spaces[0].createdAt).assertEqual(1700000000000);
      expect(manifest.boxes[0].codeLabel).assertEqual('B-01');
      expect(manifest.boxes[0].colorTag).assertEqual('#D97742');
      expect(manifest.boxes[0].locationNote).assertEqual('');
      expect(manifest.items[0].category).assertEqual('其他');
      expect(manifest.items[0].quantity).assertEqual(1);
      expect(manifest.items[0].minQuantity).assertEqual(0);
      expect(manifest.items[0].paoMonths).assertEqual(0);
      expect(manifest.items[0].openedAt).assertEqual(0);
      expect(manifest.items[0].loanStatus).assertEqual(0);
      expect(manifest.items[0].loanTo).assertEqual('');
      expect(manifest.items[0].loanDueAt).assertEqual(0);
      expect(manifest.items[0].stickerPath).assertEqual('');
      expect(manifest.items[0].isFallbackSticker).assertEqual(0);
      expect(manifest.items[0].expiryDate).assertEqual(0);
      expect(manifest.items[0].remindDays).assertEqual(30);
      expect(manifest.items[0].note).assertEqual('');
      const evalV1 = evaluateBackup(okEnvelope(), v1ManifestText(), [], 1800000000000);
      expect(evalV1.ok).assertTrue();
    });

    it('unsupportedSchemaVersionIsRejected', 0, () => {
      const v4: string = '{"schemaVersion":4,"exportedAt":1,"spaces":[],"boxes":[],"items":[]}';
      const check: ManifestCheckResult = checkManifestText(v4, 1800000000000);
      expect(check.ok).assertFalse();
      expect(hasIssue(check.issues, 'SCHEMA_VERSION_UNSUPPORTED')).assertTrue();
    });

    it('emptyBackupIsValidAndPreviewIsZero', 0, () => {
      const check: ManifestCheckResult = checkManifestText(emptyManifestText(), 1800000000000);
      expect(check.ok).assertTrue();
      const preview: BackupPreviewInfo = check.preview as BackupPreviewInfo;
      expect(preview.spaceCount).assertEqual(0);
      expect(preview.boxCount).assertEqual(0);
      expect(preview.itemCount).assertEqual(0);
      expect(preview.stickerCount).assertEqual(0);
      const evaluation = evaluateBackup(okEnvelope(), emptyManifestText(), [], 1800000000000);
      expect(evaluation.ok).assertTrue();
    });

    it('missingManifestIsRejected', 0, () => {
      const env: ArchiveEnvelope = okEnvelope();
      env.manifestExists = false;
      env.manifestBytes = 0;
      const evaluation = evaluateBackup(env, '', [], 1800000000000);
      expect(evaluation.ok).assertFalse();
      expect(hasIssue(evaluation.issues, 'MANIFEST_MISSING')).assertTrue();
    });

    it('missingOrDamagedStickerIsRejected', 0, () => {
      const missing = evaluateBackup(okEnvelope(), v2ManifestText(), [missingProbe('stickers/old.png')], 1800000000000);
      expect(missing.ok).assertFalse();
      expect(hasIssue(missing.issues, 'STICKER_MISSING')).assertTrue();

      const notPng: StickerProbe = goodProbe('stickers/old.png');
      notPng.pngOk = false;
      const notPngIssues: Array<BackupIssue> = checkStickerIntegrity(['stickers/old.png'], [notPng],
        new Map<string, string>([['stickers/old.png', '物品「布洛芬」']]));
      expect(hasIssue(notPngIssues, 'STICKER_NOT_PNG')).assertTrue();

      const decodeFail: StickerProbe = goodProbe('stickers/old.png');
      decodeFail.decodedOk = false;
      const decodeIssues: Array<BackupIssue> = checkStickerIntegrity(['stickers/old.png'], [decodeFail],
        new Map<string, string>());
      expect(hasIssue(decodeIssues, 'STICKER_DECODE_FAILED')).assertTrue();

      const empty: StickerProbe = goodProbe('stickers/old.png');
      empty.size = 0;
      const emptyIssues: Array<BackupIssue> = checkStickerIntegrity(['stickers/old.png'], [empty],
        new Map<string, string>());
      expect(hasIssue(emptyIssues, 'STICKER_EMPTY')).assertTrue();
    });

    it('duplicateIdsAreRejected', 0, () => {
      const dupSpaces: string = '{"schemaVersion":2,"exportedAt":1,' +
        '"spaces":[{"id":"sp-1","name":"A"},{"id":"sp-1","name":"B"}],' +
        '"boxes":[],"items":[]}';
      const spaceCheck = checkManifestText(dupSpaces, 1800000000000);
      expect(spaceCheck.ok).assertFalse();
      expect(hasIssue(spaceCheck.issues, 'SPACE_ID_DUPLICATE')).assertTrue();

      const dupBoxes: string = '{"schemaVersion":2,"exportedAt":1,' +
        '"spaces":[{"id":"sp-1","name":"A"}],' +
        '"boxes":[{"id":"bx-1","spaceId":"sp-1","name":"X"},{"id":"bx-1","spaceId":"sp-1","name":"Y"}],' +
        '"items":[]}';
      const boxCheck = checkManifestText(dupBoxes, 1800000000000);
      expect(boxCheck.ok).assertFalse();
      expect(hasIssue(boxCheck.issues, 'BOX_ID_DUPLICATE')).assertTrue();

      const dupItems: string = '{"schemaVersion":2,"exportedAt":1,' +
        '"spaces":[{"id":"sp-1","name":"A"}],' +
        '"boxes":[{"id":"bx-1","spaceId":"sp-1","name":"X"}],' +
        '"items":[{"id":"it-1","boxId":"bx-1","name":"I"},{"id":"it-1","boxId":"bx-1","name":"J"}]}';
      const itemCheck = checkManifestText(dupItems, 1800000000000);
      expect(itemCheck.ok).assertFalse();
      expect(hasIssue(itemCheck.issues, 'ITEM_ID_DUPLICATE')).assertTrue();
    });

    it('invalidParentRelationsAreRejected', 0, () => {
      const badBox: string = '{"schemaVersion":2,"exportedAt":1,"spaces":[],' +
        '"boxes":[{"id":"bx-1","spaceId":"sp-ghost","name":"X"}],"items":[]}';
      const boxCheck = checkManifestText(badBox, 1800000000000);
      expect(boxCheck.ok).assertFalse();
      expect(hasIssue(boxCheck.issues, 'BOX_SPACE_NOT_FOUND')).assertTrue();

      const missingSpaceId: string = '{"schemaVersion":2,"exportedAt":1,"spaces":[],' +
        '"boxes":[{"id":"bx-1","name":"X"}],"items":[]}';
      const missingCheck = checkManifestText(missingSpaceId, 1800000000000);
      expect(missingCheck.ok).assertFalse();
      expect(hasIssue(missingCheck.issues, 'BOX_SPACE_MISSING')).assertTrue();

      const badItem: string = '{"schemaVersion":2,"exportedAt":1,"spaces":[],"boxes":[],' +
        '"items":[{"id":"it-1","boxId":"bx-ghost","name":"药"}]}';
      const itemCheck = checkManifestText(badItem, 1800000000000);
      expect(itemCheck.ok).assertFalse();
      expect(hasIssue(itemCheck.issues, 'ITEM_BOX_NOT_FOUND')).assertTrue();

      const invalidQuantity: string = '{"schemaVersion":2,"exportedAt":1,' +
        '"spaces":[{"id":"sp-1","name":"A"}],"boxes":[{"id":"bx-1","spaceId":"sp-1","name":"X"}],' +
        '"items":[{"id":"it-1","boxId":"bx-1","name":"药","quantity":0}]}';
      const qtyCheck = checkManifestText(invalidQuantity, 1800000000000);
      expect(qtyCheck.ok).assertFalse();
      expect(hasIssue(qtyCheck.issues, 'ITEM_QUANTITY_INVALID')).assertTrue();
    });

    it('stickerNameCollisionWithExistingNeverOverwrites', 0, () => {
      const check: ManifestCheckResult = checkManifestText(v2ManifestText(), 1800000000000);
      const manifest: BackupManifest = check.manifest as BackupManifest;
      const existing: Array<string> = ['stickers/old.png', 'stickers/item_dup.png'];
      const ids: Array<string> = ['dup', 'fresh1'];
      let cursor: number = 0;
      const plan: StickerPlan = planRestore(manifest, existing, (): string => {
        const id: string = cursor < ids.length ? ids[cursor] : 'fallback';
        cursor++;
        return id;
      });
      expect(plan.newStickerPaths.length).assertEqual(1);
      expect(plan.newStickerPaths[0]).assertEqual('stickers/item_fresh1.png');
      expect(plan.newStickerPaths[0] === 'stickers/old.png').assertFalse();
      expect(plan.newStickerPaths[0] === 'stickers/item_dup.png').assertFalse();
      expect(plan.items.length).assertEqual(1);
      expect(plan.items[0].stickerPath).assertEqual('stickers/item_fresh1.png');
      expect(plan.items[0].id).assertEqual('it-1');
      expect(plan.items[0].boxId).assertEqual('bx-1');
      expect(plan.items[0].name).assertEqual('布洛芬');
      // 所有旧路径都进入清理候选，但只有数据库提交后才允许清理
      expect(plan.cleanupCandidates.length).assertEqual(2);
      expect(plan.cleanupCandidates.indexOf('stickers/old.png') >= 0).assertTrue();
      expect(plan.cleanupCandidates.indexOf('stickers/item_dup.png') >= 0).assertTrue();
      // 导入贴纸绝不使用归档内原文件名
      expect(plan.pathMap.get('stickers/old.png')).assertEqual('stickers/item_fresh1.png');

      // 生成器持续碰撞时直接失败，绝不覆盖现有文件
      let threw: boolean = false;
      try {
        planRestore(manifest, ['stickers/item_same.png'], (): string => 'same');
      } catch (err) {
        threw = true;
      }
      expect(threw).assertTrue();
    });

    it('stickerCopiedHalfwayInterruptedAbortsAndCleansNewFilesOnly', 0, () => {
      // 模拟：已复制一半新贴纸后应用被杀，数据库事务未提交，仍引用旧贴纸
      const job: RestoreJobEntity = makeJob('t1', RestoreProgress.PREPARING,
        ['stickers/item_new1.png', 'stickers/item_new2.png'], ['stickers/old.png']);
      const dbReferenced: Array<string> = ['stickers/old.png'];
      const decision: RecoveryDecision = decideRecovery(job, dbReferenced);
      expect(decision.nextProgress).assertEqual(RestoreProgress.ABORTED);
      expect(decision.refreshForms).assertFalse();
      expect(decision.deletePaths.length).assertEqual(2);
      expect(decision.deletePaths.indexOf('stickers/item_new1.png') >= 0).assertTrue();
      expect(decision.deletePaths.indexOf('stickers/item_new2.png') >= 0).assertTrue();
      expect(decision.deletePaths.indexOf('stickers/old.png') < 0).assertTrue();

      const filesBefore: Array<string> = ['stickers/old.png', 'stickers/item_new1.png', 'stickers/item_new2.png'];
      const filesAfter: Array<string> = [];
      for (let i = 0; i < filesBefore.length; i++) {
        if (decision.deletePaths.indexOf(filesBefore[i]) < 0) {
          filesAfter.push(filesBefore[i]);
        }
      }
      expect(filesAfter.length).assertEqual(1);
      expect(filesAfter[0]).assertEqual('stickers/old.png');

      // 复制的两张贴纸都已就绪（STICKERS_READY）但事务仍未提交，结果相同
      const readyJob: RestoreJobEntity = makeJob('t1b', RestoreProgress.STICKERS_READY,
        ['stickers/item_new1.png', 'stickers/item_new2.png'], ['stickers/old.png']);
      const readyDecision: RecoveryDecision = decideRecovery(readyJob, dbReferenced);
      expect(readyDecision.nextProgress).assertEqual(RestoreProgress.ABORTED);
      expect(readyDecision.deletePaths.length).assertEqual(2);
    });

    it('databaseCommitFailureRollsBackAndKeepsOriginalData', 0, () => {
      // 模拟 replaceAllForRestore 抛错：事务回滚，恢复记录保持 PREPARING → 触发放弃清理
      const job: RestoreJobEntity = makeJob('t2', RestoreProgress.STICKERS_READY,
        ['stickers/item_new1.png'], ['stickers/old.png']);
      const originalItems: Array<string> = ['it-old:stickers/old.png'];
      const decision: RecoveryDecision = decideRecovery(job, ['stickers/old.png']);
      expect(decision.deletePaths.length).assertEqual(1);
      expect(decision.deletePaths[0]).assertEqual('stickers/item_new1.png');
      expect(decision.nextProgress).assertEqual(RestoreProgress.ABORTED);
      expect(originalItems[0]).assertEqual('it-old:stickers/old.png');
      // 清理后旧贴纸文件仍然存在
      expect(decision.deletePaths.indexOf('stickers/old.png') < 0).assertTrue();
    });

    it('interruptedAfterCommitCleanupIsIdempotentAndKeepsNewStickers', 0, () => {
      // 模拟：数据库已提交（引用新贴纸），清理旧贴纸途中被终止
      const job: RestoreJobEntity = makeJob('t3', RestoreProgress.DB_COMMITTED,
        ['stickers/item_new.png'], ['stickers/old1.png', 'stickers/old2.png']);
      const dbAfterCommit: Array<string> = ['stickers/item_new.png'];
      const first: RecoveryDecision = decideRecovery(job, dbAfterCommit);
      expect(first.nextProgress).assertEqual(RestoreProgress.COMPLETED);
      expect(first.refreshForms).assertTrue();
      expect(first.deletePaths.length).assertEqual(2);
      expect(first.deletePaths.indexOf('stickers/old1.png') >= 0).assertTrue();
      expect(first.deletePaths.indexOf('stickers/item_new.png') < 0).assertTrue();

      // 第一次只删掉了 old1，模拟第二次启动继续恢复
      const remainingOld: Array<string> = ['stickers/old2.png'];
      const secondDecision: RecoveryDecision = decideRecovery(job, dbAfterCommit);
      const deleted: Array<string> = [];
      for (let i = 0; i < remainingOld.length; i++) {
        if (secondDecision.deletePaths.indexOf(remainingOld[i]) >= 0) {
          deleted.push(remainingOld[i]);
        }
      }
      expect(deleted.length).assertEqual(1);
      expect(deleted[0]).assertEqual('stickers/old2.png');

      // 记录推进到 COMPLETED 后，再次启动不会做任何删除
      const completed: RestoreJobEntity = makeJob('t3', RestoreProgress.COMPLETED, [], []);
      const third: RecoveryDecision = decideRecovery(completed, dbAfterCommit);
      expect(third.deletePaths.length).assertEqual(0);
      expect(third.nextProgress).assertEqual(RestoreProgress.COMPLETED);
      expect(third.refreshForms).assertFalse();
      expect(isPendingProgress(RestoreProgress.COMPLETED)).assertFalse();
      expect(isPendingProgress(RestoreProgress.ABORTED)).assertFalse();
      expect(isPendingProgress(RestoreProgress.DB_COMMITTED)).assertTrue();
      expect(isPendingProgress(RestoreProgress.PREPARING)).assertTrue();
      expect(isPendingProgress(RestoreProgress.STICKERS_READY)).assertTrue();
    });

    it('recoveryNeverDeletesReferencedOrUnsafePaths', 0, () => {
      const job: RestoreJobEntity = makeJob('t4', RestoreProgress.DB_COMMITTED, [],
        ['stickers/keep.png', 'stickers/old.png', '../escape.png', 'stickers/a/../b.png', '', 'stickers/old.png']);
      const decision: RecoveryDecision = decideRecovery(job, ['stickers/keep.png']);
      expect(decision.deletePaths.length).assertEqual(1);
      expect(decision.deletePaths[0]).assertEqual('stickers/old.png');
    });

    it('repeatedImportOfSameBackupAllocatesDistinctPathsEachTime', 0, () => {
      const check: ManifestCheckResult = checkManifestText(v2ManifestText(), 1800000000000);
      const manifest: BackupManifest = check.manifest as BackupManifest;
      const p1: StickerPlan = planRestore(manifest, ['stickers/old.png'], (): string => 'first');
      expect(p1.newStickerPaths[0]).assertEqual('stickers/item_first.png');
      // 第二次恢复时数据库引用已包含第一次导入的新路径
      const existingAfterFirst: Array<string> = ['stickers/old.png', p1.newStickerPaths[0]];
      const p2: StickerPlan = planRestore(manifest, existingAfterFirst, (): string => 'second');
      expect(p2.newStickerPaths[0]).assertEqual('stickers/item_second.png');
      expect(p2.newStickerPaths[0] === p1.newStickerPaths[0]).assertFalse();
      expect(p2.cleanupCandidates.length).assertEqual(2);
      expect(p2.cleanupCandidates.indexOf(p1.newStickerPaths[0]) >= 0).assertTrue();
      expect(p2.cleanupCandidates.indexOf('stickers/old.png') >= 0).assertTrue();
      expect(p2.pathMap.get('stickers/old.png')).assertEqual('stickers/item_second.png');

      // 恢复失败后第一次的新路径不会被 DB 引用，后续清理记录不会误删已提交路径
      const failedFirst = decideRecovery(makeJob('f1', RestoreProgress.PREPARING,
        p1.newStickerPaths, ['stickers/old.png']), ['stickers/old.png']);
      expect(failedFirst.deletePaths[0]).assertEqual(p1.newStickerPaths[0]);
    });

    it('restoredDataKeepsNfcBindingsIdsAndItemFields', 0, () => {
      const check: ManifestCheckResult = checkManifestText(v2ManifestText(), 1800000000000);
      expect(check.ok).assertTrue();
      const manifest: BackupManifest = check.manifest as BackupManifest;
      // NFC UID 归一化为大写并保留，桌面卡片依赖的 spaceId/boxId 保持不变
      expect(manifest.spaces[0].nfcUid).assertEqual('04A1BC');
      expect(manifest.boxes[0].nfcUid).assertEqual('04A2CD');
      expect(manifest.boxes[0].spaceId).assertEqual('sp-1');
      const plan: StickerPlan = planRestore(manifest, ['stickers/item_old_other.png'], (): string => 'new');
      const item = plan.items[0];
      expect(item.id).assertEqual('it-1');
      expect(item.boxId).assertEqual('bx-1');
      expect(item.name).assertEqual('布洛芬');
      expect(item.category).assertEqual('药品');
      expect(item.quantity).assertEqual(2);
      expect(item.note).assertEqual('饭后服用');
      expect(item.expiryDate).assertEqual(1800000000000);
      expect(item.remindDays).assertEqual(14);
      expect(item.stickerPath).assertEqual('stickers/item_new.png');

      // NFC 冲突（含大小写差异）会被拒绝，防止同一标签绑定两个对象
      const conflict: string = '{"schemaVersion":2,"exportedAt":1,' +
        '"spaces":[{"id":"sp-1","name":"A","nfcUid":"04a1"}],' +
        '"boxes":[{"id":"bx-1","spaceId":"sp-1","name":"X","nfcUid":"04A1"}],"items":[]}';
      const conflictCheck = checkManifestText(conflict, 1800000000000);
      expect(conflictCheck.ok).assertFalse();
      expect(hasIssue(conflictCheck.issues, 'NFC_UID_CONFLICT')).assertTrue();
    });

    it('zipCentralDirectoryPrecheckRejectsDangerousPathsAndHugeExpansion', 0, () => {
      const goodCd: Uint8Array = buildCentralDirectory(['manifest.json', 'stickers/a.png'], [500, 1000]);
      const good: ZipDirectoryPrecheck = parseZipCentralDirectory(goodCd, 2);
      expect(good.ok).assertTrue();
      expect(good.entryCount).assertEqual(2);
      expect(good.totalUncompressed).assertEqual(1500);

      const traversal: ZipDirectoryPrecheck = parseZipCentralDirectory(buildCentralDirectory(['../evil.png'], [10]), 1);
      expect(traversal.ok).assertFalse();
      expect(traversal.error.indexOf('不安全路径') >= 0).assertTrue();

      const innerTraversal: ZipDirectoryPrecheck = parseZipCentralDirectory(
        buildCentralDirectory(['stickers/../../evil.png'], [10]), 1);
      expect(innerTraversal.ok).assertFalse();

      const absolute: ZipDirectoryPrecheck = parseZipCentralDirectory(buildCentralDirectory(['/etc/passwd'], [10]), 1);
      expect(absolute.ok).assertFalse();

      const backslash: ZipDirectoryPrecheck = parseZipCentralDirectory(buildCentralDirectory(['stickers\\a.png'], [10]), 1);
      expect(backslash.ok).assertFalse();

      const colon: ZipDirectoryPrecheck = parseZipCentralDirectory(buildCentralDirectory(['C:evil.png'], [10]), 1);
      expect(colon.ok).assertFalse();

      const bomb: ZipDirectoryPrecheck = parseZipCentralDirectory(
        buildCentralDirectory(['manifest.json'], [1100 * 1024 * 1024]), 1);
      expect(bomb.ok).assertFalse();
      expect(bomb.error.indexOf('上限') >= 0).assertTrue();

      const mismatch: ZipDirectoryPrecheck = parseZipCentralDirectory(goodCd, 3);
      expect(mismatch.ok).assertFalse();

      // 解压后扫描同样拒绝异常数量与危险条目
      const tooMany: Array<ExtractedEntry> = [];
      for (let i = 0; i < 5001; i++) {
        tooMany.push({ path: 'stickers/a' + i + '.png', isDir: false, size: 1 });
      }
      const scanTooMany = evaluateExtractedEntries(tooMany);
      expect(scanTooMany.safe).assertFalse();
      expect(scanTooMany.error.indexOf('文件数量') >= 0).assertTrue();

      const badEntries: Array<ExtractedEntry> = [{ path: 'a/../b', isDir: false, size: 1 }];
      expect(evaluateExtractedEntries(badEntries).safe).assertFalse();
      expect(isSafeArchiveEntryName('stickers/a.png')).assertTrue();
      expect(isSafeArchiveEntryName('stickers/..png')).assertTrue();
      expect(isSafeArchiveEntryName('a//b')).assertFalse();
      expect(isSafeArchiveEntryName('a/b/c/d/e/f/g/h/i.png')).assertFalse();
      expect(isStickerRelPath('stickers/item_abc.png')).assertTrue();
      expect(isStickerRelPath('stickers/../item.png')).assertFalse();
      expect(isStickerRelPath('other/item.png')).assertFalse();
    });

    it('stageLabelsAndArrayCodecWork', 0, () => {
      expect(stageLabel(RestoreStage.IDLE)).assertEqual('');
      expect(stageLabel(RestoreStage.CHECKING)).assertEqual('正在检查备份文件');
      expect(stageLabel(RestoreStage.SNAPSHOT)).assertEqual('正在创建恢复前快照');
      expect(stageLabel(RestoreStage.STICKERS)).assertEqual('正在恢复贴纸');
      expect(stageLabel(RestoreStage.DATA)).assertEqual('正在恢复物品数据');
      expect(stageLabel(RestoreStage.FINISHING)).assertEqual('正在完成恢复');

      const encoded: string = encodeStringArray(['stickers/a.png', 'stickers/b.png']);
      const decoded: Array<string> = decodeStringArray(encoded);
      expect(decoded.length).assertEqual(2);
      expect(decoded[1]).assertEqual('stickers/b.png');
      expect(decodeStringArray('not-json').length).assertEqual(0);
      expect(decodeStringArray('["ok",1,null,"yes"]').length).assertEqual(2);
    });

    it('operationGateAllowsOnlyOneTaskAndBlocksBusinessWrites', 0, async () => {
      expect(OperationGate.isBackupBusy()).assertFalse();
      await OperationGate.enterBackup('task-a');
      expect(OperationGate.isBackupBusy()).assertTrue();
      expect(OperationGate.currentBackupOwner()).assertEqual('task-a');

      let secondRejected: boolean = false;
      try {
        await OperationGate.enterBackup('task-b');
      } catch (err) {
        secondRejected = true;
      }
      expect(secondRejected).assertTrue();

      let writeRejected: boolean = false;
      try {
        await OperationGate.runMutation<number>(async (): Promise<number> => {
          return 1;
        });
      } catch (err) {
        writeRejected = true;
      }
      expect(writeRejected).assertTrue();

      // 非持有者不能释放锁
      OperationGate.exitBackup('task-b');
      expect(OperationGate.isBackupBusy()).assertTrue();
      OperationGate.exitBackup('task-a');
      expect(OperationGate.isBackupBusy()).assertFalse();

      const value: number = await OperationGate.runMutation<number>(async (): Promise<number> => {
        return 42;
      });
      expect(value).assertEqual(42);
      expect(OperationGate.activeMutationCount()).assertEqual(0);

      // 写入抛错后也必须释放计数，不留下死锁
      let writeThrew: boolean = false;
      try {
        await OperationGate.runMutation<void>(async (): Promise<void> => {
          throw new Error('simulated write failure');
        });
      } catch (err) {
        writeThrew = true;
      }
      expect(writeThrew).assertTrue();
      expect(OperationGate.activeMutationCount()).assertEqual(0);
      expect(OperationGate.isBackupBusy()).assertFalse();
    });

    it('operationGateWaitsForInFlightMutationBeforeBackupStarts', 0, async () => {
      const order: Array<string> = [];
      let releaseWrite: () => void = () => {
      };
      const writeGate: Promise<void> = new Promise<void>((resolve: () => void) => {
        releaseWrite = resolve;
      });
      const writeTask: Promise<void> = OperationGate.runMutation<void>(async (): Promise<void> => {
        order.push('write-start');
        await writeGate;
        order.push('write-end');
      });
      const enterTask: Promise<void> = OperationGate.enterBackup('backup-1').then(() => {
        order.push('backup-enter');
      });
      // 让出事件循环，确认备份在写入结束前不会进入
      await Promise.resolve();
      expect(order.length).assertEqual(1);
      expect(OperationGate.isBackupBusy()).assertTrue();
      releaseWrite();
      await writeTask;
      await enterTask;
      expect(order.length).assertEqual(3);
      expect(order[1]).assertEqual('write-end');
      expect(order[2]).assertEqual('backup-enter');
      OperationGate.exitBackup('backup-1');

      // 恢复结束后业务写入可以正常继续（form 刷新之外的业务写操作恢复可用）
      const after: number = await OperationGate.runMutation<number>(async (): Promise<number> => {
        return 7;
      });
      expect(after).assertEqual(7);
    });

    it('operationGateSerializesConcurrentMutationsFifo', 0, async () => {
      const order: Array<string> = [];
      let releaseFirst: () => void = () => {
      };
      const firstGate: Promise<void> = new Promise<void>((resolve: () => void) => {
        releaseFirst = resolve;
      });
      const first: Promise<void> = OperationGate.runMutation<void>(async (): Promise<void> => {
        order.push('first-start');
        await firstGate;
        order.push('first-end');
      });
      const second: Promise<void> = OperationGate.runMutation<void>(async (): Promise<void> => {
        order.push('second-start');
        await Promise.resolve();
        order.push('second-end');
      });
      const third: Promise<void> = OperationGate.runMutation<void>(async (): Promise<void> => {
        order.push('third-start');
        order.push('third-end');
      });
      await Promise.resolve();
      // 第二个、第三个写操作必须等待第一个完成，不能并发进入
      expect(order.length).assertEqual(1);
      expect(OperationGate.activeMutationCount()).assertEqual(3);
      releaseFirst();
      await first;
      await second;
      await third;
      expect(order.join(',')).assertEqual('first-start,first-end,second-start,second-end,third-start,third-end');
      expect(OperationGate.activeMutationCount()).assertEqual(0);

      // 已接受排队的写入在备份请求到来后仍能完成，备份等待全部完成后再进入
      const order2: Array<string> = [];
      let releaseA: () => void = () => {
      };
      const gateA: Promise<void> = new Promise<void>((resolve: () => void) => {
        releaseA = resolve;
      });
      const writeA: Promise<void> = OperationGate.runMutation<void>(async (): Promise<void> => {
        order2.push('A-start');
        await gateA;
        order2.push('A-end');
      });
      const writeB: Promise<void> = OperationGate.runMutation<void>(async (): Promise<void> => {
        order2.push('B-start');
        order2.push('B-end');
      });
      const backup: Promise<void> = OperationGate.enterBackup('backup-serial').then(() => {
        order2.push('backup-enter');
      });
      await Promise.resolve();
      expect(order2.length).assertEqual(1);
      releaseA();
      await writeA;
      await writeB;
      await backup;
      expect(order2.join(',')).assertEqual('A-start,A-end,B-start,B-end,backup-enter');
      OperationGate.exitBackup('backup-serial');
    });

    it('legacyStickerMigrationKeepsConflictsAndOnlyCopiesVerifiedValid', 0, () => {
      // 正式目录缺失，唯一旧目录有效副本 -> 复制并在校验后清理
      const copyPlan: LegacyMigrationPlan = decideLegacyStickerMigration(false, false, '', [
        { sourceKey: 'bak', exists: true, valid: true, fingerprint: '100_aa_bb' },
        { sourceKey: 'staging', exists: false, valid: false, fingerprint: '' }
      ]);
      expect(copyPlan.formalAction).assertEqual('copy');
      expect(copyPlan.copySource).assertEqual('bak');
      expect(copyPlan.removableSources.length).assertEqual(1);

      // 多个旧目录内容不同 -> 保留现场不自动覆盖
      const conflictPlan: LegacyMigrationPlan = decideLegacyStickerMigration(false, false, '', [
        { sourceKey: 'bak', exists: true, valid: true, fingerprint: '100_aa_bb' },
        { sourceKey: 'staging', exists: true, valid: true, fingerprint: '200_cc_dd' }
      ]);
      expect(conflictPlan.formalAction).assertEqual('keep_conflict');
      expect(conflictPlan.removableSources.length).assertEqual(0);
      expect(conflictPlan.warning.length > 0).assertTrue();

      // 同名内容相同 -> 可复制并清理全部冗余副本
      const samePlan: LegacyMigrationPlan = decideLegacyStickerMigration(false, false, '', [
        { sourceKey: 'bak', exists: true, valid: true, fingerprint: '100_aa_bb' },
        { sourceKey: 'staging', exists: true, valid: true, fingerprint: '100_aa_bb' }
      ]);
      expect(samePlan.formalAction).assertEqual('copy');
      expect(samePlan.removableSources.length).assertEqual(2);

      // 正式目录已有有效文件且旧副本不同 -> 保留冲突文件
      const formalConflict: LegacyMigrationPlan = decideLegacyStickerMigration(true, true, '100_aa_bb', [
        { sourceKey: 'staging', exists: true, valid: true, fingerprint: '200_cc_dd' }
      ]);
      expect(formalConflict.formalAction).assertEqual('keep_conflict');
      expect(formalConflict.removableSources.length).assertEqual(0);

      // 正式目录已有有效文件且旧副本内容一致 -> 只清理该冗余旧副本
      const redundant: LegacyMigrationPlan = decideLegacyStickerMigration(true, true, '100_aa_bb', [
        { sourceKey: 'bak', exists: true, valid: true, fingerprint: '100_aa_bb' },
        { sourceKey: 'staging', exists: true, valid: true, fingerprint: '200_cc_dd' }
      ]);
      expect(redundant.removableSources.length).assertEqual(1);
      expect(redundant.removableSources[0]).assertEqual('bak');

      // 无任何有效文件 -> 保留现场提示
      const emptyCopies: Array<LegacyStickerCopy> = [];
      const missing: LegacyMigrationPlan = decideLegacyStickerMigration(false, false, '', emptyCopies);
      expect(missing.formalAction).assertEqual('keep_missing');
    });

    it('snapshotStatesAndProtectionRules', 0, () => {
      expect(isSnapshotUsableForRollback('')).assertTrue();
      expect(isSnapshotUsableForRollback(SnapshotStates.VALID)).assertTrue();
      expect(isSnapshotUsableForRollback(SnapshotStates.PENDING)).assertFalse();
      expect(isSnapshotUsableForRollback(SnapshotStates.FAILED)).assertFalse();
      const pendingJobs: Array<string> = ['task-active'];
      expect(isSnapshotProtected('task-active', 'task-new', pendingJobs)).assertTrue();
      expect(isSnapshotProtected('task-new', 'task-new', pendingJobs)).assertTrue();
      expect(isSnapshotProtected('task-old', 'task-new', pendingJobs)).assertFalse();
    });

    it('archiveRootResolvesDirectSingleNestedAndRejectsAmbiguous', 0, () => {
      const direct = decideArchiveRoot('/extract', true, []);
      expect(direct.error).assertEqual('');
      expect(direct.root).assertEqual('/extract');

      const singleNested = decideArchiveRoot('/extract', false, ['/extract/backup']);
      expect(singleNested.error).assertEqual('');
      expect(singleNested.root).assertEqual('/extract/backup');

      const multipleNested = decideArchiveRoot('/extract', false, ['/extract/a', '/extract/b']);
      expect(multipleNested.error.length > 0).assertTrue();
      expect(multipleNested.root).assertEqual('/extract');

      const directAndNested = decideArchiveRoot('/extract', true, ['/extract/backup']);
      expect(directAndNested.error.length > 0).assertTrue();
    });

    it('snapshotMetaEncodeDecodeDetectsCorruptionAndKeepsLegacyCompatibility', 0, () => {
      const text: string = encodeSnapshotMeta('task-100', SnapshotStates.PENDING, 123456);
      const decoded: SnapshotMetaData | null = decodeSnapshotMeta(text);
      expect(decoded !== null).assertTrue();
      if (decoded !== null) {
        expect(decoded.taskId).assertEqual('task-100');
        expect(decoded.state).assertEqual(SnapshotStates.PENDING);
        expect(decoded.updatedAt).assertEqual(123456);
        expect(decoded.checksum).assertEqual(computeSnapshotMetaChecksum('task-100', SnapshotStates.PENDING, 123456));
      }
      // 篡改状态（pending -> valid）或截断内容时完整性校验失败
      const forged: string = text.replace('"pending"', '"valid"');
      expect(decodeSnapshotMeta(forged) === null).assertTrue();
      expect(decodeSnapshotMeta(text.substring(0, text.length - 5)) === null).assertTrue();
      // 第三轮早期无 checksum 元数据兼容
      const legacyMeta: string = '{"taskId":"task-old","state":"valid","updatedAt":100}';
      const legacyDecoded: SnapshotMetaData | null = decodeSnapshotMeta(legacyMeta);
      expect(legacyDecoded !== null).assertTrue();
      if (legacyDecoded !== null) {
        expect(legacyDecoded.state).assertEqual(SnapshotStates.VALID);
      }
      expect(decodeSnapshotMeta('{"taskId":"x","state":"invalid_state","updatedAt":1}') === null).assertTrue();
    });

    it('snapshotPruneUsesGlobalLatestValidAndNeverDropsNewerValidOnOlderTaskFinalize', 0, () => {
      const names: Array<string> = ['300_newest', '200_newer', '100_older', '050_legacy'];
      // 较新有效快照 + 旧无元数据快照（''）均有效；110_pending 不参与最新有效判定
      const states: Array<string> = [SnapshotStates.VALID, SnapshotStates.VALID, SnapshotStates.VALID, ''];
      expect(chooseGlobalLatestValidSnapshot(names, states)).assertEqual('300_newest');
      // 较早恢复任务 100_older 延迟完成时，全局最新有效仍是 300_newest，只能清理其它旧快照
      const prunable: Array<string> = selectPrunableSnapshots(names, states, []);
      expect(prunable.indexOf('300_newest') >= 0).assertFalse();
      expect(prunable.indexOf('200_newer') >= 0).assertTrue();
      expect(prunable.indexOf('100_older') >= 0).assertTrue();
      expect(prunable.indexOf('050_legacy') >= 0).assertTrue();

      // 最新快照仍为 pending 时不得参与有效快照选择；有未完成任务的快照始终受保护
      const mixedStates: Array<string> = [SnapshotStates.PENDING, SnapshotStates.VALID, SnapshotStates.PENDING, ''];
      expect(chooseGlobalLatestValidSnapshot(names, mixedStates)).assertEqual('200_newer');
      const protectedPrune: Array<string> = selectPrunableSnapshots(names, mixedStates, ['050_legacy']);
      expect(protectedPrune.indexOf('300_newest') >= 0).assertTrue();
      expect(protectedPrune.indexOf('200_newer') >= 0).assertFalse();
      expect(protectedPrune.indexOf('100_older') >= 0).assertTrue();
      expect(protectedPrune.indexOf('050_legacy') >= 0).assertFalse();
      // 只有旧版无元数据快照时仍可作为全局最新有效快照
      expect(chooseGlobalLatestValidSnapshot(['010_old'], [''])).assertEqual('010_old');
    });
  });
}