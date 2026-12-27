import { AppColors } from './Constants';
import { accessibility } from '@kit.AccessibilityKit';
import { curves } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { vibrator } from '@kit.SensorServiceKit';
import { DockRules } from './CardMenuRules';

/**
 * 全局动效规范（暖色手账风格：克制、自然、轻快）。
 * - 页面转场（进入 240ms / 返回 200ms，仅位移与透明度）；首页 Tab 内容 220 / 160ms、位移 14vp；
 * - 底部 Dock：胶囊相邻切换拉伸 1.08、跨两格 1.14、跨三格及以上 1.18；选中图标 1.06；字重交叉淡化；
 * - 卡片长按（第六轮）：按压 0.965 / 120ms → 上升至峰值 1.065（190ms）→ 低回弹回落 1.05（130ms），
 *   浮起共 320ms；独立模糊层 300ms（ Regular，低性能 Thin）与轻量暖色遮罩 280ms（最终透明度 0.16）并行，
 *   菜单延迟 70ms 后以 0.97→1 / 上移 8vp / 260ms 进入，关闭 280ms；
 * - 拖拽排序：其他卡片让位 180ms；统一使用 FastOutSlowIn / 轻弹簧；
 * - 系统开启「减弱动效」时退化为瞬时切换（时长 0、无位移与缩放、不渲染模糊）；
 * - 低性能设备自动缩短时长（85%）、模糊降级为 BlurStyle.Thin 且强度 0.85，不做整层禁用；
 * - 开屏 / 首次引导 / 导航 / 贴纸入场等装饰性动效参数统一在本文件维护。
 */
export class Motion {
  // —— 全局推荐时长 ——
  static readonly PAGE_ENTER_MS: number = 240;
  static readonly PAGE_EXIT_MS: number = 200;
  static readonly TAB_ENTER_MS: number = 220;
  static readonly TAB_EXIT_MS: number = 160;
  static readonly DIALOG_ENTER_MS: number = 220;
  static readonly DIALOG_EXIT_MS: number = 170;
  static readonly SHEET_ENTER_MS: number = 260;
  static readonly SHEET_EXIT_MS: number = 180;
  static readonly SEGMENT_MS: number = 220;
  static readonly PANEL_ENTER_MS: number = 220;
  static readonly PANEL_EXIT_MS: number = 140;
  static readonly EXPAND_MS: number = 200;
  static readonly PRESS_MS: number = 130;
  static readonly PRESS_SCALE: number = 0.97;
  static readonly TAB_OFFSET_X: number = 14;
  /**
   * 路由转场位移（相对页面宽度百分比）：
   * - Push 入场页从右侧整页滑入（100%→0），离场页向左视差 30%；
   * - Pop 顶层页整页向右滑出屏幕（0→100%），下层页从左侧视差 30% 复位。
   * 不能用几十 vp 的微小位移：退场页仍覆盖 90%+ 屏幕时动画先结束、随后页面被移除，会形成明显「先停住再闪切」的卡顿感。
   */
  static readonly PAGE_ENTER_OFFSET_X: string = '100%';
  static readonly PAGE_PUSH_EXIT_OFFSET_X: string = '-30%';
  static readonly PAGE_POP_EXIT_OFFSET_X: string = '100%';
  static readonly PAGE_POP_ENTER_OFFSET_X: string = '-30%';
  static readonly PANEL_OFFSET_X: number = 14;
  static readonly STAGGER_LIMIT: number = 6;
  static readonly STAGGER_STEP_MS: number = 35;
  static readonly STICKER_ENTER_MS: number = 240;
  static readonly STICKER_OFFSET_Y: number = 8;

  // —— 低性能降级参数 ——
  static readonly LOW_PERF_DURATION_FACTOR: number = 0.85;
  static readonly LOW_PERF_MIN_MS: number = 80;
  static readonly LOW_PERF_STAGGER_LIMIT: number = 3;
  static readonly LOW_PERF_STAGGER_STEP_FACTOR: number = 0.6;
  static readonly LOW_PERF_ENTRANCE_MAX_ITEMS: number = 40;

