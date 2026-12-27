import { Context } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { CollapseRules } from '../common/CollapseRules';

/**
 * 首页收纳处/收纳盒展开状态持久化：
 * - 内存状态由页面立即更新，380ms 防抖合并连续点击，只保留最后一次意图；
 * - 收纳处/收纳盒分别维护 dirty 与待保存快照，只写入真正变化的一项；
 * - 等待 Preferences.flush() 实际成功后才确认 saved 快照并清除 dirty；
 * - 写入失败保留 dirty 与待保存数据，按 600ms 起指数退避重试（上限 5s）；
 * - 串行写入 + 递增 flushToken，防止旧结果覆盖最新状态；
 * - 页面隐藏 / 应用进入后台时可立即提交待保存偏好。
 * 读写失败均安全降级，不阻塞业务。
 */
export class HomeViewPrefsService {
  private static readonly STORE_NAME: string = 'spotbox_home_view_prefs';
  private static readonly KEY_SPACES: string = 'expanded_space_ids_v1';
  private static readonly KEY_BOXES: string = 'expanded_box_ids_v1';

  private static saveTimer: number = -1;
  private static pendingCtx: Context | null = null;
  private static pendingSpaces: Array<string> = [];
  private static pendingBoxes: Array<string> = [];
  private static dirtySpaces: boolean = false;
  private static dirtyBoxes: boolean = false;
  private static savedSpaces: Array<string> | null = null;
  private static savedBoxes: Array<string> | null = null;
  private static flushing: boolean = false;
  private static flushQueued: boolean = false;
  private static flushToken: number = 0;
  private static retryAttempt: number = 0;

