/**
 * 轻量数据变更信号（纯内存、无系统依赖，单进程内页面共享）。
 *
 * 目标：页面从子页返回时，根据数据是否真的发生变化决定是否刷新，避免 onPageShow 无条件全量查询。
 * 每个维度使用单调递增版本号；页面加载完成后记录已见版本，返回时只比较版本即可。
 * 额外提供全量恢复代际（dataRestoreRev）与跨盒广播版本（boxGlobalRev），确保备份恢复、删除恢复后
 * 旧缓存不会被误判为仍然有效；单条物品保存则通过 singleItemSaveSince 严格确认“仅一次单物品变更”。
 */
export interface LastItemEdit {
  boxId: string;
  itemId: string;
  rev: number;
  operation: string;
}

export class DataChangeSignal {
  private static homeRev: number = 0;
  private static itemGlobalRev: number = 0;
  private static boxHeaderRev: number = 0;
  private static deletedRev: number = 0;
  private static snapshotRev: number = 0;
  private static boxGlobalRev: number = 0;
  private static dataRestoreRev: number = 0;
  private static boxItemsRevMap: Map<string, number> = new Map<string, number>();
  private static lastItemEdit: LastItemEdit | null = null;

  /** 首页结构 / 统计（收纳处、收纳盒、物品数量、临期数量、贴纸预览）发生变化 */
  static homeVersion(): number {
    return DataChangeSignal.homeRev;
  }

  /** 全量物品变化（搜索、临期页面依赖） */
  static itemGlobalVersion(): number {
    return DataChangeSignal.itemGlobalRev;
  }

  /** 收纳盒头部（名称、位置、编码、色标、NFC、所属收纳处等）或详情页空间名变化 */
  static boxHeaderVersion(): number {
    return DataChangeSignal.boxHeaderRev;
  }

  /** 跨收纳盒物品集合广播版本：删除恢复等可能影响任意收纳盒的操作递增 */
  static boxGlobalVersion(): number {
    return DataChangeSignal.boxGlobalRev;
  }

  /** 全量恢复代际（备份恢复 / 数据重建），单调递增；旧页面缓存必须与当前代际不一致时重载 */
  static dataRestoreVersion(): number {
    return DataChangeSignal.dataRestoreRev;
  }

  /** 某个收纳盒内物品列表版本（物品增删改、移动进出、排序） */
  static boxItemsVersion(boxId: string): number {
    const value: number | undefined = DataChangeSignal.boxItemsRevMap.get(boxId);
    return value === undefined ? 0 : value;
  }

  static deletedVersion(): number {
    return DataChangeSignal.deletedRev;
  }

  static snapshotVersion(): number {
    return DataChangeSignal.snapshotRev;
  }

  static lastItemEditInfo(): LastItemEdit | null {
    return DataChangeSignal.lastItemEdit;
  }

  /**
   * 仅当自页面上次确认以来，当前盒内确实只发生了一次“单物品保存”（没有跨盒广播/全量恢复/
   * 额外排序、移动、删除等操作）时返回该编辑信息，允许页面只查这一条物品做定向刷新；
   * 其他任何多变更场景返回 null，调用方应重载当前盒物品列表。
   */
  static singleItemSaveSince(boxId: string, lastBoxVersion: number, lastBoxGlobalVersion: number,
    lastRestoreVersion: number, lastHandledEditRev: number): LastItemEdit | null {
    if (boxId.length === 0) {
      return null;
    }
    if (DataChangeSignal.boxGlobalRev !== lastBoxGlobalVersion) {
      return null;
    }
    if (DataChangeSignal.dataRestoreRev !== lastRestoreVersion) {
      return null;
    }
    if (DataChangeSignal.boxItemsVersion(boxId) !== lastBoxVersion + 1) {
      return null;
    }
    const info: LastItemEdit | null = DataChangeSignal.lastItemEdit;
    if (info === null || info.boxId !== boxId || info.operation !== 'save' || info.rev <= lastHandledEditRev) {
      return null;
    }
    return info;
  }

  private static bumpBoxItems(boxId: string): void {
    if (boxId.length === 0) {
      return;
    }
    const current: number | undefined = DataChangeSignal.boxItemsRevMap.get(boxId);
    DataChangeSignal.boxItemsRevMap.set(boxId, (current === undefined ? 0 : current) + 1);
  }