  // —— 导航（手机底部 Dock / 宽屏侧边栏）——
  static readonly NAV_ICON_MS: number = 160;
  static readonly NAV_LABEL_MS: number = 180;
  /** Dock 图标按压缩放：80–120ms 建议区间 */
  static readonly NAV_PRESS_MS: number = 100;
  /** Dock 图标颜色过渡：150–200ms 建议区间 */
  static readonly NAV_COLOR_MS: number = 170;
  /** 胶囊位移弹簧目标时长（真机以响应/阻尼体感为准） */
  static readonly DOCK_PILL_MOVE_MS: number = 260;
  /** 胶囊拉伸与回弹目标时长 */
  static readonly DOCK_PILL_STRETCH_MS: number = 220;
  /** 胶囊最大拉伸比例（用于尺寸/裁剪/阴影范围计算） */
  static readonly DOCK_PILL_MAX_STRETCH: number = 1.18;
  /** 胶囊统一视觉高度与对齐允许偏差（vp） */
  static readonly DOCK_PILL_HEIGHT: number = 48;
  static readonly DOCK_ALIGN_TOLERANCE_VP: number = 1;
  static readonly DOCK_PILL_RADIUS: number = 24;
  /** 跨 NFC 切换时原胶囊收缩目标比例 */
  static readonly DOCK_PILL_HIDDEN_SCALE: number = 0.62;
  static readonly SIDEBAR_ITEM_MS: number = 200;
  static readonly INDICATOR_RESPONSE: number = 0.34;
  static readonly INDICATOR_DAMPING: number = 0.86;
  static readonly INDICATOR_SETTLE_RESPONSE: number = 0.32;
  static readonly INDICATOR_SETTLE_DAMPING: number = 0.84;
  static readonly INDICATOR_SETTLE_MS: number = 110;
  /** 选中图标缩放：轻微放大且与胶囊拉伸分离控制 */
  static readonly DOCK_ICON_SELECTED_SCALE: number = 1.06;
  static readonly DOCK_STRETCH_HOLD_MS: number = 100;
  static readonly NFC_BUTTON_RESPONSE: number = 0.34;
  static readonly NFC_BUTTON_DAMPING: number = 0.82;
  static readonly NFC_PULSE_INTERVAL_MS: number = 920;
  static readonly NFC_PULSE_GROW_MS: number = 860;
  static readonly NFC_PULSE_START_SCALE: number = 0.92;
  static readonly NFC_PULSE_END_SCALE: number = 1.48;
  static readonly NFC_PULSE_START_OPACITY: number = 0.72;
  static readonly NFC_PULSE_STATIC_OPACITY: number = 0.6;

  // —— 长按卡片二级菜单（独立背景模糊 + 轻量遮罩 + 共享元素预览 + 操作菜单）——
  static readonly CARD_LONG_PRESS_MS: number = 400;
  static readonly CARD_LONG_PRESS_MOVE_VP: number = 10;
  /** 第六轮：更清晰的挤压反馈 0.965（0.96–0.97），120ms 自然响应 */
  static readonly CARD_PRESS_SCALE: number = 0.965;
  /** 浮起稳定比例 1.05（1.045–1.055），明显强于第五轮 1.02 */
  static readonly CARD_PREVIEW_POP_SCALE: number = 1.05;
  /** 可选轻微回弹峰值 1.065（1.06–1.07），空间不足时由布局规则等比收紧 */
  static readonly CARD_PREVIEW_PEAK_SCALE: number = 1.065;
  /** 按压反馈：120ms（100–130ms）缩小至 0.965 */
  static readonly CARD_PRESS_MS: number = 120;
  /** 浮起上升 190ms 到峰值 + 回落 130ms 到 1.05，总时长 320ms（300–340ms） */
  static readonly CARD_POP_RISE_MS: number = 190;
  static readonly CARD_POP_SETTLE_MS: number = 130;
  static readonly CARD_POP_MS: number = 320;
  /** 浮起上升使用自然减速；回落阶段使用低回弹弹簧，避免反复弹跳 */
  static readonly CARD_POP_SPRING_RESPONSE: number = 0.3;
  static readonly CARD_POP_SPRING_DAMPING: number = 0.88;
  /** 操作菜单进入：260ms（240–280ms） */
  static readonly CARD_MENU_ENTER_MS: number = 260;
  /** 菜单延迟启动：70ms（浮起开始后 60–80ms 出现） */
  static readonly CARD_MENU_START_DELAY_MS: number = 70;
  /** 关闭菜单：280ms（260–300ms） */
  static readonly CARD_MENU_EXIT_MS: number = 280;
  /** 独立背景模糊层淡入：300ms（280–320ms） */
  static readonly CARD_MENU_BACKDROP_MS: number = 300;
  /** 独立轻量遮罩层淡入：280ms（260–300ms） */
  static readonly CARD_MENU_SCRIM_MS: number = 280;
  static readonly CARD_MENU_ITEM_STAGGER_MS: number = 0;
  static readonly CARD_MENU_STAGGER_LIMIT: number = 0;
  static readonly CARD_MENU_ITEM_OFFSET_Y: number = 0;
  static readonly CARD_MENU_ENTER_OFFSET_Y: number = 8;
  /** 暖色轻量遮罩目标透明度 0.16（0.12–0.22），不再将 0.34 的深色遮罩与模糊混在同一层 */
  static readonly CARD_SCRIM_MAX_ALPHA: number = 0.16;
  static get CARD_SCRIM_COLOR(): string { return AppColors.SCRIM_BASE; }
  static readonly CARD_BACKDROP_MAX_ALPHA: number = 1.0;
  static readonly CARD_LOW_PERF_BACKDROP_ALPHA: number = 0.85;
  // —— 首页折叠卡片 ——
  /** 收纳处/收纳盒展开折叠：240ms（220–280ms 设计区间） */
  static readonly COLLAPSE_MS: number = 240;
  static readonly COLLAPSE_CHILD_OFFSET_Y: number = 6;

