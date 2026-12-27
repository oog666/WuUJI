/**
 * 数据操作协调闸门（纯逻辑、无系统依赖，可在本地单测中直接验证）。
 *
 * 约束：
 * 1. 同一时刻只允许一个备份 / 恢复 / 快照恢复 / 自检任务（backupBusy）。
 * 2. 备份任务持有独占锁期间，所有业务写入（runMutation）都会被拒绝，避免恢复快照与提交之间出现写入。
 * 3. 备份任务进入前会等待已经在途的业务写入结束，保证读取到一致的业务快照。
 * 4. 所有忙碌状态都必须在 try / finally 中通过 exitBackup 释放。
 */
export class OperationGate {
  private static backupBusy: boolean = false;
  private static backupOwner: string = '';
  private static mutationCount: number = 0;
  private static mutationBusy: boolean = false;
  private static waiters: Array<() => void> = [];
  private static mutationWaiters: Array<() => void> = [];

  static isBackupBusy(): boolean {
    return OperationGate.backupBusy;
  }

  static currentBackupOwner(): string {
    return OperationGate.backupOwner;
  }

  static activeMutationCount(): number {
    return OperationGate.mutationCount;
  }

  /**
   * 进入备份/恢复独占区。若已有其他任务持有则抛错；否则等待在途写入结束后返回。
   */
  static async enterBackup(owner: string): Promise<void> {
    if (OperationGate.backupBusy) {
      throw new Error('已有备份或恢复任务正在进行，请稍候再试');
    }
    OperationGate.backupBusy = true;
    OperationGate.backupOwner = owner;
    while (OperationGate.mutationCount > 0) {
      await OperationGate.waitRelease();
    }
  }

  private static waitRelease(): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      OperationGate.waiters.push(resolve);
    });
  }

  static exitBackup(owner: string): void {
    if (OperationGate.backupOwner !== owner) {
      return;
    }
    OperationGate.backupBusy = false;
    OperationGate.backupOwner = '';
    OperationGate.wakeAll();
  }

  private static wakeAll(): void {
    if (OperationGate.mutationCount > 0) {
      return;
    }
    const pending: Array<() => void> = OperationGate.waiters;
    OperationGate.waiters = [];
    for (let i = 0; i < pending.length; i++) {
      pending[i]();
    }
  }

  /**
   * 执行一次业务写入。备份任务进行中时直接拒绝，不会破坏恢复过程的数据快照一致性。
   */
  private static acquireMutationSlot(): Promise<void> {
    if (!OperationGate.mutationBusy) {
      OperationGate.mutationBusy = true;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      OperationGate.mutationWaiters.push(resolve);
    });
  }

  private static releaseMutationSlot(): void {
    if (OperationGate.mutationWaiters.length > 0) {
      const next: (() => void) | undefined = OperationGate.mutationWaiters.shift();
      if (next !== undefined) {
        next();
        return;
      }
    }
    OperationGate.mutationBusy = false;
  }

  /**
   * 执行一次业务写入。备份任务进行中时直接拒绝；通过后按 FIFO 严格串行执行，
   * 避免多个写事务共享同一 RdbStore 时并发交错。
   * 在进入队列时即计入 mutationCount，保证随后的 enterBackup 会等待所有已接受的写入完成。
   */
  static async runMutation<T>(task: () => Promise<T>): Promise<T> {
    if (OperationGate.backupBusy) {
      throw new Error('备份恢复进行中，暂时无法修改数据，请稍后再试');
    }
    OperationGate.mutationCount++;
    await OperationGate.acquireMutationSlot();
    try {
      return await task();
    } finally {
      OperationGate.releaseMutationSlot();
      OperationGate.mutationCount--;
      if (OperationGate.mutationCount === 0) {
        OperationGate.wakeAll();
      }
    }
  }
}