  static markItemSaved(boxId: string, itemId: string): void {
    DataChangeSignal.itemGlobalRev++;
    DataChangeSignal.homeRev++;
    DataChangeSignal.bumpBoxItems(boxId);
    const info: LastItemEdit = {
      boxId: boxId,
      itemId: itemId,
      rev: DataChangeSignal.itemGlobalRev,
      operation: 'save'
    };
    DataChangeSignal.lastItemEdit = info;
  }

  static markItemDeleted(boxId: string, itemId: string): void {
    DataChangeSignal.itemGlobalRev++;
    DataChangeSignal.homeRev++;
    DataChangeSignal.deletedRev++;
    DataChangeSignal.bumpBoxItems(boxId);
    const info: LastItemEdit = {
      boxId: boxId,
      itemId: itemId,
      rev: DataChangeSignal.itemGlobalRev,
      operation: 'delete'
    };
    DataChangeSignal.lastItemEdit = info;
  }

  static markReminderDaysChanged(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.itemGlobalRev++;
    DataChangeSignal.boxHeaderRev++;
    DataChangeSignal.boxGlobalRev++;
    DataChangeSignal.lastItemEdit = null;
  }

  static markItemMoved(sourceBoxId: string, targetBoxId: string): void {
    DataChangeSignal.itemGlobalRev++;
    DataChangeSignal.homeRev++;
    DataChangeSignal.bumpBoxItems(sourceBoxId);
    DataChangeSignal.bumpBoxItems(targetBoxId);
    DataChangeSignal.boxHeaderRev++;
    DataChangeSignal.lastItemEdit = null;
  }

  static markBoxSaved(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.boxHeaderRev++;
  }

  static markBoxMoved(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.boxHeaderRev++;
  }

  static markBoxDeleted(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.boxHeaderRev++;
    DataChangeSignal.deletedRev++;
  }

  static markSpaceSaved(): void {
    DataChangeSignal.homeRev++;
    // 收纳处改名会同步影响收纳盒卡片与收纳盒详情页头部显示的所属收纳处名称
    DataChangeSignal.boxHeaderRev++;
  }

  static markSpaceDeleted(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.boxHeaderRev++;
    DataChangeSignal.deletedRev++;
  }

  /** 排序已保存：scope = space / box / item；parentId 为所在集合的父级 ID（空间排序传空串） */
  static markOrderSaved(scope: string, parentId: string): void {
    if (scope === 'item') {
      DataChangeSignal.homeRev++;
      DataChangeSignal.bumpBoxItems(parentId);
      DataChangeSignal.lastItemEdit = null;
      return;
    }
    DataChangeSignal.homeRev++;
    if (scope === 'box') {
      DataChangeSignal.boxHeaderRev++;
    }
  }

  static markNfcChanged(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.boxHeaderRev++;
  }

  /** 删除记录新增 / 恢复 / 永久删除：相关页面需要重新拉取最近删除列表，且任意盒内列表可能变化 */
  static markDeletedChanged(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.itemGlobalRev++;
    DataChangeSignal.boxHeaderRev++;
    DataChangeSignal.deletedRev++;
    DataChangeSignal.boxGlobalRev++;
    DataChangeSignal.lastItemEdit = null;
  }

  /** 备份恢复 / 快照恢复：所有数据都可能被替换，递增全量恢复代际并清空局部编辑快捷信息 */
  static markDataRestored(): void {
    DataChangeSignal.homeRev++;
    DataChangeSignal.itemGlobalRev++;
    DataChangeSignal.boxHeaderRev++;
    DataChangeSignal.deletedRev++;
    DataChangeSignal.snapshotRev++;
    DataChangeSignal.boxGlobalRev++;
    DataChangeSignal.dataRestoreRev++;
    DataChangeSignal.boxItemsRevMap.clear();
    DataChangeSignal.lastItemEdit = null;
  }

  static markSnapshotChanged(): void {
    DataChangeSignal.snapshotRev++;
  }

  /** 仅测试使用：重置所有版本号与记录 */
  static resetForTest(): void {
    DataChangeSignal.homeRev = 0;
    DataChangeSignal.itemGlobalRev = 0;
    DataChangeSignal.boxHeaderRev = 0;
    DataChangeSignal.deletedRev = 0;
    DataChangeSignal.snapshotRev = 0;
    DataChangeSignal.boxGlobalRev = 0;
    DataChangeSignal.dataRestoreRev = 0;
    DataChangeSignal.boxItemsRevMap.clear();
    DataChangeSignal.lastItemEdit = null;
  }
}