  // —— 拖拽排序模式 ——
  static readonly SORT_SHIFT_MS: number = 180;
  static readonly SORT_MODE_ENTER_MS: number = 220;
  static readonly SORT_ROW_LIFT_SCALE: number = 1.03;
  static readonly SORT_ROW_HEIGHT: number = 76;
  static readonly SORT_ROW_GAP: number = 10;

  // —— 开屏动画（WujiSplashOverlay）——
  static readonly SPLASH_OUTER_DELAY_MS: number = 20;
  static readonly SPLASH_OUTER_ENTER_MS: number = 365;
  static readonly SPLASH_INNER_DELAY_MS: number = 80;
  static readonly SPLASH_INNER_ENTER_MS: number = 270;
  static readonly SPLASH_INNER_SETTLE_MS: number = 85;
  static readonly SPLASH_SPOT_DELAY_MS: number = 245;
  static readonly SPLASH_SPOT_ENTER_MS: number = 245;
  static readonly SPLASH_SPOT_SETTLE_MS: number = 80;
  static readonly SPLASH_TITLE_DELAY_MS: number = 310;
  static readonly SPLASH_TITLE_ENTER_MS: number = 290;
  static readonly SPLASH_DISMISS_DELAY_MS: number = 720;
  static readonly SPLASH_HANDOFF_MS: number = 340;
  static readonly SPLASH_BACKDROP_EXIT_MS: number = 260;
  static readonly SPLASH_CHROME_DELAY_MS: number = 60;
  static readonly SPLASH_CHROME_ENTER_MS: number = 300;
  static readonly SPLASH_CONTENT_DELAY_MS: number = 245;
  static readonly SPLASH_CONTENT_ENTER_MS: number = 155;
  static readonly SPLASH_EXIT_MS: number = 400;
  static readonly SPLASH_REDUCED_HOLD_MS: number = 240;
  static readonly SPLASH_MARK_SIZE: number = 144;
  static readonly SPLASH_MARK_OFFSET_Y: number = -55;
  static readonly SPLASH_TITLE_OFFSET_Y: number = 24;

  // —— 首次引导（OnboardingOverlay）——
  static readonly ONBOARDING_ENTER_DELAY_MS: number = 20;
  static readonly ONBOARDING_SCRIM_MS: number = 240;
  static readonly ONBOARDING_CARD_RESPONSE: number = 0.36;
  static readonly ONBOARDING_CARD_DAMPING: number = 0.82;
  static readonly ONBOARDING_CARD_START_SCALE: number = 0.93;
  static readonly ONBOARDING_CARD_START_OFFSET_Y: number = 28;
  static readonly ONBOARDING_STEP_MS: number = 240;
  static readonly ONBOARDING_STEP_OFFSET_X: number = 24;
  static readonly ONBOARDING_EXIT_MS: number = 210;
  static readonly ONBOARDING_EXIT_SCALE: number = 0.94;
  static readonly ONBOARDING_EXIT_OFFSET_Y: number = 18;

  private static lowPerfCached: boolean = false;
  private static lowPerfChecked: boolean = false;
  private static reducedCached: boolean = false;
  private static reducedChecked: boolean = false;

  /**
   * 刷新系统「减弱动效」开关缓存。
   * 该接口为同步无障碍查询，若每次动画/属性计算都调用会在页面重建与转场开始时造成主线程停顿；
   * 由 EntryAbility 在启动与回到前台时刷新，首次访问时兜底读取一次。
   */
  static refreshReduced(): boolean {
    try {
      Motion.reducedCached = accessibility.isAnimationReduceEnabledSync();
    } catch (err) {
      Motion.reducedCached = false;
    }
    Motion.reducedChecked = true;
    return Motion.reducedCached;
  }

  /** 系统「减弱动效」开关（无障碍设置，缓存读取；读取失败时按未开启处理） */
  static reduced(): boolean {
    if (!Motion.reducedChecked) {
      return Motion.refreshReduced();
    }
    return Motion.reducedCached;
  }

  /** 低性能设备（仅用于减少叠层与阴影动画，不降低核心反馈） */
  static lowPerf(): boolean {
    if (!Motion.lowPerfChecked) {
      Motion.lowPerfChecked = true;
      try {
        Motion.lowPerfCached = deviceInfo.performanceClass === deviceInfo.PerformanceClassLevel.CLASS_LEVEL_LOW;
      } catch (err) {
        Motion.lowPerfCached = false;
      }
    }
    return Motion.lowPerfCached;
  }

  /** 减弱动效或低性能设备：跳过双重内容叠层、悬停阴影等较重效果 */
  static lite(): boolean {
    return Motion.reduced() || Motion.lowPerf();
  }

  /** 统一时长：减弱动效 → 0；低性能设备 → 85%；其余保持设计值 */
  static d(ms: number): number {
    if (Motion.reduced()) {
      return 0;
    }
    if (Motion.lowPerf()) {
      return Math.max(Motion.LOW_PERF_MIN_MS, Math.round(ms * Motion.LOW_PERF_DURATION_FACTOR));
    }
    return ms;
  }

  static pageEnterDuration(): number {
    return Motion.d(Motion.PAGE_ENTER_MS);
  }

  static pageExitDuration(): number {
    return Motion.d(Motion.PAGE_EXIT_MS);
  }

