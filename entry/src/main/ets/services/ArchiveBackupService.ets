import { Context } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { zlib } from '@kit.BasicServicesKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  BackupIssue,
  BackupManifest,
  BackupPreviewInfo,
  BoxEntity,
  ImportPreparation,
  ItemEntity,
  RestoreJobEntity,
  RestoreOutcome,
  RestoreProgress,
  RestoreStage,
  RestoreSummary,
  SnapshotInfo,
  SpaceEntity
} from '../common/Types';
import { BackupLimits, PathConstants } from '../common/Constants';
import { DateUtil } from '../common/DateUtil';
import { IdUtil } from '../common/IdUtil';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { OperationGate } from '../data/OperationGate';
import { RdbHelper } from '../data/RdbHelper';
import { ExpirySyncCoordinator } from './ExpirySyncCoordinator';
import {
  ArchiveEnvelope,
  ArchiveRootResolution,
  checkArchiveEnvelope,
  checkManifestText,
  checkStickerIntegrity,
  decideArchiveRoot,
  decideLegacyStickerMigration,
  decideRecovery,
  decodeSnapshotMeta,
  encodeSnapshotMeta,
  evaluateExtractedEntries,
  ExtractedEntry,
  hasPngSignature, mediaPaths, isManagedMediaRelPath, hasValidMediaSignature,
  buildV3Manifest,
  isPendingProgress,
  isSnapshotUsableForRollback,
  isStickerRelPath,
  LegacyMigrationPlan,
  LegacyStickerCopy,
  LegacyStickerDirs,
  ManifestCheckResult,
  parseZipCentralDirectory,
  planRestore,
  RecoveryDecision,
  selectPrunableSnapshots,
  SnapshotMetaData,
  SnapshotStates,
  StickerPlan,
  StickerProbe,
  ZipDirectoryPrecheck
} from './BackupRules';
import { filterDeletableStickerPaths } from './DeletionRules';

interface ExportBundle {
  zipPath: string;
  stagingDir: string;
  spaceCount: number;
  boxCount: number;
  itemCount: number;
  stickerCount: number;
}

interface PreparedSession {
  taskId: string;
  createdAt: number;
  sourceLabel: string;
  workDir: string;
  archiveRoot: string;
  cleanupPaths: Array<string>;
  manifest: BackupManifest;
  preview: BackupPreviewInfo;
  referencedStickerPaths: Array<string>;
}

interface ExtractedValidation {
  ok: boolean;
  issues: Array<BackupIssue>;
  manifest: BackupManifest | null;
  referencedStickerPaths: Array<string>;
  preview: BackupPreviewInfo | null;
  archiveRoot: string;
}

interface SnapshotBuildResult {
  dir: string;
  stickerCount: number;
}

/**
 * 故障注入钩子：仅用于自动化测试 / 故障注入验证，生产运行为 null。
 * 钩子内抛出的异常等价于对应阶段发生故障（复制中断、提交失败、清理中断等）。
 */
export interface RestoreFaultHooks {
  afterStickerCopied?: (copiedCount: number, relPath: string) => void;
  beforeDatabaseCommit?: () => void;
  /** 在事务已实际提交成功、replaceAllForRestore 返回后立刻触发；用于模拟“提交已成功但随后抛错” */
  afterDatabaseCommitCall?: () => void;
  afterDatabaseCommit?: () => void;
  /** 在重新读取 restore_jobs 核对提交状态前触发；用于模拟提交状态重新查询失败 */
  beforeRestoreJobRecheck?: () => void;
  /** 在读取贴纸引用关系前触发；用于模拟引用查询失败 */
  beforeStickerReferenceRead?: (purpose: string) => void;
  beforeCleanupFile?: (relPath: string) => void;
  /** 在写入快照元数据（pending/valid）前触发；用于模拟元数据写入失败 */
  beforeSnapshotMetaWrite?: (taskId: string, state: string) => void;
  /** 在快照元数据原子落盘并复核成功后触发；用于模拟元数据持久化后立即中断 */
  afterSnapshotStatePersisted?: (taskId: string, state: string) => void;
}

export class ArchiveBackupService {
  private static preparedSessions: Map<string, PreparedSession> = new Map<string, PreparedSession>();
  private static activePreparedTaskId: string = '';
  private static recoverPromise: Promise<void> | null = null;
  private static faultHooks: RestoreFaultHooks | null = null;
  private static legacyMigrationWarning: string = '';

  static getLegacyMigrationWarning(): string {
    return ArchiveBackupService.legacyMigrationWarning;
  }

  static clearLegacyMigrationWarning(): void {
    ArchiveBackupService.legacyMigrationWarning = '';
  }

  static setFaultHooks(hooks: RestoreFaultHooks | null): void {
    ArchiveBackupService.faultHooks = hooks;
  }

  // =========================================================================
  // 备份导出
  // =========================================================================

  static async exportBackup(context: Context): Promise<string> {
    const ts: number = Date.now();
    const owner: string = `export_${ts}`;
    try {
      await OperationGate.enterBackup(owner);
    } catch (err) {
      return `导出失败：${ArchiveBackupService.errorText(err)}`;
    }
    let bundle: ExportBundle | null = null;
    try {
      bundle = await ArchiveBackupService.buildArchive(context, ts);
      const zipPath: string = bundle.zipPath;
      const pickerOptions: picker.DocumentSaveOptions = {
        newFileNames: [`spotbox_backup_${DateUtil.formatCompactDate(ts)}.sboxzip`]
      };
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await documentPicker.save(pickerOptions);
      if (uris.length === 0) {
        ArchiveBackupService.cleanup(bundle.stagingDir, zipPath);
        return '已取消导出';
      }
      await ArchiveBackupService.writeFileToUri(zipPath, uris[0]);
      ArchiveBackupService.cleanup(bundle.stagingDir, zipPath);
      return `导出成功：${bundle.spaceCount} 个收纳处 / ${bundle.boxCount} 个收纳盒 / ${bundle.itemCount} 件物品 / ${bundle.stickerCount} 张贴纸`;
    } catch (err) {
      if (bundle !== null) {
        ArchiveBackupService.cleanup(bundle.stagingDir, bundle.zipPath);
      }
      return `导出失败：${ArchiveBackupService.errorText(err)}`;
    } finally {
      OperationGate.exitBackup(owner);
    }
  }

  static async requiresShareAuth(context: Context): Promise<boolean> {
    if (AppStorage.get<boolean>('appLockEnabled')) return true;
    try {
      const store = await RdbHelper.getStore(context);
      const rows = await store.querySql('SELECT 1 FROM spaces WHERE is_locked=1 UNION ALL ' +
        'SELECT 1 FROM boxes WHERE is_locked=1 LIMIT 1');
      try {
        return rows.goToNextRow();
      } finally {
        rows.close();
      }
    } catch {
      throw new Error('无法核实私密锁状态，已取消分享');
    }
  }

  static async buildArchiveForShare(context: Context, authorize?: () => Promise<boolean>): Promise<string> {
    const ts = Date.now();
    const owner = 'share_' + ts;
    await OperationGate.enterBackup(owner);
    let bundle: ExportBundle | null = null;
    try {
      // 独占期间复核权限，避免在检查与生成之间修改私密标记。
      if (await ArchiveBackupService.requiresShareAuth(context) && (!authorize || !await authorize())) return '';
      const dir = context.cacheDir + '/share_latest';
      ArchiveBackupService.recreateDir(dir);
      bundle = await ArchiveBackupService.buildArchive(context, ts);
      const path = dir + '/spotbox_backup_' + DateUtil.formatCompactDate(ts) + '_' + ts + '.sboxzip';
      fileIo.renameSync(bundle.zipPath, path);
      return path;
    } catch (error) {
      throw new Error('生成分享备份失败：' + ArchiveBackupService.errorText(error));
    } finally {
      if (bundle) ArchiveBackupService.cleanup(bundle.stagingDir, bundle.zipPath);
      OperationGate.exitBackup(owner);
    }
  }

  private static async buildArchive(context: Context, ts: number): Promise<ExportBundle> {
    const stagingDir: string = `${context.cacheDir}/export_${ts}`;
    const stickersDir: string = `${stagingDir}/stickers`;
    const zipPath: string = `${context.cacheDir}/export_${ts}.zip`;
    try {
      ArchiveBackupService.recreateDir(stagingDir);
      ArchiveBackupService.recreateDir(stickersDir);
      ArchiveBackupService.writeText(`${stickersDir}/${PathConstants.KEEP_FILE}`, '');

      const spaces: Array<SpaceEntity> = await SpotBoxRepository.allSpaces(context);
      const boxes: Array<BoxEntity> = await SpotBoxRepository.allBoxes(context);
      const items: Array<ItemEntity> = await SpotBoxRepository.allItems(context);

      const missing: Array<string> = [];
      for (const rel of mediaPaths(spaces, items)) {
        const src: string = `${context.filesDir}/${rel}`;
        const probe: StickerProbe = await ArchiveBackupService.probeSticker(rel, src);
        const checkError: string = ArchiveBackupService.probeIssue(probe);
        if (checkError.length > 0) {
          missing.push(`${rel}（${checkError}）`);
          continue;
        }
        try {
          ArchiveBackupService.ensureDir(stagingDir + '/' + rel.split('/')[0]);
          ArchiveBackupService.copyFileWithHandles(src, `${stagingDir}/${rel}`, BackupLimits.MAX_STICKER_BYTES);
        } catch (copyErr) {
          throw new Error(`复制贴纸失败（${rel}）：${ArchiveBackupService.errorText(copyErr)}`);
        }
      }
      if (missing.length > 0) {
        const first: string = missing[0];
        const more: string = missing.length > 1 ? ` 等共 ${missing.length} 个` : '';
        throw new Error(`检测到贴纸文件缺失或损坏（${first}${more}），已中止生成不完整备份，请先修复贴纸后再导出`);
      }
      const manifest = buildV3Manifest(spaces, boxes, items, await SpotBoxRepository.listCategories(context), ts);
      ArchiveBackupService.writeText(`${stagingDir}/${PathConstants.MANIFEST_NAME}`, JSON.stringify(manifest));

      // 导出前先对暂存目录执行与导入完全一致的完整性校验（实体字段、父子关系、PNG 可解码、文件数量/体积上限）
      const stageValidation: ExtractedValidation =
        await ArchiveBackupService.validateExtractedArchive(stagingDir, true, 1);
      if (!stageValidation.ok || stageValidation.manifest === null || stageValidation.preview === null) {
        throw new Error(`导出前完整性校验未通过：${ArchiveBackupService.summarizeIssues(stageValidation.issues)}`);
      }

      const options: zlib.Options = { level: zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION };
      await zlib.compressFile(stagingDir, zipPath, options);
      // 压缩完成后再走一次“导入同款”ZIP 预检、解压与完整校验，确认交付文件可被正常导入
      const zipCheck: ExtractedValidation = await ArchiveBackupService.verifyZipArchive(context, zipPath, ts);
      if (!zipCheck.ok || zipCheck.manifest === null || zipCheck.preview === null) {
        throw new Error(`生成的归档未通过完整性校验：${ArchiveBackupService.summarizeIssues(zipCheck.issues)}`);
      }
      const bundle: ExportBundle = {
        zipPath: zipPath,
        stagingDir: stagingDir,
        spaceCount: spaces.length,
        boxCount: boxes.length,
        itemCount: items.length,
        stickerCount: manifest.stickerFiles.length
      };
      return bundle;
    } catch (err) {
      ArchiveBackupService.removeDir(stagingDir);
      ArchiveBackupService.removeFile(zipPath);
      throw new Error(ArchiveBackupService.errorText(err));
    }
  }

  // =========================================================================
  // 备份导入：第一步（选择文件 -> 解压到独立临时目录 -> 完整预检 -> 返回预览）
  // =========================================================================

