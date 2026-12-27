/**
 * 首页折叠状态纯规则：以唯一 ID 数组保存展开的收纳处/收纳盒。
 * - JSON 编解码容错：损坏数据、非数组、重复/空 ID 均安全归一化；
 * - toggle 返回新数组，支持连续快速切换；
 * - 仅管理界面展示状态，不触碰数据层排序与父子关系。
 */
export class CollapseRules {
  static readonly MAX_IDS: number = 20000;
  /** 折叠偏好合并写入防抖：300–500ms，连续点击只落盘最终状态 */
  static readonly PERSIST_DEBOUNCE_MS: number = 380;

  static sameIds(a: Array<string>, b: Array<string>): boolean {
    const left: Array<string> = CollapseRules.normalize(a);
    const right: Array<string> = CollapseRules.normalize(b);
    if (left.length !== right.length) {
      return false;
    }
    for (let i = 0; i < left.length; i++) {
      if (left[i] !== right[i]) {
        return false;
      }
    }
    return true;
  }

  /**
   * 清理已不存在的收纳处/收纳盒 ID（删除恢复、备份恢复或换机数据变化后调用）。
   * 仅保留 validIds 中仍存在的 ID，并维持归一化顺序与去重。
   */
  static pruneWhenSnapshotLoaded(ids: Array<string>, validIds: Array<string>, snapshotLoaded: boolean): Array<string> {
    if (!snapshotLoaded) {
      return CollapseRules.normalize(ids);
    }
    return CollapseRules.prune(ids, validIds);
  }

  /** 持久化失败重试退避：600ms 起，指数增长，上限 5000ms */
  static persistRetryDelayMs(attempt: number): number {
    if (!Number.isFinite(attempt)) {
      return 600;
    }
    const safeAttempt: number = Math.max(1, Math.floor(attempt));
    const delay: number = 600 * Math.pow(2, Math.min(3, safeAttempt - 1));
    return Math.min(5000, Math.round(delay));
  }

  static prune(ids: Array<string>, validIds: Array<string>): Array<string> {
    const clean: Array<string> = CollapseRules.normalize(ids);
    const valid: Array<string> = CollapseRules.normalize(validIds);
    if (valid.length === 0) {
      return [];
    }
    const result: Array<string> = [];
    for (let i = 0; i < clean.length; i++) {
      if (valid.indexOf(clean[i]) >= 0) {
        result.push(clean[i]);
      }
    }
    return result;
  }

  static encode(ids: Array<string>): string {
    const clean: Array<string> = CollapseRules.normalize(ids);
    try {
      return JSON.stringify(clean);
    } catch (err) {
      return '[]';
    }
  }

  static decode(raw: string): Array<string> {
    if (raw === undefined || raw === null || raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const source: Array<Object> = parsed as Array<Object>;
      const result: Array<string> = [];
      for (let i = 0; i < source.length; i++) {
        const value: Object = source[i];
        if (typeof value === 'string') {
          const text: string = value as string;
          if (text.length > 0 && result.indexOf(text) < 0 && result.length < CollapseRules.MAX_IDS) {
            result.push(text);
          }
        }
      }
      return result;
    } catch (err) {
      return [];
    }
  }

  static normalize(ids: Array<string>): Array<string> {
    const result: Array<string> = [];
    if (ids === undefined || ids === null) {
      return result;
    }
    for (let i = 0; i < ids.length; i++) {
      const id: string = ids[i];
      if (typeof id === 'string' && id.length > 0 && result.indexOf(id) < 0 &&
        result.length < CollapseRules.MAX_IDS) {
        result.push(id);
      }
    }
    return result;
  }

  static isExpanded(ids: Array<string>, id: string): boolean {
    return id.length > 0 && ids.indexOf(id) >= 0;
  }

  /** 切换指定 ID 的展开状态，返回新数组（不修改入参） */
  static toggle(ids: Array<string>, id: string): Array<string> {
    const base: Array<string> = CollapseRules.normalize(ids);
    if (id.length === 0) {
      return base;
    }
    const index: number = base.indexOf(id);
    if (index >= 0) {
      base.splice(index, 1);
      return base;
    }
    if (base.length < CollapseRules.MAX_IDS) {
      base.push(id);
    }
    return base;
  }

  /** 展开指定 ID（已展开时原样返回归一化副本），用于 NFC/扫码定位收纳处 */
  static expand(ids: Array<string>, id: string): Array<string> {
    const base: Array<string> = CollapseRules.normalize(ids);
    if (id.length > 0 && base.indexOf(id) < 0 && base.length < CollapseRules.MAX_IDS) {
      base.push(id);
    }
    return base;
  }
}