  /** 返回页面后延迟刷新数据的时间：等返回转场完全结束并留出缓冲后再开启刷新，避免刷新与转场末帧叠加掉帧 */
  static pageRefreshDelayMs(): number {
    if (Motion.reduced()) {
      return 0;
    }
    return Motion.d(Motion.PAGE_EXIT_MS + 80);
  }

  /**
   * 进入页面后允许提交首屏异步数据、播放贴纸入场动画及落盘偏好的时间：
   * 等 Push 转场（入场页与离场页同步时长）完全结束并留出缓冲，避免状态提交/重建与转场动画叠加造成停顿。
   */
  static pageEnterSettleMs(): number {
    if (Motion.reduced()) {
      return 0;
    }
    return Math.max(Motion.pageEnterDuration(), Motion.pageExitDuration()) + 60;
  }

  /** 按压缩放比例：减弱动效时不缩放 */
  static pressScale(): number {
    return Motion.reduced() ? 1.0 : Motion.PRESS_SCALE;
  }

  /** Dock 指示器拉伸比例：相邻 1.08、跨两格 1.14、跨三格及以上 1.18；减弱动效时不拉伸 */
  static dockStretch(distance: number): number {
    if (Motion.reduced()) {
      return 1.0;
    }
    return DockRules.stretchForStep(distance);
  }

  /** Dock 选中图标缩放：1.06；减弱动效时不缩放 */
  static dockIconScale(selected: boolean): number {
    if (!selected || Motion.reduced()) {
      return 1.0;
    }
    return Motion.DOCK_ICON_SELECTED_SCALE;
  }

  /** 长按触发时长：设计值 400ms（减弱动效不改变触发时长，仅关闭视觉动画） */
  static cardLongPressMs(): number {
    return Motion.CARD_LONG_PRESS_MS;
  }

