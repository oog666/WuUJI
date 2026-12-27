/**
 * 智感握姿（HoldingHand）方向映射纯规则（零 @kit.* 依赖，可直接本地单测）。
 * - 默认位于左下角（'left'），右手握持切至右下角（'right'），左手握持或平放回默认左下角；
 * - 双手握持或未识别态保持当前侧，防止操作途中左右抖动。
 */

export class HoldingHandCode {
  static readonly NOT_HELD: number = 0;
  static readonly LEFT_HAND_HELD: number = 1;
  static readonly RIGHT_HAND_HELD: number = 2;
  static readonly BOTH_HANDS_HELD: number = 3;
  static readonly UNKNOWN_STATUS: number = 16;
}

export type VoiceDockSide = 'left' | 'right';

export function resolveHoldingHandSide(status: number, currentSide: VoiceDockSide = 'left'): VoiceDockSide {
  if (status === HoldingHandCode.RIGHT_HAND_HELD) {
    return 'right';
  }
  if (status === HoldingHandCode.LEFT_HAND_HELD || status === HoldingHandCode.NOT_HELD) {
    return 'left';
  }
  return currentSide;
}
