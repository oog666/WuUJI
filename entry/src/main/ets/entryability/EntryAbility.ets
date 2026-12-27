import { IntentShareService } from '../services/IntentShareService';
import { PrivacyLockPrefsService } from '../services/PrivacyLockPrefsService';
import { AppColors } from '../common/Constants';
import { ThemeId } from '../common/ThemeCatalog';
import { ThemePrefsService } from '../services/ThemePrefsService';
import { Configuration, ConfigurationConstant, AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { RouteDispatcher } from '../common/RouteDispatcher';
import { Motion } from '../common/Motion';
import { NfcTagService } from '../services/NfcTagService';
import { StartupMaintenance } from '../services/StartupMaintenance';
import { HoldingHandService } from '../services/HoldingHandService';
import { VoiceSpeechService } from '../services/VoiceSpeechService';

const DOMAIN: number = 0x0001;
const TAG: string = 'SpotBox';

export default class EntryAbility extends UIAbility {
  private envId: number = -1;
  private mainWindow: window.Window | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    const app = this.context.getApplicationContext();
    PrivacyLockPrefsService.initialize(this.context);
    const pref = ThemePrefsService.load(this.context);
    this.envId = app.on('environment', {
      onConfigurationUpdated: (config: Configuration) => {
        if (AppStorage.get<string>('colorModePref') === 'system' &&
          (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
          config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT)) {
          ThemePrefsService.applyRuntimeState('system', AppStorage.get<ThemeId>('themeId') ?? 'warm_cream',
            config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
        }
      },
      onMemoryLevel: () => {}
    });
    ThemePrefsService.applyRuntimeState(pref.colorMode, pref.themeId,
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK, app);
    Motion.refreshReduced();
    IntentShareService.shareIntent(this.context);
    HoldingHandService.start();
    AppStorage.setOrCreate<number>('safeTopVp', 0);
    AppStorage.setOrCreate<number>('safeBottomVp', 0);
    AppStorage.setOrCreate<number>('keyboardHeightVp', 0);
    AppStorage.setOrCreate<number>('foregroundPulse', 0);
    AppStorage.setOrCreate<number>('backgroundPulse', 0);
    RouteDispatcher.dispatchFromWant(want).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, `dispatch want failed: ${err.message}`);
    });
    // 与 Index.bootstrap 共享同一启动维护任务：数据库初始化、备份恢复、贴纸清理、表单刷新只执行一次
    StartupMaintenance.run(this.context).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, `startup maintenance failed: ${err.message}`);
    });
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onNewWant');
    RouteDispatcher.dispatchFromWant(want).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, `dispatch new want failed: ${err.message}`);
    });
  }

  private syncAvoidAreas(win: window.Window): void {
    try {
      const uiContext = win.getUIContext();
      const systemArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const indicatorArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const keyboardArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD);
      const topVp: number = uiContext.px2vp(systemArea.topRect.height);
      const bottomVp: number = uiContext.px2vp(indicatorArea.bottomRect.height);
      const kbVp: number = uiContext.px2vp(keyboardArea.bottomRect.height);
      AppStorage.setOrCreate<number>('safeTopVp', topVp > 0 ? topVp : 0);
      AppStorage.setOrCreate<number>('safeBottomVp', bottomVp > 0 ? bottomVp : 0);
      AppStorage.setOrCreate<number>('keyboardHeightVp', kbVp > 0 ? kbVp : 0);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.error(DOMAIN, TAG, `sync avoid area failed: ${error.message}`);
    }
  }

  private setupWindowImmersion(win: window.Window): void {
    const isDesktop: boolean = deviceInfo.deviceType === '2in1';
    if (!isDesktop) {
      win.setWindowLayoutFullScreen(true).then(() => {
        this.syncAvoidAreas(win);
      }).catch((err: BusinessError) => {
        hilog.error(DOMAIN, TAG, `setWindowLayoutFullScreen failed: ${err.message}`);
      });
      const refreshBars = (): void => {
        win.setWindowSystemBarProperties({
          statusBarColor: '#00000000',
          statusBarContentColor: AppColors.STATUS_BAR_CONTENT,
          navigationBarColor: '#00000000',
          navigationBarContentColor: AppColors.STATUS_BAR_CONTENT
        }).catch((err: BusinessError) => {
          hilog.error(DOMAIN, TAG, `setWindowSystemBarProperties failed: ${err.message}`);
        });
      };
      ThemePrefsService.setSystemBarUpdater(refreshBars);
      refreshBars();
    } else {
      AppStorage.setOrCreate<number>('safeTopVp', 0);
      AppStorage.setOrCreate<number>('safeBottomVp', 0);
      AppStorage.setOrCreate<number>('keyboardHeightVp', 0);
    }

    try {
      win.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
        if (isDesktop) {
          return;
        }
        try {
          const uiContext = win.getUIContext();
          if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
            const topVp: number = uiContext.px2vp(data.area.topRect.height);
            AppStorage.setOrCreate<number>('safeTopVp', topVp > 0 ? topVp : 0);
          } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
            const bottomVp: number = uiContext.px2vp(data.area.bottomRect.height);
            AppStorage.setOrCreate<number>('safeBottomVp', bottomVp > 0 ? bottomVp : 0);
          } else if (data.type === window.AvoidAreaType.TYPE_KEYBOARD) {
            const kbVp: number = uiContext.px2vp(data.area.bottomRect.height);
            AppStorage.setOrCreate<number>('keyboardHeightVp', kbVp > 0 ? kbVp : 0);
          }
        } catch (err) {
          const error: BusinessError = err as BusinessError;
          hilog.error(DOMAIN, TAG, `avoidAreaChange failed: ${error.message}`);
        }
      });
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.error(DOMAIN, TAG, `register avoidAreaChange failed: ${error.message}`);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, `loadContent failed: ${err.message}`);
        return;
      }
      hilog.info(DOMAIN, TAG, 'loadContent success');
      try {
        const win = windowStage.getMainWindowSync();
        this.mainWindow = win;
        this.setupWindowImmersion(win);
      } catch (e) {
        const error: BusinessError = e as BusinessError;
        hilog.error(DOMAIN, TAG, `getMainWindowSync failed: ${error.message}`);
      }
    });
  }

  onWindowStageDestroy(): void {
    ThemePrefsService.setSystemBarUpdater();
    if (this.mainWindow !== null) {
      try {
        this.mainWindow.off('avoidAreaChange');
      } catch (e) {
      }
      this.mainWindow = null;
    }
  }

  onForeground(): void {
    PrivacyLockPrefsService.foreground();
    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground');
    Motion.refreshReduced();
    HoldingHandService.start();
    const pulse: number = (AppStorage.get<number>('foregroundPulse') ?? 0) + 1;
    AppStorage.setOrCreate<number>('foregroundPulse', pulse);
  }

  onBackground(): void {
    PrivacyLockPrefsService.background();
    hilog.info(DOMAIN, TAG, 'EntryAbility onBackground');
    NfcTagService.stopReader();
    HoldingHandService.stop();
    VoiceSpeechService.stopAll().catch(() => {});
    AppStorage.setOrCreate<number>('keyboardHeightVp', 0);
    const pulse: number = (AppStorage.get<number>('backgroundPulse') ?? 0) + 1;
    AppStorage.setOrCreate<number>('backgroundPulse', pulse);
  }

  onDestroy(): void {
    HoldingHandService.stop();
    VoiceSpeechService.stopAll().catch(() => {});
    ThemePrefsService.setSystemBarUpdater();
    if (this.envId >= 0) {
      this.context.getApplicationContext().off('environment', this.envId);
    }
    hilog.info(DOMAIN, TAG, 'EntryAbility onDestroy');
  }
}