  private static loadIds(context: Context, key: string): Array<string> {
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, {
        name: HomeViewPrefsService.STORE_NAME
      });
      const value: preferences.ValueType = store.getSync(key, '[]');
      if (typeof value === 'string') {
        return CollapseRules.decode(value as string);
      }
      return [];
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error(`HomeViewPrefsService.load ${key} failed: ${error.code} ${error.message}`);
      return [];
    }
  }

  static loadExpandedSpaces(context: Context): Array<string> {
    if (HomeViewPrefsService.dirtySpaces) {
      // 内存中已有尚未落盘的新状态：页面重建时优先返回最新意图
      return HomeViewPrefsService.pendingSpaces.slice();
    }
    const ids: Array<string> = HomeViewPrefsService.loadIds(context, HomeViewPrefsService.KEY_SPACES);
    if (!HomeViewPrefsService.flushing) {
      HomeViewPrefsService.savedSpaces = ids.slice();
      HomeViewPrefsService.pendingSpaces = ids.slice();
    }
    return ids;
  }

  static loadExpandedBoxes(context: Context): Array<string> {
    if (HomeViewPrefsService.dirtyBoxes) {
      return HomeViewPrefsService.pendingBoxes.slice();
    }
    const ids: Array<string> = HomeViewPrefsService.loadIds(context, HomeViewPrefsService.KEY_BOXES);
    if (!HomeViewPrefsService.flushing) {
      HomeViewPrefsService.savedBoxes = ids.slice();
      HomeViewPrefsService.pendingBoxes = ids.slice();
    }
    return ids;
  }

  private static cancelTimer(): void {
    if (HomeViewPrefsService.saveTimer >= 0) {
      clearTimeout(HomeViewPrefsService.saveTimer);
      HomeViewPrefsService.saveTimer = -1;
    }
  }

  private static scheduleDebounceTimer(): void {
    HomeViewPrefsService.cancelTimer();
    HomeViewPrefsService.saveTimer = setTimeout(() => {
      HomeViewPrefsService.saveTimer = -1;
      if (HomeViewPrefsService.flushing) {
        HomeViewPrefsService.flushQueued = true;
        return;
      }
      HomeViewPrefsService.startFlush();
    }, CollapseRules.PERSIST_DEBOUNCE_MS);
  }

  private static scheduleRetryTimer(): void {
    HomeViewPrefsService.cancelTimer();
    const delay: number = CollapseRules.persistRetryDelayMs(HomeViewPrefsService.retryAttempt);
    HomeViewPrefsService.saveTimer = setTimeout(() => {
      HomeViewPrefsService.saveTimer = -1;
      if (HomeViewPrefsService.flushing) {
        HomeViewPrefsService.flushQueued = true;
        return;
      }
      HomeViewPrefsService.startFlush();
    }, delay);
  }

  /** 仅当收纳处展开状态变化时合并进防抖队列；写入前不确认 saved */
  static scheduleExpandedSpaces(context: Context, ids: Array<string>): void {
    const normalized: Array<string> = CollapseRules.normalize(ids);
    if (CollapseRules.sameIds(normalized, HomeViewPrefsService.pendingSpaces)) {
      if (HomeViewPrefsService.dirtySpaces && !HomeViewPrefsService.flushing &&
        HomeViewPrefsService.saveTimer < 0) {
        HomeViewPrefsService.scheduleDebounceTimer();
      }
      return;
    }
    // 非写入期间回退到已保存状态：取消该类别 dirty，避免无意义写入
    if (!HomeViewPrefsService.flushing && HomeViewPrefsService.savedSpaces !== null &&
      CollapseRules.sameIds(normalized, HomeViewPrefsService.savedSpaces as Array<string>)) {
      HomeViewPrefsService.pendingSpaces = normalized;
      HomeViewPrefsService.dirtySpaces = false;
      if (HomeViewPrefsService.dirtyBoxes) {
        HomeViewPrefsService.scheduleDebounceTimer();
      } else {
        HomeViewPrefsService.cancelTimer();
      }
      return;
    }
    HomeViewPrefsService.pendingSpaces = normalized;
    HomeViewPrefsService.dirtySpaces = true;
    HomeViewPrefsService.pendingCtx = context;
    if (HomeViewPrefsService.flushing) {
      HomeViewPrefsService.flushQueued = true;
    } else {
      HomeViewPrefsService.scheduleDebounceTimer();
    }
  }

  /** 仅当收纳盒展开状态变化时合并进防抖队列 */
  static scheduleExpandedBoxes(context: Context, ids: Array<string>): void {
    const normalized: Array<string> = CollapseRules.normalize(ids);
    if (CollapseRules.sameIds(normalized, HomeViewPrefsService.pendingBoxes)) {
      if (HomeViewPrefsService.dirtyBoxes && !HomeViewPrefsService.flushing &&
        HomeViewPrefsService.saveTimer < 0) {
        HomeViewPrefsService.scheduleDebounceTimer();
      }
      return;
    }
    if (!HomeViewPrefsService.flushing && HomeViewPrefsService.savedBoxes !== null &&
      CollapseRules.sameIds(normalized, HomeViewPrefsService.savedBoxes as Array<string>)) {
      HomeViewPrefsService.pendingBoxes = normalized;
      HomeViewPrefsService.dirtyBoxes = false;
      if (HomeViewPrefsService.dirtySpaces) {
        HomeViewPrefsService.scheduleDebounceTimer();
      } else {
        HomeViewPrefsService.cancelTimer();
      }
      return;
    }
    HomeViewPrefsService.pendingBoxes = normalized;
    HomeViewPrefsService.dirtyBoxes = true;
    HomeViewPrefsService.pendingCtx = context;
    if (HomeViewPrefsService.flushing) {
      HomeViewPrefsService.flushQueued = true;
    } else {
      HomeViewPrefsService.scheduleDebounceTimer();
    }
  }

  /** 页面隐藏 / 应用进入后台 / 组件销毁时立即提交尚未保存的偏好 */
  static flushNow(context: Context | null): void {
    HomeViewPrefsService.cancelTimer();
    if (context !== null) {
      HomeViewPrefsService.pendingCtx = context;
    }
    if (!HomeViewPrefsService.dirtySpaces && !HomeViewPrefsService.dirtyBoxes) {
      return;
    }
    if (HomeViewPrefsService.flushing) {
      HomeViewPrefsService.flushQueued = true;
      return;
    }
    HomeViewPrefsService.startFlush();
  }

  private static startFlush(): void {
    if (HomeViewPrefsService.flushing) {
      HomeViewPrefsService.flushQueued = true;
      return;
    }
    if (!HomeViewPrefsService.dirtySpaces && !HomeViewPrefsService.dirtyBoxes) {
      return;
    }
    const target: Context | null = HomeViewPrefsService.pendingCtx;
    if (target === null) {
      return;
    }
    HomeViewPrefsService.cancelTimer();
    HomeViewPrefsService.flushing = true;
    const token: number = ++HomeViewPrefsService.flushToken;
    const writeSpaces: Array<string> = HomeViewPrefsService.pendingSpaces.slice();
    const writeBoxes: Array<string> = HomeViewPrefsService.pendingBoxes.slice();
    const writeDirtySpaces: boolean = HomeViewPrefsService.dirtySpaces;
    const writeDirtyBoxes: boolean = HomeViewPrefsService.dirtyBoxes;
    HomeViewPrefsService.performFlush(target, token, writeSpaces, writeBoxes,
      writeDirtySpaces, writeDirtyBoxes).catch((err: BusinessError) => {
      console.error(`HomeViewPrefsService.performFlush failed: ${err.code} ${err.message}`);
    });
  }

  private static async performFlush(context: Context, token: number, writeSpaces: Array<string>,
    writeBoxes: Array<string>, writeDirtySpaces: boolean, writeDirtyBoxes: boolean): Promise<void> {
    let failed: boolean = false;
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, {
        name: HomeViewPrefsService.STORE_NAME
      });
      if (writeDirtySpaces) {
        store.putSync(HomeViewPrefsService.KEY_SPACES, CollapseRules.encode(writeSpaces));
      }
      if (writeDirtyBoxes) {
        store.putSync(HomeViewPrefsService.KEY_BOXES, CollapseRules.encode(writeBoxes));
      }
      // 必须等待 flush 实际成功后才确认保存完成并清理 dirty
      await store.flush();
    } catch (err) {
      failed = true;
      HomeViewPrefsService.retryAttempt++;
      const error: BusinessError = err as BusinessError;
      console.error(`HomeViewPrefsService.flush failed (attempt ${HomeViewPrefsService.retryAttempt}): ` +
        `${error.code} ${error.message}`);
    } finally {
      HomeViewPrefsService.flushing = false;
      if (!failed && token === HomeViewPrefsService.flushToken) {
        HomeViewPrefsService.retryAttempt = 0;
        if (writeDirtySpaces) {
          HomeViewPrefsService.savedSpaces = writeSpaces.slice();
          // 仅当待保存仍等于本次实际写入快照时才清除 dirty；否则保留新状态继续写入
          HomeViewPrefsService.dirtySpaces =
            !CollapseRules.sameIds(HomeViewPrefsService.pendingSpaces, writeSpaces);
        }
        if (writeDirtyBoxes) {
          HomeViewPrefsService.savedBoxes = writeBoxes.slice();
          HomeViewPrefsService.dirtyBoxes =
            !CollapseRules.sameIds(HomeViewPrefsService.pendingBoxes, writeBoxes);
        }
      }
      // 失败时保留 dirty 与待保存快照；若期间有后台立即提交请求，仍按退避重试避免抖动
      const hasDirty: boolean = HomeViewPrefsService.dirtySpaces || HomeViewPrefsService.dirtyBoxes;
      if (failed) {
        HomeViewPrefsService.flushQueued = false;
        if (hasDirty) {
          HomeViewPrefsService.scheduleRetryTimer();
        }
      } else if (hasDirty) {
        if (HomeViewPrefsService.flushQueued) {
          HomeViewPrefsService.flushQueued = false;
          HomeViewPrefsService.startFlush();
        } else {
          HomeViewPrefsService.scheduleDebounceTimer();
        }
      } else {
        HomeViewPrefsService.flushQueued = false;
      }
    }
  }

  /** 兼容旧调用：调度合并写入 */
  static saveExpandedSpaces(context: Context, ids: Array<string>): void {
    HomeViewPrefsService.scheduleExpandedSpaces(context, ids);
  }

  static saveExpandedBoxes(context: Context, ids: Array<string>): void {
    HomeViewPrefsService.scheduleExpandedBoxes(context, ids);
  }
}