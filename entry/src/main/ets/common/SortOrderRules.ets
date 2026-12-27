/**
 * 卡片排序纯规则：不依赖任何 @kit.* 能力，可直接在本地单元测试中验证。
 * 排序目标统一为「完整有序 ID 列表」，Repository 在 SQLite 事务中校验集合并写回。
 */
export class SortOrderRules {
  /** 移到顶部：目标置为第 0 位，其余保持相对顺序 */
  static moveTop(ids: Array<string>, id: string): Array<string> {
    return SortOrderRules.moveTo(ids, id, 0);
  }

  /** 移到底部：目标置为最后一位，其余保持相对顺序 */
  static moveBottom(ids: Array<string>, id: string): Array<string> {
    return SortOrderRules.moveTo(ids, id, ids.length - 1);
  }

  /** 上移 / 下移一步：已在边界时返回与当前一致的副本（幂等） */
  static moveStep(ids: Array<string>, id: string, delta: number): Array<string> {
    const index: number = ids.indexOf(id);
    if (index < 0) {
      return ids.slice();
    }
    const target: number = SortOrderRules.clampIndex(index + delta, ids.length);
    return SortOrderRules.moveTo(ids, id, target);
  }

  /** 将 id 移到 targetIndex（越界自动夹紧），返回新数组 */
  static moveTo(ids: Array<string>, id: string, targetIndex: number): Array<string> {
    const result: Array<string> = [];
    const index: number = ids.indexOf(id);
    if (index < 0) {
      return ids.slice();
    }
    for (let i = 0; i < ids.length; i++) {
      if (ids[i] !== id) {
        result.push(ids[i]);
      }
    }
    const insertAt: number = SortOrderRules.clampIndex(targetIndex, result.length);
    result.splice(insertAt, 0, id);
    return result;
  }

  /** 拖拽落点：把 fromIndex 位置的项移动到 toIndex（两者都基于当前完整列表） */
  static reorder(ids: Array<string>, fromIndex: number, toIndex: number): Array<string> {
    if (fromIndex < 0 || fromIndex >= ids.length) {
      return ids.slice();
    }
    const target: number = SortOrderRules.clampIndex(toIndex, ids.length - 1);
    const moving: string = ids[fromIndex];
    return SortOrderRules.moveTo(ids, moving, target);
  }

  /**
   * 拖拽中根据手指纵向位移计算目标落点索引。
   * 使用被拖拽项中心所在槽位：center = fromIndex * stride + offsetY + stride / 2。
   */
  static computeDragTargetIndex(fromIndex: number, dragOffsetY: number, stride: number,
    count: number): number {
    if (count <= 0 || stride <= 0) {
      return 0;
    }
    const raw: number = Math.floor((fromIndex * stride + dragOffsetY + stride / 2) / stride);
    return SortOrderRules.clampIndex(raw, count - 1);
  }

  /**
   * 拖拽过程中，非拖拽卡片为了让出位置产生的纵向位移（vp）。
   * 返回 0 表示保持原位；-stride 表示整体上移一格；+stride 表示整体下移一格。
   */
  static rowShiftY(index: number, fromIndex: number, hoverIndex: number, stride: number): number {
    if (fromIndex === hoverIndex) {
      return 0;
    }
    if (fromIndex < hoverIndex) {
      if (index > fromIndex && index <= hoverIndex) {
        return -stride;
      }
      return 0;
    }
    if (index >= hoverIndex && index < fromIndex) {
      return stride;
    }
    return 0;
  }

