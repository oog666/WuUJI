import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { StorageKeys } from '../common/Constants';
import { resolveHoldingHandSide, VoiceDockSide } from '../common/HoldingHandRules';

const HILOG_DOMAIN: number = 0x0001;
const HILOG_TAG: string = 'SpotBoxGrip';

/**
 * 智感握姿感知服务：
 * - 依赖 system_grant 普通权限 ohos.permission.DETECT_GESTURE（无弹窗、免 ACL）。
 * - 仅在手持移动设备前台订阅 holdingHandChanged，后台或销毁时成对取消订阅。
 * - 不支持设备或模拟器静默保持默认左下角（'left'）。
 */
export class HoldingHandService {
  private static subscribed: boolean = false;
  private static currentSide: VoiceDockSide = 'left';

  private static readonly onHoldingHandChanged = (status: motion.HoldingHandStatus): void => {
    const nextSide: VoiceDockSide = resolveHoldingHandSide(Number(status), HoldingHandService.currentSide);
    if (nextSide !== HoldingHandService.currentSide) {
      HoldingHandService.currentSide = nextSide;
      AppStorage.setOrCreate<string>(StorageKeys.HOLDING_HAND_SIDE, nextSide);
    }
  };

  static isSupported(): boolean {
    try {
      if (deviceInfo.deviceType === '2in1') {
        return false;
      }
      return canIUse('SystemCapability.MultimodalAwareness.Motion');
    } catch {
      return false;
    }
  }

  static start(): void {
    AppStorage.setOrCreate<string>(StorageKeys.HOLDING_HAND_SIDE, HoldingHandService.currentSide);
    if (HoldingHandService.subscribed || !HoldingHandService.isSupported()) {
      return;
    }
    try {
      motion.on('holdingHandChanged', HoldingHandService.onHoldingHandChanged);
      HoldingHandService.subscribed = true;
    } catch (err) {
      const be: BusinessError = err as BusinessError;
      hilog.warn(HILOG_DOMAIN, HILOG_TAG, 'subscribe holdingHandChanged skipped code=%{public}d',
        typeof be.code === 'number' ? be.code : -1);
      HoldingHandService.subscribed = false;
    }
  }

  static stop(): void {
    if (!HoldingHandService.subscribed) {
      return;
    }
    try {
      motion.off('holdingHandChanged', HoldingHandService.onHoldingHandChanged);
    } catch {
      // 忽略退订状态竞态
    } finally {
      HoldingHandService.subscribed = false;
    }
  }
}
