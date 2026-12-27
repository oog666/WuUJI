import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { CardMenuAction, CardMenuLayoutModes, CardMenuRules } from '../common/CardMenuRules';
import { Motion } from '../common/Motion';
import {
  SharedCardLayout,
  SharedCardPhases,
  SharedCardStateMachine,
  SharedElementRules,
  SharedElementTransform
} from '../common/SharedElementRules';
import { CardKinds, CardMenuTarget, CardRect } from '../common/Types';
import { BoxCardVisual, SpaceSummaryVisual, StickerCardVisual } from './SharedCardVisuals';

/**
 * 长按卡片共享元素悬浮层（第六轮视觉与交接打磨）：
 * - 状态：Idle → Pressing → Preparing → Lifting → Expanded → Closing → Idle；
 *   Preparing 阶段先在原位置渲染不可见副本，等待容器布局已测 + 预览所需贴纸首帧结算
 *   （或超时取消），再同帧显示副本并通知父页面隐藏源卡片，避免空白贴纸、原卡提前消失或双卡；
 * - 分层：原页面 → 独立背景模糊层（BlurStyle.Regular / 低性能 Thin，仅改变透明度 0→1，300ms）
 *   → 独立轻量暖色遮罩层（透明度 0→0.16，280ms，负责点击关闭）
 *   → 共享元素预览（0.965 → 1.065 峰值 → 1.05 稳定：上升 190ms + 回落 130ms = 320ms）
 *   → 操作菜单（延迟 70ms 后 260ms 淡入上移，未真正出现前不响应点击）；
 * - 触发来源：触摸长按从真实挤压比例 0.965 起浮，鼠标右键/键盘从 1.0 起浮，避免二次缩放跳变；
 * - 内容一致：复用响应式模型统计、focused 绿色聚焦边框与展开状态，展开收纳盒贴纸同步加载；
 * - 关闭：280ms 沿轨迹回位 + 模糊/遮罩/菜单同步消失，源卡不可见时自然淡出降级；
 * - 窗口变化：浮起/展开阶段按当前动画进度估算实时位姿并换算到新布局，从当前视觉状态迁移；
 *   关闭阶段重算回位目标与时长，真正到达新目标后才恢复源卡；令牌保证旧回调失效。
 */
@Component
export struct CardContextMenuOverlay {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop @Watch('onOpenChanged') open: boolean = true;
  @Require @Prop @Watch('onTargetChanged') target: CardMenuTarget;
  @Prop @Watch('onViewportChanged') screenW: number = 360;
  @Prop @Watch('onViewportChanged') screenH: number = 760;
  @Prop @Watch('onViewportChanged') safeTopVp: number = 0;
  @Prop @Watch('onViewportChanged') safeBottomVp: number = 0;
  onAction: (actionId: string) => void = () => {};
  onClosed: () => void = () => {};
  /** 悬浮预览已显示且与源卡片完成视觉交接，父页面据此同帧隐藏列表源卡片 */
  onPreviewReady: () => void = () => {};

  @State mounted: boolean = false;
  @State layout: SharedCardLayout = SharedElementRules.fallbackLayout();
  /** 悬浮预览是否可见：Preparing 期间为 false（仅测量布局），交接后与 opacity 共同呈现 */
  @State previewVisible: boolean = false;
  @State previewOffsetX: number = 0;
  @State previewOffsetY: number = 0;
  /** 统一等比缩放（横纵同一值，避免文字/贴纸被拉伸） */
  @State previewScale: number = 1.0;
  /** 仅源卡片消失降级关闭时使用；正常交接与回位期间保持 1.0 */
  @State previewFade: number = 1.0;
  /** 独立背景模糊层透明度：0 → 1（由布局透明度合成，不削弱模糊强度） */
  @State backdropAlpha: number = 0;
  /** 独立轻量遮罩层进度：0 → 1，最终透明度 = scrimAlpha * CARD_SCRIM_MAX_ALPHA */
  @State scrimAlpha: number = 0;
  @State menuShown: boolean = false;
  /** 菜单真正可见后才允许点击菜单项；进入淡入期间与关闭期间均为 false */
  @State menuInteractive: boolean = false;
  /** 阴影交叉淡化进度：0=贴近按压缩小阴影，1=浮起增强阴影 */
  @State shadowProgress: number = 0;
  @State pressedAction: string = '';

  private enterTimer: number = -1;
  private prepTimer: number = -1;
  private riseTimer: number = -1;
  private liftTimer: number = -1;
  private itemTimer: number = -1;
  private menuReadyTimer: number = -1;
  private exitTimer: number = -1;
  private viewportTimer: number = -1;
  private closing: boolean = false;
  private finished: boolean = false;
  private degradedClosing: boolean = false;
  private chosenAction: string = '';
  private anchorRect: CardRect = { x: 0, y: 0, width: 1, height: 1 };
  private layoutCache: SharedCardLayout | null = null;
  private actionsCache: Array<CardMenuAction> = [];
  private stateMachine: SharedCardStateMachine = new SharedCardStateMachine();

  // —— 准备交接 ——
  private prepActive: boolean = false;
  private prepToken: number = -1;
  private layoutReady: boolean = false;
  private imagesExpected: number = 0;
  private imagesDone: number = 0;
  private previewReadyNotified: boolean = false;

  // —— 触发来源（布局矩形 vs 实际视觉矩形、触摸 0.965 / 右键 1.0）——
  private triggerScale: number = 1.0;
  private triggerVisualRect: CardRect = { x: 0, y: 0, width: 1, height: 1 };

  // —— 浮起时间线（窗口变化时估算实时位姿）——
  private liftStartedAt: number = 0;
  private liftDuration: number = 1;
  private liftStartPose: SharedElementTransform = { offsetX: 0, offsetY: 0, scale: 1 };
  private retargetActive: boolean = false;
  private retargetStartedAt: number = 0;
  private retargetDuration: number = 1;
  private retargetStartPose: SharedElementTransform = { offsetX: 0, offsetY: 0, scale: 1 };
  private retargetTargetPose: SharedElementTransform = { offsetX: 0, offsetY: 0, scale: 1 };

  // —— 关闭时间线（窗口变化时重新计算目标与时长）——
  private closeStartedAt: number = 0;
  private closeDuration: number = 1;
  private closeStartPose: SharedElementTransform = { offsetX: 0, offsetY: 0, scale: 1 };
  private closeTargetPose: SharedElementTransform = { offsetX: 0, offsetY: 0, scale: 1 };