  static async prepareImport(context: Context): Promise<ImportPreparation> {
    const ts: number = Date.now();
    const owner: string = `prepare_${ts}`;
    try {
      await OperationGate.enterBackup(owner);
    } catch (err) {
      return ArchiveBackupService.failPreparation(ArchiveBackupService.errorText(err));
    }
    let zipPath: string = '';
    let extractDir: string = '';
    let keepPrepared: boolean = false;
    try {
      ArchiveBackupService.discardActiveSession();
      const selectOptions: picker.DocumentSelectOptions = {
        maxSelectNumber: 1,
        fileSuffixFilters: ['.sboxzip', '.zip']
      };
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await documentPicker.select(selectOptions);
      if (uris.length === 0) {
        const cancelled: ImportPreparation = {
          taskId: '', cancelled: true, ok: true, issues: [], preview: null
        };
        return cancelled;
      }
      const taskId: string = ArchiveBackupService.newTaskId(ts);
      zipPath = `${context.cacheDir}/import_${taskId}.zip`;
      extractDir = `${context.cacheDir}/import_extract_${taskId}`;
      await ArchiveBackupService.copyUriToPath(uris[0], zipPath);
      const prepared: ImportPreparation = await ArchiveBackupService.validateAndRegisterPrepared(
        context, taskId, ts, '备份归档', zipPath, extractDir);
      keepPrepared = prepared.ok;
      return prepared;
    } catch (err) {
      return ArchiveBackupService.failPreparation(ArchiveBackupService.errorText(err));
    } finally {
      if (!keepPrepared) {
        if (extractDir.length > 0) {
          ArchiveBackupService.removeDir(extractDir);
        }
        if (zipPath.length > 0) {
          ArchiveBackupService.removeFile(zipPath);
        }
      }
      OperationGate.exitBackup(owner);
    }
  }

  /**
   * 从应用可访问的本地路径准备一次导入：与文档选择器路径复用完全相同的校验、解压与预览登记逻辑。
   * 主要供设备端自动化 / 故障注入测试使用，不改变正常导入流程。
   */
  static async prepareImportFromZipFile(context: Context, sourceFilePath: string,
    sourceLabel: string): Promise<ImportPreparation> {
    const ts: number = Date.now();
    const owner: string = `prepare_file_${ts}`;
    try {
      await OperationGate.enterBackup(owner);
    } catch (err) {
      return ArchiveBackupService.failPreparation(ArchiveBackupService.errorText(err));
    }
    let zipPath: string = '';
    let extractDir: string = '';
    let keepPrepared: boolean = false;
    try {
      ArchiveBackupService.discardActiveSession();
      const taskId: string = ArchiveBackupService.newTaskId(ts);
      zipPath = `${context.cacheDir}/import_${taskId}.zip`;
      extractDir = `${context.cacheDir}/import_extract_${taskId}`;
      ArchiveBackupService.copyFileWithHandles(sourceFilePath, zipPath);
      const label: string = sourceLabel.length > 0 ? sourceLabel : '备份归档';
      const prepared: ImportPreparation = await ArchiveBackupService.validateAndRegisterPrepared(
        context, taskId, ts, label, zipPath, extractDir);
      keepPrepared = prepared.ok;
      return prepared;
    } catch (err) {
      return ArchiveBackupService.failPreparation(ArchiveBackupService.errorText(err));
    } finally {
      if (!keepPrepared) {
        if (extractDir.length > 0) {
          ArchiveBackupService.removeDir(extractDir);
        }
        if (zipPath.length > 0) {
          ArchiveBackupService.removeFile(zipPath);
        }
      }
      OperationGate.exitBackup(owner);
    }
  }

