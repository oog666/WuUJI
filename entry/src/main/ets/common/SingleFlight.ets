/**
 * 通用单飞任务闸门：并发调用时共享同一个 Promise，任务失败后清理状态允许后续安全重试。
 * 纯 TS 实现，可直接在本地单元测试中验证并发/失败重试语义。
 */
export class SingleFlight<T> {
  private pending: Promise<T> | null = null;

  run(factory: () => Promise<T>): Promise<T> {
    if (this.pending !== null) {
      return this.pending;
    }
    const task: Promise<T> = factory();
    this.pending = task;
    return task.then((value: T): T => {
      if (this.pending === task) {
        this.pending = null;
      }
      return value;
    }, (err: Error): T => {
      if (this.pending === task) {
        this.pending = null;
      }
      const message: string = err !== undefined && err !== null && err.message !== undefined
        ? err.message : '任务执行失败';
      throw new Error(message);
    });
  }

  current(): Promise<T> | null {
    return this.pending;
  }

  hasPending(): boolean {
    return this.pending !== null;
  }

  reset(): void {
    this.pending = null;
  }
}