  aboutToAppear(): void {
    this.actionsCache = CardMenuRules.actionsForKind(this.target.kind, this.target.loanActive ?? false);
    this.layoutCache = null;
    this.beginEnter();
  }

  aboutToDisappear(): void {
    this.stateMachine.reset();
    this.clearTimers();
    this.finished = true;
    this.closing = true;
    this.prepActive = false;
    this.retargetActive = false;
    this.degradedClosing = false;
    this.releaseState();
  }

  private clearTimers(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.prepTimer >= 0) {
      clearTimeout(this.prepTimer);
      this.prepTimer = -1;
    }
    if (this.riseTimer >= 0) {
      clearTimeout(this.riseTimer);
      this.riseTimer = -1;
    }
    if (this.liftTimer >= 0) {
      clearTimeout(this.liftTimer);
      this.liftTimer = -1;
    }
    if (this.itemTimer >= 0) {
      clearTimeout(this.itemTimer);
      this.itemTimer = -1;
    }
    if (this.menuReadyTimer >= 0) {
      clearTimeout(this.menuReadyTimer);
      this.menuReadyTimer = -1;
    }
    if (this.exitTimer >= 0) {
      clearTimeout(this.exitTimer);
      this.exitTimer = -1;
    }
    if (this.viewportTimer >= 0) {
      clearTimeout(this.viewportTimer);
      this.viewportTimer = -1;
    }
  }

  private releaseState(): void {
    this.mounted = false;
    this.previewVisible = false;
    this.backdropAlpha = 0;
    this.scrimAlpha = 0;
    this.menuShown = false;
    this.menuInteractive = false;
    this.shadowProgress = 0;
    this.previewFade = 1.0;
    this.previewOffsetX = 0;
    this.previewOffsetY = 0;
    this.previewScale = 1.0;
    this.pressedAction = '';
    this.prepActive = false;
    this.layoutReady = false;
    this.imagesExpected = 0;
    this.imagesDone = 0;
  }

  private actions(): Array<CardMenuAction> {
    if (this.actionsCache.length === 0) {
      this.actionsCache = CardMenuRules.actionsForKind(this.target.kind, this.target.loanActive ?? false);
    }
    return this.actionsCache;
  }

  private computeLayoutFor(rect: CardRect): SharedCardLayout {
    return SharedElementRules.computeLayout(
      rect,
      Math.max(1, this.screenW),
      Math.max(1, this.screenH),
      this.safeTopVp,
      this.safeBottomVp,
      CardMenuRules.MENU_DEFAULT_WIDTH,
      this.actions().length,
      Motion.sharedLiftScale()
    );
  }

  private rebuildLayout(rect: CardRect): SharedCardLayout {
    const next: SharedCardLayout = this.computeLayoutFor(rect);
    this.layoutCache = next;
    return next;
  }

  private resolveTriggerGeometry(): void {
    let scale: number = 1.0;
    if (!Motion.reduced()) {
      scale = SharedElementRules.triggerScaleForSource(
        this.target.triggerSource, this.target.triggerScale, Motion.sharedPressScale());
    }
    this.triggerScale = CardMenuRules.clamp(scale, 0.8, 1.05);
    const derived: CardRect = SharedElementRules.visualRectFromLayout(this.anchorRect, this.triggerScale);
    const supplied: CardRect = this.target.visualRect;
    if (supplied.width > 0 && supplied.height > 0) {
      // 采用调用方记录的真实视觉矩形中心，避免布局矩形与按压缩放重复施加
      this.triggerVisualRect = {
        x: supplied.x,
        y: supplied.y,
        width: derived.width,
        height: derived.height
      };
      // 以布局中心为准修正尺寸，保留 supplied 的实际中心
      this.triggerVisualRect.x = SharedElementRules.rectCenterX(supplied) - derived.width / 2;
      this.triggerVisualRect.y = SharedElementRules.rectCenterY(supplied) - derived.height / 2;
    } else {
      this.triggerVisualRect = derived;
    }
  }

  /** 起点几何：使用实际视觉矩形中心与真实触发比例，容器保持布局自然尺寸，不重复施加按压缩放 */
  private applyTriggerStartGeometry(layout: SharedCardLayout): void {
    const start: SharedElementTransform = SharedElementRules.startTransformForVisual(
      layout, this.triggerVisualRect, this.triggerScale);
    this.previewOffsetX = start.offsetX;
    this.previewOffsetY = start.offsetY;
    this.previewScale = start.scale;
  }

  private applyOpenFinalState(): void {
    this.previewVisible = true;
    this.backdropAlpha = Motion.sharedBackdropMaxAlpha();
    this.scrimAlpha = 1;
    this.menuShown = true;
    this.menuInteractive = true;
    this.shadowProgress = 1;
    this.previewFade = 1.0;
    this.previewOffsetX = 0;
    this.previewOffsetY = 0;
    this.previewScale = this.layout.targetScale;
    this.retargetActive = false;
  }

  private expectedPreviewImages(): number {
    const stickerCount: number = this.target.boxSnapshot !== null ?
      this.target.boxSnapshot.previewStickers.length : 0;
    return SharedElementRules.previewImageCount(
      this.target.kind, this.target.hasImage, this.target.expandedState, stickerCount);
  }

  private notifyPreviewReady(): void {
    if (this.previewReadyNotified) {
      return;
    }
    this.previewReadyNotified = true;
    this.onPreviewReady();
  }

  /** 悬浮副本容器实际测量完成（局部分配到的尺寸有效） */
  private onPreviewAreaMeasured(widthVp: number, heightVp: number): void {
    if (!this.mounted || !this.prepActive || this.closing || this.finished) {
      return;
    }
    if (Number.isNaN(widthVp) || Number.isNaN(heightVp) || widthVp <= 0 || heightVp <= 0) {
      return;
    }
    if (this.stateMachine.phase !== SharedCardPhases.PREPARING || !this.stateMachine.isActive(this.prepToken)) {
      return;
    }
    this.layoutReady = true;
    this.tryCompletePreparation(this.prepToken);
  }

  /** 预览内贴纸首帧结算（加载完成或失败均计数） */
  private onPreviewImageSettled(): void {
    if (!this.prepActive || this.closing || this.finished) {
      return;
    }
    if (this.stateMachine.phase !== SharedCardPhases.PREPARING || !this.stateMachine.isActive(this.prepToken)) {
      return;
    }
    if (this.imagesDone < this.imagesExpected) {
      this.imagesDone++;
    }
    this.tryCompletePreparation(this.prepToken);
  }

  /** 布局与必要图片均已就绪后进行一次原子式视觉交接：先显示悬浮副本，再同帧通知隐藏源卡片 */
  private tryCompletePreparation(prepToken: number): void {
    if (!this.prepActive || this.closing || this.finished) {
      return;
    }
    if (!this.layoutReady || this.imagesDone < this.imagesExpected) {
      return;
    }
    if (this.stateMachine.phase !== SharedCardPhases.PREPARING || !this.stateMachine.isActive(prepToken)) {
      return;
    }
    const liftToken: number = this.stateMachine.markReady(prepToken);
    if (liftToken < 0) {
      return;
    }
    this.prepActive = false;
    this.prepToken = -1;
    if (this.prepTimer >= 0) {
      clearTimeout(this.prepTimer);
      this.prepTimer = -1;
    }
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    this.previewVisible = true;
    this.notifyPreviewReady();
    if (Motion.reduced()) {
      this.applyOpenFinalState();
      this.stateMachine.expand(liftToken);
      return;
    }
    // 下一帧开始从当前真实触发位姿浮起
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      if (liftToken !== this.stateMachine.token || this.stateMachine.phase !== SharedCardPhases.LIFTING ||
        this.closing || this.finished) {
        return;
      }
      this.animateOpenFromCurrent(liftToken);
    }, 16);
  }

  /** 准备超时/失败或准备期间关闭：安全取消并恢复源卡片（源卡从未被隐藏） */
  private cancelPreparation(): void {
    if (!this.prepActive) {
      return;
    }
    this.stateMachine.cancelPreparing();
    this.prepActive = false;
    this.prepToken = -1;
    this.clearTimers();
    this.finished = true;
    this.closing = true;
    this.releaseState();
    this.onClosed();
  }

  private scheduleRiseSettle(token: number): void {
    if (this.riseTimer >= 0) {
      clearTimeout(this.riseTimer);
      this.riseTimer = -1;
    }
    this.riseTimer = setTimeout(() => {
      this.riseTimer = -1;
      if (token !== this.stateMachine.token || this.stateMachine.phase !== SharedCardPhases.LIFTING ||
        this.closing || this.finished) {
        return;
      }
      this.getUIContext().animateTo(Motion.sharedLiftSettleAnimation(), () => {
        this.previewScale = this.layout.targetScale;
      });
    }, Math.max(0, Motion.sharedLiftRiseMs()));
  }

  private scheduleLiftCompletionIn(token: number, delayMs: number): void {
    if (this.liftTimer >= 0) {
      clearTimeout(this.liftTimer);
      this.liftTimer = -1;
    }
    this.liftTimer = setTimeout(() => {
      this.liftTimer = -1;
      if (this.stateMachine.phase === SharedCardPhases.LIFTING && this.stateMachine.isActive(token) &&
        !this.closing && !this.finished) {
        this.retargetActive = false;
        this.stateMachine.expand(token);
      }
    }, Math.max(0, delayMs));
  }

  private scheduleMenuInteractionReady(token: number): void {
    if (this.menuReadyTimer >= 0) {
      clearTimeout(this.menuReadyTimer);
      this.menuReadyTimer = -1;
    }
    this.menuReadyTimer = setTimeout(() => {
      this.menuReadyTimer = -1;
      if (!this.stateMachine.isActive(token) || this.closing || this.finished || !this.menuShown) {
        return;
      }
      const phase: string = this.stateMachine.phase;
      if (phase === SharedCardPhases.LIFTING || phase === SharedCardPhases.EXPANDED) {
        this.menuInteractive = true;
      }
    }, Math.max(0, Motion.cardMenuEnterDuration()));
  }

  private scheduleMenuEnter(token: number): void {
    if (this.itemTimer >= 0) {
      clearTimeout(this.itemTimer);
      this.itemTimer = -1;
    }
    this.itemTimer = setTimeout(() => {
      this.itemTimer = -1;
      if (!this.stateMachine.isActive(token) || this.closing || this.finished) {
        return;
      }
      const phase: string = this.stateMachine.phase;
      if (phase !== SharedCardPhases.LIFTING && phase !== SharedCardPhases.EXPANDED) {
        return;
      }
      this.getUIContext().animateTo(Motion.sharedMenuEnterAnimation(), () => {
        this.menuShown = true;
      });
      this.scheduleMenuInteractionReady(token);
    }, Math.max(0, Motion.cardMenuStartDelayMs()));
  }

  /**
   * 各阶段协调重叠：上升 190ms 到峰值 1.065 并位移归零 + 模糊层 300ms 淡入 + 轻遮罩 280ms 淡入并行；
   * 190ms 时以低回弹弹簧回落至 1.05（130ms）；菜单延迟 70ms 后 260ms 淡入上移。
   */
  private animateOpenFromCurrent(token: number): void {
    this.liftStartedAt = Date.now();
    this.liftDuration = Math.max(1, Motion.sharedLiftDuration());
    this.liftStartPose = {
      offsetX: this.previewOffsetX,
      offsetY: this.previewOffsetY,
      scale: this.previewScale
    };
    this.retargetActive = false;
    const ui = this.getUIContext();
    ui.animateTo(Motion.sharedLiftRiseAnimation(), () => {
      this.previewOffsetX = 0;
      this.previewOffsetY = 0;
      this.previewScale = this.layout.peakScale;
      this.shadowProgress = 1;
    });
    ui.animateTo(Motion.sharedBackdropAnimation(), () => {
      this.backdropAlpha = Motion.sharedBackdropMaxAlpha();
    });
    ui.animateTo(Motion.sharedScrimAnimation(), () => {
      this.scrimAlpha = 1;
    });
    this.scheduleRiseSettle(token);
    this.scheduleLiftCompletionIn(token, Motion.sharedLiftDuration());
    this.scheduleMenuEnter(token);
  }

  /** 进入：先进入 Preparing 渲染不可见副本等待布局与贴纸首帧，就绪后再交接并浮起 */
  private beginEnter(): void {
    this.clearTimers();
    this.stateMachine.reset();
    this.stateMachine.press();
    const prepToken: number = this.stateMachine.prepare();
    if (prepToken < 0) {
      return;
    }
    this.prepToken = prepToken;
    this.closing = false;
    this.finished = false;
    this.degradedClosing = false;
    this.retargetActive = false;
    this.chosenAction = '';
    this.previewReadyNotified = false;
    this.anchorRect = this.target.rect;
    this.actionsCache = CardMenuRules.actionsForKind(this.target.kind, this.target.loanActive ?? false);
    const next: SharedCardLayout = this.rebuildLayout(this.anchorRect);
    this.layout = next;
    this.resolveTriggerGeometry();
    this.previewVisible = false;
    this.backdropAlpha = 0;
    this.scrimAlpha = 0;
    this.menuShown = false;
    this.menuInteractive = false;
    this.pressedAction = '';
    this.previewFade = 1.0;
    this.shadowProgress = 0;
    this.liftStartedAt = 0;
    this.closeDuration = 0;
    this.applyTriggerStartGeometry(next);
    this.layoutReady = false;
    this.prepActive = true;
    this.imagesExpected = this.expectedPreviewImages();
    this.imagesDone = 0;
    this.mounted = true;
    if (Motion.reduced()) {
      // 减弱动效：下一事件循环立即呈现完整菜单并完成交接，取消全部过渡动画延迟
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        if (!this.prepActive || this.closing || this.finished) {
          return;
        }
        if (this.stateMachine.phase !== SharedCardPhases.PREPARING ||
          !this.stateMachine.isActive(prepToken)) {
          return;
        }
        const liftToken: number = this.stateMachine.markReady(prepToken);
        if (liftToken < 0) {
          return;
        }
        this.prepActive = false;
        this.prepToken = -1;
        this.previewVisible = true;
        this.notifyPreviewReady();
        this.applyOpenFinalState();
        this.stateMachine.expand(liftToken);
      }, 0);
      return;
    }
    // 布局确认兜底帧（通常 onAreaChange 会先到达）
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      if (!this.prepActive || this.closing || this.finished) {
        return;
      }
      if (this.stateMachine.phase !== SharedCardPhases.PREPARING ||
        !this.stateMachine.isActive(prepToken)) {
        return;
      }
      this.layoutReady = true;
      this.tryCompletePreparation(prepToken);
    }, SharedElementRules.PREVIEW_LAYOUT_FRAME_MS);
    // 准备超时：安全取消，恢复源卡片可见
    this.prepTimer = setTimeout(() => {
      this.prepTimer = -1;
      if (!this.prepActive || this.closing || this.finished) {
        return;
      }
      if (this.stateMachine.phase !== SharedCardPhases.PREPARING ||
        !this.stateMachine.isActive(prepToken)) {
        return;
      }
      this.cancelPreparation();
    }, SharedElementRules.PREVIEW_READY_TIMEOUT_MS);
  }

  private onOpenChanged(): void {
    if (!this.open) {
      this.startExit(false);
      return;
    }
    if (this.finished || !this.mounted) {
      this.beginEnter();
      return;
    }
    if (this.closing || this.stateMachine.phase === SharedCardPhases.CLOSING) {
      this.reopenFromClosing();
    }
  }

  /** 关闭动画过程中再次打开：从当前视觉状态接续浮起，旧关闭回调因令牌变化失效 */
  private reopenFromClosing(): void {
    if (this.stateMachine.phase !== SharedCardPhases.CLOSING) {
      return;
    }
    const livePose: SharedElementTransform = this.currentLivePose();
    this.clearTimers();
    this.retargetActive = false;
    this.degradedClosing = false;
    this.closeDuration = 0;
    const prepToken: number = this.stateMachine.reopen();
    if (prepToken < 0) {
      return;
    }
    this.closing = false;
    this.finished = false;
    this.chosenAction = '';
    this.previewFade = 1.0;
    this.previewOffsetX = livePose.offsetX;
    this.previewOffsetY = livePose.offsetY;
    this.previewScale = livePose.scale;
    this.previewVisible = true;
    if (Motion.reduced()) {
      const reducedToken: number = this.stateMachine.markReady(prepToken);
      if (reducedToken >= 0) {
        this.applyOpenFinalState();
        this.stateMachine.expand(reducedToken);
      }
      return;
    }
    // 预览早已就绪，直接完成准备并接续浮起
    const liftToken: number = this.stateMachine.markReady(prepToken);
    if (liftToken < 0) {
      return;
    }
    this.previewOffsetX = livePose.offsetX;
    this.previewOffsetY = livePose.offsetY;
    this.previewScale = livePose.scale;
    // 关闭途中已发过 ready 通知时无需重复；若曾释放则重新通知
    this.notifyPreviewReady();
    this.animateOpenFromCurrent(liftToken);
  }

  private onTargetChanged(): void {
    if (!this.mounted || this.closing || this.finished) {
      return;
    }
    this.anchorRect = this.target.rect;
    this.actionsCache = CardMenuRules.actionsForKind(this.target.kind, this.target.loanActive ?? false);
    const next: SharedCardLayout = this.computeLayoutFor(this.anchorRect);
    if (SharedElementRules.sameLayout(this.layout, next)) {
      this.layoutCache = next;
      return;
    }
    this.layoutCache = next;
    const phase: string = this.stateMachine.phase;
    if (Motion.reduced()) {
      this.layout = next;
      this.resolveTriggerGeometry();
      if (this.prepActive || phase === SharedCardPhases.PREPARING || phase === SharedCardPhases.PRESSING) {
        this.applyTriggerStartGeometry(next);
      } else {
        this.applyOpenFinalState();
      }
      return;
    }
    if (this.prepActive || phase === SharedCardPhases.PREPARING || phase === SharedCardPhases.PRESSING) {
      this.layout = next;
      this.resolveTriggerGeometry();
      this.applyTriggerStartGeometry(next);
      return;
    }
    if (phase === SharedCardPhases.LIFTING) {
      this.retargetLiftingTo(this.anchorRect, next);
      return;
    }
    if (phase === SharedCardPhases.EXPANDED) {
      this.retargetExpandedTo(next);
    }
  }

  /** 源卡片元素 ID：三类卡片均以完整共享视觉根节点为回位目标 */
  private sourceElementIds(): Array<string> {
    if (this.target.kind === CardKinds.SPACE) {
      return [`space_summary_${this.target.id}`];
    }
    if (this.target.kind === CardKinds.BOX) {
      return [`box_card_${this.target.id}`];
    }
    return [`item_card_${this.target.id}`];
  }

  private measureElementRect(id: string): CardRect | null {
    try {
      const ui = this.getUIContext();
      const info = ui.getComponentUtils().getRectangleById(id);
      const w: number = ui.px2vp(info.size.width);
      const h: number = ui.px2vp(info.size.height);
      if (w <= 0 || h <= 0) {
        return null;
      }
      const x: number = ui.px2vp(info.windowOffset.x);
      const y: number = ui.px2vp(info.windowOffset.y);
      const visible: boolean = x + w > 0 && x < this.screenW && y + h > 0 && y < this.screenH;
      if (!visible) {
        return null;
      }
      return { x: x, y: y, width: w, height: h };
    } catch (err) {
      return null;
    }
  }

  /** 重新测量源卡片最新矩形；原卡片以透明占位保留布局，因此仍可读回其当前屏幕矩形 */
  private measureSourceRect(reference: CardRect | null): CardRect | null {
    const ids: Array<string> = this.sourceElementIds();
    const candidates: Array<CardRect> = [];
    for (let i = 0; i < ids.length; i++) {
      const rect: CardRect | null = this.measureElementRect(ids[i]);
      if (rect !== null) {
        candidates.push(rect);
      }
    }
    if (candidates.length === 0) {
      return null;
    }
    if (reference === null) {
      return candidates[0];
    }
    const refX: number = SharedElementRules.rectCenterX(reference);
    const refY: number = SharedElementRules.rectCenterY(reference);
    let best: CardRect = candidates[0];
    let bestDist: number = Number.POSITIVE_INFINITY;
    for (let i = 0; i < candidates.length; i++) {
      const dx: number = SharedElementRules.rectCenterX(candidates[i]) - refX;
      const dy: number = SharedElementRules.rectCenterY(candidates[i]) - refY;
      const dist: number = dx * dx + dy * dy;
      if (dist < bestDist) {
        bestDist = dist;
        best = candidates[i];
      }
    }
    return best;
  }

  /** 当前实时显示位姿估算：用于窗口变化/关闭时保持视觉连续（props 会立即变为动画目标值） */
  private currentLivePose(): SharedElementTransform {
    if (this.closing && this.closeDuration > 0) {
      const progress: number = SharedElementRules.liftProgress(
        this.closeStartedAt, Date.now(), this.closeDuration);
      return SharedElementRules.lerpTransform(this.closeStartPose, this.closeTargetPose, progress);
    }
    if (this.retargetActive && this.retargetDuration > 0) {
      const progress: number = SharedElementRules.liftProgress(
        this.retargetStartedAt, Date.now(), this.retargetDuration);
      return SharedElementRules.lerpTransform(this.retargetStartPose, this.retargetTargetPose, progress);
    }
    if (this.stateMachine.phase === SharedCardPhases.LIFTING && this.liftStartedAt > 0) {
      const progress: number = SharedElementRules.liftProgress(
        this.liftStartedAt, Date.now(), this.liftDuration);
      return SharedElementRules.liftPoseAt(progress, this.liftStartPose, this.layout);
    }
    return { offsetX: this.previewOffsetX, offsetY: this.previewOffsetY, scale: this.previewScale };
  }

  private onViewportChanged(): void {
    if (!this.mounted || this.finished) {
      return;
    }
    if (this.viewportTimer >= 0) {
      clearTimeout(this.viewportTimer);
      this.viewportTimer = -1;
    }
    const token: number = this.stateMachine.token;
    this.viewportTimer = setTimeout(() => {
      this.viewportTimer = -1;
      if (!this.mounted || this.finished || token !== this.stateMachine.token) {
        return;
      }
      this.relayoutForViewport();
    }, 16);
  }

  /** 窗口尺寸/安全区变化：按当前阶段从实时位姿平滑迁移，避免重放或提前卸载 */
  private relayoutForViewport(): void {
    const measured: CardRect | null = this.measureSourceRect(this.anchorRect);
    if (measured === null) {
      if (this.closing) {
        // 关闭/降级中源卡消失：让当前退出时间线自然完成
        return;
      }
      this.startExit(true);
      return;
    }
    this.anchorRect = measured;
    this.triggerVisualRect = SharedElementRules.visualRectFromLayout(measured, this.triggerScale);
    const next: SharedCardLayout = this.computeLayoutFor(measured);
    if (SharedElementRules.sameLayout(this.layout, next)) {
      this.layoutCache = next;
      return;
    }
    this.layoutCache = next;
    if (Motion.reduced()) {
      this.layout = next;
      if (this.closing) {
        return;
      }
      if (this.prepActive) {
        this.applyTriggerStartGeometry(next);
      } else {
        this.applyOpenFinalState();
      }
      return;
    }
    if (this.closing) {
      this.retargetClosingTo(measured, next);
      return;
    }
    const phase: string = this.stateMachine.phase;
    if (phase === SharedCardPhases.PREPARING || phase === SharedCardPhases.PRESSING) {
      this.layout = next;
      this.applyTriggerStartGeometry(next);
      // 新尺寸下重新确认布局首帧，不重置已结算的图片计数
      this.layoutReady = false;
      if (this.enterTimer >= 0) {
        clearTimeout(this.enterTimer);
        this.enterTimer = -1;
      }
      const prepToken: number = this.prepToken;
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        if (!this.prepActive || this.prepToken !== prepToken || this.closing || this.finished) {
          return;
        }
        if (this.stateMachine.phase !== SharedCardPhases.PREPARING ||
          !this.stateMachine.isActive(prepToken)) {
          return;
        }
        this.layoutReady = true;
        this.tryCompletePreparation(prepToken);
      }, 16);
      return;
    }
    if (phase === SharedCardPhases.LIFTING) {
      this.retargetLiftingTo(measured, next);
      return;
    }
    if (phase === SharedCardPhases.EXPANDED) {
      this.retargetExpandedTo(next);
    }
  }

  /** 浮起阶段窗口变化：读取当前位姿并换算到新布局，从当前状态迁移到新目标，不回到按压起点 */
  private retargetLiftingTo(measured: CardRect, next: SharedCardLayout): void {
    const oldLayout: SharedCardLayout = this.layout;
    const livePose: SharedElementTransform = this.currentLivePose();
    const token: number = this.stateMachine.retargetLifting();
    if (token < 0) {
      return;
    }
    const wasMenuShown: boolean = this.menuShown;
    const wasMenuInteractive: boolean = this.menuInteractive;
    this.clearTimers();
    const converted: SharedElementTransform = SharedElementRules.retargetPose(oldLayout, livePose, next);
    this.anchorRect = measured;
    this.layoutCache = next;
    this.layout = next;
    this.retargetActive = false;
    this.liftStartedAt = 0;
    this.previewOffsetX = converted.offsetX;
    this.previewOffsetY = converted.offsetY;
    this.previewScale = converted.scale;
    const laneToken: number = token;
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      if (!this.stateMachine.isActive(laneToken) || this.stateMachine.phase !== SharedCardPhases.LIFTING ||
        this.closing || this.finished) {
        return;
      }
      const target: SharedElementTransform = SharedElementRules.targetTransform(next);
      const ms: number = Motion.sharedRetargetDuration();
      const ui = this.getUIContext();
      this.retargetActive = true;
      this.retargetStartedAt = Date.now();
      this.retargetDuration = ms;
      this.retargetStartPose = converted;
      this.retargetTargetPose = target;
      ui.animateTo(Motion.sharedRetargetAnimation(), () => {
        this.previewOffsetX = 0;
        this.previewOffsetY = 0;
        this.previewScale = next.targetScale;
        this.shadowProgress = 1;
      });
      ui.animateTo(Motion.sharedBackdropAnimation(), () => {
        this.backdropAlpha = Motion.sharedBackdropMaxAlpha();
      });
      ui.animateTo(Motion.sharedScrimAnimation(), () => {
        this.scrimAlpha = 1;
      });
      this.scheduleLiftCompletionIn(laneToken, ms);
      if (wasMenuShown) {
        this.menuShown = true;
        this.menuInteractive = true;
      } else {
        this.scheduleMenuEnter(laneToken);
      }
    }, 16);
  }

  /** 已展开（或内容目标变化）窗口变化：保持中心不跳动，从当前位姿平滑迁移到新布局目标 */
  private retargetExpandedTo(next: SharedCardLayout): void {
    const oldLayout: SharedCardLayout = this.layout;
    const livePose: SharedElementTransform = this.currentLivePose();
    const converted: SharedElementTransform = SharedElementRules.retargetPose(oldLayout, livePose, next);
    this.layoutCache = next;
    this.layout = next;
    this.retargetActive = false;
    this.previewOffsetX = converted.offsetX;
    this.previewOffsetY = converted.offsetY;
    this.previewScale = converted.scale;
    const token: number = this.stateMachine.token;
    const phaseAtSchedule: string = this.stateMachine.phase;
    if (this.viewportTimer >= 0) {
      clearTimeout(this.viewportTimer);
      this.viewportTimer = -1;
    }
    this.viewportTimer = setTimeout(() => {
      this.viewportTimer = -1;
      if (!this.mounted || this.finished || this.closing || token !== this.stateMachine.token) {
        return;
      }
      if (this.stateMachine.phase !== phaseAtSchedule) {
        return;
      }
      if (this.stateMachine.phase !== SharedCardPhases.EXPANDED &&
        this.stateMachine.phase !== SharedCardPhases.LIFTING) {
        return;
      }
      const target: SharedElementTransform = SharedElementRules.targetTransform(next);
      const ms: number = Motion.sharedRetargetDuration();
      this.retargetActive = true;
      this.retargetStartedAt = Date.now();
      this.retargetDuration = ms;
      this.retargetStartPose = converted;
      this.retargetTargetPose = target;
      this.getUIContext().animateTo(Motion.sharedRetargetAnimation(), () => {
        this.previewOffsetX = 0;
        this.previewOffsetY = 0;
        this.previewScale = next.targetScale;
        this.shadowProgress = 1;
      });
    }, 16);
  }

  /** 关闭阶段窗口变化：从当前关闭位姿换算到新布局，重算回位目标与时长，到达新目标后才恢复源卡 */
  private retargetClosingTo(measured: CardRect, next: SharedCardLayout): void {
    if (this.degradedClosing) {
      return;
    }
    const oldLayout: SharedCardLayout = this.layout;
    const livePose: SharedElementTransform = this.currentLivePose();
    const token: number = this.stateMachine.retargetClosing();
    if (token < 0) {
      return;
    }
    if (this.exitTimer >= 0) {
      clearTimeout(this.exitTimer);
      this.exitTimer = -1;
    }
    const converted: SharedElementTransform = SharedElementRules.retargetPose(oldLayout, livePose, next);
    const target: SharedElementTransform = SharedElementRules.closeTransform(next, measured);
    const elapsedProgress: number = this.closeDuration > 0 ?
      SharedElementRules.liftProgress(this.closeStartedAt, Date.now(), this.closeDuration) : 1;
    const ms: number = SharedElementRules.closeRetargetDuration(Motion.sharedCloseDuration(), elapsedProgress);
    this.anchorRect = measured;
    this.layoutCache = next;
    this.layout = next;
    this.retargetActive = false;
    this.previewOffsetX = converted.offsetX;
    this.previewOffsetY = converted.offsetY;
    this.previewScale = converted.scale;
    this.closeStartPose = converted;
    this.closeTargetPose = target;
    this.closeStartedAt = Date.now() + 16;
    this.closeDuration = ms;
    this.viewportTimer = setTimeout(() => {
      this.viewportTimer = -1;
      if (!this.stateMachine.isActive(token) || this.stateMachine.phase !== SharedCardPhases.CLOSING ||
        this.finished) {
        return;
      }
      this.closeStartedAt = Date.now();
      this.getUIContext().animateTo({
        duration: ms,
        curve: Curve.FastOutSlowIn,
        onFinish: () => {
          if (this.stateMachine.isActive(token)) {
            this.finishExit(token);
          }
        }
      }, () => {
        this.backdropAlpha = 0;
        this.scrimAlpha = 0;
        this.menuShown = false;
        this.menuInteractive = false;
        this.shadowProgress = 0;
        this.previewFade = 1.0;
        this.previewOffsetX = target.offsetX;
        this.previewOffsetY = target.offsetY;
        this.previewScale = target.scale;
      });
      this.exitTimer = setTimeout(() => {
        this.exitTimer = -1;
        if (this.stateMachine.isActive(token)) {
          this.finishExit(token);
        }
      }, ms + 120);
    }, 16);
  }

  private chooseAction(actionId: string): void {
    if (this.closing || this.finished || !this.menuShown || !this.menuInteractive) {
      return;
    }
    if (this.stateMachine.phase !== SharedCardPhases.EXPANDED &&
      this.stateMachine.phase !== SharedCardPhases.LIFTING) {
      return;
    }
    this.pressedAction = '';
    this.chosenAction = actionId;
    this.startExit(false);
  }

  private launchClose(latest: CardRect, token: number, ms: number,
    startPose: SharedElementTransform): void {
    const close: SharedElementTransform = SharedElementRules.closeTransform(this.layout, latest);
    this.closeStartPose = startPose;
    this.closeTargetPose = close;
    this.closeStartedAt = Date.now();
    this.closeDuration = Math.max(1, ms);
    this.getUIContext().animateTo({
      duration: ms,
      curve: Curve.FastOutSlowIn,
      onFinish: () => {
        if (this.stateMachine.isActive(token)) {
          this.finishExit(token);
        }
      }
    }, () => {
      this.backdropAlpha = 0;
      this.scrimAlpha = 0;
      this.menuShown = false;
      this.menuInteractive = false;
      this.shadowProgress = 0;
      this.previewOffsetX = close.offsetX;
      this.previewOffsetY = close.offsetY;
      this.previewScale = close.scale;
      this.previewFade = 1.0;
    });
    this.exitTimer = setTimeout(() => {
      this.exitTimer = -1;
      if (this.stateMachine.isActive(token)) {
        this.finishExit(token);
      }
    }, ms + 120);
  }

  private startDegradedExit(token: number, livePose: SharedElementTransform): void {
    this.degradedClosing = true;
    this.retargetActive = false;
    this.closeDuration = 0;
    const fadeScale: number = Math.max(0.4, livePose.scale * 0.9);
    this.getUIContext().animateTo(Motion.sharedDegradedCloseAnimation(), () => {
      this.backdropAlpha = 0;
      this.scrimAlpha = 0;
      this.menuShown = false;
      this.menuInteractive = false;
      this.shadowProgress = 0;
      this.previewFade = 0;
      this.previewOffsetX = livePose.offsetX;
      this.previewOffsetY = livePose.offsetY;
      this.previewScale = fadeScale;
    });
    const fallbackMs: number = Motion.sharedDegradedCloseDuration() + 120;
    this.exitTimer = setTimeout(() => {
      this.exitTimer = -1;
      if (this.stateMachine.isActive(token)) {
        this.finishExit(token);
      }
    }, fallbackMs);
  }

  /**
   * 统一退出：菜单淡出收缩 + 独立模糊/遮罩层渐隐 + 悬浮卡沿轨迹等比回到最新源矩形；
   * 预览 alpha 保持 1，结束帧释放悬浮层并由父页面恢复原卡可见性，交接无闪烁。
   */
  private startExit(degraded: boolean): void {
    if (this.closing || this.finished) {
      return;
    }
    if (this.prepActive || this.stateMachine.phase === SharedCardPhases.PREPARING) {
      // 准备阶段尚未交接：源卡仍可见，直接安全取消
      this.cancelPreparation();
      return;
    }
    const livePose: SharedElementTransform = this.currentLivePose();
    const token: number = this.stateMachine.close();
    if (token < 0) {
      return;
    }
    this.closing = true;
    this.degradedClosing = false;
    this.retargetActive = false;
    this.clearTimers();
    this.pressedAction = '';
    this.menuInteractive = false;
    if (Motion.reduced()) {
      this.finishExit(token);
      return;
    }
    const latest: CardRect | null = degraded ? null : this.measureSourceRect(this.anchorRect);
    if (latest === null) {
      // 源卡片已删除或完全不可见：不强行回位，缩小平滑淡出
      this.startDegradedExit(token, livePose);
      return;
    }
    this.anchorRect = latest;
    this.launchClose(latest, token, Motion.sharedCloseDuration(), livePose);
  }

  private finishExit(token: number): void {
    if (this.finished) {
      return;
    }
    if (!this.stateMachine.finishClose(token)) {
      return;
    }
    this.finished = true;
    this.closing = true;
    this.retargetActive = false;
    this.degradedClosing = false;
    this.closeDuration = 0;
    this.clearTimers();
    const action: string = this.chosenAction;
    this.chosenAction = '';
    // 先卸载预览/菜单/模糊节点，再通知父页面恢复源卡片或执行业务动作
    this.releaseState();
    if (action.length > 0) {
      this.onAction(action);
    } else {
      this.onClosed();
    }
  }

  private menuIconSize(layout: SharedCardLayout): number {
    if (layout.mode === CardMenuLayoutModes.MINIMAL) {
      return 15;
    }
    return layout.mode === CardMenuLayoutModes.COMPACT ? 16 : 18;
  }

  private menuFontSize(layout: SharedCardLayout): number {
    if (layout.mode === CardMenuLayoutModes.MINIMAL) {
      return 12.5;
    }
    return layout.mode === CardMenuLayoutModes.COMPACT ? 13.5 : 14;
  }

  private menuRowPadding(layout: SharedCardLayout): number {
    if (layout.mode === CardMenuLayoutModes.MINIMAL) {
      return 10;
    }
    return layout.mode === CardMenuLayoutModes.COMPACT ? 12 : 14;
  }

  private iconRes(icon: string): Resource {
    switch (icon) {
      case 'edit':
        return $r('sys.symbol.square_and_pencil');
      case 'move':
        return $r('sys.symbol.arrow_left_arrow_right');
      case 'sort':
        return $r('sys.symbol.arrow_down_and_line_horizontal_and_arrow_up');
      case 'top':
        return $r('sys.symbol.arrow_up_to_line');
      case 'bottom':
        return $r('sys.symbol.arrow_down_to_line');
      case 'tags':
        return $r('sys.symbol.nfc');
      case 'inspect':
        return $r('sys.symbol.info_circle');
      default:
        return $r('sys.symbol.trash');
    }
  }

  private visualRadius(): number {
    return SharedElementRules.radiusForKind(this.target.kind);
  }

  /** 悬浮内容：与列表原卡片使用同一视觉组件、同一响应式模型统计、focused 状态与展开/折叠状态 */
  @Builder
  PreviewContent() {
    if (this.target.kind === CardKinds.SPACE) {
      SpaceSummaryVisual({
        iconKey: this.target.iconKey ?? 'home',
        spaceId: this.target.id,
        spaceName: this.target.title,
        accentColor: this.target.accentColor,
        nfcBound: this.target.nfcBound,
        boxCount: this.target.boxCount,
        totalItems: this.target.itemCount,
        alertCount: this.target.alertCount,
        expanded: this.target.expandedState,
        focused: this.target.focusedState,
        interactive: false,
        showShadow: false
      })
    } else if (this.target.kind === CardKinds.BOX) {
      if (this.target.boxSnapshot !== null) {
        BoxCardVisual({
          box: this.target.boxSnapshot,
          expanded: this.target.expandedState,
          fullWidth: true,
          filesDir: this.target.filesDir,
          interactive: false,
          showShadow: false,
          syncLoad: true,
          onImageSettled: () => {
            this.onPreviewImageSettled();
          }
        })
      }
    } else {
      StickerCardVisual({
        stickerUri: this.target.stickerUri,
        itemName: this.target.title,
        quantity: this.target.quantity,
        level: this.target.badgeLevel,
        badgeText: this.target.badgeText,
        tilt: this.target.tilt,
        hasImage: this.target.hasImage,
        hovered: false,
        pressed: false,
        showShadow: false,
        syncLoad: true,
        onImageSettled: () => {
          this.onPreviewImageSettled();
        }
      })
    }
  }

  /**
   * 共享元素悬浮层：
   * 透明定位/位移动画容器（自然尺寸）→ 双层交叉淡化圆角阴影（保持原卡圆角）→
   * 圆角裁剪层承载与源卡片完全一致的视觉内容；仅使用 scale/translate/opacity 动画。
   */
  @Builder
  PreviewLayer() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(this.visualRadius())
        .backgroundColor(this.colors().CARD_BG)
        .shadow(Motion.previewRestShadowOptions())
        .opacity(1 - this.shadowProgress)

      Column()
        .width('100%')
        .height('100%')
        .borderRadius(this.visualRadius())
        .backgroundColor(this.colors().CARD_BG)
        .shadow(Motion.previewShadowOptions())
        .opacity(this.shadowProgress)

      Stack({ alignContent: Alignment.TopStart }) {
        this.PreviewContent()
      }
      .width('100%')
      .height('100%')
      .borderRadius(this.visualRadius())
      .clip(true)
    }
    .id('shared_preview_root')
    .width(this.layout.sourceWidth)
    .height(this.layout.sourceHeight)
    .position({ x: this.layout.nodeX, y: this.layout.nodeY })
    .translate({ x: this.previewOffsetX, y: this.previewOffsetY })
    .scale({
      x: this.previewScale,
      y: this.previewScale,
      centerX: '50%',
      centerY: '50%'
    })
    .opacity(this.previewVisible ? this.previewFade : 0)
    .hitTestBehavior(HitTestMode.None)
    .zIndex(2)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      this.onPreviewAreaMeasured(Number(newArea.width), Number(newArea.height));
    })
  }

  @Builder
  MenuRow(layout: SharedCardLayout, action: CardMenuAction, index: number, total: number) {
    Column() {
      Row({ space: layout.mode === CardMenuLayoutModes.MINIMAL ? 8 : 10 }) {
        SymbolGlyph(this.iconRes(action.icon))
          .fontSize(this.menuIconSize(layout))
          .fontColor([action.danger ? this.colors().BRICK : this.colors().TEXT_SUB])
          .flexShrink(0)
        Text(action.label)
          .fontSize(this.menuFontSize(layout))
          .fontWeight(FontWeight.Medium)
          .fontColor(action.danger ? this.colors().BRICK : this.colors().TEXT_MAIN)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
      }
      .width('100%')
      .height(layout.menuItemHeight)
      .padding({ left: this.menuRowPadding(layout), right: this.menuRowPadding(layout) })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.pressedAction === action.id ? this.colors().CHIP_BG : Color.Transparent)
      .onTouch((event: TouchEvent) => {
        if (!this.menuInteractive || !this.menuShown || this.closing || this.finished) {
          return;
        }
        if (event.type === TouchType.Down) {
          this.pressedAction = action.id;
        } else if ((event.type === TouchType.Up || event.type === TouchType.Cancel) &&
          this.pressedAction === action.id) {
          this.pressedAction = '';
        }
      })
      .onClick(() => {
        this.chooseAction(action.id);
      })

      if (index < total - 1) {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor(this.colors().SURFACE_TRAY)
          .margin({ left: 38, right: 12 })
      }
    }
    .width('100%')
  }

  /**
   * 菜单层：opacity/scale/translate 全部由 menuShown 驱动；
   * 进入为 0.97→1、上移 8vp、alpha 0→1（260ms，延迟 70ms），关闭淡出并轻微收缩；
   * 菜单未真正出现/交互前 hitTestBehavior 为 None，避免误触业务操作。
   */
  @Builder
  MenuLayer(layout: SharedCardLayout) {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(18)
        .backgroundColor(this.colors().SURFACE_ELEVATED)
        .shadow(Motion.menuShadowOptions())

      Column() {
        Scroll() {
          Column() {
            ForEach(this.actions(), (action: CardMenuAction, index: number) => {
              this.MenuRow(layout, action, index, this.actions().length)
            }, (action: CardMenuAction): string => this.themeRev + '_' + (action.id + action.label))
          }
          .width('100%')
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .enableScrollInteraction(this.menuInteractive)
      }
      .width('100%')
      .height('100%')
      .borderRadius(18)
      .border({ width: 1, color: this.colors().CARD_STROKE })
      .clip(true)
    }
    .width(layout.menuWidth)
    .height(layout.maxMenuHeight)
    .position({ x: layout.menuX, y: layout.menuY })
    .opacity(this.menuShown ? 1 : 0)
    .translate({ y: this.menuShown ? 0 : Motion.CARD_MENU_ENTER_OFFSET_Y })
    .scale({
      x: this.menuShown ? 1 : Motion.sharedMenuInitialScale(),
      y: this.menuShown ? 1 : Motion.sharedMenuInitialScale(),
      centerX: '50%',
      centerY: '50%'
    })
    .hitTestBehavior(this.menuInteractive ? HitTestMode.Default : HitTestMode.None)
    .zIndex(3)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      // 1) 独立背景模糊层：单层、稳定模糊半径，仅以透明度柔和淡入淡出（低性能降为 Thin，减弱动效不渲染）
      if (this.mounted && Motion.cardBackdropBlurEnabled()) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundBlurStyle(Motion.sharedBackdropBlurStyle())
          .opacity(this.backdropAlpha)
          .hitTestBehavior(HitTestMode.None)
      }

      // 2) 独立轻量暖色遮罩层：明显减少灰感，负责空白处点击关闭
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Motion.CARD_SCRIM_COLOR)
        .opacity(this.scrimAlpha * Motion.CARD_SCRIM_MAX_ALPHA)
        .onClick(() => {
          this.startExit(false);
        })

      // 3) 共享元素预览（Preparing 期间 opacity 0 仅用于布局测量，不拦截点击）
      if (this.mounted) {
        this.PreviewLayer()
      }

      // 4) 操作菜单：浮起后延迟进入，未交互前不接收点击
      if (this.mounted && this.layout.maxMenuHeight > 0) {
        this.MenuLayer(this.layout)
      }
    }
    .width('100%')
    .height('100%')
    .position({ x: 0, y: 0 })
    .zIndex(40)
  }
}