  /**
   * 校验已复制到本地的归档文件（魔数、体积、ZIP 中央目录预检、解压、统一校验）并登记为待确认会话。
   * 调用方需持有 OperationGate；失败时由调用方清理 zipPath / extractDir。
   */
  private static async validateAndRegisterPrepared(context: Context, taskId: string, ts: number,
    sourceLabel: string, zipPath: string, extractDir: string): Promise<ImportPreparation> {
    let archiveBytes: number = 0;
    try {
      const zipStat: fileIo.Stat = fileIo.statSync(zipPath);
      archiveBytes = zipStat.size;
    } catch (statErr) {
      archiveBytes = 0;
    }
    const zipMagicOk: boolean = ArchiveBackupService.hasZipMagic(zipPath);
    if (!zipMagicOk) {
      const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_ZIP_INVALID', '所选文件不是有效的 ZIP 归档')];
      return ArchiveBackupService.failPreparationWithIssues(taskId, issues);
    }
    if (archiveBytes <= 0 || archiveBytes > BackupLimits.MAX_ARCHIVE_BYTES) {
      const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_SIZE_INVALID',
        archiveBytes <= 0 ? '归档文件为空' : `归档文件过大（${Math.round(archiveBytes / 104857.6) / 10} MB，上限 ${Math.round(BackupLimits.MAX_ARCHIVE_BYTES / 104857.6) / 10} MB）`)];
      return ArchiveBackupService.failPreparationWithIssues(taskId, issues);
    }

    // 解压前先解析 ZIP 中央目录：危险路径、异常文件数量与解压体积在落盘前就被拒绝
    const precheck: ZipDirectoryPrecheck = ArchiveBackupService.preflightZip(zipPath, archiveBytes);
    if (!precheck.ok) {
      const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_STRUCTURE_INVALID',
        `归档预检未通过：${precheck.error}`)];
      return ArchiveBackupService.failPreparationWithIssues(taskId, issues);
    }

    ArchiveBackupService.recreateDir(extractDir);
    const options: zlib.Options = {};
    try {
      await zlib.decompressFile(zipPath, extractDir, options);
    } catch (unzipErr) {
      const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_UNZIP_FAILED',
        `ZIP 归档已损坏或无法解压：${ArchiveBackupService.errorText(unzipErr)}`)];
      return ArchiveBackupService.failPreparationWithIssues(taskId, issues);
    }

    const validation: ExtractedValidation = await ArchiveBackupService.validateExtractedArchive(extractDir, zipMagicOk, archiveBytes);
    if (!validation.ok || validation.manifest === null || validation.preview === null) {
      return ArchiveBackupService.failPreparationWithIssues(taskId, validation.issues);
    }

    const session: PreparedSession = {
      taskId: taskId,
      createdAt: ts,
      sourceLabel: sourceLabel,
      workDir: extractDir,
      archiveRoot: validation.archiveRoot,
      cleanupPaths: [extractDir, zipPath],
      manifest: validation.manifest,
      preview: validation.preview,
      referencedStickerPaths: validation.referencedStickerPaths
    };
    ArchiveBackupService.preparedSessions.set(taskId, session);
    ArchiveBackupService.activePreparedTaskId = taskId;
    const ok: ImportPreparation = {
      taskId: taskId, cancelled: false, ok: true, issues: [], preview: validation.preview
    };
    return ok;
  }

  static async discardPreparedImport(taskId: string): Promise<void> {
    const session: PreparedSession | undefined = ArchiveBackupService.preparedSessions.get(taskId);
    if (session !== undefined) {
      ArchiveBackupService.preparedSessions.delete(taskId);
      if (ArchiveBackupService.activePreparedTaskId === taskId) {
        ArchiveBackupService.activePreparedTaskId = '';
      }
      for (let i = 0; i < session.cleanupPaths.length; i++) {
        ArchiveBackupService.removeDir(session.cleanupPaths[i]);
      }
    }
  }

  private static discardActiveSession(): void {
    const activeId: string = ArchiveBackupService.activePreparedTaskId;
    if (activeId.length === 0) {
      return;
    }
    const session: PreparedSession | undefined = ArchiveBackupService.preparedSessions.get(activeId);
    if (session !== undefined) {
      ArchiveBackupService.preparedSessions.delete(activeId);
      for (let i = 0; i < session.cleanupPaths.length; i++) {
        ArchiveBackupService.removeDir(session.cleanupPaths[i]);
      }
    }
    ArchiveBackupService.activePreparedTaskId = '';
  }

  private static failPreparation(message: string): ImportPreparation {
    const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('IMPORT_PREPARE_FAILED', message)];
    const failed: ImportPreparation = {
      taskId: '', cancelled: false, ok: false, issues: issues, preview: null
    };
    return failed;
  }

  private static failPreparationWithIssues(taskId: string, issues: Array<BackupIssue>): ImportPreparation {
    const failed: ImportPreparation = {
      taskId: taskId, cancelled: false, ok: false, issues: issues, preview: null
    };
    return failed;
  }

  // =========================================================================
  // 备份导入：第二步（用户确认覆盖 -> 创建恢复前快照 -> 复制新贴纸 -> 事务替换 -> 清理）
  // =========================================================================

  static async commitPreparedImport(context: Context, taskId: string,
    onStage?: (stage: number) => void): Promise<RestoreOutcome> {
    const session: PreparedSession | undefined = ArchiveBackupService.preparedSessions.get(taskId);
    if (session === undefined) {
      return ArchiveBackupService.makeFailureOutcome(taskId, '导入准备已失效，请重新选择备份文件',
        RestoreStage.IDLE, '当前数据未发生任何变化，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
        ArchiveBackupService.emptySummary(), false);
    }
    const owner: string = `restore_${taskId}`;
    try {
      await OperationGate.enterBackup(owner);
    } catch (err) {
      ArchiveBackupService.preparedSessions.delete(taskId);
      if (ArchiveBackupService.activePreparedTaskId === taskId) {
        ArchiveBackupService.activePreparedTaskId = '';
      }
      for (let i = 0; i < session.cleanupPaths.length; i++) {
        ArchiveBackupService.removeDir(session.cleanupPaths[i]);
      }
      return ArchiveBackupService.makeFailureOutcome(taskId, ArchiveBackupService.errorText(err),
        RestoreStage.IDLE, '当前数据未发生任何变化，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
        ArchiveBackupService.summaryOf(session.manifest), false);
    }
    try {
      const outcome: RestoreOutcome = await ArchiveBackupService.runPreparedRestore(context, session, onStage);
      return outcome;
    } catch (err) {
      const message: string = ArchiveBackupService.errorText(err);
      return ArchiveBackupService.makeFailureOutcome(taskId, `恢复过程发生未预期异常：${message}`,
        RestoreStage.IDLE, '当前数据状态请以页面刷新后的内容为准。',
        ArchiveBackupService.summaryOf(session.manifest), false);
    } finally {
      ArchiveBackupService.preparedSessions.delete(taskId);
      if (ArchiveBackupService.activePreparedTaskId === taskId) {
        ArchiveBackupService.activePreparedTaskId = '';
      }
      for (let i = 0; i < session.cleanupPaths.length; i++) {
        ArchiveBackupService.removeDir(session.cleanupPaths[i]);
      }
      OperationGate.exitBackup(owner);
    }
  }

  private static async runPreparedRestore(context: Context, session: PreparedSession,
    onStage: ((stage: number) => void) | undefined): Promise<RestoreOutcome> {
    const taskId: string = session.taskId;
    const manifest: BackupManifest = session.manifest;
    const summary: RestoreSummary = ArchiveBackupService.summaryOf(manifest);
    let snapshotDir: string = '';
    let plan: StickerPlan | null = null;

    // ---- 阶段 2：创建恢复前快照并确认可读取 ----
    ArchiveBackupService.emitStage(onStage, RestoreStage.SNAPSHOT);
    try {
      const snap: SnapshotBuildResult = await ArchiveBackupService.createPreRestoreSnapshot(context, taskId);
      snapshotDir = snap.dir;
    } catch (snapErr) {
      return ArchiveBackupService.makeFailureOutcome(taskId, `创建恢复前快照失败：${ArchiveBackupService.errorText(snapErr)}`,
        RestoreStage.SNAPSHOT, '尚未修改任何数据，原有收纳处、收纳盒、物品与贴纸保持完整可用。', summary, false);
    }

    // ---- 规划唯一贴纸路径并持久化恢复记录（在复制任何新文件之前） ----
    let existingPaths: Array<string> = [];
    try {
      existingPaths = await SpotBoxRepository.allReservedStickerPaths(context);
      plan = planRestore(manifest, existingPaths, () => IdUtil.uuid());
      for (const target of plan.newStickerPaths) {
        if (fileIo.accessSync(context.filesDir + '/' + target)) throw new Error('目标文件已存在');
      }
    } catch (planErr) {
      return ArchiveBackupService.makeFailureOutcome(taskId, `生成恢复计划失败：${ArchiveBackupService.errorText(planErr)}`,
        RestoreStage.SNAPSHOT, '尚未修改任何数据，原有收纳处、收纳盒、物品与贴纸保持完整可用。', summary, false);
    }
    if (plan === null) {
      return ArchiveBackupService.makeFailureOutcome(taskId, '生成恢复计划失败：未生成有效的贴纸映射',
        RestoreStage.SNAPSHOT, '尚未修改任何数据，原有收纳处、收纳盒、物品与贴纸保持完整可用。', summary, false);
    }
    summary.stickerCount = manifest.stickerFiles.length;
    const now: number = Date.now();
    const job: RestoreJobEntity = {
      taskId: taskId,
      createdAt: now,
      updatedAt: now,
      snapshotDir: snapshotDir,
      sourceLabel: session.sourceLabel,
      newStickerPaths: plan.newStickerPaths,
      cleanupCandidates: plan.cleanupCandidates,
      progress: RestoreProgress.PREPARING,
      errorMessage: ''
    };
    try {
      await SpotBoxRepository.saveRestoreJob(context, job);
      await SpotBoxRepository.pruneRestoreJobs(context, taskId);
    } catch (jobErr) {
      return ArchiveBackupService.makeFailureOutcome(taskId, `写入恢复记录失败：${ArchiveBackupService.errorText(jobErr)}`,
        RestoreStage.SNAPSHOT, '尚未修改任何数据，原有收纳处、收纳盒、物品与贴纸保持完整可用。', summary, false);
    }

    // ---- 阶段 3：复制新贴纸（唯一文件名，绝不覆盖当前数据库引用的文件） ----
    ArchiveBackupService.emitStage(onStage, RestoreStage.STICKERS);
    const stickersDir: string = `${context.filesDir}/${PathConstants.STICKER_DIR}`;
    ArchiveBackupService.ensureDir(stickersDir);
    // 结构 B（备份位于唯一外层目录）时必须从真实归档根复制，而不是原始解压目录
    const archiveRoot: string = session.archiveRoot.length > 0 ? session.archiveRoot : session.workDir;
    try {
      let copied: number = 0;
      for (let i = 0; i < plan.sourcePaths.length; i++) {
        const srcRel: string = plan.sourcePaths[i];
        const newRel: string = plan.newStickerPaths[i];
        const srcFull: string = `${archiveRoot}/${srcRel}`;
        ArchiveBackupService.ensureDir(context.filesDir + '/' + newRel.split('/')[0]);
        const dstFull: string = context.filesDir + '/' + newRel;
        if (fileIo.accessSync(dstFull)) throw new Error('目标文件已存在');
        ArchiveBackupService.copyFileWithHandles(srcFull, dstFull, BackupLimits.MAX_STICKER_BYTES);
        const verifyError: string = await ArchiveBackupService.verifyStickerFile(newRel, dstFull);
        if (verifyError.length > 0) {
          throw new Error(verifyError);
        }
        copied++;
        ArchiveBackupService.invokeAfterStickerCopied(copied, newRel);
      }
      await SpotBoxRepository.updateRestoreJobProgress(context, taskId, RestoreProgress.STICKERS_READY, '');
    } catch (copyErr) {
      const copyMessage: string = ArchiveBackupService.errorText(copyErr);
      const aborted: boolean = await ArchiveBackupService.abortBeforeCommit(context, taskId, plan,
        `恢复贴纸失败：${copyMessage}`);
      if (aborted) {
        return ArchiveBackupService.makeFailureOutcome(taskId, `恢复贴纸失败：${copyMessage}`,
          RestoreStage.STICKERS, '已放弃本次恢复并清理新复制的贴纸，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
          summary, false);
      }
      return ArchiveBackupService.makeFailureOutcome(taskId, `恢复贴纸失败：${copyMessage}`,
        RestoreStage.STICKERS,
        '数据库未切换到新数据，原有收纳处、收纳盒、物品与贴纸保持完整可用；当前无法确认贴纸引用关系，本次新建的贴纸与恢复任务已保留，将在下次启动时继续安全清理。',
        summary, true);
    }

    // ---- 阶段 4：SQLite 事务内替换数据 + 推进恢复记录为 DB_COMMITTED ----
    ArchiveBackupService.emitStage(onStage, RestoreStage.DATA);
    // 明确区分三种状态：已提交 / 已确认回滚 / 提交状态无法确认
    let commitState: string = 'uncommitted';
    let dbErrorMessage: string = '';
    try {
      ArchiveBackupService.invokeBeforeDatabaseCommit();
      await SpotBoxRepository.replaceAllForRestore(context, plan.spaces, manifest.boxes, plan.items, taskId, manifest.categories);
      // 模拟“数据库事务已实际提交成功，但提交调用随后抛出异常”
      ArchiveBackupService.invokeAfterDatabaseCommitCall();
      commitState = 'committed';
    } catch (dbErr) {
      dbErrorMessage = ArchiveBackupService.errorText(dbErr);
      let recheck: RestoreJobEntity | null = null;
      let recheckFailed: boolean = false;
      try {
        ArchiveBackupService.invokeBeforeRestoreJobRecheck();
        recheck = await SpotBoxRepository.getRestoreJob(context, taskId);
      } catch (readErr) {
        recheckFailed = true;
        recheck = null;
      }
      if (!recheckFailed && recheck !== null && recheck.progress === RestoreProgress.DB_COMMITTED) {
        commitState = 'committed';
      } else if (!recheckFailed && recheck !== null &&
        (recheck.progress === RestoreProgress.PREPARING || recheck.progress === RestoreProgress.STICKERS_READY)) {
        commitState = 'rolled_back';
      } else {
        commitState = 'indeterminate';
      }
    }
    if (commitState === 'rolled_back') {
      const aborted: boolean = await ArchiveBackupService.abortBeforeCommit(context, taskId, plan,
        `写入物品数据失败：${dbErrorMessage}`);
      if (aborted) {
        return ArchiveBackupService.makeFailureOutcome(taskId, `写入物品数据失败：${dbErrorMessage}`,
          RestoreStage.DATA, '数据库事务已回滚，原有收纳处、收纳盒、物品与贴纸保持完整可用。', summary, false);
      }
      return ArchiveBackupService.makeFailureOutcome(taskId, `写入物品数据失败：${dbErrorMessage}`,
        RestoreStage.DATA,
        '数据库事务已回滚，原有收纳处、收纳盒、物品与贴纸保持完整可用；当前无法确认贴纸引用关系，本次新建的贴纸与恢复任务已保留，将在下次启动时继续安全清理。',
        summary, true);
    }
    if (commitState === 'indeterminate') {
      // 绝不删除新贴纸、不降级任务状态、不删除恢复前快照：等待数据库可读后由持久化恢复记录判定
      return ArchiveBackupService.makeFailureOutcome(taskId,
        `数据库提交状态待确认：${dbErrorMessage.length > 0 ? dbErrorMessage : '无法重新读取恢复记录'}`,
        RestoreStage.DATA,
        '数据库提交状态待确认，恢复任务记录、恢复前快照与本次涉及的贴纸文件均已保留；请勿重复操作，应用下次启动时会依据持久化恢复记录自动核对并继续处理。',
        summary, false);
    }

    // 已确认提交成功：先持久化快照有效状态并复核；失败时保留上一份有效快照且任务保持 DB_COMMITTED 可重试
    try {
      await ArchiveBackupService.finalizeSnapshotAfterCommit(context, taskId, snapshotDir);
    } catch (snapFinalizeErr) {
      const finalizeMessage: string = ArchiveBackupService.errorText(snapFinalizeErr);
      console.error(`finalize snapshot after commit failed: ${finalizeMessage}`);
      try {
        await SpotBoxRepository.updateRestoreJobProgress(context, taskId, RestoreProgress.DB_COMMITTED,
          `恢复前快照有效化失败：${finalizeMessage}；将在下次启动时重试，上一份有效快照保持不变`);
      } catch (markErr) {
        console.error(`mark snapshot finalize retry failed: ${ArchiveBackupService.errorText(markErr)}`);
      }
      ExpirySyncCoordinator.syncAll(context);
      return ArchiveBackupService.makeFailureOutcome(taskId,
        `数据库已提交，但恢复前快照有效化失败：${finalizeMessage}`,
        RestoreStage.FINISHING,
        '数据库已切换到新数据，新贴纸与数据保持完整可用；上一份有效恢复前快照仍保留，本次恢复任务将保持待完成状态，下次启动会自动重试快照有效化与旧贴纸清理。',
        summary, true);
    }

    // ---- 阶段 5：提交后清理旧贴纸（仅删除不再被当前数据库引用的文件） ----
    ArchiveBackupService.invokeAfterDatabaseCommit();
    ArchiveBackupService.emitStage(onStage, RestoreStage.FINISHING);
    let cleanupPending: boolean = false;
    try {
      // 旧贴纸清理必须同时保护活跃数据与最近删除（deleted_records）引用的贴纸文件
      const referencedAfter: Array<string> = await SpotBoxRepository.allBackupRetainedStickerPaths(context, taskId);
      const jobAfter: RestoreJobEntity = {
        taskId: taskId,
        createdAt: now,
        updatedAt: Date.now(),
        snapshotDir: snapshotDir,
        sourceLabel: session.sourceLabel,
        newStickerPaths: plan.newStickerPaths,
        cleanupCandidates: plan.cleanupCandidates,
        progress: RestoreProgress.DB_COMMITTED,
        errorMessage: ''
      };
      const decision: RecoveryDecision = decideRecovery(jobAfter, referencedAfter);
      const failedDeletes: number = await ArchiveBackupService.deleteStickerFiles(context, decision.deletePaths, true);
      if (failedDeletes === 0) {
        try {
          await SpotBoxRepository.updateRestoreJobProgress(context, taskId, RestoreProgress.COMPLETED, '');
        } catch (markErr) {
          console.error(`mark restore completed failed: ${ArchiveBackupService.errorText(markErr)}`);
        }
      } else {
        cleanupPending = true;
        try {
          await SpotBoxRepository.updateRestoreJobProgress(context, taskId, RestoreProgress.DB_COMMITTED,
            `${failedDeletes} 个旧贴纸残留文件将在下次启动时继续清理`);
        } catch (markErr) {
          console.error(`mark restore cleanup pending failed: ${ArchiveBackupService.errorText(markErr)}`);
        }
      }
    } catch (cleanErr) {
      cleanupPending = true;
      console.error(`post-commit cleanup failed: ${ArchiveBackupService.errorText(cleanErr)}`);
    }

    // ---- 桌面卡片：仅在数据库成功提交之后刷新 ----
    ExpirySyncCoordinator.syncAll(context);

    const success: RestoreOutcome = {
      success: true,
      cancelled: false,
      message: `恢复完成：${summary.spaceCount} 个收纳处 · ${summary.boxCount} 个收纳盒 · ${summary.itemCount} 件物品 · ${summary.stickerCount} 张贴纸`,
      failedStage: RestoreStage.IDLE,
      dataState: cleanupPending
        ? '新数据与新贴纸已完整恢复；部分旧贴纸残留文件将在下次启动时继续清理，不影响正常使用。'
        : '新数据与新贴纸已完整恢复并校验一致，可正常使用。',
      cleanupPending: cleanupPending,
      summary: summary,
      taskId: taskId
    };
    return success;
  }

  /**
   * 提交前失败 / 中止：只有成功读取数据库实际贴纸引用关系后才清理本次新建且未被引用的贴纸，
   * 并将仍处于未提交阶段的恢复记录标记为已放弃。
   * 引用查询失败时不做任何删除、也不降级任务状态，返回 false 交给下次启动安全处理。
   * 绝不会把 DB_COMMITTED 的任务改回 ABORTED / PREPARING。
   */
  private static async abortBeforeCommit(context: Context, taskId: string, plan: StickerPlan,
    reason: string): Promise<boolean> {
    let referenced: Array<string> = [];
    try {
      ArchiveBackupService.invokeBeforeStickerReferenceRead('abort');
      referenced = await SpotBoxRepository.allBackupRetainedStickerPaths(context, taskId);
    } catch (readErr) {
      try {
        await SpotBoxRepository.setRestoreJobErrorIfUncommitted(context, taskId,
          `${reason}；当前贴纸引用关系读取失败，已保留本次新建贴纸与恢复任务记录，将在下次启动时继续安全处理`);
      } catch (markErr) {
        console.error(`mark restore abort pending failed: ${ArchiveBackupService.errorText(markErr)}`);
      }
      return false;
    }
    // 只删除同时不在 活跃数据 / 最近删除记录 引用中的新贴纸（统一引用过滤规则）
    const deletable: Array<string> = filterDeletableStickerPaths(plan.newStickerPaths, referenced, [], []);
    let failed: number = 0;
    for (let i = 0; i < deletable.length; i++) {
      if (!ArchiveBackupService.unlinkQuietly(`${context.filesDir}/${deletable[i]}`)) {
        failed++;
      }
    }
    try {
      if (failed === 0) {
        await SpotBoxRepository.updateRestoreJobProgressIfUncommitted(context, taskId, RestoreProgress.ABORTED, reason);
      } else {
        // 保留任务在未提交阶段，下次启动时继续按未提交任务幂等清理，不覆盖已提交记录
        await SpotBoxRepository.updateRestoreJobProgressIfUncommitted(context, taskId, RestoreProgress.PREPARING,
          `${reason}；${failed} 个新贴纸残留文件将在下次启动时继续清理`);
      }
    } catch (markErr) {
      console.error(`mark restore aborted failed: ${ArchiveBackupService.errorText(markErr)}`);
    }
    return failed === 0;
  }

  // =========================================================================
  // 恢复前快照（本地目录，格式与 .sboxzip 的 manifest 一致，可重新走导入校验）
  // =========================================================================

  private static async createPreRestoreSnapshot(context: Context, taskId: string): Promise<SnapshotBuildResult> {
    const root: string = `${context.filesDir}/${PathConstants.SNAPSHOT_DIR}`;
    ArchiveBackupService.ensureDir(root);
    const dir: string = `${root}/${taskId}`;
    try {
      return await ArchiveBackupService.fillPreRestoreSnapshot(context, taskId, root, dir);
    } catch (err) {
      // 任何一步失败都不能留下半成品快照目录
      ArchiveBackupService.removeDir(dir);
      throw new Error(ArchiveBackupService.errorText(err));
    }
  }

  private static async fillPreRestoreSnapshot(context: Context, taskId: string, root: string,
    dir: string): Promise<SnapshotBuildResult> {
    const stickersDir: string = `${dir}/${PathConstants.STICKER_DIR}`;
    ArchiveBackupService.recreateDir(dir);
    // 在写入任何正式快照内容（贴纸/manifest）之前先持久化 PENDING 元数据：
    // 若此刻应用中断，残留目录会被识别为待确认快照，绝不会被当作有效历史快照。
    ArchiveBackupService.writeSnapshotMeta(dir, taskId, SnapshotStates.PENDING);
    ArchiveBackupService.ensureDir(stickersDir);

    const spaces: Array<SpaceEntity> = await SpotBoxRepository.allSpaces(context);
    const boxes: Array<BoxEntity> = await SpotBoxRepository.allBoxes(context);
    const items: Array<ItemEntity> = await SpotBoxRepository.allItems(context);

    for (const rel of mediaPaths(spaces, items)) {
      const src: string = `${context.filesDir}/${rel}`;
      const probe: StickerProbe = await ArchiveBackupService.probeSticker(rel, src);
      const issue: string = ArchiveBackupService.probeIssue(probe);
      if (issue.length > 0) {
        ArchiveBackupService.removeDir(dir);
        throw new Error(`当前数据中的贴纸「${rel}」${issue}，无法生成完整的恢复前快照，已取消本次恢复`);
      }
      ArchiveBackupService.ensureDir(dir + '/' + rel.split('/')[0]);
      ArchiveBackupService.copyFileWithHandles(src, dir + '/' + rel);
    }
    const manifest = buildV3Manifest(spaces, boxes, items, await SpotBoxRepository.listCategories(context), Date.now());
    ArchiveBackupService.writeText(`${dir}/${PathConstants.MANIFEST_NAME}`, JSON.stringify(manifest));

    // 校验快照可读取、可解析、贴纸齐全
    const verify: ExtractedValidation = await ArchiveBackupService.validateExtractedArchive(dir, true, 1);
    if (!verify.ok) {
      const first: string = verify.issues.length > 0 ? verify.issues[0].message : '快照校验未通过';
      ArchiveBackupService.removeDir(dir);
      throw new Error(`恢复前快照校验失败：${first}`);
    }

    // PENDING 元数据已在写入正式内容前落盘；校验通过后仍保持 pending，等待提交确认后再有效化
    const result: SnapshotBuildResult = { dir: dir, stickerCount: manifest.stickerFiles.length };
    return result;
  }

  private static snapshotMetaPath(dir: string): string {
    return `${dir}/snapshot_meta.json`;
  }

  /**
   * 临时文件写入 -> 完整性复核 -> 原子替换正式元数据文件。
   * 任何一步失败都清理临时文件并抛出异常，绝不静默忽略；替换失败时旧元数据文件保持不变。
   */
  private static writeSnapshotMeta(dir: string, taskId: string, state: string): void {
    const target: string = ArchiveBackupService.snapshotMetaPath(dir);
    const temp: string = `${target}.tmp`;
    try {
      ArchiveBackupService.invokeBeforeSnapshotMetaWrite(taskId, state);
      ArchiveBackupService.removeFile(temp);
      const content: string = encodeSnapshotMeta(taskId, state, Date.now());
      let file: fileIo.File | null = null;
      try {
        file = fileIo.openSync(temp, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(file.fd, content);
        fileIo.fsyncSync(file.fd);
      } finally {
        if (file !== null) {
          fileIo.closeSync(file);
        }
      }
      // 临时文件完整性检查：解析成功、校验值一致、任务与目标状态匹配后才允许替换
      const tempText: string = fileIo.readTextSync(temp);
      const tempMeta: SnapshotMetaData | null = decodeSnapshotMeta(tempText);
      if (tempMeta === null || tempMeta.taskId !== taskId || tempMeta.state !== state) {
        throw new Error('快照元数据临时文件完整性校验失败');
      }
      fileIo.renameSync(temp, target);
      // 正式文件落盘后再次复核，确保调用方返回时目标状态已真实持久化
      const finalMeta: SnapshotMetaData | null = decodeSnapshotMeta(fileIo.readTextSync(target));
      if (finalMeta === null || finalMeta.taskId !== taskId || finalMeta.state !== state) {
        throw new Error('快照元数据替换后完整性复核失败');
      }
      ArchiveBackupService.invokeAfterSnapshotStatePersisted(taskId, state);
    } catch (err) {
      ArchiveBackupService.removeFile(temp);
      throw new Error(`写入快照元数据失败：${ArchiveBackupService.errorText(err)}`);
    }
  }

  private static readSnapshotState(dir: string): string {
    const path: string = ArchiveBackupService.snapshotMetaPath(dir);
    try {
      if (!fileIo.accessSync(path)) {
        // 旧版本生成的快照没有元数据，按有效历史快照兼容
        return '';
      }
      const text: string = fileIo.readTextSync(path);
      const meta: SnapshotMetaData | null = decodeSnapshotMeta(text);
      if (meta === null) {
        // 损坏、截断或校验不符的元数据按待确认处理，不能作为有效回滚快照
        return SnapshotStates.PENDING;
      }
      return meta.state.length > 0 ? meta.state : SnapshotStates.PENDING;
    } catch (err) {
      return SnapshotStates.PENDING;
    }
  }

  /**
   * 数据库提交确认成功后才调用：把本次恢复前快照持久化为 VALID，复核成功后才清理旧快照。
   * 有效化失败会抛出异常，由调用方保留任务为可重试状态并跳过历史快照清理。
   */
  private static async finalizeSnapshotAfterCommit(context: Context, taskId: string,
    snapshotDir: string): Promise<void> {
    if (snapshotDir.length === 0) {
      throw new Error('恢复前快照路径为空，无法完成快照有效化');
    }
    let exists: boolean = false;
    try {
      exists = fileIo.accessSync(snapshotDir);
    } catch (err) {
      exists = false;
    }
    if (!exists) {
      throw new Error('恢复前快照目录不存在，无法完成快照有效化');
    }
    ArchiveBackupService.writeSnapshotMeta(snapshotDir, taskId, SnapshotStates.VALID);
    if (ArchiveBackupService.readSnapshotState(snapshotDir) !== SnapshotStates.VALID) {
      throw new Error('快照有效状态复核失败');
    }
    // 只有确认本次有效状态成功持久化后才允许执行旧快照清理；清理以全局最新有效快照为依据
    await ArchiveBackupService.pruneSnapshots(context);
  }

  private static async pruneSnapshots(context: Context): Promise<void> {
    const root: string = `${context.filesDir}/${PathConstants.SNAPSHOT_DIR}`;
    try {
      if (!fileIo.accessSync(root)) {
        return;
      }
      let jobs: Array<RestoreJobEntity> = [];
      try {
        jobs = await SpotBoxRepository.listRestoreJobs(context);
      } catch (jobErr) {
        // 无法读取未完成任务时不清理任何快照，避免误删仍被引用的快照
        return;
      }
      const pendingJobTaskIds: Array<string> = [];
      for (let i = 0; i < jobs.length; i++) {
        if (isPendingProgress(jobs[i].progress)) {
          pendingJobTaskIds.push(jobs[i].taskId);
        }
      }
      const names: Array<string> = fileIo.listFileSync(root);
      const states: Array<string> = [];
      for (let i = 0; i < names.length; i++) {
        states.push(ArchiveBackupService.readSnapshotState(`${root}/${names[i]}`));
      }
      // 以全局最新有效快照为准：补偿较早恢复任务时不会误删较新的有效快照
      const prunable: Array<string> = selectPrunableSnapshots(names, states, pendingJobTaskIds);
      for (let i = 0; i < prunable.length; i++) {
        ArchiveBackupService.removeDir(`${root}/${prunable[i]}`);
      }
    } catch (err) {
      console.error(`pruneSnapshots failed: ${ArchiveBackupService.errorText(err)}`);
    }
  }

  static async getLatestSnapshotInfo(context: Context): Promise<SnapshotInfo | null> {
    const root: string = `${context.filesDir}/${PathConstants.SNAPSHOT_DIR}`;
    try {
      if (!fileIo.accessSync(root)) {
        return null;
      }
      const names: Array<string> = fileIo.listFileSync(root);
      names.sort((a: string, b: string): number => a < b ? 1 : (a > b ? -1 : 0));
      for (let i = 0; i < names.length; i++) {
        const dir: string = `${root}/${names[i]}`;
        // 仅历史有效快照可被用于恢复；候选/失败快照跳过，保证失败后仍能找到上一次有效快照
        if (!isSnapshotUsableForRollback(ArchiveBackupService.readSnapshotState(dir))) {
          continue;
        }
        const manifestPath: string = `${dir}/${PathConstants.MANIFEST_NAME}`;
        try {
          const stat: fileIo.Stat = fileIo.statSync(manifestPath);
          if (stat.size <= 0 || stat.size > BackupLimits.MAX_MANIFEST_BYTES) {
            continue;
          }
          const text: string = fileIo.readTextSync(manifestPath);
          const check: ManifestCheckResult = checkManifestText(text, Date.now());
          if (!check.ok || check.manifest === null || check.preview === null) {
            continue;
          }
          const info: SnapshotInfo = {
            taskId: names[i],
            createdAt: check.manifest.exportedAt,
            spaceCount: check.preview.spaceCount,
            boxCount: check.preview.boxCount,
            itemCount: check.preview.itemCount,
            stickerCount: check.preview.stickerCount
          };
          return info;
        } catch (readErr) {
          // 尝试更旧快照
        }
      }
    } catch (err) {
      console.error(`getLatestSnapshotInfo failed: ${ArchiveBackupService.errorText(err)}`);
    }
    return null;
  }

  /**
   * 使用最近一次恢复前快照回滚当前数据：快照会先复制到独立临时目录，再复用同一条正式恢复流程。
   */
  static async restoreFromSnapshot(context: Context, snapshotTaskId: string,
    onStage?: (stage: number) => void): Promise<RestoreOutcome> {
    const ts: number = Date.now();
    const newTaskId: string = ArchiveBackupService.newTaskId(ts);
    const srcDir: string = `${context.filesDir}/${PathConstants.SNAPSHOT_DIR}/${snapshotTaskId}`;
    const workDir: string = `${context.cacheDir}/snapshot_src_${newTaskId}`;
    // 快照校验与复制到临时目录阶段同样纳入并发闸门，防止与其它备份/恢复任务交错
    const prepOwner: string = `snapshot_prepare_${ts}`;
    try {
      await OperationGate.enterBackup(prepOwner);
    } catch (lockErr) {
      return ArchiveBackupService.makeFailureOutcome(newTaskId, ArchiveBackupService.errorText(lockErr),
        RestoreStage.IDLE, '当前数据未发生任何变化，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
        ArchiveBackupService.emptySummary(), false);
    }
    let prepared: boolean = false;
    try {
      if (!fileIo.accessSync(srcDir)) {
        return ArchiveBackupService.makeFailureOutcome(newTaskId, '恢复前快照不存在或已被清理',
          RestoreStage.IDLE, '当前数据未发生任何变化，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
          ArchiveBackupService.emptySummary(), false);
      }
      const validation: ExtractedValidation = await ArchiveBackupService.validateExtractedArchive(srcDir, true, 1);
      if (!validation.ok || validation.manifest === null || validation.preview === null) {
        const first: string = validation.issues.length > 0 ? validation.issues[0].message : '快照内容校验失败';
        return ArchiveBackupService.makeFailureOutcome(newTaskId, `恢复前快照校验失败：${first}`,
          RestoreStage.IDLE, '当前数据未发生任何变化，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
          ArchiveBackupService.emptySummary(), false);
      }
      ArchiveBackupService.recreateDir(workDir);
      ArchiveBackupService.ensureDir(`${workDir}/${PathConstants.STICKER_DIR}`);
      for (let i = 0; i < validation.referencedStickerPaths.length; i++) {
        const rel: string = validation.referencedStickerPaths[i];
        ArchiveBackupService.ensureDir(workDir + '/' + rel.split('/')[0]);
        ArchiveBackupService.copyFileWithHandles(validation.archiveRoot + '/' + rel,
          workDir + '/' + rel, BackupLimits.MAX_STICKER_BYTES);
      }
      const session: PreparedSession = {
        taskId: newTaskId,
        createdAt: ts,
        sourceLabel: '恢复前快照',
        workDir: workDir,
        archiveRoot: workDir,
        cleanupPaths: [workDir],
        manifest: validation.manifest,
        preview: validation.preview,
        referencedStickerPaths: validation.referencedStickerPaths
      };
      ArchiveBackupService.preparedSessions.set(newTaskId, session);
      ArchiveBackupService.activePreparedTaskId = newTaskId;
      prepared = true;
    } catch (err) {
      ArchiveBackupService.removeDir(workDir);
      return ArchiveBackupService.makeFailureOutcome(newTaskId, `恢复前快照恢复失败：${ArchiveBackupService.errorText(err)}`,
        RestoreStage.IDLE, '当前数据未发生任何变化，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
        ArchiveBackupService.emptySummary(), false);
    } finally {
      OperationGate.exitBackup(prepOwner);
    }
    if (!prepared) {
      ArchiveBackupService.removeDir(workDir);
      return ArchiveBackupService.makeFailureOutcome(newTaskId, '恢复前快照准备失败',
        RestoreStage.IDLE, '当前数据未发生任何变化，原有收纳处、收纳盒、物品与贴纸保持完整可用。',
        ArchiveBackupService.emptySummary(), false);
    }
    // 紧随释放之后同步重新获取闸门（commitPreparedImport 内部第一时间 enterBackup），中间无异步让出
    return await ArchiveBackupService.commitPreparedImport(context, newTaskId, onStage);
  }

  // =========================================================================
  // 应用启动时的未完成恢复任务检查（幂等，可多次执行）
  // =========================================================================

  static recoverPendingTasks(context: Context): Promise<void> {
    if (ArchiveBackupService.recoverPromise !== null) {
      return ArchiveBackupService.recoverPromise;
    }
    const task: Promise<void> = ArchiveBackupService.doRecoverPending(context).then(() => {
      ArchiveBackupService.recoverPromise = null;
    }).catch((err: BusinessError) => {
      ArchiveBackupService.recoverPromise = null;
      console.error(`recoverPendingTasks wrapper failed: ${err.message}`);
    });
    ArchiveBackupService.recoverPromise = task;
    return task;
  }

  private static async doRecoverPending(context: Context): Promise<void> {
    const owner: string = `recover_${Date.now()}`;
    try {
      await OperationGate.enterBackup(owner);
    } catch (err) {
      return;
    }
    try {
      await RdbHelper.getStore(context);
      const jobs: Array<RestoreJobEntity> = await SpotBoxRepository.listRestoreJobs(context);
      for (let i = 0; i < jobs.length; i++) {
        const job: RestoreJobEntity = jobs[i];
        if (!isPendingProgress(job.progress)) {
          continue;
        }
        try {
          // 已提交任务必须先完成快照有效化持久化，之后才允许清理旧贴纸并把任务标记为 COMPLETED
          if (job.progress === RestoreProgress.DB_COMMITTED) {
            try {
              await ArchiveBackupService.finalizeSnapshotAfterCommit(context, job.taskId, job.snapshotDir);
            } catch (snapErr) {
              const snapMessage: string = ArchiveBackupService.errorText(snapErr);
              console.error(`finalize snapshot during recovery failed: ${snapMessage}`);
              try {
                await SpotBoxRepository.updateRestoreJobProgress(context, job.taskId, RestoreProgress.DB_COMMITTED,
                  `恢复前快照有效化失败：${snapMessage}；将在下次启动时重试，上一份有效快照保持不变`);
              } catch (markErr) {
                console.error(`mark recovery snapshot retry failed: ${ArchiveBackupService.errorText(markErr)}`);
              }
              continue;
            }
          }
          // 恢复任务继续清理贴纸前必须成功读取实际引用关系；读取失败时保持任务与文件原样，下次启动重试
          let referenced: Array<string> = [];
          try {
            ArchiveBackupService.invokeBeforeStickerReferenceRead('recover');
            referenced = await SpotBoxRepository.allBackupRetainedStickerPaths(context, job.taskId);
            // 待清理引用也必须保护：未完成任务的活跃数据 + 最近删除已包含在 allBackupRetained；新贴纸在 DB_COMMITTED 时已被活跃数据引用
          } catch (refErr) {
            console.error(`read sticker references during recovery failed: ${ArchiveBackupService.errorText(refErr)}`);
            continue;
          }
          const decision: RecoveryDecision = decideRecovery(job, referenced);
          const failedDeletes: number = await ArchiveBackupService.deleteStickerFiles(context, decision.deletePaths, false);
          if (job.progress === RestoreProgress.DB_COMMITTED) {
            if (failedDeletes === 0) {
              await SpotBoxRepository.updateRestoreJobProgress(context, job.taskId, RestoreProgress.COMPLETED, '');
              // 任务已完成后再清理一次：较早任务补偿完成时，以全局最新有效快照为准，不删除较新有效快照
              await ArchiveBackupService.pruneSnapshots(context);
            } else {
              await SpotBoxRepository.updateRestoreJobProgress(context, job.taskId, RestoreProgress.DB_COMMITTED,
                `${failedDeletes} 个旧贴纸残留文件将在下次启动时继续清理`);
            }
            ExpirySyncCoordinator.syncAll(context);
          } else {
            if (failedDeletes === 0) {
              await SpotBoxRepository.updateRestoreJobProgress(context, job.taskId, RestoreProgress.ABORTED, decision.errorMessage);
            } else {
              await SpotBoxRepository.updateRestoreJobProgress(context, job.taskId, job.progress,
                `${decision.errorMessage}；${failedDeletes} 个残留文件将在下次启动时继续清理`);
            }
          }
        } catch (jobErr) {
          // 单个任务失败不影响其它任务与后续旧目录迁移
          console.error(`recover restore job ${job.taskId} failed: ${ArchiveBackupService.errorText(jobErr)}`);
        }
      }
      await ArchiveBackupService.repairLegacyStickerDirs(context);
      ArchiveBackupService.cleanStaleCache(context);
    } catch (err) {
      console.error(`recoverPendingTasks failed: ${ArchiveBackupService.errorText(err)}`);
    } finally {
      OperationGate.exitBackup(owner);
    }
  }

  private static legacyDirExists(dir: string): boolean {
    const stat: fileIo.Stat | null = ArchiveBackupService.statOrNull(dir);
    return stat !== null && stat.isDirectory();
  }

  private static legacySourceFile(context: Context, sourceKey: string, base: string): string {
    const root: string = sourceKey === LegacyStickerDirs.BAK
      ? `${context.filesDir}/${PathConstants.STICKER_BAK_DIR}`
      : `${context.filesDir}/${PathConstants.STICKER_STAGING_DIR}`;
    const direct: string = `${root}/${base}`;
    const directStat: fileIo.Stat | null = ArchiveBackupService.statOrNull(direct);
    if (directStat !== null && directStat.isFile()) {
      return direct;
    }
    const nested: string = `${root}/${PathConstants.STICKER_DIR}/${base}`;
    const nestedStat: fileIo.Stat | null = ArchiveBackupService.statOrNull(nested);
    if (nestedStat !== null && nestedStat.isFile()) {
      return nested;
    }
    return '';
  }

  private static fileFingerprint(path: string): string {
    let file: fileIo.File | null = null;
    let total: number = 0;
    let h1: number = 2166136261;
    let h2: number = 5381;
    try {
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const buffer: ArrayBuffer = new ArrayBuffer(65536);
      let read: number = fileIo.readSync(file.fd, buffer);
      while (read > 0) {
        const bytes: Uint8Array = new Uint8Array(buffer, 0, read);
        for (let i = 0; i < read; i++) {
          const b: number = bytes[i];
          h1 = Math.imul(h1 ^ b, 16777619) >>> 0;
          h2 = (((h2 * 33) >>> 0) ^ b) >>> 0;
        }
        total += read;
        read = fileIo.readSync(file.fd, buffer);
      }
      return `${total}_${h1.toString(16)}_${h2.toString(16)}`;
    } catch (err) {
      return '';
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          // ignore
        }
      }
    }
  }

  private static unlinkLegacySource(context: Context, sourceKey: string, base: string): void {
    const path: string = ArchiveBackupService.legacySourceFile(context, sourceKey, base);
    if (path.length > 0) {
      ArchiveBackupService.unlinkQuietly(path);
    }
  }

  /**
   * 安全迁移旧版本遗留的 stickers_bak / stickers_staging 目录：
   * - 迁移前读取活跃物品与最近删除记录引用的全部贴纸路径，读取失败则完全暂停、保留现场；
   * - 正式目录缺失且旧目录存在可解码验证的有效文件时，先复制到临时文件校验通过后再原子改名；
   * - 复制校验成功后才清理对应的冗余旧副本；同名但内容不同/损坏/归属不明时保留现场并提示；
   * - 可重复执行，中断后下次启动继续；禁止按目录存在直接删除内容。
   */
  private static async repairLegacyStickerDirs(context: Context): Promise<void> {
    const stickers: string = `${context.filesDir}/${PathConstants.STICKER_DIR}`;
    const legacyBak: string = `${context.filesDir}/${PathConstants.STICKER_BAK_DIR}`;
    const legacyStaging: string = `${context.filesDir}/${PathConstants.STICKER_STAGING_DIR}`;
    let referenced: Array<string> = [];
    try {
      referenced = await SpotBoxRepository.allBackupRetainedStickerPaths(context);
    } catch (err) {
      ArchiveBackupService.legacyMigrationWarning =
        '旧版贴纸目录迁移已暂停：无法读取当前数据的贴纸引用关系，已保留原有目录与文件，下次启动会继续尝试。';
      console.error(`legacy sticker migration paused: ${ArchiveBackupService.errorText(err)}`);
      return;
    }
    const bakExists: boolean = ArchiveBackupService.legacyDirExists(legacyBak);
    const stagingExists: boolean = ArchiveBackupService.legacyDirExists(legacyStaging);
    ArchiveBackupService.ensureDir(stickers);
    if (!bakExists && !stagingExists) {
      ArchiveBackupService.legacyMigrationWarning = '';
      return;
    }
    const warnings: Array<string> = [];
    const sourceKeys: Array<string> = [LegacyStickerDirs.BAK, LegacyStickerDirs.STAGING];
    for (let i = 0; i < referenced.length; i++) {
      const rel: string = referenced[i];
      if (!isStickerRelPath(rel)) {
        continue;
      }
      const base: string = ArchiveBackupService.basename(rel);
      const formalPath: string = `${context.filesDir}/${rel}`;
      const formalStat: fileIo.Stat | null = ArchiveBackupService.statOrNull(formalPath);
      const formalExists: boolean = formalStat !== null && formalStat.isFile();
      let formalValid: boolean = false;
      let formalFingerprint: string = '';
      if (formalExists) {
        const probe: StickerProbe = await ArchiveBackupService.probeSticker(rel, formalPath);
        formalValid = ArchiveBackupService.probeIssue(probe).length === 0;
        if (formalValid) {
          formalFingerprint = ArchiveBackupService.fileFingerprint(formalPath);
        }
      }
      const copies: Array<LegacyStickerCopy> = [];
      for (let s = 0; s < sourceKeys.length; s++) {
        const key: string = sourceKeys[s];
        const dirExists: boolean = key === LegacyStickerDirs.BAK ? bakExists : stagingExists;
        const sourcePath: string = dirExists ? ArchiveBackupService.legacySourceFile(context, key, base) : '';
        const exists: boolean = sourcePath.length > 0;
        let valid: boolean = false;
        let fingerprint: string = '';
        if (exists) {
          const probe: StickerProbe = await ArchiveBackupService.probeSticker(rel, sourcePath);
          valid = ArchiveBackupService.probeIssue(probe).length === 0;
          if (valid) {
            fingerprint = ArchiveBackupService.fileFingerprint(sourcePath);
          }
        }
        const copy: LegacyStickerCopy = {
          sourceKey: key, exists: exists, valid: valid, fingerprint: fingerprint
        };
        copies.push(copy);
      }
      const plan: LegacyMigrationPlan =
        decideLegacyStickerMigration(formalExists, formalValid, formalFingerprint, copies);
      if (plan.warning.length > 0) {
        warnings.push(`${base}：${plan.warning}`);
      }
      if (plan.formalAction === 'copy') {
        const sourcePath: string = ArchiveBackupService.legacySourceFile(context, plan.copySource, base);
        const tempPath: string = `${stickers}/.migrating_${base}`;
        let copiedOk: boolean = false;
        try {
          if (sourcePath.length > 0 && !fileIo.accessSync(formalPath)) {
            ArchiveBackupService.copyFileWithHandles(sourcePath, tempPath, BackupLimits.MAX_STICKER_BYTES);
            const tempProbe: StickerProbe = await ArchiveBackupService.probeSticker(base, tempPath);
            if (ArchiveBackupService.probeIssue(tempProbe).length === 0) {
              fileIo.renameSync(tempPath, formalPath);
              const finalProbe: StickerProbe = await ArchiveBackupService.probeSticker(rel, formalPath);
              copiedOk = ArchiveBackupService.probeIssue(finalProbe).length === 0;
            }
          }
        } catch (copyErr) {
          console.error(`migrate legacy sticker ${base} failed: ${ArchiveBackupService.errorText(copyErr)}`);
          copiedOk = false;
        }
        if (copiedOk) {
          for (let r = 0; r < plan.removableSources.length; r++) {
            ArchiveBackupService.unlinkLegacySource(context, plan.removableSources[r], base);
          }
        } else {
          ArchiveBackupService.removeFile(tempPath);
          warnings.push(`${base}：从旧版贴纸目录复制并校验失败，已保留旧文件与现场，请在文件管理中确认`);
        }
      } else if (plan.formalAction === 'ok' || plan.formalAction === 'keep_conflict') {
        // 正式文件有效时，仅清理内容完全一致的旧副本；冲突文件保留
        for (let r = 0; r < plan.removableSources.length; r++) {
          ArchiveBackupService.unlinkLegacySource(context, plan.removableSources[r], base);
        }
      }
    }
    // 只有在旧目录完全为空时才移除空目录；仍有未引用/冲突/归属不明文件则保留现场
    for (let s = 0; s < sourceKeys.length; s++) {
      const key: string = sourceKeys[s];
      const dir: string = key === LegacyStickerDirs.BAK ? legacyBak : legacyStaging;
      if (!ArchiveBackupService.legacyDirExists(dir)) {
        continue;
      }
      try {
        const remaining: Array<string> = fileIo.listFileSync(dir);
        if (remaining.length === 0) {
          fileIo.rmdirSync(dir);
        } else {
          warnings.push('旧版贴纸目录中仍有未确认归属或冲突的文件，已保留现场，请在文件管理中核对后再手动清理');
        }
      } catch (listErr) {
        warnings.push('旧版贴纸目录状态无法确认，已保留现场');
      }
    }
    ArchiveBackupService.legacyMigrationWarning = warnings.length > 0 ? warnings.join('；') : '';
    if (warnings.length > 0) {
      console.warn(`legacy sticker migration warnings: ${ArchiveBackupService.legacyMigrationWarning}`);
    }
  }

  private static cleanStaleCache(context: Context): void {
    const prefixes: Array<string> = ['import_', 'snapshot_src_', 'selfcheck_', 'export_'];
    try {
      const names: Array<string> = fileIo.listFileSync(context.cacheDir);
      for (let i = 0; i < names.length; i++) {
        const name: string = names[i];
        for (let j = 0; j < prefixes.length; j++) {
          if (name.startsWith(prefixes[j])) {
            ArchiveBackupService.removeDir(`${context.cacheDir}/${name}`);
            break;
          }
        }
      }
    } catch (err) {
      // 缓存清理失败不影响启动
    }
  }

  // =========================================================================
  // 归档自检：与正式导入完全一致的核心校验逻辑
  // =========================================================================

  static async selfCheck(context: Context): Promise<string> {
    const ts: number = Date.now();
    const owner: string = `selfcheck_${ts}`;
    try {
      await OperationGate.enterBackup(owner);
    } catch (err) {
      return `自检失败：${ArchiveBackupService.errorText(err)}`;
    }
    let bundle: ExportBundle | null = null;
    let extractDir: string = '';
    try {
      bundle = await ArchiveBackupService.buildArchive(context, ts);
      const zipMagicOk: boolean = ArchiveBackupService.hasZipMagic(bundle.zipPath);
      let archiveBytes: number = 0;
      try {
        archiveBytes = fileIo.statSync(bundle.zipPath).size;
      } catch (statErr) {
        archiveBytes = 0;
      }
      extractDir = `${context.cacheDir}/selfcheck_${ts}`;
      const precheck: ZipDirectoryPrecheck = ArchiveBackupService.preflightZip(bundle.zipPath, archiveBytes);
      if (!precheck.ok) {
        return `自检失败：归档预检未通过：${precheck.error}`;
      }
      ArchiveBackupService.recreateDir(extractDir);
      await zlib.decompressFile(bundle.zipPath, extractDir, {});
      const validation: ExtractedValidation = await ArchiveBackupService.validateExtractedArchive(extractDir, zipMagicOk, archiveBytes);
      if (!validation.ok || validation.preview === null) {
        return `自检失败：${ArchiveBackupService.summarizeIssues(validation.issues)}`;
      }
      const preview: BackupPreviewInfo = validation.preview;
      return `自检通过：空间 ${preview.spaceCount} / 箱盒 ${preview.boxCount} / 物品 ${preview.itemCount} / 贴纸 ${preview.stickerCount}（关联关系与贴纸完整性校验通过）`;
    } catch (err) {
      return `自检失败：${ArchiveBackupService.errorText(err)}`;
    } finally {
      if (extractDir.length > 0) {
        ArchiveBackupService.removeDir(extractDir);
      }
      if (bundle !== null) {
        ArchiveBackupService.cleanup(bundle.stagingDir, bundle.zipPath);
      }
      OperationGate.exitBackup(owner);
    }
  }

  // =========================================================================
  // 解压目录的统一校验（归档外壳 -> manifest -> 贴纸完整性）
  // =========================================================================

  private static async validateExtractedArchive(extractDir: string, zipMagicOk: boolean,
    archiveBytes: number): Promise<ExtractedValidation> {
    const entries: Array<ExtractedEntry> = [];
    ArchiveBackupService.collectEntries(extractDir, extractDir, '', 0, entries);
    const scan = evaluateExtractedEntries(entries);

    const rootResolution: ArchiveRootResolution = ArchiveBackupService.resolveExtractRoot(extractDir);
    const extractRoot: string = rootResolution.root;
    const manifestPath: string = `${extractRoot}/${PathConstants.MANIFEST_NAME}`;
    let manifestExists: boolean = false;
    let manifestBytes: number = 0;
    let manifestReadError: string = '';
    let manifestText: string = '';
    if (rootResolution.error.length === 0) {
      const manifestStat: fileIo.Stat | null = ArchiveBackupService.statOrNull(manifestPath);
      if (manifestStat !== null && manifestStat.isFile()) {
        manifestExists = true;
        manifestBytes = manifestStat.size;
        if (manifestBytes <= 0) {
          manifestReadError = '文件为空';
        } else if (manifestBytes > BackupLimits.MAX_MANIFEST_BYTES) {
          manifestReadError = '';
        } else {
          try {
            manifestText = fileIo.readTextSync(manifestPath);
          } catch (readErr) {
            manifestReadError = ArchiveBackupService.errorText(readErr);
          }
        }
      }
    }

    const envelope: ArchiveEnvelope = {
      zipMagicOk: zipMagicOk,
      archiveBytes: archiveBytes,
      manifestExists: manifestExists,
      manifestReadError: manifestReadError,
      manifestBytes: manifestBytes,
      entriesSafe: scan.safe,
      entriesError: scan.error,
      entryCount: scan.entryCount,
      extractedBytes: scan.totalBytes
    };
    const issues: Array<BackupIssue> = checkArchiveEnvelope(envelope);
    if (rootResolution.error.length > 0) {
      issues.unshift(ArchiveBackupService.makeIssue('ARCHIVE_ROOT_AMBIGUOUS', rootResolution.error));
    }
    let manifest: BackupManifest | null = null;
    let referenced: Array<string> = [];
    let preview: BackupPreviewInfo | null = null;

    if (rootResolution.error.length === 0 && manifestExists && manifestReadError.length === 0 &&
      manifestBytes > 0 && manifestBytes <= BackupLimits.MAX_MANIFEST_BYTES) {
      const manifestCheck: ManifestCheckResult = checkManifestText(manifestText, Date.now());
      for (let i = 0; i < manifestCheck.issues.length; i++) {
        if (issues.length < BackupLimits.MAX_ISSUE_COUNT) {
          issues.push(manifestCheck.issues[i]);
        }
      }
      referenced = manifestCheck.referencedStickerPaths;
      if (manifestCheck.ok && manifestCheck.manifest !== null) {
        manifest = manifestCheck.manifest;
        preview = manifestCheck.preview;
        const expected = new Set<string>(referenced);
        const prefix = extractRoot === extractDir ? '' : extractRoot.substring(extractDir.length + 1) + '/';
        for (const entry of entries) {
          if (entry.isDir) continue;
          const rel = entry.path.substring(prefix.length);
          if (entry.path.startsWith(prefix) && (rel === PathConstants.MANIFEST_NAME ||
            extractDir + '/' + entry.path === ArchiveBackupService.snapshotMetaPath(extractRoot) ||
            (rel === 'stickers/' + PathConstants.KEEP_FILE && entry.size === 0) ||
            (isManagedMediaRelPath(rel) && expected.has(rel)))) continue;
          issues.push({ code: 'INVALID_MEDIA', message: '归档含非法或未引用的文件' });
          break;
        }
        const probes: Array<StickerProbe> = [];
        for (let i = 0; i < referenced.length; i++) {
          const rel: string = referenced[i];
          const probe: StickerProbe = await ArchiveBackupService.probeSticker(rel, `${extractRoot}/${rel}`);
          probes.push(probe);
        }
        const stickerIssues: Array<BackupIssue> = checkStickerIntegrity(referenced, probes, manifestCheck.stickerOwners);
        for (let i = 0; i < stickerIssues.length; i++) {
          if (issues.length < BackupLimits.MAX_ISSUE_COUNT) {
            issues.push(stickerIssues[i]);
          }
        }
      }
    }

    const ok: boolean = issues.length === 0 && manifest !== null && preview !== null;
    const result: ExtractedValidation = {
      ok: ok,
      issues: issues,
      manifest: ok ? manifest : null,
      referencedStickerPaths: referenced,
      preview: ok ? preview : null,
      archiveRoot: extractRoot
    };
    return result;
  }

  /**
   * 对已生成的 ZIP 文件执行与正式导入完全一致的校验链路（魔数/体积 -> 中央目录预检 -> 解压 -> 统一校验），
   * 临时解压目录在返回前清理。供导出交付前自检与自检功能复用。
   */
  private static async verifyZipArchive(context: Context, zipPath: string,
    ts: number): Promise<ExtractedValidation> {
    let archiveBytes: number = 0;
    try {
      archiveBytes = fileIo.statSync(zipPath).size;
    } catch (statErr) {
      archiveBytes = 0;
    }
    const zipMagicOk: boolean = ArchiveBackupService.hasZipMagic(zipPath);
    const verifyDir: string = `${context.cacheDir}/export_verify_${ts}`;
    try {
      if (!zipMagicOk) {
        const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_ZIP_INVALID', '生成的归档不是有效的 ZIP 文件')];
        return { ok: false, issues: issues, manifest: null, referencedStickerPaths: [], preview: null, archiveRoot: '' };
      }
      if (archiveBytes <= 0 || archiveBytes > BackupLimits.MAX_ARCHIVE_BYTES) {
        const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_SIZE_INVALID', '生成的归档体积异常或超过上限')];
        return { ok: false, issues: issues, manifest: null, referencedStickerPaths: [], preview: null, archiveRoot: '' };
      }
      const precheck: ZipDirectoryPrecheck = ArchiveBackupService.preflightZip(zipPath, archiveBytes);
      if (!precheck.ok) {
        const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_STRUCTURE_INVALID',
          `生成的归档预检未通过：${precheck.error}`)];
        return { ok: false, issues: issues, manifest: null, referencedStickerPaths: [], preview: null, archiveRoot: '' };
      }
      ArchiveBackupService.recreateDir(verifyDir);
      const options: zlib.Options = {};
      await zlib.decompressFile(zipPath, verifyDir, options);
      return await ArchiveBackupService.validateExtractedArchive(verifyDir, zipMagicOk, archiveBytes);
    } catch (err) {
      const issues: Array<BackupIssue> = [ArchiveBackupService.makeIssue('ARCHIVE_VERIFY_FAILED',
        `生成的归档校验失败：${ArchiveBackupService.errorText(err)}`)];
      return { ok: false, issues: issues, manifest: null, referencedStickerPaths: [], preview: null, archiveRoot: '' };
    } finally {
      ArchiveBackupService.removeDir(verifyDir);
    }
  }

  private static collectEntries(rootDir: string, currentDir: string, relativePrefix: string,
    depth: number, entries: Array<ExtractedEntry>): void {
    if (depth > BackupLimits.MAX_EXTRACT_DEPTH + 2 || entries.length > BackupLimits.MAX_EXTRACTED_ENTRIES + 200) {
      return;
    }
    let names: Array<string> = [];
    try {
      names = fileIo.listFileSync(currentDir);
    } catch (listErr) {
      return;
    }
    for (let i = 0; i < names.length; i++) {
      const name: string = names[i];
      const full: string = `${currentDir}/${name}`;
      const rel: string = relativePrefix.length > 0 ? `${relativePrefix}/${name}` : name;
      let stat: fileIo.Stat | null = null;
      try {
        stat = fileIo.statSync(full);
      } catch (statErr) {
        stat = null;
      }
      if (stat === null) {
        const unmeasuredEntry: ExtractedEntry = { path: rel, isDir: false, size: 0 };
        entries.push(unmeasuredEntry);
        continue;
      }
      const isDir: boolean = stat.isDirectory();
      if (isDir) {
        const dirEntry: ExtractedEntry = { path: rel, isDir: true, size: 0 };
        entries.push(dirEntry);
        ArchiveBackupService.collectEntries(rootDir, full, rel, depth + 1, entries);
      } else {
        const fileEntry: ExtractedEntry = { path: rel, isDir: false, size: stat.size };
        entries.push(fileEntry);
      }
    }
  }

  private static resolveExtractRoot(extractDir: string): ArchiveRootResolution {
    const direct: string = `${extractDir}/${PathConstants.MANIFEST_NAME}`;
    const directStat: fileIo.Stat | null = ArchiveBackupService.statOrNull(direct);
    const hasDirect: boolean = directStat !== null && directStat.isFile();
    const nestedDirs: Array<string> = [];
    try {
      const children: Array<string> = fileIo.listFileSync(extractDir);
      for (let i = 0; i < children.length; i++) {
        const child: string = `${extractDir}/${children[i]}`;
        const childStat: fileIo.Stat | null = ArchiveBackupService.statOrNull(child);
        if (childStat === null || !childStat.isDirectory()) {
          continue;
        }
        const nestedStat: fileIo.Stat | null = ArchiveBackupService.statOrNull(`${child}/${PathConstants.MANIFEST_NAME}`);
        if (nestedStat !== null && nestedStat.isFile()) {
          nestedDirs.push(child);
        }
      }
    } catch (e) {
      // 目录读取失败时交给后续 manifest 检查报错
    }
    return decideArchiveRoot(extractDir, hasDirect, nestedDirs);
  }

  // =========================================================================
  // 贴纸文件探测 / 复制 / 清理
  // =========================================================================

  private static async probeSticker(relPath: string, fullPath: string): Promise<StickerProbe> {
    const probe: StickerProbe = {
      relPath: relPath, exists: false, readable: false, pngOk: false, decodedOk: false, size: 0, error: ''
    };
    const stat: fileIo.Stat | null = ArchiveBackupService.statOrNull(fullPath);
    if (stat === null) {
      return probe;
    }
    if (!stat.isFile()) {
      probe.exists = false;
      probe.error = '不是普通文件';
      return probe;
    }
    probe.exists = true;
    probe.size = stat.size;
    if (probe.size <= 0 || probe.size > BackupLimits.MAX_STICKER_BYTES) {
      return probe;
    }
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(fullPath, fileIo.OpenMode.READ_ONLY);
      const buffer: ArrayBuffer = new ArrayBuffer(12);
      const read: number = fileIo.readSync(file.fd, buffer);
      if (read > 0) {
        probe.readable = true;
      }
      if (read >= 8) {
        const bytes: Uint8Array = new Uint8Array(buffer);
        const header: Array<number> = [];
        for (let i = 0; i < read; i++) {
          header.push(bytes[i]);
        }
        probe.pngOk = relPath.includes('/') ? hasValidMediaSignature(relPath, header) : hasPngSignature(header);
      }
      if (probe.pngOk) {
        let source: image.ImageSource | null = null;
        let pixel: image.PixelMap | null = null;
        try {
          source = image.createImageSource(file.fd);
          const info: image.ImageInfo = await source.getImageInfo();
          const width: number = info.size.width;
          const height: number = info.size.height;
          if (width <= 0 || height <= 0) {
            probe.decodedOk = false;
            probe.error = '图片尺寸无效';
          } else if (width > BackupLimits.MAX_STICKER_DIMENSION || height > BackupLimits.MAX_STICKER_DIMENSION ||
            width * height > BackupLimits.MAX_STICKER_PIXELS) {
            // 超限图片不进入像素解码，避免解码内存峰值
            probe.decodedOk = false;
            probe.error = '图片尺寸超出安全限制';
          } else {
            // 以缩小采样尺寸实际解码一次，既验证 PNG 数据完整可解码，又控制内存占用
            const sampleW: number = Math.max(1, Math.min(BackupLimits.STICKER_DECODE_SAMPLE, width));
            const sampleH: number = Math.max(1, Math.min(BackupLimits.STICKER_DECODE_SAMPLE, height));
            const decodeOptions: image.DecodingOptions = { desiredSize: { width: sampleW, height: sampleH } };
            pixel = await source.createPixelMap(decodeOptions);
            probe.decodedOk = pixel !== null && pixel !== undefined;
            if (!probe.decodedOk) {
              probe.error = '图片像素解码失败';
            }
          }
        } catch (decodeErr) {
          probe.decodedOk = false;
          probe.error = ArchiveBackupService.errorText(decodeErr);
        } finally {
          if (pixel !== null) {
            try {
              await pixel.release();
            } catch (pixelErr) {
              // 释放失败忽略
            }
          }
          if (source !== null) {
            try {
              await source.release();
            } catch (releaseErr) {
              // 释放失败忽略
            }
          }
        }
      }
    } catch (err) {
      probe.readable = false;
      probe.error = ArchiveBackupService.errorText(err);
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          // 忽略关闭异常
        }
      }
    }
    return probe;
  }

  private static probeIssue(probe: StickerProbe): string {
    if (!probe.exists) {
      return probe.error.length > 0 ? probe.error : '文件不存在';
    }
    if (probe.size <= 0) {
      return '文件为空';
    }
    if (probe.size > BackupLimits.MAX_STICKER_BYTES) {
      return '文件过大';
    }
    if (!probe.readable) {
      return probe.error.length > 0 ? `无法读取（${probe.error}）` : '无法读取';
    }
    if (!probe.pngOk) {
      return '媒体格式与文件扩展名不符';
    }
    if (!probe.decodedOk) {
      return probe.error.length > 0 ? `图片无法解码（${probe.error}）` : '图片无法解码';
    }
    return '';
  }

  private static async verifyStickerFile(relPath: string, fullPath: string): Promise<string> {
    const probe: StickerProbe = await ArchiveBackupService.probeSticker(relPath, fullPath);
    const issue: string = ArchiveBackupService.probeIssue(probe);
    return issue.length > 0 ? `新贴纸 ${relPath} ${issue}` : '';
  }

  private static quickPngCheck(fullPath: string): string {
    const stat: fileIo.Stat | null = ArchiveBackupService.statOrNull(fullPath);
    if (stat === null) {
      return '文件不存在';
    }
    if (!stat.isFile()) {
      return '不是普通文件';
    }
    if (stat.size <= 0) {
      return '文件为空';
    }
    if (stat.size > BackupLimits.MAX_STICKER_BYTES) {
      return '文件过大';
    }
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(fullPath, fileIo.OpenMode.READ_ONLY);
      const buffer: ArrayBuffer = new ArrayBuffer(8);
      const read: number = fileIo.readSync(file.fd, buffer);
      if (read < 8) {
        return '无法读取 PNG 文件头';
      }
      const bytes: Uint8Array = new Uint8Array(buffer);
      const header: Array<number> = [];
      for (let i = 0; i < 8; i++) {
        header.push(bytes[i]);
      }
      return hasPngSignature(header) ? '' : '不是有效的 PNG 图片';
    } catch (err) {
      return `无法读取（${ArchiveBackupService.errorText(err)}）`;
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          // ignore
        }
      }
    }
  }

  /**
   * 删除一批贴纸文件，返回删除失败的数量（失败文件保持原样，供下次启动继续清理）。
   */
  private static async deleteStickerFiles(context: Context, paths: Array<string>,
    useHook: boolean): Promise<number> {
    let failed: number = 0;
    for (let i = 0; i < paths.length; i++) {
      const rel: string = paths[i];
      if (!isManagedMediaRelPath(rel)) {
        continue;
      }
      if (useHook) {
        try {
          ArchiveBackupService.invokeBeforeCleanupFile(rel);
        } catch (hookErr) {
          failed++;
          continue;
        }
      }
      if (!ArchiveBackupService.unlinkQuietly(`${context.filesDir}/${rel}`)) {
        failed++;
      }
    }
    return failed;
  }

  private static unlinkQuietly(fullPath: string): boolean {
    try {
      if (fileIo.accessSync(fullPath)) {
        fileIo.unlinkSync(fullPath);
      }
      return true;
    } catch (err) {
      return false;
    }
  }

  // =========================================================================
  // 故障注入钩子调用
  // =========================================================================

  private static invokeAfterStickerCopied(copiedCount: number, relPath: string): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.afterStickerCopied !== undefined) {
      hooks.afterStickerCopied(copiedCount, relPath);
    }
  }

  private static invokeBeforeDatabaseCommit(): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.beforeDatabaseCommit !== undefined) {
      hooks.beforeDatabaseCommit();
    }
  }

  private static invokeAfterDatabaseCommitCall(): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.afterDatabaseCommitCall !== undefined) {
      hooks.afterDatabaseCommitCall();
    }
  }

  private static invokeBeforeRestoreJobRecheck(): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.beforeRestoreJobRecheck !== undefined) {
      hooks.beforeRestoreJobRecheck();
    }
  }

  private static invokeBeforeStickerReferenceRead(purpose: string): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.beforeStickerReferenceRead !== undefined) {
      hooks.beforeStickerReferenceRead(purpose);
    }
  }

  private static invokeBeforeSnapshotMetaWrite(taskId: string, state: string): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.beforeSnapshotMetaWrite !== undefined) {
      hooks.beforeSnapshotMetaWrite(taskId, state);
    }
  }

  private static invokeAfterSnapshotStatePersisted(taskId: string, state: string): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.afterSnapshotStatePersisted !== undefined) {
      hooks.afterSnapshotStatePersisted(taskId, state);
    }
  }

  private static invokeAfterDatabaseCommit(): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.afterDatabaseCommit !== undefined) {
      hooks.afterDatabaseCommit();
    }
  }

  private static invokeBeforeCleanupFile(relPath: string): void {
    const hooks: RestoreFaultHooks | null = ArchiveBackupService.faultHooks;
    if (hooks !== null && hooks.beforeCleanupFile !== undefined) {
      hooks.beforeCleanupFile(relPath);
    }
  }

  // =========================================================================
  // 杂项工具
  // =========================================================================

  private static emitStage(onStage: ((stage: number) => void) | undefined, stage: number): void {
    if (onStage === undefined) {
      return;
    }
    try {
      onStage(stage);
    } catch (err) {
      // 进度回调异常不影响恢复流程
    }
  }

  private static newTaskId(ts: number): string {
    const uuid: string = IdUtil.uuid();
    const compact: string = uuid.replace(new RegExp('-', 'g'), '');
    return `${ts}_${compact.substring(0, 12)}`;
  }

  private static summaryOf(manifest: BackupManifest): RestoreSummary {
    const summary: RestoreSummary = {
      cancelled: false,
      spaceCount: manifest.spaces.length,
      boxCount: manifest.boxes.length,
      itemCount: manifest.items.length,
      stickerCount: manifest.stickerFiles.length
    };
    return summary;
  }

  private static emptySummary(): RestoreSummary {
    const summary: RestoreSummary = {
      cancelled: false, spaceCount: 0, boxCount: 0, itemCount: 0, stickerCount: 0
    };
    return summary;
  }

  private static makeFailureOutcome(taskId: string, message: string, failedStage: number, dataState: string,
    summary: RestoreSummary, cleanupPending: boolean): RestoreOutcome {
    const outcome: RestoreOutcome = {
      success: false,
      cancelled: false,
      message: message,
      failedStage: failedStage,
      dataState: dataState,
      cleanupPending: cleanupPending,
      summary: summary,
      taskId: taskId
    };
    return outcome;
  }

  private static makeIssue(code: string, message: string): BackupIssue {
    const issue: BackupIssue = { code: code, message: message };
    return issue;
  }

  private static summarizeIssues(issues: Array<BackupIssue>): string {
    if (issues.length === 0) {
      return '校验未通过';
    }
    let text: string = '';
    const max: number = Math.min(3, issues.length);
    for (let i = 0; i < max; i++) {
      if (i > 0) {
        text += '；';
      }
      text += issues[i].message;
    }
    if (issues.length > max) {
      text += ` 等共 ${issues.length} 项问题`;
    }
    return text;
  }

  private static statOrNull(path: string): fileIo.Stat | null {
    try {
      if (!fileIo.accessSync(path)) {
        return null;
      }
      return fileIo.statSync(path);
    } catch (err) {
      return null;
    }
  }

  private static errorText(err: Object | null | undefined): string {
    if (err === null || err === undefined) {
      return '未知错误';
    }
    if (err instanceof Error) {
      return err.message;
    }
    const businessError: BusinessError = err as BusinessError;
    if (businessError.message !== undefined && businessError.message !== null) {
      return `${businessError.message}`;
    }
    return `${err}`;
  }

  private static copyFileWithHandles(srcPath: string, dstPath: string,
    maxBytes: number = BackupLimits.MAX_ARCHIVE_BYTES): void {
    let src: fileIo.File | null = null;
    let dst: fileIo.File | null = null;
    let total: number = 0;
    try {
      src = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
      const srcStat: fileIo.Stat = fileIo.statSync(srcPath);
      if (srcStat.size > maxBytes) {
        throw new Error(`源文件超过大小上限（${srcStat.size} 字节，上限 ${maxBytes} 字节）`);
      }
      dst = fileIo.openSync(dstPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      const buffer: ArrayBuffer = new ArrayBuffer(65536);
      let read: number = fileIo.readSync(src.fd, buffer);
      while (read > 0) {
        total += read;
        if (total > maxBytes) {
          throw new Error(`复制内容超过大小上限（上限 ${maxBytes} 字节）`);
        }
        let written: number = 0;
        while (written < read) {
          const chunk: ArrayBuffer = buffer.slice(written, read);
          const once: number = fileIo.writeSync(dst.fd, chunk);
          if (once <= 0) {
            throw new Error('写入目标文件失败');
          }
          written += once;
        }
        read = fileIo.readSync(src.fd, buffer);
      }
    } finally {
      if (dst !== null) {
        fileIo.closeSync(dst);
      }
      if (src !== null) {
        fileIo.closeSync(src);
      }
    }
  }

  private static basename(rel: string): string {
    const idx: number = rel.lastIndexOf('/');
    return idx >= 0 ? rel.substring(idx + 1) : rel;
  }

  private static hasZipMagic(zipPath: string): boolean {
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(zipPath, fileIo.OpenMode.READ_ONLY);
      const buffer: ArrayBuffer = new ArrayBuffer(4);
      const read: number = fileIo.readSync(file.fd, buffer);
      if (read < 4) {
        return false;
      }
      const bytes: Uint8Array = new Uint8Array(buffer);
      return bytes[0] === 0x50 && bytes[1] === 0x4B && bytes[2] === 0x03 && bytes[3] === 0x04;
    } catch (err) {
      return false;
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          // ignore
        }
      }
    }
  }

  private static u32LE(data: Uint8Array, offset: number): number {
    return (data[offset] & 0xFF) + (data[offset + 1] & 0xFF) * 256 +
      (data[offset + 2] & 0xFF) * 65536 + (data[offset + 3] & 0xFF) * 16777216;
  }

  private static readFileRange(fd: number, offset: number, length: number): Uint8Array {
    const out: Uint8Array = new Uint8Array(length);
    fileIo.lseek(fd, offset, fileIo.WhenceType.SEEK_SET);
    let written: number = 0;
    while (written < length) {
      const want: number = Math.min(65536, length - written);
      const tmpBuf: ArrayBuffer = new ArrayBuffer(want);
      const n: number = fileIo.readSync(fd, tmpBuf);
      if (n <= 0) {
        break;
      }
      const chunk: Uint8Array = new Uint8Array(tmpBuf, 0, n);
      out.set(chunk, written);
      written += n;
    }
    if (written < length) {
      throw new Error(`读取归档数据不完整（期望 ${length} 字节，实际 ${written} 字节）`);
    }
    return out;
  }

  private static precheckFail(message: string): ZipDirectoryPrecheck {
    const failed: ZipDirectoryPrecheck = {
      ok: false, error: message, entryCount: 0, totalUncompressed: 0, entries: []
    };
    return failed;
  }

  /**
   * 解压前预检：从文件尾部定位 EOCD，读取 ZIP 中央目录并交给纯规则逐条校验。
   * 任何危险路径、异常条目数量或超限解压体积都会在写盘（解压）之前被拒绝。
   */
  private static preflightZip(zipPath: string, archiveBytes: number): ZipDirectoryPrecheck {
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(zipPath, fileIo.OpenMode.READ_ONLY);
      const size: number = archiveBytes > 0 ? archiveBytes : fileIo.statSync(zipPath).size;
      if (size < 22) {
        return ArchiveBackupService.precheckFail('ZIP 文件不完整');
      }
      const tailLen: number = Math.min(size, 65557);
      const tail: Uint8Array = ArchiveBackupService.readFileRange(file.fd, size - tailLen, tailLen);
      let eocd: number = -1;
      for (let i = tailLen - 22; i >= 0; i--) {
        if (tail[i] === 0x50 && tail[i + 1] === 0x4B && tail[i + 2] === 0x05 && tail[i + 3] === 0x06) {
          const commentLen: number = (tail[i + 20] & 0xFF) | ((tail[i + 21] & 0xFF) << 8);
          if (i + 22 + commentLen <= tailLen) {
            eocd = i;
            break;
          }
        }
      }
      if (eocd < 0) {
        return ArchiveBackupService.precheckFail('未找到 ZIP 目录结束标记，归档可能已损坏');
      }
      const totalEntries: number = (tail[eocd + 10] & 0xFF) | ((tail[eocd + 11] & 0xFF) << 8);
      const cdSize: number = ArchiveBackupService.u32LE(tail, eocd + 12);
      const cdOffset: number = ArchiveBackupService.u32LE(tail, eocd + 16);
      if (totalEntries > BackupLimits.MAX_EXTRACTED_ENTRIES) {
        return ArchiveBackupService.precheckFail(
          `文件数量 ${totalEntries} 个，超过上限 ${BackupLimits.MAX_EXTRACTED_ENTRIES} 个`);
      }
      if (totalEntries === 0xFFFF || cdSize === 0xFFFFFFFF || cdOffset === 0xFFFFFFFF) {
        return ArchiveBackupService.precheckFail('归档使用了 ZIP64 扩展结构，超出支持范围');
      }
      if (cdSize > 33554432) {
        return ArchiveBackupService.precheckFail('ZIP 中央目录体积异常');
      }
      if (cdOffset + cdSize > size) {
        return ArchiveBackupService.precheckFail('ZIP 中央目录越界，归档可能已损坏');
      }
      if (cdSize === 0) {
        if (totalEntries === 0) {
          const emptyOk: ZipDirectoryPrecheck = {
            ok: true, error: '', entryCount: 0, totalUncompressed: 0, entries: []
          };
          return emptyOk;
        }
        return ArchiveBackupService.precheckFail('ZIP 中央目录为空但声明了条目');
      }
      const cdBytes: Uint8Array = ArchiveBackupService.readFileRange(file.fd, cdOffset, cdSize);
      return parseZipCentralDirectory(cdBytes, totalEntries);
    } catch (err) {
      return ArchiveBackupService.precheckFail(`读取归档目录失败：${ArchiveBackupService.errorText(err)}`);
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          // ignore
        }
      }
    }
  }

  private static writeAllBytes(dstFd: number, buffer: ArrayBuffer, length: number): void {
    let written: number = 0;
    while (written < length) {
      const chunk: ArrayBuffer = buffer.slice(written, length);
      const once: number = fileIo.writeSync(dstFd, chunk);
      if (once <= 0) {
        throw new Error('写入目标文件失败');
      }
      written += once;
    }
  }

  private static async writeFileToUri(srcPath: string, uri: string): Promise<void> {
    let src: fileIo.File | null = null;
    let dst: fileIo.File | null = null;
    let total: number = 0;
    try {
      const srcStat: fileIo.Stat = fileIo.statSync(srcPath);
      if (srcStat.size <= 0 || srcStat.size > BackupLimits.MAX_ARCHIVE_BYTES) {
        throw new Error('归档文件体积异常或超过上限');
      }
      src = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
      dst = fileIo.openSync(uri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      const buffer: ArrayBuffer = new ArrayBuffer(65536);
      let read: number = fileIo.readSync(src.fd, buffer);
      while (read > 0) {
        total += read;
        if (total > BackupLimits.MAX_ARCHIVE_BYTES) {
          throw new Error('导出内容超过归档大小上限');
        }
        ArchiveBackupService.writeAllBytes(dst.fd, buffer, read);
        read = fileIo.readSync(src.fd, buffer);
      }
    } finally {
      if (src !== null) {
        fileIo.closeSync(src);
      }
      if (dst !== null) {
        fileIo.closeSync(dst);
      }
    }
  }

  private static async copyUriToPath(uri: string, destPath: string): Promise<void> {
    let src: fileIo.File | null = null;
    let dst: fileIo.File | null = null;
    let total: number = 0;
    try {
      src = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      ArchiveBackupService.removeFile(destPath);
      dst = fileIo.openSync(destPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      const buffer: ArrayBuffer = new ArrayBuffer(65536);
      let read: number = fileIo.readSync(src.fd, buffer);
      while (read > 0) {
        total += read;
        if (total > BackupLimits.MAX_ARCHIVE_BYTES) {
          throw new Error('所选归档文件超过大小上限');
        }
        ArchiveBackupService.writeAllBytes(dst.fd, buffer, read);
        read = fileIo.readSync(src.fd, buffer);
      }
    } finally {
      if (src !== null) {
        fileIo.closeSync(src);
      }
      if (dst !== null) {
        fileIo.closeSync(dst);
      }
    }
  }

  private static writeText(path: string, content: string): void {
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
    } finally {
      if (file !== null) {
        fileIo.closeSync(file);
      }
    }
  }

  private static ensureDir(path: string): void {
    try {
      if (!fileIo.accessSync(path)) {
        fileIo.mkdirSync(path, true);
      }
    } catch (err) {
      try {
        fileIo.mkdirSync(path, true);
      } catch (e2) {
        // ignore
      }
    }
  }

  private static recreateDir(path: string): void {
    ArchiveBackupService.removeDir(path);
    fileIo.mkdirSync(path, true);
  }

  private static removeFile(path: string): void {
    try {
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (err) {
      // ignore
    }
  }

  private static removeDir(path: string): void {
    try {
      if (!fileIo.accessSync(path)) {
        return;
      }
      const stat: fileIo.Stat = fileIo.statSync(path);
      if (!stat.isDirectory()) {
        fileIo.unlinkSync(path);
        return;
      }
      const children: Array<string> = fileIo.listFileSync(path);
      for (let i = 0; i < children.length; i++) {
        ArchiveBackupService.removeDir(`${path}/${children[i]}`);
      }
      fileIo.rmdirSync(path);
    } catch (err) {
      // ignore
    }
  }

  private static cleanup(stagingDir: string, zipPath: string): void {
    ArchiveBackupService.removeDir(stagingDir);
    ArchiveBackupService.removeFile(zipPath);
  }
}