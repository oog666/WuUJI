import { afterEach, beforeAll, describe, expect, it } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { zlib } from '@kit.BasicServicesKit';
import { Context } from '@kit.AbilityKit';
import { ArchiveBackupService } from '../../../main/ets/services/ArchiveBackupService';
import { SpotBoxRepository } from '../../../main/ets/data/SpotBoxRepository';
import { RdbHelper } from '../../../main/ets/data/RdbHelper';
import { PathConstants } from '../../../main/ets/common/Constants';
import {
  SnapshotInfo,
  BoxEntity,
  ImportPreparation,
  ItemEntity,
  RestoreJobEntity,
  RestoreOutcome,
  RestoreProgress,
  RestoreStage,
  RestoreSummary,
  SpaceEntity
} from '../../../main/ets/common/Types';

const TINY_PNG_BASE64: string =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

function ensureDir(path: string): void {
  try {
    if (!fileIo.accessSync(path)) {
      fileIo.mkdirSync(path, true);
    }
  } catch (err) {
    // ignore
  }
}

function writeText(path: string, text: string): void {
  const file: fileIo.File = fileIo.openSync(path,
    fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
  try {
    fileIo.writeSync(file.fd, text);
  } finally {
    fileIo.closeSync(file);
  }
}

function writeBytes(path: string, bytes: Uint8Array): void {
  const file: fileIo.File = fileIo.openSync(path,
    fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
  try {
    const buffer: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
    fileIo.writeSync(file.fd, buffer);
  } finally {
    fileIo.closeSync(file);
  }
}

/** 在应用缓存目录里构造一个最小但合法的 .sboxzip（单收纳处/单盒/单物品/一张真实可解码 PNG）。 */
async function makeArchive(context: Context, tag: string, itemName: string): Promise<string> {
  const ts: number = Date.now();
  const srcDir: string = `${context.cacheDir}/fault_src_${tag}_${ts}`;
  const stickersDir: string = `${srcDir}/stickers`;
  ensureDir(srcDir);
  ensureDir(stickersDir);
  const manifest: string = '{"schemaVersion":2,"appVersion":"1.1.0","exportedAt":' + ts + ',' +
    '"spaces":[{"id":"sp-fi","name":"故障注入收纳处","createdAt":' + ts + ',"updatedAt":' + ts + '}],' +
    '"boxes":[{"id":"bx-fi","spaceId":"sp-fi","name":"故障注入盒","createdAt":' + ts + ',"updatedAt":' + ts + '}],' +
    '"items":[{"id":"it-fi-' + tag + '","boxId":"bx-fi","name":"' + itemName + '","category":"测试",' +
    '"quantity":1,"stickerPath":"stickers/original.png","createdAt":' + ts + ',"updatedAt":' + ts + '}],' +
    '"stickerFiles":["stickers/original.png"]}';
  writeText(`${srcDir}/manifest.json`, manifest);
  const pngBytes: Uint8Array = new util.Base64Helper().decodeSync(TINY_PNG_BASE64);
  writeBytes(`${stickersDir}/original.png`, pngBytes);
  const zipPath: string = `${context.cacheDir}/fault_archive_${tag}_${ts}.zip`;
  const archivePath: string = `${context.cacheDir}/fault_archive_${tag}_${ts}.sboxzip`;
  const options: zlib.Options = { level: zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION };
  await zlib.compressFile(srcDir, zipPath, options);
  fileIo.renameSync(zipPath, archivePath);
  try {
    fileIo.rmdirSync(srcDir);
  } catch (err) {
    // ignore
  }
  return archivePath;
}

async function prepareArchive(context: Context, tag: string, itemName: string): Promise<ImportPreparation> {
  const zipPath: string = await makeArchive(context, tag, itemName);
  const preparation = await ArchiveBackupService.prepareImportFromZipFile(context, zipPath, '故障注入测试归档');
  if (!preparation.ok) {
    throw new Error(`测试归档预检失败：${preparation.issues.map(issue => issue.message).join('；')}`);
  }
  return preparation;
}

async function restoreArchive(context: Context, tag: string, itemName: string): Promise<RestoreOutcome> {
  const prep: ImportPreparation = await prepareArchive(context, tag, itemName);
  expect(prep.ok).assertTrue();
  expect(prep.preview !== null).assertTrue();
  return await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
}

function firstItem(items: Array<ItemEntity>): ItemEntity {
  expect(items.length > 0).assertTrue();
  return items[0];
}

async function jobOf(context: Context, taskId: string): Promise<RestoreJobEntity> {
  const job: RestoreJobEntity | null = await SpotBoxRepository.getRestoreJob(context, taskId);
  expect(job !== null).assertTrue();
  return job as RestoreJobEntity;
}

async function latestSnapshotTaskId(context: Context): Promise<string> {
  const info: SnapshotInfo | null = await ArchiveBackupService.getLatestSnapshotInfo(context);
  expect(info !== null).assertTrue();
  return info !== null ? info.taskId : '';
}

export default function backupFaultInjectionTest() {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  let context: Context = delegator.getAppContext();

  describe('backupFaultInjectionTest', () => {
    beforeAll(async () => {
      const ability = await delegator.getCurrentTopAbility();
      context = ability.context;
      await RdbHelper.getStore(context);
      ArchiveBackupService.setFaultHooks(null);
    });

    afterEach(() => {
      ArchiveBackupService.setFaultHooks(null);
    });

    it('normalImportCommitsDataWritesSnapshotAndCompletesJob', 0, async () => {
      const stages: Array<number> = [];
      const prep: ImportPreparation = await prepareArchive(context, 'normal', '正常导入物品');
      expect(prep.ok).assertTrue();
      const preview = prep.preview;
      expect(preview !== null).assertTrue();
      if (preview !== null) {
        expect(preview.spaceCount).assertEqual(1);
        expect(preview.boxCount).assertEqual(1);
        expect(preview.itemCount).assertEqual(1);
        expect(preview.stickerCount).assertEqual(1);
      }
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId,
        (stage: number): void => {
          stages.push(stage);
        });
      expect(outcome.success).assertTrue();
      expect(stages.indexOf(RestoreStage.SNAPSHOT) >= 0).assertTrue();
      expect(stages.indexOf(RestoreStage.STICKERS) >= 0).assertTrue();
      expect(stages.indexOf(RestoreStage.DATA) >= 0).assertTrue();
      expect(stages.indexOf(RestoreStage.FINISHING) >= 0).assertTrue();

      const spaces: Array<SpaceEntity> = await SpotBoxRepository.allSpaces(context);
      const boxes: Array<BoxEntity> = await SpotBoxRepository.allBoxes(context);
      const items: Array<ItemEntity> = await SpotBoxRepository.allItems(context);
      expect(spaces.length).assertEqual(1);
      expect(boxes.length).assertEqual(1);
      expect(items.length).assertEqual(1);
      const item: ItemEntity = items[0];
      expect(item.id).assertEqual('it-fi-normal');
      expect(item.name).assertEqual('正常导入物品');
      expect(item.stickerPath !== 'stickers/original.png').assertTrue();
      expect(item.stickerPath.startsWith('stickers/item_')).assertTrue();
      expect(fileIo.accessSync(`${context.filesDir}/${item.stickerPath}`)).assertTrue();

      const job: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(job.progress).assertEqual(RestoreProgress.COMPLETED);
      expect(job.sourceLabel).assertEqual('故障注入测试归档');
      const snapshot = await ArchiveBackupService.getLatestSnapshotInfo(context);
      expect(snapshot !== null).assertTrue();
      const summary: RestoreSummary = outcome.summary;
      expect(summary.stickerCount).assertEqual(1);
    });

    it('stickerCopyFaultInjectedAbortsAndKeepsOriginalData', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'baseSticker', '基线物品');
      expect(baseline.success).assertTrue();
      const baselineItems: Array<ItemEntity> = await SpotBoxRepository.allItems(context);
      const oldRel: string = firstItem(baselineItems).stickerPath;
      expect(fileIo.accessSync(`${context.filesDir}/${oldRel}`)).assertTrue();

      const prep: ImportPreparation = await prepareArchive(context, 'faultSticker', '故障贴纸物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        afterStickerCopied: (copiedCount: number, relPath: string): void => {
          throw new Error(`注入故障：复制第 ${copiedCount} 张贴纸（${relPath}）后中断`);
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      expect(outcome.success).assertFalse();
      expect(outcome.failedStage).assertEqual(RestoreStage.STICKERS);
      expect(outcome.dataState.indexOf('原有') >= 0).assertTrue();

      const itemsAfter: Array<ItemEntity> = await SpotBoxRepository.allItems(context);
      const kept: ItemEntity = firstItem(itemsAfter);
      expect(kept.id).assertEqual('it-fi-baseSticker');
      expect(kept.name).assertEqual('基线物品');
      expect(kept.stickerPath).assertEqual(oldRel);
      expect(fileIo.accessSync(`${context.filesDir}/${oldRel}`)).assertTrue();

      const job: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(job.progress).assertEqual(RestoreProgress.ABORTED);
      for (let i = 0; i < job.newStickerPaths.length; i++) {
        expect(fileIo.accessSync(`${context.filesDir}/${job.newStickerPaths[i]}`)).assertFalse();
      }
    });

    it('databaseCommitFaultInjectedRollsBackAndKeepsOriginalData', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'baseDb', '基线物品');
      expect(baseline.success).assertTrue();
      const oldRel: string = firstItem(await SpotBoxRepository.allItems(context)).stickerPath;

      const prep: ImportPreparation = await prepareArchive(context, 'faultDb', '故障事务物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        beforeDatabaseCommit: (): void => {
          throw new Error('注入故障：数据库事务提交前失败');
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      expect(outcome.success).assertFalse();
      expect(outcome.failedStage).assertEqual(RestoreStage.DATA);
      expect(outcome.dataState.indexOf('回滚') >= 0).assertTrue();

      const itemsAfter: Array<ItemEntity> = await SpotBoxRepository.allItems(context);
      const kept: ItemEntity = firstItem(itemsAfter);
      expect(kept.id).assertEqual('it-fi-baseDb');
      expect(kept.stickerPath).assertEqual(oldRel);
      expect(fileIo.accessSync(`${context.filesDir}/${oldRel}`)).assertTrue();

      const job: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(job.progress).assertEqual(RestoreProgress.ABORTED);
      for (let i = 0; i < job.newStickerPaths.length; i++) {
        expect(fileIo.accessSync(`${context.filesDir}/${job.newStickerPaths[i]}`)).assertFalse();
      }
    });

    it('cleanupFaultAfterCommitLeavesPendingJobAndStartupRecoveryCompletes', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'baseCleanup', '基线物品');
      expect(baseline.success).assertTrue();
      const oldRel: string = firstItem(await SpotBoxRepository.allItems(context)).stickerPath;

      const prep: ImportPreparation = await prepareArchive(context, 'faultCleanup', '提交后清理中断物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        beforeCleanupFile: (relPath: string): void => {
          throw new Error(`注入故障：清理旧贴纸 ${relPath} 前中断`);
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      expect(outcome.success).assertTrue();
      expect(outcome.cleanupPending).assertTrue();
      expect(fileIo.accessSync(`${context.filesDir}/${oldRel}`)).assertTrue();

      const committedItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(committedItem.id).assertEqual('it-fi-faultCleanup');
      const newRel: string = committedItem.stickerPath;
      expect(newRel !== oldRel).assertTrue();
      expect(fileIo.accessSync(`${context.filesDir}/${newRel}`)).assertTrue();
      const pendingJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(pendingJob.progress).assertEqual(RestoreProgress.DB_COMMITTED);

      // 模拟下一次应用启动：幂等恢复清理必须完成，且绝不删除新数据引用的贴纸
      await ArchiveBackupService.recoverPendingTasks(context);
      const doneJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(doneJob.progress).assertEqual(RestoreProgress.COMPLETED);
      expect(fileIo.accessSync(`${context.filesDir}/${oldRel}`)).assertFalse();
      expect(fileIo.accessSync(`${context.filesDir}/${newRel}`)).assertTrue();
      const finalItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(finalItem.stickerPath).assertEqual(newRel);
    });

    it('repeatedImportOfSameArchiveProducesDifferentUniqueStickerPaths', 0, async () => {
      const completedFirst: RestoreOutcome = await restoreArchive(context, 'repeatFirst', '重复导入第一次');
      expect(completedFirst.success).assertTrue();
      const rel1: string = firstItem(await SpotBoxRepository.allItems(context)).stickerPath;

      const zipPath: string = await makeArchive(context, 'repeatSame', '重复导入第二次');
      const prep1: ImportPreparation = await ArchiveBackupService.prepareImportFromZipFile(context, zipPath, '重复归档');
      expect(prep1.ok).assertTrue();
      const out1: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep1.taskId);
      expect(out1.success).assertTrue();
      const rel2: string = firstItem(await SpotBoxRepository.allItems(context)).stickerPath;

      const prep2: ImportPreparation = await ArchiveBackupService.prepareImportFromZipFile(context, zipPath, '重复归档');
      expect(prep2.ok).assertTrue();
      const out2: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep2.taskId);
      expect(out2.success).assertTrue();
      const rel3: string = firstItem(await SpotBoxRepository.allItems(context)).stickerPath;

      expect(rel2 !== rel1).assertTrue();
      expect(rel3 !== rel2).assertTrue();
      expect(rel3 !== rel1).assertTrue();
      expect(fileIo.accessSync(`${context.filesDir}/${rel3}`)).assertTrue();
      expect(fileIo.accessSync(`${context.filesDir}/${rel2}`)).assertFalse();
      expect(fileIo.accessSync(`${context.filesDir}/${rel1}`)).assertFalse();
    });

    it('postCommitCallThrowsButRecheckSeesCommittedKeepsNewDataAndStickers', 0, async () => {
      await restoreArchive(context, 'basePostCommit', '基线物品');
      const prep: ImportPreparation = await prepareArchive(context, 'faultPostCommit', '提交后抛错物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        afterDatabaseCommitCall: (): void => {
          throw new Error('注入故障：数据库已提交，但提交调用返回后抛错');
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      // 重查任务记录已为 DB_COMMITTED，必须判定为 committed，不得误删新贴纸或回滚
      expect(outcome.success).assertTrue();
      const item: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(item.id).assertEqual('it-fi-faultPostCommit');
      expect(fileIo.accessSync(`${context.filesDir}/${item.stickerPath}`)).assertTrue();
      const job: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(job.progress).assertEqual(RestoreProgress.COMPLETED);
    });

    it('commitStateUnknownKeepsJobAndNewStickersThenStartupRecoveryConverges', 0, async () => {
      await restoreArchive(context, 'baseUnknown', '基线物品');
      const prep: ImportPreparation = await prepareArchive(context, 'faultUnknown', '提交状态未知物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        afterDatabaseCommitCall: (): void => {
          throw new Error('注入故障：提交返回后抛错');
        },
        beforeRestoreJobRecheck: (): void => {
          throw new Error('注入故障：提交状态重查失败');
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      expect(outcome.success).assertFalse();
      expect(outcome.dataState.indexOf('待确认') >= 0).assertTrue();
      // 状态未知：绝不能删除新贴纸，也不能把 DB_COMMITTED 降级或标记为已回滚
      const committedItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(committedItem.id).assertEqual('it-fi-faultUnknown');
      const newRel: string = committedItem.stickerPath;
      expect(fileIo.accessSync(`${context.filesDir}/${newRel}`)).assertTrue();
      const pendingJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(pendingJob.progress).assertEqual(RestoreProgress.DB_COMMITTED);

      // 重启后自动核对：任务从 DB_COMMITTED 安全收敛 COMPLETED，新贴纸仍引用有效
      await ArchiveBackupService.recoverPendingTasks(context);
      const doneJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(doneJob.progress).assertEqual(RestoreProgress.COMPLETED);
      expect(fileIo.accessSync(`${context.filesDir}/${newRel}`)).assertTrue();
      const finalItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(finalItem.id).assertEqual('it-fi-faultUnknown');
      expect(finalItem.stickerPath).assertEqual(newRel);
    });

    it('abortReferenceReadFaultKeepsNewStickersAndJobPendingForNextStartup', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'baseAbortRef', '基线物品');
      expect(baseline.success).assertTrue();
      const oldRel: string = firstItem(await SpotBoxRepository.allItems(context)).stickerPath;

      const prep: ImportPreparation = await prepareArchive(context, 'faultAbortRef', '回滚引用读取失败物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        beforeDatabaseCommit: (): void => {
          throw new Error('注入故障：事务回滚');
        },
        beforeStickerReferenceRead: (purpose: string): void => {
          if (purpose === 'abort') {
            throw new Error('注入故障：回滚时读取贴纸引用失败');
          }
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      expect(outcome.success).assertFalse();
      expect(outcome.dataState.indexOf('保留') >= 0).assertTrue();
      const kept: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(kept.id).assertEqual('it-fi-baseAbortRef');
      expect(kept.stickerPath).assertEqual(oldRel);
      expect(fileIo.accessSync(`${context.filesDir}/${oldRel}`)).assertTrue();
      // 引用读取失败时不得按“候选路径全部删除”的旧回退逻辑误删，任务与贴纸均保留
      const pendingJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(pendingJob.progress).assertEqual(RestoreProgress.STICKERS_READY);
      expect(pendingJob.newStickerPaths.length > 0).assertTrue();
      for (let i = 0; i < pendingJob.newStickerPaths.length; i++) {
        expect(fileIo.accessSync(`${context.filesDir}/${pendingJob.newStickerPaths[i]}`)).assertTrue();
      }

      // 重启后引用读取恢复正常，未提交任务被安全中止，新建贴纸得到清理，原数据贴纸保留
      await ArchiveBackupService.recoverPendingTasks(context);
      const recoveredJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(recoveredJob.progress).assertEqual(RestoreProgress.ABORTED);
      for (let i = 0; i < recoveredJob.newStickerPaths.length; i++) {
        expect(fileIo.accessSync(`${context.filesDir}/${recoveredJob.newStickerPaths[i]}`)).assertFalse();
      }
      expect(fileIo.accessSync(`${context.filesDir}/${oldRel}`)).assertTrue();
      const finalItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(finalItem.id).assertEqual('it-fi-baseAbortRef');
    });

    it('snapshotMetaPendingWriteFailureAbortsBeforeDataChangeAndKeepsOldSnapshot', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'basePendingFail', '基线物品');
      expect(baseline.success).assertTrue();
      const oldItemId: string = firstItem(await SpotBoxRepository.allItems(context)).id;
      const oldSnapshotTaskId: string = await latestSnapshotTaskId(context);

      const prep: ImportPreparation = await prepareArchive(context, 'faultPendingMeta', '待确认元数据写入失败物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        beforeSnapshotMetaWrite: (taskId: string, state: string): void => {
          if (state === 'pending') {
            throw new Error('注入故障：PENDING 快照元数据写入失败');
          }
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      // 元数据写入失败必须返回失败，不能静默继续写入数据或清理历史快照
      expect(outcome.success).assertFalse();
      expect(outcome.failedStage).assertEqual(RestoreStage.SNAPSHOT);
      expect(outcome.message.indexOf('创建恢复前快照失败') >= 0).assertTrue();
      const keptItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(keptItem.id).assertEqual(oldItemId);
      expect(fileIo.accessSync(`${context.filesDir}/${keptItem.stickerPath}`)).assertTrue();
      expect(await latestSnapshotTaskId(context)).assertEqual(oldSnapshotTaskId);
    });

    it('snapshotBuildInterruptedAfterPendingPersistedIsNeverTreatedAsValid', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'baseBuildCrash', '基线物品');
      expect(baseline.success).assertTrue();
      const oldItemId: string = firstItem(await SpotBoxRepository.allItems(context)).id;
      const oldSnapshotTaskId: string = await latestSnapshotTaskId(context);

      const prep: ImportPreparation = await prepareArchive(context, 'faultBuildCrash', '快照生成中断物品');
      expect(prep.ok).assertTrue();
      let capturedMeta: string = '';
      let formalContentExistedAtPending: boolean = true;
      ArchiveBackupService.setFaultHooks({
        afterSnapshotStatePersisted: (taskId: string, state: string): void => {
          if (state === 'pending') {
            const dir: string = `${context.filesDir}/${PathConstants.SNAPSHOT_DIR}/${taskId}`;
            capturedMeta = fileIo.readTextSync(`${dir}/snapshot_meta.json`);
            formalContentExistedAtPending = fileIo.accessSync(`${dir}/${PathConstants.MANIFEST_NAME}`);
            throw new Error('注入故障：PENDING 元数据持久化后、写正式快照内容前应用中断');
          }
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      // PENDING 状态必须在任何正式快照内容（manifest）之前落盘且带完整性校验值
      expect(capturedMeta.indexOf('"state":"pending"') >= 0).assertTrue();
      expect(capturedMeta.indexOf('"checksum"') >= 0).assertTrue();
      expect(formalContentExistedAtPending).assertFalse();
      expect(outcome.success).assertFalse();
      expect(outcome.failedStage).assertEqual(RestoreStage.SNAPSHOT);
      const keptItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(keptItem.id).assertEqual(oldItemId);
      // 中断残留/清理后都不能影响上一份有效历史快照
      expect(await latestSnapshotTaskId(context)).assertEqual(oldSnapshotTaskId);
    });

    it('snapshotValidWriteFailureAfterCommitKeepsOldSnapshotAndJobRetryable', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'baseValidFail', '基线物品');
      expect(baseline.success).assertTrue();
      const oldSnapshotTaskId: string = await latestSnapshotTaskId(context);

      const prep: ImportPreparation = await prepareArchive(context, 'faultValidMeta', '有效化失败物品');
      expect(prep.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        beforeSnapshotMetaWrite: (taskId: string, state: string): void => {
          if (state === 'valid') {
            throw new Error('注入故障：VALID 快照元数据写入失败');
          }
        }
      });
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prep.taskId);
      ArchiveBackupService.setFaultHooks(null);
      expect(outcome.success).assertFalse();
      expect(outcome.failedStage).assertEqual(RestoreStage.FINISHING);
      expect(outcome.message.indexOf('快照有效化失败') >= 0).assertTrue();
      // 数据库已提交：新数据与新贴纸生效；但任务保持 DB_COMMITTED 可重试，旧有效快照仍是全局最新
      const newItem: ItemEntity = firstItem(await SpotBoxRepository.allItems(context));
      expect(newItem.id).assertEqual('it-fi-faultValidMeta');
      const newRel: string = newItem.stickerPath;
      expect(fileIo.accessSync(`${context.filesDir}/${newRel}`)).assertTrue();
      const pendingJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(pendingJob.progress).assertEqual(RestoreProgress.DB_COMMITTED);
      expect(pendingJob.errorMessage.indexOf('快照有效化失败') >= 0).assertTrue();
      expect(await latestSnapshotTaskId(context)).assertEqual(oldSnapshotTaskId);

      // 下次启动重试：先持久化 VALID，再清理并标记 COMPLETED
      await ArchiveBackupService.recoverPendingTasks(context);
      const doneJob: RestoreJobEntity = await jobOf(context, outcome.taskId);
      expect(doneJob.progress).assertEqual(RestoreProgress.COMPLETED);
      expect(await latestSnapshotTaskId(context)).assertEqual(outcome.taskId);
      expect(fileIo.accessSync(`${context.filesDir}/${newRel}`)).assertTrue();
    });

    it('delayedOlderRestoreFinalizeKeepsNewerValidSnapshot', 0, async () => {
      const baseline: RestoreOutcome = await restoreArchive(context, 'baseDelayOld', '基线物品');
      expect(baseline.success).assertTrue();

      // 较早任务 O：数据库提交后有效化失败，任务停留在 DB_COMMITTED，快照保持 pending
      const prepOld: ImportPreparation = await prepareArchive(context, 'faultDelayOld', '较早延迟任务');
      expect(prepOld.ok).assertTrue();
      ArchiveBackupService.setFaultHooks({
        beforeSnapshotMetaWrite: (taskId: string, state: string): void => {
          if (state === 'valid') {
            throw new Error('注入故障：较早任务快照有效化中断');
          }
        }
      });
      const oldOutcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(context, prepOld.taskId);
      ArchiveBackupService.setFaultHooks(null);
      expect(oldOutcome.success).assertFalse();
      const oldJobPending: RestoreJobEntity = await jobOf(context, oldOutcome.taskId);
      expect(oldJobPending.progress).assertEqual(RestoreProgress.DB_COMMITTED);

      // 较新任务 N 正常完成并成为全局最新有效快照（O 的待处理快照受保护）
      const newer: RestoreOutcome = await restoreArchive(context, 'newerValid', '较新完成物品');
      expect(newer.success).assertTrue();
      expect(await latestSnapshotTaskId(context)).assertEqual(newer.taskId);

      // 补偿较早任务 O：快照有效化后清理必须以全局最新有效快照 N 为依据，绝不删除 N
      await ArchiveBackupService.recoverPendingTasks(context);
      const oldJobDone: RestoreJobEntity = await jobOf(context, oldOutcome.taskId);
      expect(oldJobDone.progress).assertEqual(RestoreProgress.COMPLETED);
      expect(await latestSnapshotTaskId(context)).assertEqual(newer.taskId);
      expect(fileIo.accessSync(
        `${context.filesDir}/${PathConstants.SNAPSHOT_DIR}/${newer.taskId}/${PathConstants.MANIFEST_NAME}`)).assertTrue();
    });
  });
}
