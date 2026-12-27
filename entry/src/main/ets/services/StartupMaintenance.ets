import { Context } from '@kit.AbilityKit';
import { SingleFlight } from '../common/SingleFlight';
import { RdbHelper } from '../data/RdbHelper';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { ArchiveBackupService } from './ArchiveBackupService';
import { ExpirySyncCoordinator } from './ExpirySyncCoordinator';

/**
 * 启动维护任务单飞入口：EntryAbility.onCreate 与 Index.bootstrap 并发调用时共享同一 Promise，
 * 避免备份恢复、贴纸清理队列、表单刷新重复执行；失败后清理状态，后续调用可安全重试。
 */
export class StartupMaintenance {
  private static gate: SingleFlight<void> = new SingleFlight<void>();
  private static completed: boolean = false;
  private static initialSync: Promise<void> = Promise.resolve();

  static whenSynced(): Promise<void> {
    return StartupMaintenance.initialSync;
  }

  static async run(context: Context): Promise<void> {
    if (StartupMaintenance.completed) {
      return;
    }
    try {
      await StartupMaintenance.gate.run(async (): Promise<void> => {
        if (StartupMaintenance.completed) {
          return;
        }
        await StartupMaintenance.runTasks(context);
        StartupMaintenance.completed = true;
      });
    } catch (err) {
      StartupMaintenance.completed = false;
      const error: Error = err as Error;
      throw new Error(error.message);
    }
  }

  private static async runTasks(context: Context): Promise<void> {
    await RdbHelper.getStore(context);
    // 启动时检查并继续处理上次未完成的备份恢复任务（幂等：回滚未提交的新贴纸 / 继续清理已提交任务的残留旧贴纸）
    await ArchiveBackupService.recoverPendingTasks(context);
    // 继续处理上次永久删除时未清理成功的贴纸文件（按统一引用检查，避免误删）
    await SpotBoxRepository.processStickerCleanupQueue(context);
    StartupMaintenance.initialSync = ExpirySyncCoordinator.syncAll(context);
  }

  /** 仅用于测试重置单飞状态 */
  static resetForTest(): void {
    StartupMaintenance.gate.reset();
    StartupMaintenance.initialSync = Promise.resolve();
    StartupMaintenance.completed = false;
  }
}
