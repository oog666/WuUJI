/**
 * 页面异步请求版本守卫与提交条件纯规则：统一同一数据域的请求版本管理，
 * 防止旧搜索/旧临期请求覆盖新结果，或过期请求清除新请求的刷新标记。
 */
export class AsyncRequestGuard {
  private token: number = 0;

  /** 开始新请求并返回本次令牌（单调递增） */
  begin(): number {
    this.token++;
    return this.token;
  }

  /** 使当前在途请求失效（页面隐藏、切离页面、清空关键词等） */
  invalidate(): void {
    this.token++;
  }

  isCurrent(token: number): boolean {
    return token === this.token;
  }

  current(): number {
    return this.token;
  }

  reset(): void {
    this.token = 0;
  }
}

export class AsyncCommitRules {
  /** 搜索结果提交前校验：请求令牌、当前关键词、当前搜索页、数据版本与本地自然日全部匹配 */
  static canCommitSearch(isLatestToken: boolean, requestKeyword: string, currentKeyword: string,
    requestDataVersion: number, currentDataVersion: number,
    requestDayKey: string, currentDayKey: string, onSearchTab: boolean): boolean {
    if (!isLatestToken || !onSearchTab) {
      return false;
    }
    if (requestKeyword !== currentKeyword) {
      return false;
    }
    if (requestDataVersion !== currentDataVersion) {
      return false;
    }
    return requestDayKey === currentDayKey;
  }

  /** 临期列表提交前校验：请求令牌、数据版本与本地自然日 */
  static canCommitExpiry(isLatestToken: boolean, requestDataVersion: number, currentDataVersion: number,
    requestDayKey: string, currentDayKey: string): boolean {
    return isLatestToken && requestDataVersion === currentDataVersion && requestDayKey === currentDayKey;
  }

  /** 数据加载完成后的兜底单条刷新条件判断（纯规则测试用） */
  static canSingleItemRefresh(boxVersionDelta: number, boxGlobalUnchanged: boolean,
    restoreUnchanged: boolean, editInSameBox: boolean, editRevAfterLastHandled: boolean): boolean {
    return boxVersionDelta === 1 && boxGlobalUnchanged && restoreUnchanged &&
      editInSameBox && editRevAfterLastHandled;
  }
}