/**
 * 长按交互时序参数（纯常量，便于单元测试与报告核对；实际动效统一经 Motion 使用）。
 * 第六轮：挤压 0.965 / 120ms → 弹起 1.065 → 稳定 1.05（上升 190ms + 回落 130ms = 320ms）、
 * 背景模糊 300ms / 独立遮罩 280ms → 菜单延迟 70ms 后以 260ms 淡入上移 → 关闭 280ms。
 */
export class InteractionTimingRules {
  static readonly CARD_PRESS_MS: number = 120;
  static readonly CARD_POP_RISE_MS: number = 190;
  static readonly CARD_POP_SETTLE_MS: number = 130;
  static readonly CARD_POP_MS: number = 320;
  static readonly MENU_ENTER_MS: number = 260;
  static readonly MENU_START_DELAY_MS: number = 70;
  static readonly MENU_BACKDROP_MS: number = 300;
  static readonly MENU_SCRIM_MS: number = 280;
  static readonly MENU_EXIT_MS: number = 280;
  static readonly COLLAPSE_MS: number = 240;
  static readonly COLLAPSE_MIN_MS: number = 220;
  static readonly COLLAPSE_MAX_MS: number = 280;
  static readonly CARD_PRESS_SCALE: number = 0.965;
  static readonly CARD_POP_SCALE: number = 1.05;
  static readonly CARD_POP_PEAK_SCALE: number = 1.065;
  static readonly MENU_ENTER_OFFSET_Y: number = 8;
  static readonly SCRIM_MAX_ALPHA: number = 0.16;

  /** 菜单于浮起开始后 70ms 启动、持续 260ms，与卡片浮起 320ms 自然重叠 */
  static menuEnterEndMs(): number {
    return InteractionTimingRules.MENU_START_DELAY_MS + InteractionTimingRules.MENU_ENTER_MS;
  }

  static overlapEnterTotalMs(): number {
    return Math.max(InteractionTimingRules.CARD_POP_MS, InteractionTimingRules.MENU_BACKDROP_MS,
      InteractionTimingRules.menuEnterEndMs());
  }

  static clampCollapseMs(requestedMs: number): number {
    if (!Number.isFinite(requestedMs)) {
      return InteractionTimingRules.COLLAPSE_MS;
    }
    return Math.min(InteractionTimingRules.COLLAPSE_MAX_MS,
      Math.max(InteractionTimingRules.COLLAPSE_MIN_MS, Math.round(requestedMs)));
  }
}