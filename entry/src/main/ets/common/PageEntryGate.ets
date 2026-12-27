/**
 * 页面入场转场错峰闸门：
 * - 页面 Push 进入时，路由转场动画会占用主线程渲染与布局；
 * - 首屏异步数据如果在转场中途提交 @State，会触发整页重建并让动画「停顿一下」；
 * - 通过 begin(delay) 在转场期间保持关闭，wait() 可让首个异步加载等待转场结束（含少量缓冲）后再提交状态；
 * - 页面提前隐藏/销毁时调用 cancel() 立即放行等待者，由调用方自行用序号或可见性判断是否丢弃结果。
 */
export class PageEntryGate {
  private active: boolean = false;
  private timer: number = -1;
  private resolvers: Array<() => void> = [];

  /** 开始一次入场转场等待；delayMs <= 0（如减弱动效）时立即放行 */
  begin(delayMs: number): void {
    this.cancel();
    if (delayMs <= 0) {
      return;
    }
    this.active = true;
    this.timer = setTimeout(() => {
      this.timer = -1;
      this.finish();
    }, delayMs);
  }

  /** 等待入场转场结束；不在转场等待窗口内时立即完成 */
  wait(): Promise<void> {
    if (!this.active) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      this.resolvers.push(resolve);
    });
  }

  /** 提前结束等待并放行所有等待者 */
  cancel(): void {
    this.finish();
  }

  private finish(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.active = false;
    if (this.resolvers.length === 0) {
      return;
    }
    const pending: Array<() => void> = this.resolvers;
    this.resolvers = [];
    for (let i = 0; i < pending.length; i++) {
      pending[i]();
    }
  }
}