  /** 校验拖拽/提交的有序 ID 列表是否与当前活跃集合完全一致（无缺失、无重复、无多余） */
  static isCompleteOrder(activeIds: Array<string>, orderedIds: Array<string>): boolean {
    if (activeIds.length !== orderedIds.length) {
      return false;
    }
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < orderedIds.length; i++) {
      const id: string = orderedIds[i];
      if (seen.has(id) || activeIds.indexOf(id) < 0) {
        return false;
      }
      seen.add(id);
    }
    return true;
  }

  /** 将下标夹紧到 [0, max]；max < 0 时返回 0 */
  static clampIndex(value: number, max: number): number {
    if (max <= 0) {
      return 0;
    }
    if (value < 0) {
      return 0;
    }
    if (value > max) {
      return max;
    }
    return value;
  }

  /** 空数组安全判断 */
  static isUsableStride(stride: number): boolean {
    return stride > 0 && Number.isFinite(stride);
  }

  /**
   * 拖拽自动滚动速度：手指进入上下边缘热区后，速度随指尖深度平滑变化（0 → maxSpeed），
   * 返回值带方向：负值向上滚动、正值向下滚动；topInset/bottomInset 为列表内容内边距。
   */
  static edgeAutoScrollDelta(fingerY: number, viewportH: number, topInset: number, bottomInset: number,
    maxSpeed: number = 24): number {
    if (viewportH <= 1 || maxSpeed <= 0) {
      return 0;
    }
    const safeTop: number = Math.max(0, topInset);
    const safeBottom: number = Math.max(0, bottomInset);
    if (safeTop + safeBottom >= viewportH) {
      return 0;
    }
    const usableHeight: number = viewportH - safeTop - safeBottom;
    const zone: number = Math.max(28, Math.min(88, usableHeight * 0.22));
    const topEdge: number = safeTop + zone;
    const bottomEdge: number = viewportH - safeBottom - zone;
    if (fingerY < topEdge) {
      const depth: number = SortOrderRules.clampUnit((topEdge - fingerY) / zone);
      return -maxSpeed * depth;
    }
    if (fingerY > bottomEdge) {
      const depth: number = SortOrderRules.clampUnit((fingerY - bottomEdge) / zone);
      return maxSpeed * depth;
    }
    return 0;
  }

  private static clampUnit(value: number): number {
    if (!Number.isFinite(value) || value <= 0) {
      return 0;
    }
    if (value >= 1) {
      return 1;
    }
    return value;
  }

  /**
   * 恢复删除记录时的合法插入位置：
   * - 删除前的 sortOrder 作为目标位置，按当前同级数量夹紧到 [0, currentCount]；
   * - 非法/缺失序号（旧记录兜底）追加到末尾，避免抢占现有卡片位置。
   */
  static restoreInsertIndex(originalSortOrder: number, currentCount: number): number {
    const count: number = currentCount > 0 ? Math.floor(currentCount) : 0;
    if (typeof originalSortOrder !== 'number' || !Number.isFinite(originalSortOrder) ||
      originalSortOrder < 0) {
      return count;
    }
    return SortOrderRules.clampIndex(Math.floor(originalSortOrder), count);
  }

  /**
   * 合并当前同级有序 ID 与待恢复 ID：恢复 ID 插入到原 sortOrder 对应的合法位置，
   * 其余卡片保持相对顺序并整体顺延，结果不存在重复 ID。
   */
  /**
   * 拖拽结束提交/取消规则：正常松手返回重排后的副本；系统手势取消或中断时恢复拖拽前顺序。
   */
  static applyDragEnd(ids: Array<string>, fromIndex: number, toIndex: number, commit: boolean): Array<string> {
    if (!commit) {
      return ids.slice();
    }
    return SortOrderRules.reorder(ids, fromIndex, toIndex);
  }

  static mergeRestoredOrder(activeIds: Array<string>, restoredId: string, originalSortOrder: number): Array<string> {
    const remaining: Array<string> = [];
    for (let i = 0; i < activeIds.length; i++) {
      if (activeIds[i] !== restoredId) {
        remaining.push(activeIds[i]);
      }
    }
    const insertAt: number = SortOrderRules.restoreInsertIndex(originalSortOrder, remaining.length);
    remaining.splice(insertAt, 0, restoredId);
    return remaining;
  }
}