  /** 卡片按压反馈：按下立即 0.965，120ms 自然响应；缩放原点为卡片中心 */
  static cardPressAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.CARD_PRESS_MS), curve: Curve.FastOutSlowIn };
  }

  /** 浮起上升/回落共用的低回弹弹簧曲线（回落阶段使用） */
  static cardPopCurve(): ICurve {
    return curves.springMotion(Motion.CARD_POP_SPRING_RESPONSE, Motion.CARD_POP_SPRING_DAMPING);
  }

  /** 压到底后向上弹起：190ms 自然减速到峰值 1.065 */
  static cardPopRiseAnimation(): AnimateParam {
    if (Motion.reduced()) {
      return { duration: 0, curve: Curve.Linear };
    }
    return { duration: Motion.d(Motion.CARD_POP_RISE_MS), curve: Curve.FastOutSlowIn };
  }

  /** 峰值回落到稳定悬浮：130ms 低回弹弹簧（低性能设备改为自然减速） */
  static cardPopSettleAnimation(): AnimateParam {
    if (Motion.reduced()) {
      return { duration: 0, curve: Curve.Linear };
    }
    if (Motion.lowPerf()) {
      return { duration: Motion.d(Motion.CARD_POP_SETTLE_MS), curve: Curve.FastOutSlowIn };
    }
    return { curve: Motion.cardPopCurve() };
  }

  /** 兼容旧调用：完整浮起窗口 320ms 的低回弹弹簧（主路径使用 rise + settle 两段） */
  static cardPopAnimation(): AnimateParam {
    if (Motion.reduced()) {
      return { duration: 0, curve: Curve.Linear };
    }
    if (Motion.lowPerf()) {
      return { duration: Motion.d(Motion.CARD_POP_MS), curve: Curve.FastOutSlowIn };
    }
    return { curve: Motion.cardPopCurve() };
  }

  /** 独立背景模糊层淡入：由 BlurStyle.Regular（低性能 Thin）透明度 0 → 1，300ms */
  static cardBackdropAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.CARD_MENU_BACKDROP_MS), curve: Curve.FastOutSlowIn };
  }

  /** 独立轻量遮罩层淡入：由 0 → CARD_SCRIM_MAX_ALPHA，280ms */
  static cardScrimAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.CARD_MENU_SCRIM_MS), curve: Curve.FastOutSlowIn };
  }

  static cardMenuEnterAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.CARD_MENU_ENTER_MS), curve: Curve.FastOutSlowIn };
  }

  static cardMenuExitAnimation(): AnimateParam {
    return { duration: Motion.cardMenuExitAllDuration(), curve: Curve.FastOutSlowIn };
  }

  static cardPressScale(): number {
    return Motion.reduced() ? 1.0 : Motion.CARD_PRESS_SCALE;
  }

  /** 长按触发即时轻触觉反馈（失败静默忽略，不阻塞菜单呈现） */
  static cardLongPressHaptic(): void {
    try {
      vibrator.startVibration({ type: 'time', duration: 12 }, { id: 0, usage: 'touch' }).catch(() => {});
    } catch (err) {
      // 设备不支持振动或权限受限时忽略
    }
  }

  /** 长按预览是否需要延迟到浮起动画结束后再加载新贴纸图片 */
  static cardImageRevealDelayMs(): number {
    return Motion.reduced() ? 0 : Motion.cardPopDuration();
  }

  static dockPillHeight(): number {
    return Motion.DOCK_PILL_HEIGHT;
  }

  static dockPillRadius(): number {
    return Motion.DOCK_PILL_RADIUS;
  }

  static dockAlignmentTolerance(): number {
    return Motion.DOCK_ALIGN_TOLERANCE_VP;
  }

  static cardPreviewScaleX(): number {
    return Motion.cardPreviewScale();
  }

  static cardPreviewScaleY(): number {
    return Motion.cardPreviewScale();
  }

  /** 卡片浮起总时长 320ms（上升 190ms + 回落 130ms） */
  static cardPopDuration(): number {
    return Motion.d(Motion.CARD_POP_RISE_MS) + Motion.d(Motion.CARD_POP_SETTLE_MS);
  }

  static cardPopRiseMs(): number {
    return Motion.d(Motion.CARD_POP_RISE_MS);
  }

  static cardPopSettleMs(): number {
    return Motion.d(Motion.CARD_POP_SETTLE_MS);
  }

  static cardPreviewScale(): number {
    return Motion.reduced() ? 1.0 : Motion.CARD_PREVIEW_POP_SCALE;
  }

  /** 峰值缩放：减弱动效为 1.0，其余为 1.065（布局会再按可用空间收紧） */
  static cardPreviewPeakScale(): number {
    return Motion.reduced() ? 1.0 : Motion.CARD_PREVIEW_PEAK_SCALE;
  }

  static cardMenuEnterDuration(): number {
    return Motion.d(Motion.CARD_MENU_ENTER_MS);
  }

  static cardMenuStartDelayMs(): number {
    return Motion.reduced() ? 0 : Motion.CARD_MENU_START_DELAY_MS;
  }

  static cardMenuExitDuration(): number {
    return Motion.d(Motion.CARD_MENU_EXIT_MS);
  }

  static cardBackdropDuration(): number {
    return Motion.d(Motion.CARD_MENU_BACKDROP_MS);
  }

  static cardScrimDuration(): number {
    return Motion.d(Motion.CARD_MENU_SCRIM_MS);
  }

  /** 预览层浮起阴影：radius 8 / offsetY 4（低性能 radius 6 / offsetY 3），配合安全边距 8/14 */
  static previewShadowOptions(): ShadowOptions {
    if (Motion.lowPerf()) {
      return { radius: 6, color: AppColors.SHADOW_COLOR, offsetY: 3 };
    }
    return { radius: 8, color: AppColors.SHADOW_COLOR, offsetY: 4 };
  }

  /** 共享元素起始（按压）阴影：明显弱于浮起阴影，随 shadowProgress 交叉淡化增强 */
  static previewRestShadowOptions(): ShadowOptions {
    if (Motion.lowPerf()) {
      return { radius: 3, color: AppColors.SHADOW_COLOR_SOFT, offsetY: 1 };
    }
    return { radius: 4, color: AppColors.SHADOW_COLOR_SOFT, offsetY: 1 };
  }

  // ———————————————— 共享元素长按动画 ————————————————

  static sharedPressScale(): number {
    return Motion.cardPressScale();
  }

  static sharedLiftScale(): number {
    return Motion.cardPreviewScale();
  }

  static sharedLiftPeakScale(): number {
    return Motion.cardPreviewPeakScale();
  }

  /** 上升段：190ms 到峰值 */
  static sharedLiftRiseAnimation(): AnimateParam {
    return Motion.cardPopRiseAnimation();
  }

  /** 回落段：低回弹弹簧回到稳定比例 1.05 */
  static sharedLiftSettleAnimation(): AnimateParam {
    return Motion.cardPopSettleAnimation();
  }

  /** 兼容旧调用的总浮起参数 */
  static sharedLiftAnimation(): AnimateParam {
    return Motion.cardPopAnimation();
  }

  static sharedLiftDuration(): number {
    return Motion.cardPopDuration();
  }

  static sharedLiftRiseMs(): number {
    return Motion.cardPopRiseMs();
  }

  /** 窗口变化时从当前位姿平滑迁移到新目标：220ms 自然减速，避免重置回按压起点 */
  static sharedRetargetAnimation(): AnimateParam {
    return { duration: Motion.sharedRetargetDuration(), curve: Curve.FastOutSlowIn };
  }

  static sharedRetargetDuration(): number {
    return Motion.d(220);
  }

  /** 独立背景模糊层淡入：300ms，仅改变 backdropAlpha（最终为 1.0，不再被遮罩透明度削弱） */
  static sharedBackdropAnimation(): AnimateParam {
    return Motion.cardBackdropAnimation();
  }

  /** 独立轻量遮罩层淡入：280ms，目标 scrimAlpha=1（最终透明度由 CARD_SCRIM_MAX_ALPHA=0.16 控制） */
  static sharedScrimAnimation(): AnimateParam {
    return Motion.cardScrimAnimation();
  }

  static sharedMenuEnterAnimation(): AnimateParam {
    return Motion.cardMenuEnterAnimation();
  }

  /** 共享元素回位与菜单/背景恢复同周期（280ms，设计区间 260–300ms） */
  static sharedCloseDuration(): number {
    return Motion.cardMenuExitDuration();
  }

  static sharedCloseAnimation(): AnimateParam {
    return { duration: Motion.sharedCloseDuration(), curve: Curve.FastOutSlowIn };
  }

  /** 源卡片消失/不可见时的降级收起淡出时长 */
  static sharedDegradedCloseDuration(): number {
    return Motion.d(180);
  }

  static sharedDegradedCloseAnimation(): AnimateParam {
    return { duration: Motion.sharedDegradedCloseDuration(), curve: Curve.FastOutSlowIn };
  }

  static sharedMenuInitialScale(): number {
    return Motion.reduced() ? 1.0 : 0.97;
  }

  static sharedMenuExitScale(): number {
    return Motion.reduced() ? 1.0 : 0.97;
  }

  /**
   * 背景模糊层样式：普通设备使用更高一级的 BlurStyle.Regular（明显柔化背景），
   * 低性能设备降为 BlurStyle.Thin，减弱动效模式不启用模糊。
   */
  static sharedBackdropBlurStyle(): BlurStyle {
    if (Motion.reduced()) {
      return BlurStyle.NONE;
    }
    if (Motion.lowPerf()) {
      return BlurStyle.Thin;
    }
    return BlurStyle.Regular;
  }

  /** 模糊层最终合成透明度：普通 1.0；低性能 0.85 降低强度；减弱动效 0（不渲染模糊） */
  static sharedBackdropMaxAlpha(): number {
    if (Motion.reduced()) {
      return 0;
    }
    if (Motion.lowPerf()) {
      return Motion.CARD_LOW_PERF_BACKDROP_ALPHA;
    }
    return Motion.CARD_BACKDROP_MAX_ALPHA;
  }

  /** 菜单阴影：比预览更克制，偏移与半径之和不超过 SAFE_VISUAL_MARGIN */
  static menuShadowOptions(): ShadowOptions {
    if (Motion.lowPerf()) {
      return { radius: 14, color: AppColors.SHADOW_COLOR, offsetY: 4 };
    }
    return { radius: 16, color: AppColors.SHADOW_COLOR, offsetY: 6 };
  }

  static cardPreviewRadius(): number {
    return 20;
  }

  /** 折叠展开动画参数：240ms 平滑展开/折叠；减弱动效时 0ms */
  static collapseDuration(): number {
    return Motion.d(Motion.COLLAPSE_MS);
  }

  static collapseAnimation(): AnimateParam {
    return { duration: Motion.collapseDuration(), curve: Curve.FastOutSlowIn };
  }

  static collapseArrowAnimation(): AnimateParam {
    return { duration: Motion.collapseDuration(), curve: Curve.FastOutSlowIn };
  }

  static collapseTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const appear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: -Motion.COLLAPSE_CHILD_OFFSET_Y }))
      .animation({ duration: Motion.collapseDuration(), curve: Curve.FastOutSlowIn });
    const disappear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: -Motion.COLLAPSE_CHILD_OFFSET_Y }))
      .animation({ duration: Motion.collapseDuration(), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  /** 菜单退出统一时长：菜单与遮罩同步 280ms 淡出；模糊层关闭跟随同一回位周期，避免图层残留 */
  static cardMenuExitAllDuration(): number {
    return Math.max(Motion.cardMenuExitDuration(), Motion.cardScrimDuration());
  }

  /** Dock 胶囊尺寸计算使用的最大拉伸值（不受减弱动效影响，用于保证裁剪边界始终足够） */
  static dockMaxStretch(): number {
    return Motion.DOCK_PILL_MAX_STRETCH;
  }

  /** 跨 NFC 切换时隐藏胶囊的收缩比例 */
  static dockHiddenScale(): number {
    return Motion.reduced() ? 1.0 : Motion.DOCK_PILL_HIDDEN_SCALE;
  }

  /** Dock 图标按压动画：80–120ms */
  static navPressAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.NAV_PRESS_MS), curve: Curve.FastOutSlowIn };
  }

  /** Dock 图标颜色过渡：150–200ms */
  static navColorAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.NAV_COLOR_MS), curve: Curve.FastOutSlowIn };
  }

  /** Dock 胶囊位移曲线（Telegram 式弹性反馈，暖色设计体系下保持克制） */
  static dockPillMoveCurve(): ICurve {
    return curves.springMotion(Motion.INDICATOR_RESPONSE, Motion.INDICATOR_DAMPING);
  }

  /** Dock 胶囊拉伸回落曲线 */
  static dockPillStretchCurve(): ICurve {
    return curves.springMotion(Motion.INDICATOR_SETTLE_RESPONSE, Motion.INDICATOR_SETTLE_DAMPING);
  }

  /** 长按预览是否启用实时背景模糊：低性能设备降为 Thin，减弱动效使用纯遮罩替代 */
  static cardBackdropBlurEnabled(): boolean {
    return !Motion.reduced();
  }

  /** 排序让位动画：其他卡片平滑移动到新槽位 */
  static sortShiftAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.SORT_SHIFT_MS), curve: Curve.FastOutSlowIn };
  }

  static sortShiftDuration(): number {
    return Motion.d(Motion.SORT_SHIFT_MS);
  }

  static sortLiftScale(): number {
    return Motion.reduced() ? 1.0 : Motion.SORT_ROW_LIFT_SCALE;
  }

  static sortModeEnterDuration(): number {
    return Motion.d(Motion.SORT_MODE_ENTER_MS);
  }

  /** 常用按钮/控件的原生按压反馈：0.97 倍；减弱动效时关闭 */
  static pressEffect(): ClickEffect | null {
    if (Motion.reduced()) {
      return null;
    }
    const effect: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: Motion.PRESS_SCALE };
    return effect;
  }

  // ———————————————— 导航动效（Dock / 宽屏侧边栏） ————————————————

  /** 导航指示器统一弹簧曲线：手机底部 Dock 与宽屏侧边栏共用 */
  static indicatorCurve(): ICurve {
    return curves.springMotion(Motion.INDICATOR_RESPONSE, Motion.INDICATOR_DAMPING);
  }

  /** 指示器拉伸后的回落曲线（与主弹簧同源，阻尼略高） */
  static indicatorSettleCurve(): ICurve {
    return curves.springMotion(Motion.INDICATOR_SETTLE_RESPONSE, Motion.INDICATOR_SETTLE_DAMPING);
  }

  /** 底部正中 NFC 按钮状态切换的轻弹簧 */
  static nfcButtonCurve(): ICurve {
    return curves.springMotion(Motion.NFC_BUTTON_RESPONSE, Motion.NFC_BUTTON_DAMPING);
  }

  /** 底部正中 NFC 按钮 / 其它按压态控件：统一 130ms 过渡，减弱动效时 0ms 瞬时 */
  static pressAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.PRESS_MS), curve: Curve.FastOutSlowIn };
  }

  /** 底部 Dock 选中图标：低性能缩短，减弱动效 0ms 瞬时 */
  static navIconAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.NAV_ICON_MS), curve: Curve.FastOutSlowIn };
  }

  /** 底部 Dock 选中文字：低性能缩短，减弱动效 0ms 瞬时 */
  static navLabelAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.NAV_LABEL_MS), curve: Curve.FastOutSlowIn };
  }

  /** 宽屏侧边栏选中图标/文字/指示器：与 Dock 共用统一的 200ms 规范与缓动 */
  static sidebarItemAnimation(): AnimateParam {
    return { duration: Motion.d(Motion.SIDEBAR_ITEM_MS), curve: Curve.FastOutSlowIn };
  }

  /** 底部正中 NFC 按钮图标旋转 / 配色切换；减弱动效时瞬时 */
  static nfcButtonAnimation(): AnimateParam {
    if (Motion.reduced()) {
      return { duration: 0 };
    }
    return { curve: Motion.nfcButtonCurve() };
  }

  // ———————————————— 开屏动画（WujiSplashOverlay） ————————————————

  /** 开屏停留后开始归位转场：正常运行 720ms 入场与停驻 + 400ms 接力。 */
  static splashDismissDelayMs(): number {
    if (Motion.reduced()) {
      return Motion.SPLASH_REDUCED_HOLD_MS;
    }
    if (Motion.lowPerf()) {
      return Math.round(Motion.SPLASH_DISMISS_DELAY_MS * 0.8);
    }
    return Motion.SPLASH_DISMISS_DELAY_MS;
  }

  /** 开屏退出时长：减弱动效 0ms 瞬时 */
  static splashExitDuration(): number {
    if (Motion.reduced()) {
      return 0;
    }
    return Motion.d(Motion.SPLASH_EXIT_MS);
  }

  // ———————————————— 首次引导（OnboardingOverlay） ————————————————

  static onboardingEnterDelayMs(): number {
    return Motion.ONBOARDING_ENTER_DELAY_MS;
  }

  static onboardingScrimDuration(): number {
    return Motion.d(Motion.ONBOARDING_SCRIM_MS);
  }

  static onboardingCardCurve(): ICurve {
    return curves.springMotion(Motion.ONBOARDING_CARD_RESPONSE, Motion.ONBOARDING_CARD_DAMPING);
  }

  static onboardingStepDuration(): number {
    return Motion.d(Motion.ONBOARDING_STEP_MS);
  }

  static onboardingExitDuration(): number {
    return Motion.d(Motion.ONBOARDING_EXIT_MS);
  }

  /** 引导演示动画是否按完整形态播放：仅普通设备为 true；减弱动效 / 低性能设备使用静态演示 */
  static onboardingDemoFull(): boolean {
    return !Motion.lite();
  }

  // ———————————————— 贴纸入场 ————————————————

  /** 首次展示贴纸网格是否允许播放入场：减弱动效跳过；低性能设备大量物品时跳过以保证滚动响应 */
  static stickerEntranceAllowed(itemCount: number): boolean {
    if (itemCount <= 0 || Motion.reduced()) {
      return false;
    }
    if (Motion.lowPerf() && itemCount > Motion.LOW_PERF_ENTRANCE_MAX_ITEMS) {
      return false;
    }
    return true;
  }

  /** 首次展示贴纸错峰入场窗口（毫秒）：窗口结束后不再向新建卡片下发入场序号，避免刷新/数据更新重播 */
  static stickerEntranceWindowMs(): number {
    const limit: number = Motion.lowPerf() ? Motion.LOW_PERF_STAGGER_LIMIT : Motion.STAGGER_LIMIT;
    const step: number = Motion.lowPerf()
      ? Math.round(Motion.STAGGER_STEP_MS * Motion.LOW_PERF_STAGGER_STEP_FACTOR)
      : Motion.STAGGER_STEP_MS;
    return (limit - 1) * step + Motion.d(Motion.STICKER_ENTER_MS) + 60;
  }

  // ———————————————— 通用转场 ————————————————

  /** 普通弹窗：0.96→1、上移 10vp、0→1 淡入；关闭时轻微缩小并淡出（160～180ms） */
  static dialogTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const appear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
      .combine(TransitionEffect.translate({ y: 10 }))
      .animation({ duration: Motion.d(Motion.DIALOG_ENTER_MS), curve: Curve.FastOutSlowIn });
    const disappear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
      .combine(TransitionEffect.translate({ y: 6 }))
      .animation({ duration: Motion.d(Motion.DIALOG_EXIT_MS), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  static sheetAnimation(opening: boolean): AnimateParam {
    return { duration: Motion.d(opening ? Motion.SHEET_ENTER_MS : Motion.SHEET_EXIT_MS), curve: Curve.FastOutSlowIn };
  }

  /** NfcActionMenuSheet：手机端底部上移进入；宽屏居中淡入缩放；退出 180ms */
  static sheetTransition(isWide: boolean): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const enterMs: number = Motion.d(Motion.SHEET_ENTER_MS);
    const exitMs: number = Motion.d(Motion.SHEET_EXIT_MS);
    if (isWide) {
      const appearWide: TransitionEffect = TransitionEffect.opacity(0)
        .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ duration: enterMs, curve: Curve.FastOutSlowIn });
      const disappearWide: TransitionEffect = TransitionEffect.opacity(0)
        .combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
        .animation({ duration: exitMs, curve: Curve.FastOutSlowIn });
      return TransitionEffect.asymmetric(appearWide, disappearWide);
    }
    const appearPhone: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: 56 }))
      .animation({ duration: enterMs, curve: Curve.FastOutSlowIn });
    const disappearPhone: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: 44 }))
      .animation({ duration: exitMs, curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appearPhone, disappearPhone);
  }

  /** 最近删除全屏弹层：轻微上移 + 淡入 */
  static panelTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const appear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: 14 }))
      .animation({ duration: Motion.d(240), curve: Curve.FastOutSlowIn });
    const disappear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: 8 }))
      .animation({ duration: Motion.d(Motion.DIALOG_EXIT_MS), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  /** 撤销提示条：底部上移 12vp 并淡入；关闭时快速淡出 */
  static snackBarTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const appear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: 12 }))
      .animation({ duration: Motion.d(200), curve: Curve.FastOutSlowIn });
    const disappear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: 6 }))
      .animation({ duration: Motion.d(140), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  /** 最近删除等列表记录增删：平滑淡入淡出并轻微缩放 */
  static listItemTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const appear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
      .animation({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.FastOutSlowIn });
    const disappear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
      .animation({ duration: Motion.d(160), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  /** 展开/收起次级内容区域：淡入并轻微下滑（约 200ms） */
  static expandTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const appear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: -6 }))
      .animation({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.FastOutSlowIn });
    const disappear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ y: -4 }))
      .animation({ duration: Motion.d(150), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  /** 标签工坊 NFC / 二维码内容切换：按方向轻微横移进入，旧内容快速淡出 */
  static modePanelTransition(dir: number): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    const appear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ x: dir * Motion.PANEL_OFFSET_X }))
      .animation({ duration: Motion.d(Motion.PANEL_ENTER_MS), curve: Curve.FastOutSlowIn });
    const disappear: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ x: -dir * 6 }))
      .animation({ duration: Motion.d(Motion.PANEL_EXIT_MS), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(appear, disappear);
  }

  /** 二维码预览图片淡入（轻微缩放 0.98→1） */
  static qrImageTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.opacity(0)
      .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
      .animation({ duration: Motion.d(240), curve: Curve.FastOutSlowIn });
  }

  /** 首次展示贴纸卡片：仅少量卡片按顺序错峰，其余（或减弱动效）返回 -1 直接显示 */
  static stickerEnterDelay(index: number): number {
    const limit: number = Motion.lowPerf() ? Motion.LOW_PERF_STAGGER_LIMIT : Motion.STAGGER_LIMIT;
    if (index < 0 || index >= limit) {
      return -1;
    }
    if (Motion.reduced()) {
      return -1;
    }
    const step: number = Motion.lowPerf()
      ? Math.round(Motion.STAGGER_STEP_MS * Motion.LOW_PERF_STAGGER_STEP_FACTOR)
      : Motion.STAGGER_STEP_MS;
    return index * step;
  }
}
