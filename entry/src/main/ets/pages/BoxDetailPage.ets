import { InventoryAuditSheet } from '../components/InventoryAuditSheet';
import { InventoryChange, inventoryBadge, isLoanActive, isLoanOverdue } from '../common/InventoryRules';
import { CategoryEntity, BoxEntity } from '../common/Types';
import { effectiveExpiryDate } from '../common/InventoryRules';
import { KnockShareService } from '../services/KnockShareService';
import { PrivacyLockPrefsService } from '../services/PrivacyLockPrefsService';
import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';
import { FeatureGate, FeatureKeys } from '../common/FeatureGate';
import { hasValidPin } from '../common/SpaceMapRules';
import { IconCatalog } from '../common/IconCatalog';
import { ThemePalette } from '../common/ThemeCatalog';
import { router } from '@kit.ArkUI';
import { KeyCode } from '@kit.InputKit';
import { Context } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppColors } from '../common/Constants';
import {
  BoxSummary,
  CardKinds,
  CardMenuTarget,
  CardRect,
  CardTriggerInfo,
  DeleteAttemptReasons,
  DeleteAttemptResult,
  DeleteKinds,
  DeletePreview,
  ItemEntity,
  MoveOutcome,
  RouteParams,
  SortableCardData,
  SpaceEntity,
  SpaceWithBoxes,
  TagTargetType
} from '../common/Types';
import { DateUtil } from '../common/DateUtil';
import { IdUtil } from '../common/IdUtil';
import { Motion } from '../common/Motion';
import { PageEntryGate } from '../common/PageEntryGate';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { CardMenuActionIds } from '../common/CardMenuRules';
import { TextDetailPayload } from '../common/TextPreviewUtil';
import { HomeSnapshot, SpotBoxRepository } from '../data/SpotBoxRepository';
import { StickerCardItem } from '../components/StickerCardItem';
import { TextDetailOverlay, createTextDetail } from '../components/TextDetailOverlay';
import { UndoSnackBar } from '../components/UndoSnackBar';
import { DeleteConfirmDialog } from '../components/DeleteConfirmDialog';
import { CardContextMenuOverlay } from '../components/CardContextMenuOverlay';
import { SortModeOverlay } from '../components/SortModeOverlay';
import { MoveItemDialog } from '../components/MoveItemDialog';
import { ExpirySyncCoordinator } from '../services/ExpirySyncCoordinator';
import { undoAfterRestoreAction } from '../services/DeletionRules';
import { HelpEntry } from '../components/HelpEntry';
import { HelpCenter, HelpOverlay } from '../components/HelpOverlay';
import { HelpTopicIds } from '../common/HelpCatalog';

@Entry
@Component
struct BoxDetailPage {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @State @Watch('syncKnock') box: BoxSummary | null = null;
  @State @Watch('syncKnock') parentSpace: SpaceEntity | null = null;
  @State loaded: boolean = false;
  @State items: Array<ItemEntity> = [];
  @State filesDir: string = '';
  @State pageWidth: number = 0;
  @State textDetail: TextDetailPayload | null = null;
  /** 二级帮助当前主题（全局唯一，HelpEntry 写入，本页 HelpOverlay 渲染） */
  @StorageLink('helpTopicId') helpTopicId: string = '';
  @State missingMessage: string = '目标不存在或已被删除';
  @State undoBusy: boolean = false;
  /** 仅首次展示贴纸网格时为 true，让前少量卡片错峰淡入上移；刷新/返回不再重播 */
  @State playStickerEntrance: boolean = false;
  @State pageHeight: number = 760;
  // 统一卡片长按二级菜单
  @State cardMenuTarget: CardMenuTarget | null = null;
  @State cardMenuOpen: boolean = false;
  /** 悬浮预览就绪并完成交接后才隐藏源贴纸卡片，准备阶段保留原卡可见 */
  @State cardMenuPreviewReady: boolean = false;
  // 物品持久化排序模式
  @State sortActive: boolean = false;
  @State sortTitle: string = '';
  @State sortItems: Array<SortableCardData> = [];
  @State sortBusy: boolean = false;
  @State sortError: string = '';
  // 移动物品（跨收纳盒，分级选择）
  @State moveItemId: string = '';
  @State moveItemName: string = '';
  @State moveItemSourceBoxId: string = '';
  @State moveSpaces: Array<SpaceWithBoxes> = [];
  @State moveBusy: boolean = false;
  @State moveError: string = '';
  // 删除物品确认（复用统一删除确认与最近删除/撤销链路）
  @State showDeleteConfirm: boolean = false;
  @State deletePreview: DeletePreview | null = null;
  @State deleteBusy: boolean = false;
  @State deleteError: string = '';
  @StorageLink('pendingUndoRecordId') @Watch('onUndoSignal') undoRecordId: string = '';
  @StorageLink('pendingUndoMessage') undoMessage: string = '';
  @StorageProp('safeTopVp') safeTopVp: number = 0;
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;
  @StorageProp('foregroundPulse') @Watch('onForegroundPulse') foregroundPulse: number = 0;
  /** 本地自然日标识：跨越午夜后变化，驱动物品剩余天数/临期角标重建 */
  @State dayKey: string = DateUtil.localDayKey();
  private ctx: Context | null = null;
  private boxId: string = '';
  private loadSeq: number = 0;
  private undoHideTimer: number = -1;
  private entranceScheduled: boolean = false;
  private entranceTimer: number = -1;
  private firstShowHandled: boolean = false;
  private pageVisible: boolean = false;
  private knock: KnockShareService = new KnockShareService();
  @StorageProp('backgroundPulse') @Watch('stopKnock') backgroundPulse: number = 0;

  private stopKnock(): void {
    this.knock.stop();
  }

  private syncKnock(): void {
    if (this.pageVisible && !this.privacyCovered && this.box && this.box.id === this.boxId &&
      this.parentSpace && this.parentSpace.id === this.box.spaceId &&
      this.box.isLocked !== 1 && this.parentSpace.isLocked !== 1) {
      this.knock.listen(this.getUIContext(), this.boxId);
    } else {
      this.knock.stop();
    }
  }
  private refreshTimer: number = -1;
  private midnightTimer: number = -1;
  private scrollRestoreTimer: number = -1;
  private lastItemsVer: number = -1;
  private lastHeaderVer: number = -1;
  private lastBoxGlobalVer: number = -1;
  private lastRestoreVer: number = -1;
  private lastHandledEditRev: number = 0;
  private loadInFlight: boolean = false;
  private forceDayRefreshPending: boolean = false;
  private entryGate: PageEntryGate = new PageEntryGate();
  private detailScroller: Scroller = new Scroller();
  private detailScrollY: number = 0;

  aboutToAppear(): void {
    const host: Context | undefined = this.getUIContext().getHostContext();
    this.ctx = host !== undefined ? host : null;
    this.filesDir = this.ctx !== null ? this.ctx.filesDir : '';
    const rawParams: Object | undefined = this.getUIContext().getRouter().getParams();
    const params: RouteParams = rawParams !== undefined ? (rawParams as RouteParams) : {};
    this.boxId = params.boxId !== undefined ? params.boxId : '';
    // 列表页已带入摘要时，首帧直接渲染完整头部与统计；异步明细等转场结束后再提交，避免转场中途整页重建
    if (params.boxPreview !== undefined && params.boxPreview.id === this.boxId) {
      this.box = params.boxPreview;
      if (params.spacePreview !== undefined && params.spacePreview.id === params.boxPreview.spaceId) {
        this.parentSpace = params.spacePreview;
      }
    }
    this.dayKey = DateUtil.localDayKey();
    this.pageVisible = true;
    this.entryGate.begin(Motion.pageEnterSettleMs());
    if (this.undoRecordId.length > 0) {
      this.restartUndoTimer();
    }
    this.load();
    this.scheduleMidnightTimer();
  }

  aboutToDisappear(): void {
    this.pageVisible = false;
    this.stopKnock();
    this.entryGate.cancel();
    this.cancelPageTasks();
    if (this.undoHideTimer >= 0) {
      clearTimeout(this.undoHideTimer);
      this.undoHideTimer = -1;
    }
    if (this.entranceTimer >= 0) {
      clearTimeout(this.entranceTimer);
      this.entranceTimer = -1;
    }
  }

  private cancelPageTasks(): void {
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
    if (this.midnightTimer >= 0) {
      clearTimeout(this.midnightTimer);
      this.midnightTimer = -1;
    }
    if (this.scrollRestoreTimer >= 0) {
      clearTimeout(this.scrollRestoreTimer);
      this.scrollRestoreTimer = -1;
    }
  }

  /** 页面隐藏：取消尚未执行的延迟刷新并让过期异步请求失效，返回时优先展示现有内容 */
  onPageHide(): void {
    this.pageVisible = false;
    this.stopKnock();
    this.entryGate.cancel();
    HelpCenter.close();
    this.cancelPageTasks();
    this.loadSeq++;
    this.loadInFlight = false;
  }

  private onForegroundPulse(): void {
    this.syncKnock();
    if (this.pageVisible) {
      const changed: boolean = this.refreshDayKeyIfNeeded();
      if (!this.loaded && !this.loadInFlight && this.boxId.length > 0) {
        // 首屏加载在后台期间被取消时，回到前台等转场缓冲结束后补齐
        this.entryGate.begin(Motion.pageRefreshDelayMs());
        this.load();
      } else if (changed) {
        this.scheduleReturnRefresh(true);
      }
      this.scheduleMidnightTimer();
    }
  }

  /** 检查本地自然日是否变化；变化时更新 dayKey（触发贴纸卡片剩余天数重建）并返回 true */
  private refreshDayKeyIfNeeded(): boolean {
    const today: string = DateUtil.localDayKey();
    if (this.dayKey !== today) {
      this.dayKey = today;
      return true;
    }
    return false;
  }

  private scheduleMidnightTimer(): void {
    if (this.midnightTimer >= 0) {
      clearTimeout(this.midnightTimer);
      this.midnightTimer = -1;
    }
    if (!this.pageVisible) {
      return;
    }
    this.midnightTimer = setTimeout(() => {
      this.midnightTimer = -1;
      if (!this.pageVisible) {
        return;
      }
      const changed: boolean = this.refreshDayKeyIfNeeded();
      if (changed) {
        // 跨午夜：刷新当前盒物品与统计，重建剩余天数与临期角标
        this.scheduleReturnRefresh(true);
      }
      this.scheduleMidnightTimer();
    }, DateUtil.nextLocalMidnightDelayMs());
  }

  private recordDetailScroll(): void {
    try {
      this.detailScrollY = this.detailScroller.currentOffset().yOffset;
    } catch (err) {
      // 滚动容器尚未挂载时忽略
    }
  }

  /** 刷新物品后恢复 Scroller 记录的实际滚动偏移，避免返回时位置跳动 */
  private restoreDetailScroll(): void {
    if (this.scrollRestoreTimer >= 0) {
      clearTimeout(this.scrollRestoreTimer);
    }
    const target: number = this.detailScrollY;
    if (target <= 0) {
      return;
    }
    this.scrollRestoreTimer = setTimeout(() => {
      this.scrollRestoreTimer = -1;
      if (!this.pageVisible) {
        return;
      }
      try {
        this.detailScroller.scrollTo({ xOffset: 0, yOffset: target, animation: false });
      } catch (err) {
        // 容器未挂载时忽略
      }
    }, 0);
  }

  pageTransition() {
    // 转场只做位移，避免整页透明度触发离屏合成造成掉帧；退场页完整滑出屏幕，避免动画结束仍停留屏内后闪切
    PageTransitionEnter({
      type: RouteType.Push,
      duration: Motion.pageEnterDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_ENTER_OFFSET_X })
    PageTransitionExit({
      type: RouteType.Push,
      duration: Motion.pageEnterDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_PUSH_EXIT_OFFSET_X })
    PageTransitionExit({
      type: RouteType.Pop,
      duration: Motion.pageExitDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_POP_EXIT_OFFSET_X })
    PageTransitionEnter({
      type: RouteType.Pop,
      duration: Motion.pageExitDuration(),
      curve: Curve.FastOutSlowIn
    })
      .translate({ x: Motion.reduced() ? 0 : Motion.PAGE_POP_ENTER_OFFSET_X })
  }

  private onUndoSignal(): void {
    if (this.undoRecordId.length > 0) {
      this.restartUndoTimer();
    } else if (this.undoHideTimer >= 0) {
      clearTimeout(this.undoHideTimer);
      this.undoHideTimer = -1;
    }
  }

  private restartUndoTimer(): void {
    if (this.undoHideTimer >= 0) {
      clearTimeout(this.undoHideTimer);
    }
    this.undoHideTimer = setTimeout(() => {
      this.undoHideTimer = -1;
      if (!this.undoBusy) {
        this.clearUndoFor(this.undoRecordId);
      }
    }, 9000);
  }

  /**
   * 仅清理属于 expectedRecordId 的当前提示条，防止异步恢复误清除后来产生的新撤销记录。
   */
  private clearUndoFor(expectedRecordId: string): void {
    if (expectedRecordId.length === 0 || this.undoRecordId !== expectedRecordId) {
      return;
    }
    if (this.undoHideTimer >= 0) {
      clearTimeout(this.undoHideTimer);
      this.undoHideTimer = -1;
    }
    AppStorage.setOrCreate<string>('pendingUndoRecordId', '');
    AppStorage.setOrCreate<string>('pendingUndoMessage', '');
  }

  private dismissUndo(): void {
    if (this.undoBusy) {
      return;
    }
    this.clearUndoFor(this.undoRecordId);
  }

  private async performUndo(): Promise<void> {
    if (this.ctx === null || this.undoBusy || this.undoRecordId.length === 0) {
      return;
    }
    this.undoBusy = true;
    const targetRecordId: string = this.undoRecordId;
    try {
      const outcome = await SpotBoxRepository.restoreDeletedRecord(this.ctx, targetRecordId);
      this.getUIContext().getPromptAction().showToast({ message: outcome.message });
      if (undoAfterRestoreAction(outcome.success, this.undoRecordId, targetRecordId) === 'clear') {
        // 成功：立即关闭提示条，不受 undoBusy 限制，也不影响后来产生的新记录
        this.clearUndoFor(targetRecordId);
      } else if (this.undoRecordId === targetRecordId) {
        this.restartUndoTimer();
      }
      if (outcome.success) {
        DataChangeSignal.markDeletedChanged();
        await this.load();
        ExpirySyncCoordinator.syncAll(this.ctx);
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.getUIContext().getPromptAction().showToast({ message: `撤销失败：${error.message}` });
      if (this.undoRecordId === targetRecordId) {
        this.restartUndoTimer();
      }
    } finally {
      this.undoBusy = false;
    }
  }

  private undoBottomOffset(): number {
    if (this.pageWidth < 760) {
      return Math.max(88, this.safeBottomVp + 80);
    }
    return Math.max(24, this.safeBottomVp + 16);
  }

  /**
   * 页面显示：
   * - 首次显示：aboutToAppear 已经触发全量加载，跳过重复 load（修复首次双加载）；
   * - 从 ItemEditPage / TagStudioPage 返回：仅在数据版本确实变化时，延迟到返回转场结束后做定向刷新：
   *   头部变化 → 只更新 box + space；仅物品变化且有单条编辑记录 → 只查该物品并更新统计；
   *   其它物品变化（排序/移动/新增/撤销）→ 只重拉当前盒物品与统计，不重建头部、不重置滚动位置、不重播入场动画。
   */
  onPageShow(): void {
    this.pageVisible = true;
    this.scheduleMidnightTimer();
    const dayChanged: boolean = this.refreshDayKeyIfNeeded();
    const rawParams: Object | undefined = this.getUIContext().getRouter().getParams();
    const params: RouteParams = rawParams !== undefined ? (rawParams as RouteParams) : {};
    const nextId: string = params.boxId !== undefined ? params.boxId : '';
    let targetChanged: boolean = false;
    if (nextId.length > 0 && nextId !== this.boxId) {
      this.closeInventory();
      this.items = [];
      this.box = null;
      this.parentSpace = null;
      this.loaded = false;
      this.cardMenuTarget = null;
      this.textDetail = null;
      this.showDeleteConfirm = false;
      this.deletePreview = null;
      this.boxId = nextId;
      targetChanged = true;
    }
    this.syncKnock();
    if (this.undoRecordId.length > 0) {
      this.restartUndoTimer();
    }
    if (!this.firstShowHandled) {
      this.firstShowHandled = true;
      if (targetChanged || (!this.loaded && !this.loadInFlight) && this.boxId.length > 0) {
        this.load();
      } else if (dayChanged) {
        this.scheduleReturnRefresh(true);
      }
      return;
    }
    if (targetChanged) {
      this.load();
      return;
    }
    if (!this.loaded && !this.loadInFlight && this.boxId.length > 0) {
      // 极端情况下在首次明细尚未提交时进入子页又返回：重新等待返回转场结束后补齐明细
      this.entryGate.begin(Motion.pageRefreshDelayMs());
      this.load();
      return;
    }
    this.scheduleReturnRefresh(dayChanged);
  }

  private scheduleReturnRefresh(forceDayRefresh: boolean = false): void {
    if (this.ctx === null || this.boxId.length === 0) {
      return;
    }
    if (forceDayRefresh) {
      this.forceDayRefreshPending = true;
    }
    const vItems: number = DataChangeSignal.boxItemsVersion(this.boxId);
    const vHeader: number = DataChangeSignal.boxHeaderVersion();
    const vBoxGlobal: number = DataChangeSignal.boxGlobalVersion();
    const vRestore: number = DataChangeSignal.dataRestoreVersion();
    const needItems: boolean = forceDayRefresh || vItems !== this.lastItemsVer ||
      vBoxGlobal !== this.lastBoxGlobalVer || vRestore !== this.lastRestoreVer;
    const needHeader: boolean = vHeader !== this.lastHeaderVer;
    if (!needItems && !needHeader) {
      return;
    }
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
    }
    this.refreshTimer = setTimeout(() => {
      this.refreshTimer = -1;
      if (!this.pageVisible) {
        return;
      }
      this.runReturnRefresh();
    }, Motion.pageRefreshDelayMs());
  }

  private async runReturnRefresh(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const verItems: number = DataChangeSignal.boxItemsVersion(this.boxId);
    const verHeader: number = DataChangeSignal.boxHeaderVersion();
    const verBoxGlobal: number = DataChangeSignal.boxGlobalVersion();
    const verRestore: number = DataChangeSignal.dataRestoreVersion();
    const forceDay: boolean = this.forceDayRefreshPending;
    this.forceDayRefreshPending = false;
    const needItems: boolean = forceDay || verItems !== this.lastItemsVer ||
      verBoxGlobal !== this.lastBoxGlobalVer || verRestore !== this.lastRestoreVer;
    const needHeader: boolean = verHeader !== this.lastHeaderVer;
    // 仅确认当前盒内确实只有一次单物品保存时才做单卡片刷新；多次编辑/移动/删除/排序/恢复等必须整表重载
    const single = needItems && !forceDay
      ? DataChangeSignal.singleItemSaveSince(this.boxId, this.lastItemsVer, this.lastBoxGlobalVer,
        this.lastRestoreVer, this.lastHandledEditRev)
      : null;
    try {
      if (needItems) {
        if (needHeader) {
          // 头部与物品同时变化（如恢复、移动收纳盒、备份恢复）：完整加载保证名称/所属位置/物品一致
          await this.load();
        } else if (single !== null) {
          const singleOk: boolean = await this.refreshSingleItem(
            single.itemId, verItems, single.rev, verBoxGlobal, verRestore);
          if (!singleOk) {
            await this.refreshItemsAndStats();
          }
        } else {
          await this.refreshItemsAndStats();
        }
      } else if (needHeader) {
        await this.refreshHeaderOnly();
      }
    } catch (err) {
      // 返回后的定向刷新失败不打断页面，保留现有数据
    }
  }

  /** 仅头部变化（收纳盒信息 / NFC / 所属收纳处名称与位置）：只查询 box 与 space，保留物品数组与滚动位置 */
  private async refreshHeaderOnly(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const seq: number = ++this.loadSeq;
    const headerVer: number = DataChangeSignal.boxHeaderVersion();
    try {
      const loadedBox: BoxSummary | null = await SpotBoxRepository.getBox(this.ctx, this.boxId);
      if (seq !== this.loadSeq) {
        return;
      }
      if (loadedBox === null) {
        await this.load();
        return;
      }
      // 始终重取所属收纳处，确保收纳处改名或收纳盒移动后头部关联名称同步
      const loadedSpace: SpaceEntity | null = await SpotBoxRepository.getSpace(this.ctx, loadedBox.spaceId);
      if (seq !== this.loadSeq) {
        return;
      }
      if (!loadedSpace || loadedBox.isLocked !== this.box?.isLocked ||
        loadedSpace.isLocked !== this.parentSpace?.isLocked || loadedBox.spaceId !== this.box?.spaceId) {
        this.closeInventory();
        this.items = [];
        this.loaded = false;
        await this.load();
        return;
      }
      this.box = loadedBox;
      this.parentSpace = loadedSpace;
      this.lastHeaderVer = headerVer;
    } catch (err) {
      // 保留已有数据
    }
  }

  /** 物品列表变化（多次编辑 / 排序 / 移动 / 删除恢复 / 备份恢复）：重载当前盒物品与统计，保留头部与滚动位置 */
  private async refreshItemsAndStats(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const seq: number = ++this.loadSeq;
    const itemsVer: number = DataChangeSignal.boxItemsVersion(this.boxId);
    const headerVer: number = DataChangeSignal.boxHeaderVersion();
    const boxGlobalVer: number = DataChangeSignal.boxGlobalVersion();
    const restoreVer: number = DataChangeSignal.dataRestoreVersion();
    try {
      const loadedItems: Array<ItemEntity> = await SpotBoxRepository.listItemsByBox(this.ctx, this.boxId);
      const freshBox: BoxSummary | null = await SpotBoxRepository.getBox(this.ctx, this.boxId);
      if (seq !== this.loadSeq) {
        return;
      }
      if (freshBox === null) {
        await this.load();
        return;
      }
      this.items = loadedItems;
      this.box = freshBox;
      this.lastItemsVer = itemsVer;
      this.lastHeaderVer = headerVer;
      this.lastBoxGlobalVer = boxGlobalVer;
      this.lastRestoreVer = restoreVer;
      this.restoreDetailScroll();
    } catch (err) {
      // 保留已有数据
    }
  }

  /** 单条物品保存后的定向更新：只查询该物品并替换原数组对应槽位，保留其余物品引用与滚动位置 */
  private async refreshSingleItem(itemId: string, itemsVer: number, editRev: number,
    boxGlobalVer: number, restoreVer: number): Promise<boolean> {
    if (this.ctx === null) {
      return false;
    }
    const seq: number = ++this.loadSeq;
    try {
      const item: ItemEntity | null = await SpotBoxRepository.getItem(this.ctx, itemId);
      if (seq !== this.loadSeq) {
        return true;
      }
      if (item === null || item.boxId !== this.boxId) {
        return false;
      }
      let idx: number = -1;
      for (let i = 0; i < this.items.length; i++) {
        if (this.items[i].id === itemId) {
          idx = i;
          break;
        }
      }
      if (idx < 0) {
        // 新建物品：需要按排序位置重拉列表
        return false;
      }
      const next: Array<ItemEntity> = this.items.slice();
      next[idx] = item;
      const freshBox: BoxSummary | null = await SpotBoxRepository.getBox(this.ctx, this.boxId);
      if (seq !== this.loadSeq) {
        return true;
      }
      // 提交前校验数据版本未再次变化；变化时不确认版本，交由下一次返回/刷新重载
      if (DataChangeSignal.boxItemsVersion(this.boxId) !== itemsVer ||
        DataChangeSignal.boxGlobalVersion() !== boxGlobalVer ||
        DataChangeSignal.dataRestoreVersion() !== restoreVer) {
        return false;
      }
      this.items = next;
      if (freshBox !== null) {
        this.box = freshBox;
      }
      this.lastItemsVer = itemsVer;
      this.lastHandledEditRev = editRev;
      this.lastBoxGlobalVer = boxGlobalVer;
      this.lastRestoreVer = restoreVer;
      this.restoreDetailScroll();
      return true;
    } catch (err) {
      return false;
    }
  }

  private async load(): Promise<void> {
    if (this.ctx === null || this.boxId.length === 0) {
      this.loaded = true;
      this.loadInFlight = false;
      return;
    }
    const seq: number = ++this.loadSeq;
    this.loadInFlight = true;
    const itemsVer: number = DataChangeSignal.boxItemsVersion(this.boxId);
    const headerVer: number = DataChangeSignal.boxHeaderVersion();
    const boxGlobalVer: number = DataChangeSignal.boxGlobalVersion();
    const restoreVer: number = DataChangeSignal.dataRestoreVersion();
    const info = DataChangeSignal.lastItemEditInfo();
    try {
      const loadedBox: BoxSummary | null = await SpotBoxRepository.getBox(this.ctx, this.boxId);
      let loadedSpace: SpaceEntity | null = null;
      let loadedItems: Array<ItemEntity> = [];
      if (loadedBox !== null) {
        loadedSpace = await SpotBoxRepository.getSpace(this.ctx, loadedBox.spaceId);
        if (!loadedSpace) throw new Error('所属收纳处不可用');
        if (seq !== this.loadSeq) return;
        if (loadedBox.isLocked === 1 || loadedSpace.isLocked === 1) {
          AppStorage.setOrCreate('privateRoute', true);
          if (!await SpotBoxRepository.canIntake(this.ctx, this.boxId)) {
            if (seq !== this.loadSeq) return;
            this.box = loadedBox;
            this.parentSpace = loadedSpace;
            this.items = [];
            this.loaded = false;
            this.loadInFlight = false;
            AppStorage.setOrCreate('privacyCovered', true);
            return;
          }
        }
        loadedItems = await SpotBoxRepository.listItemsByBox(this.ctx, this.boxId);
      }
      const deleted: boolean = loadedBox === null &&
        await SpotBoxRepository.isTargetRecentlyDeleted(this.ctx, DeleteKinds.BOX, this.boxId);
      if (seq !== this.loadSeq) {
        return;
      }
      // 转场期间只发起查询不提交 @State：等 Push 转场结束（含缓冲）后再一次性渲染，避免中途重建造成动画停顿
      await this.entryGate.wait();
      if (seq !== this.loadSeq) {
        return;
      }
      if (!this.pageVisible) {
        this.loadInFlight = false;
        return;
      }
      this.loadInFlight = false;
      this.box = loadedBox;
      this.parentSpace = loadedSpace;
      this.items = loadedItems;
      this.lastItemsVer = itemsVer;
      this.lastHeaderVer = headerVer;
      this.lastBoxGlobalVer = boxGlobalVer;
      this.lastRestoreVer = restoreVer;
      if (info !== null && info.boxId === this.boxId && info.rev > this.lastHandledEditRev) {
        this.lastHandledEditRev = info.rev;
      }
      if (!this.entranceScheduled && loadedItems.length > 0) {
        // 首次真正展示贴纸网格时才播放少量卡片的入场动画；
        // 减弱动效 / 低性能大量物品跳过，且仅在有限窗口内下发入场序号，避免刷新或数据库更新重播
        this.entranceScheduled = true;
        if (Motion.stickerEntranceAllowed(loadedItems.length)) {
          this.playStickerEntrance = true;
          if (this.entranceTimer >= 0) {
            clearTimeout(this.entranceTimer);
          }
          this.entranceTimer = setTimeout(() => {
            this.entranceTimer = -1;
            this.playStickerEntrance = false;
          }, Motion.stickerEntranceWindowMs());
        }
      }
      this.missingMessage = deleted
        ? '目标不存在或已被删除，可在「备份 - 最近删除」中恢复后重新访问'
        : '该收纳盒不存在或已被删除';
      this.loaded = true;
    } catch (err) {
      if (seq !== this.loadSeq) {
        return;
      }
      this.loadInFlight = false;
      const error: BusinessError = err as BusinessError;
      this.loaded = true;
      this.getUIContext().getPromptAction().showToast({ message: `加载失败：${error.message}` });
    }
  }

  private stickerUri(rel: string): string {
    if (rel.length === 0) {
      return '';
    }
    return `file://${this.filesDir}/${rel}`;
  }

  private openItem(item: ItemEntity): void {
    const params: RouteParams = { boxId: this.boxId, itemId: item.id, itemPreview: item, unlockKeys: this.privateKeys() };
    const options: router.RouterOptions = { url: 'pages/ItemEditPage', params: params };
    this.getUIContext().getRouter().pushUrl(options);
  }

  private async addItem(batch: boolean = false): Promise<void> {
    // 按钮、Ctrl+N 快捷键与路由入口统一校验：目标收纳盒已删除或不存在时禁止新增孤儿物品
    if (this.ctx === null) {
      return;
    }
    if (this.box === null) {
      this.getUIContext().getPromptAction().showToast({ message: this.missingMessage });
      return;
    }
    let existing: BoxSummary | null = null;
    try {
      existing = await SpotBoxRepository.getBox(this.ctx, this.boxId);
    } catch (err) {
      existing = null;
    }
    if (existing === null) {
      await this.load();
      this.getUIContext().getPromptAction().showToast({ message: this.missingMessage });
      return;
    }
    if (!await SpotBoxRepository.canIntake(this.ctx, this.boxId)) {
      this.getUIContext().getPromptAction().showToast({ message: '请重新解锁收纳盒' });
      return;
    }
    const params: RouteParams = { boxId: this.boxId, unlockKeys: this.privateKeys() };
    const options: router.RouterOptions = { url: batch ? 'pages/BatchIntakePage' : 'pages/ItemEditPage', params: params };
    this.getUIContext().getRouter().pushUrl(options);
  }

  private openTagStudio(): void {
    if (this.box?.isLocked === 1 || this.parentSpace?.isLocked === 1) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '私密内容不支持生成分享标签' });
      } catch {
        console.warn('标签提示暂不可用');
      }
      return;
    }
    const params: RouteParams = { boxId: this.boxId, targetType: TagTargetType.BOX };
    if (this.box !== null) {
      params.boxPreview = this.box;
    }
    const options: router.RouterOptions = { url: 'pages/TagStudioPage', params: params };
    this.getUIContext().getRouter().pushUrl(options);
  }

  private stickerCardWidth(): string {
    if (this.pageWidth >= 960) {
      return '23.5%';
    }
    if (this.pageWidth >= 660) {
      return '31.5%';
    }
    return '48%';
  }

  private showSpaceNameDetail(): void {
    if (this.box === null) {
      return;
    }
    this.textDetail = createTextDetail(
      '所属收纳处',
      this.box.spaceName,
      `当前收纳盒：${this.box.codeLabel} · ${this.box.name}`,
      '',
      this.box.colorTag
    );
  }

  private showBoxDetail(): void {
    if (this.box === null) {
      return;
    }
    this.textDetail = createTextDetail(
      `收纳盒 · ${this.box.codeLabel}`,
      this.box.name,
      this.box.locationNote.length > 0 ? this.box.locationNote : `所属收纳处：${this.box.spaceName}`,
      `${this.box.itemCount} 件物品`,
      this.box.colorTag
    );
  }

  private showBoxLocationDetail(): void {
    if (this.box === null) {
      return;
    }
    this.textDetail = createTextDetail(
      '收纳盒位置说明',
      this.box.name,
      this.box.locationNote,
      `编号：${this.box.codeLabel} · 所属：${this.box.spaceName}`,
      this.box.colorTag
    );
  }

  private showItemDetail(item: ItemEntity): void {
    this.textDetail = createTextDetail(
      `物品详情 · ${item.category}`,
      item.name,
      item.note.length > 0 ? item.note : '暂无备注',
      `数量：×${item.quantity} · 效期：${DateUtil.itemDaysText(item)}`,
      this.box !== null ? this.box.colorTag : this.colors().PRIMARY
    );
  }

  private findItem(itemId: string): ItemEntity | null {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === itemId) {
        return this.items[i];
      }
    }
    return null;
  }

  private openItemMenu(item: ItemEntity, rect: CardRect, trigger: CardTriggerInfo): void {
    if (this.box === null) {
      return;
    }
    const subtitle: string = `${item.category} · ×${item.quantity} · ${DateUtil.itemDaysText(item)}`;
    const meta: string = item.note.length > 0 ? item.note : '暂无备注';
    this.cardMenuPreviewReady = false;
    this.cardMenuTarget = {
      kind: CardKinds.ITEM,
      loanActive: isLoanActive(item),
      id: item.id,
      parentId: this.boxId,
      spaceName: this.box.spaceName,
      boxName: this.box.name,
      title: item.name,
      subtitle: subtitle,
      accentColor: this.box.colorTag,
      codeLabel: `×${item.quantity}`,
      locationNote: item.note,
      metaText: meta,
      nfcBound: false,
      itemCount: item.quantity,
      alertCount: this.box.alertCount,
      stickerUri: this.stickerUri(item.stickerPath),
      hasImage: item.stickerPath.length > 0,
      imageWarm: true,
      quantity: item.quantity,
      badgeText: DateUtil.itemDaysText(item),
      badgeLevel: DateUtil.levelOf(effectiveExpiryDate(item), item.remindDays),
      tilt: IdUtil.stickerTilt(item.id),
      rect: rect,
      filesDir: this.filesDir,
      expandedState: false,
      boxCount: 0,
      boxSnapshot: null,
      focusedState: false,
      visualRect: trigger.visualRect,
      triggerSource: trigger.source,
      triggerScale: trigger.scale
    };
    this.cardMenuOpen = true;
  }

  private closeCardMenuNow(): void {
    this.cardMenuOpen = false;
    this.cardMenuPreviewReady = false;
    this.cardMenuTarget = null;
  }

  @State selecting: boolean = false;
  @State selectedIds: string[] = [];
  @State auditing: boolean = false;
  @State auditItems: ItemEntity[] = [];
  @State destinations: BoxEntity[] = [];
  @State batchCategories: CategoryEntity[] = [];
  @State batchPanel: string = '';
  @State batchSignatures: string[] = [];
  @State batchNames: string[] = [];
  @State batchBusy: boolean = false;
  @State batchDays: number = 30;

  private closeInventory(): void {
    this.batchPanel = '';
    this.batchSignatures = [];
    this.selectedIds = [];
    this.selecting = false;
    this.auditing = false;
    this.auditItems = [];
  }

  private backInventory(): boolean {
    if (this.batchBusy) return true;
    if (this.batchSignatures.length) this.batchSignatures = [];
    else if (this.batchPanel) this.batchPanel = '';
    else if (this.selecting || this.auditing) this.closeInventory();
    else return false;
    return true;
  }

  private toggleId(id: string): void {
    if (this.batchBusy) return;
    this.selectedIds = this.selectedIds.includes(id) ? this.selectedIds.filter((v: string) => v !== id) :
      this.selectedIds.concat([id]);
    if (!this.selectedIds.length) this.batchPanel = '';
  }

  private async startInventory(audit: boolean): Promise<void> {
    if (!this.ctx || this.batchBusy || this.privacyCovered) return;
    const boxId = this.boxId;
    this.batchBusy = true;
    try {
      const destinations = (await SpotBoxRepository.listUnlockedBoxes(this.ctx))
        .filter((b: BoxEntity) => b.id !== this.boxId);
      const categories = await SpotBoxRepository.listCategories(this.ctx);
      if (!this.pageVisible || this.privacyCovered || boxId !== this.boxId) return;
      this.destinations = destinations;
      this.batchCategories = categories;
      if (audit) {
        this.auditItems = this.items.slice();
        this.auditing = true;
      } else this.selecting = true;
    } catch {
      this.getUIContext().getPromptAction().showToast({ message: '暂时无法读取收纳盒和分类' });
    } finally { this.batchBusy = false; }
  }

  private async previewBatch(): Promise<void> {
    if (!this.ctx || this.batchBusy) return;
    this.batchBusy = true;
    try {
      const signatures: string[] = [];
      const labels: string[] = [];
      for (const id of this.selectedIds) {
        const preview = await SpotBoxRepository.getItemDeletePreview(this.ctx, id);
        if (!preview) throw new Error('物品已变更');
        signatures.push(preview.signature);
        labels.push(preview.targetName);
      }
      this.batchNames = labels;
      this.batchSignatures = signatures;
    } catch {
      this.closeInventory();
      await this.refreshItemsAndStats();
      this.getUIContext().getPromptAction().showToast({ message: '物品已变更，请重新选择' });
    } finally { this.batchBusy = false; }
  }

  private async changeInventory(action: string, value: string = '', date: number = 0,
    changes: InventoryChange[] = []): Promise<void> {
    if (!this.ctx || this.batchBusy) return;
    this.batchBusy = true;
    let mismatch = false;
    try {
      if (action === 'audit') await SpotBoxRepository.applyInventory(this.ctx, changes);
      else if (action === 'batchMove') await SpotBoxRepository.batchMoveItems(this.ctx, this.selectedIds, value);
      else if (action === 'batchCategory') await SpotBoxRepository.batchUpdateItemsCategory(this.ctx, this.selectedIds, value);
      else if (action === 'batchExpiry') {
        await SpotBoxRepository.batchUpdateItemsExpiry(this.ctx, this.selectedIds, date, this.batchDays);
      } else if (action === 'batchDelete') {
        await SpotBoxRepository.batchDeleteItems(this.ctx, this.selectedIds, this.batchSignatures);
      } else if (action === CardMenuActionIds.MORE || action === CardMenuActionIds.LESS) {
        await SpotBoxRepository.adjustItemQuantity(this.ctx, value, action === CardMenuActionIds.MORE ? 1 : -1);
      } else if ([CardMenuActionIds.LOAN, CardMenuActionIds.TAKE, CardMenuActionIds.RETURN].includes(action)) {
        await SpotBoxRepository.updateItemLoan(this.ctx, value,
          action === CardMenuActionIds.LOAN ? 2 : action === CardMenuActionIds.TAKE ? 1 : 0, '', 0);
      } else return;
      this.closeInventory();
      ExpirySyncCoordinator.syncAll(this.ctx);
      await this.refreshItemsAndStats();
    } catch (err) {
      mismatch = err instanceof Error && err.message === 'signature_mismatch';
      this.getUIContext().getPromptAction().showToast({ message: mismatch ? '内容已变更，请重新确认' :
        err instanceof Error ? err.message : '操作未完成' });
    } finally { this.batchBusy = false; }
    if (mismatch) await this.previewBatch();
  }

  @Builder
  BatchBar() {
    Column({ space: 6 }) {
      if (this.batchPanel === 'expiry') {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.Center }) {
          Text('提前天数').fontColor(this.colors().TEXT_SUB).fontSize(13)
          TextInput({ text: String(this.batchDays) }).width(62).maxLength(3).type(InputType.Number)
            .fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().INPUT_BG)
            .onChange((s: string) => { this.batchDays = Math.min(365, Math.max(1, Number(s) || 1)); })
          Button('选包装日期').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => {
            this.getUIContext().showDatePickerDialog({ selected: new Date(),
              onDateAccept: (d: Date) => { this.changeInventory('batchExpiry', '', DateUtil.startOfDay(d.getTime())); } });
          })
          Button('清除').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.changeInventory('batchExpiry'))
        }
      } else if (this.batchPanel) {
        Scroll() {
          Column() {
            if (this.batchPanel === 'move') {
              if (!this.destinations.length) {
                Text('暂无其他未锁定收纳盒').fontColor(this.colors().TEXT_SUB)
              }
              ForEach(this.destinations, (b: BoxEntity) => {
                Button(b.codeLabel + ' · ' + b.name).fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.changeInventory('batchMove', b.id))
              }, (b: BoxEntity) => b.id + b.name + b.codeLabel + b.updatedAt + '_' + this.themeRev)
            } else {
              ForEach(this.batchCategories, (c: CategoryEntity) => {
                Button(c.name).fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.changeInventory('batchCategory', c.name))
              }, (c: CategoryEntity) => c.id + c.name + c.updatedAt + '_' + this.themeRev)
            }
          }
        }.constraintSize({ maxHeight: 170 })
      }
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
        Button('移动').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { this.batchPanel = 'move'; })
        Button('改分类').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { this.batchPanel = 'category'; })
        Button('改效期').fontSize(13).margin(2).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { this.batchPanel = 'expiry'; })
        Button('删除').fontColor(this.colors().BRICK).backgroundColor(this.colors().CHIP_BG).fontSize(13).margin(2).onClick(() => this.previewBatch())
      }.enabled(this.selectedIds.length > 0)
    }.width('100%').padding({ top: 8, bottom: this.safeBottomVp + 8 }).backgroundColor(this.colors().CARD_BG)
      .enabled(!this.batchBusy)
  }

  private onCardMenuAction(actionId: string): void {
    const target = this.cardMenuTarget;
    this.cardMenuOpen = false;
    this.cardMenuPreviewReady = false;
    this.cardMenuTarget = null;
    if (target === null) {
      return;
    }
    const item: ItemEntity | null = this.findItem(target.id);
    if (item === null) {
      this.getUIContext().getPromptAction().showToast({ message: '物品不存在或已被删除' });
      this.refreshItemsAndStats();
      return;
    }
    if (actionId === CardMenuActionIds.EDIT) {
      this.openItem(item);
    } else if (actionId === CardMenuActionIds.MOVE) {
      this.openMoveDialog(item);
    } else if (actionId === CardMenuActionIds.SORT) {
      this.openItemSort();
    } else if (actionId === CardMenuActionIds.TOP) {
      this.runItemEdge(item.id, true);
    } else if (actionId === CardMenuActionIds.BOTTOM) {
      this.runItemEdge(item.id, false);
    } else if (actionId === CardMenuActionIds.INSPECT) {
      this.showItemDetail(item);
    } else if (actionId === CardMenuActionIds.DELETE) {
      this.requestItemDelete(item.id);
    } else {
      this.changeInventory(actionId, item.id);
    }
  }

  // ---------- 移动物品（跨收纳盒） ----------

  private async openMoveDialog(item: ItemEntity): Promise<void> {
    if (this.ctx === null || this.box === null) {
      return;
    }
    try {
      const snapshot: HomeSnapshot = await SpotBoxRepository.loadHomeSnapshot(this.ctx);
      this.moveSpaces = snapshot.spaces;
      this.moveItemId = item.id;
      this.moveItemName = item.name;
      this.moveItemSourceBoxId = this.boxId;
      this.moveBusy = false;
      this.moveError = '';
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.getUIContext().getPromptAction().showToast({ message: `打开移动面板失败：${error.message}` });
    }
  }

  private cancelMoveItem(): void {
    if (this.moveBusy) {
      return;
    }
    this.moveItemId = '';
    this.moveItemName = '';
    this.moveItemSourceBoxId = '';
    this.moveError = '';
  }

  private async confirmMoveItem(targetBoxId: string): Promise<void> {
    if (this.ctx === null || this.moveBusy || this.moveItemId.length === 0) {
      return;
    }
    this.moveBusy = true;
    this.moveError = '';
    const sourceBoxId: string = this.boxId;
    const itemId: string = this.moveItemId;
    try {
      const outcome: MoveOutcome =
        await SpotBoxRepository.moveItemToBox(this.ctx, itemId, targetBoxId);
      if (outcome.success) {
        DataChangeSignal.markItemMoved(sourceBoxId, targetBoxId);
        this.moveBusy = false;
        this.moveItemId = '';
        this.moveItemName = '';
        this.moveItemSourceBoxId = '';
        this.moveError = '';
        await this.refreshItemsAndStats();
        this.getUIContext().getPromptAction().showToast({ message: outcome.message });
        return;
      }
      this.moveBusy = false;
      if (outcome.code === 'same_parent' || outcome.code === 'not_found') {
        this.moveItemId = '';
        this.moveItemName = '';
        this.moveItemSourceBoxId = '';
        this.moveError = '';
        await this.refreshItemsAndStats();
        this.getUIContext().getPromptAction().showToast({ message: outcome.message });
        return;
      }
      this.moveError = outcome.message;
      if (outcome.code === 'target_missing' || outcome.code === 'parent_missing') {
        try {
          const snapshot: HomeSnapshot = await SpotBoxRepository.loadHomeSnapshot(this.ctx);
          this.moveSpaces = snapshot.spaces;
        } catch (err) {
          // 保留原选项，错误文案已提示
        }
      }
    } catch (err) {
      this.moveBusy = false;
      const error: BusinessError = err as BusinessError;
      this.moveError = `移动失败：${error.message}`;
    }
  }

  // ---------- 物品持久化排序 ----------

  private openItemSort(): void {
    if (this.items.length === 0) {
      return;
    }
    const list: Array<SortableCardData> = [];
    for (let i = 0; i < this.items.length; i++) {
      const item: ItemEntity = this.items[i];
      const uri: string = this.stickerUri(item.stickerPath);
      const hasImg: boolean = item.stickerPath.length > 0;
      const leading: string = item.quantity > 1 ? `×${item.quantity}` : '物品';
      list.push({
        id: item.id,
        title: item.name,
        subtitle: item.quantity > 1
          ? `${item.category} · ×${item.quantity} · ${DateUtil.itemDaysText(item)}`
          : `${item.category} · ${DateUtil.itemDaysText(item)}`,
        badgeText: '',
        accentColor: this.box !== null ? this.box.colorTag : this.colors().PRIMARY,
        leadingText: leading,
        imageUri: uri,
        hasImage: hasImg
      });
    }
    this.sortItems = list;
    this.sortTitle = this.box !== null ? `调整「${this.box.name}」物品排序` : '调整物品排序';
    this.sortBusy = false;
    this.sortError = '';
    this.sortActive = true;
  }

  private cancelSort(): void {
    if (this.sortBusy) {
      return;
    }
    this.sortActive = false;
    this.sortItems = [];
    this.sortTitle = '';
    this.sortError = '';
  }

  private async commitItemSort(orderedIds: Array<string>): Promise<void> {
    if (this.ctx === null || !this.sortActive || this.sortBusy) {
      return;
    }
    this.sortBusy = true;
    this.sortError = '';
    try {
      const outcome: MoveOutcome = await SpotBoxRepository.reorderItems(this.ctx, this.boxId, orderedIds);
      if (outcome.success) {
        DataChangeSignal.markOrderSaved('item', this.boxId);
        this.sortBusy = false;
        this.sortActive = false;
        this.sortItems = [];
        this.sortTitle = '';
        this.sortError = '';
        await this.refreshItemsAndStats();
        this.getUIContext().getPromptAction().showToast({ message: '排序已保存' });
        return;
      }
      this.sortBusy = false;
      this.sortError = `${outcome.message}，已保留当前排序草稿，请点击“重试保存”。`;
      if (outcome.code === 'parent_missing' || outcome.code === 'invalid_order') {
        this.sortError = outcome.message;
        await this.refreshItemsAndStats();
        if (outcome.code === 'parent_missing') {
          this.sortActive = false;
          this.sortItems = [];
          this.sortTitle = '';
        }
      }
    } catch (err) {
      this.sortBusy = false;
      const error: BusinessError = err as BusinessError;
      // 保存失败保留排序草稿与排序层，由用户点击“重试保存”再次提交
      this.sortError = `排序保存失败：${error.message}。已保留当前排序草稿，请点击“重试保存”。`;
    }
  }

  private async runItemEdge(itemId: string, toTop: boolean): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    try {
      const outcome: MoveOutcome =
        await SpotBoxRepository.moveItemToEdge(this.ctx, this.boxId, itemId, toTop);
      if (outcome.success) {
        DataChangeSignal.markOrderSaved('item', this.boxId);
        await this.refreshItemsAndStats();
      } else if (outcome.code === 'parent_missing' || outcome.code === 'not_found') {
        await this.refreshItemsAndStats();
      }
      this.getUIContext().getPromptAction().showToast({ message: outcome.message });
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.getUIContext().getPromptAction().showToast({ message: `操作失败：${error.message}` });
    }
  }

  // ---------- 删除物品（统一删除确认 + 最近删除 + 撤销） ----------

  private async requestItemDelete(itemId: string): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    try {
      const preview: DeletePreview | null =
        await SpotBoxRepository.getItemDeletePreview(this.ctx, itemId);
      if (preview === null) {
        this.getUIContext().getPromptAction().showToast({ message: '目标不存在或已被删除' });
        await this.refreshItemsAndStats();
        return;
      }
      this.deletePreview = preview;
      this.deleteError = '';
      this.showDeleteConfirm = true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.getUIContext().getPromptAction().showToast({ message: `读取删除影响范围失败：${error.message}` });
    }
  }

  private cancelItemDelete(): void {
    if (this.deleteBusy) {
      return;
    }
    this.showDeleteConfirm = false;
    this.deletePreview = null;
    this.deleteError = '';
  }

  private async confirmItemDelete(): Promise<void> {
    if (this.ctx === null || this.deletePreview === null || this.deleteBusy) {
      return;
    }
    this.deleteBusy = true;
    this.deleteError = '';
    const targetId: string = this.deletePreview.targetId;
    try {
      const fresh: DeletePreview | null =
        await SpotBoxRepository.getItemDeletePreview(this.ctx, targetId);
      if (fresh === null) {
        this.showDeleteConfirm = false;
        this.deletePreview = null;
        this.getUIContext().getPromptAction().showToast({ message: '目标已不存在或已被删除，未执行任何操作' });
        await this.refreshItemsAndStats();
        return;
      }
      if (fresh.signature !== this.deletePreview.signature) {
        this.deletePreview = fresh;
        this.deleteError = '确认期间数据已发生变化，已更新影响范围，请核对后再次确认';
        return;
      }
      const expectedSignature: string = this.deletePreview.signature;
      const attempt: DeleteAttemptResult =
        await SpotBoxRepository.deleteItem(this.ctx, targetId, expectedSignature);
      if (!attempt.success) {
        if (attempt.reason === DeleteAttemptReasons.SIGNATURE_MISMATCH) {
          if (attempt.preview !== null) {
            this.deletePreview = attempt.preview;
          }
          this.deleteError = attempt.message;
          return;
        }
        if (attempt.reason === DeleteAttemptReasons.NOT_FOUND) {
          this.showDeleteConfirm = false;
          this.deletePreview = null;
          this.getUIContext().getPromptAction().showToast({ message: attempt.message });
          await this.refreshItemsAndStats();
          return;
        }
        this.deleteError = attempt.message;
        return;
      }
      const record = attempt.record;
      if (record === null) {
        this.deleteError = '删除失败：未生成删除记录';
        return;
      }
      DataChangeSignal.markItemDeleted(this.boxId, targetId);
      ExpirySyncCoordinator.syncAll(this.ctx);
      AppStorage.setOrCreate<string>('pendingUndoRecordId', record.id);
      AppStorage.setOrCreate<string>('pendingUndoMessage', `已删除「${record.targetName}」`);
      this.showDeleteConfirm = false;
      this.deletePreview = null;
      await this.refreshItemsAndStats();
      this.restartUndoTimer();
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.deleteError = `删除失败：${error.message}`;
    } finally {
      this.deleteBusy = false;
    }
  }

  onBackPress(): boolean {
    if (this.privacyCovered) return true;
    if (this.helpTopicId.length > 0) {
      HelpCenter.close();
      return true;
    }
    if (this.cardMenuTarget !== null) {
      // 返回键只发起一次关闭；悬浮层关闭动画结束后通过 onClosed 清理目标
      if (this.cardMenuOpen) {
        this.cardMenuOpen = false;
      }
      return true;
    }
    if (this.sortActive) {
      if (!this.sortBusy) {
        this.cancelSort();
      }
      return true;
    }
    if (this.moveItemId.length > 0) {
      if (!this.moveBusy) {
        this.cancelMoveItem();
      }
      return true;
    }
    if (this.showDeleteConfirm) {
      if (!this.deleteBusy) {
        this.cancelItemDelete();
      }
      return true;
    }
    if (this.textDetail !== null) {
      this.textDetail = null;
      return true;
    }
    return this.backInventory();
  }

  private handleKeyEvent(event: KeyEvent): void {
    if (event.type === KeyType.Down && !this.textDetail && (this.selecting || this.auditing || this.batchBusy)) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) this.backInventory();
      return;
    }
    if (event.type !== KeyType.Down) {
      return;
    }
    if (this.helpTopicId.length > 0) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        HelpCenter.close();
      }
      return;
    }
    if (this.cardMenuOpen || this.cardMenuTarget !== null) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && this.cardMenuOpen) {
        this.cardMenuOpen = false;
      }
      return;
    }
    if (this.sortActive) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.sortBusy) {
        this.cancelSort();
      }
      return;
    }
    if (this.moveItemId.length > 0) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.moveBusy) {
        this.cancelMoveItem();
      }
      return;
    }
    if (this.showDeleteConfirm) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.deleteBusy) {
        this.cancelItemDelete();
      }
      return;
    }
    let hasCtrl: boolean = false;
    if (event.getModifierKeyState !== undefined) {
      try {
        hasCtrl = event.getModifierKeyState(['Ctrl']);
      } catch (e) {
        hasCtrl = false;
      }
    }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      if (this.textDetail !== null) {
        this.textDetail = null;
        return;
      }
      this.getUIContext().getRouter().back();
    } else if (hasCtrl && event.keyCode === KeyCode.KEYCODE_N) {
      this.addItem();
    }
  }

  @Builder
  HeaderCard() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(28)
          .fontColor(this.colors().TEXT_MAIN)
          .width(34)
          .height(34)
          .textAlign(TextAlign.Center)
          .borderRadius(10)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })
        Text(this.box !== null ? this.box.spaceName : '')
          .fontSize(13)
          .fontColor(this.colors().TEXT_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)
          .margin({ left: 4, right: 8 })
          .layoutWeight(1)
          .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
            this.showSpaceNameDetail();
          }))
        Button('分享给家人').fontSize(12).height(30).padding({ left: 9, right: 9 }).flexShrink(0)
          .fontColor(this.colors().PRIMARY).backgroundColor(this.colors().PRIMARY_SOFT).margin({ right: 6 })
          .onClick(() => { this.knock.manual(this.getUIContext(), this.boxId); })
        Text('贴纸 / NFC')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().PRIMARY)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(this.colors().PRIMARY_SOFT)
          .borderRadius(12)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.openTagStudio();
          })
      }
      .width('100%')

      if (this.box !== null) {
        Row({ space: 10 }) {
          SymbolGlyph(IconCatalog.symbol(this.box.iconKey)).fontSize(19).fontColor([this.box.colorTag])
          Text(this.box.codeLabel)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.box.colorTag)
            .backgroundColor(this.colors().CHIP_BG)
            .borderRadius(9)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .flexShrink(0)
          Text(this.box.name)
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
            .lineHeight(28)
            .wordBreak(WordBreak.BREAK_ALL)
            .layoutWeight(1)
            .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
              this.showBoxDetail();
            }))
          HelpEntry({ topicId: HelpTopicIds.BOX_DETAIL, iconSize: 16, hitSize: 32 })
        }
        .width('100%')
        .margin({ top: 14 })
        .alignItems(VerticalAlign.Top)

        if (this.box.locationNote.length > 0) {
          Text(this.box.locationNote)
            .fontSize(12)
            .fontColor(this.colors().TEXT_SUB)
            .lineHeight(18)
            .wordBreak(WordBreak.BREAK_ALL)
            .width('100%')
            .margin({ top: 6 })
            .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
              this.showBoxLocationDetail();
            }))
        }

        // 紧凑统计：物品数量 / 临期数量 / 本盒已绑 NFC 绿色图标 / 「上级已绑 NFC」精简状态
        Flex({ wrap: FlexWrap.Wrap }) {
          Text(`${this.box.itemCount} 件`)
            .fontSize(11.5)
            .fontColor(this.colors().TEXT_SUB)
            .backgroundColor(this.colors().CHIP_BG)
            .borderRadius(999)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .margin({ right: 8, bottom: 6 })
          if (this.box.nfcBoundAt > 0) {
            Row() {
              SymbolGlyph($r('sys.symbol.nfc'))
                .fontSize(12.5)
                .fontColor([this.colors().GREEN])
            }
            .height(24)
            .padding({ left: 8, right: 8 })
            .borderRadius(999)
            .backgroundColor(this.colors().GREEN_SOFT)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .margin({ right: 8, bottom: 6 })
            .accessibilityText('本盒已绑 NFC')
          }
          if (FeatureGate.isEnabled(FeatureKeys.SPACE_MAP) && this.parentSpace?.mapImagePath &&
            hasValidPin(this.box.mapX, this.box.mapY)) {
            Button('看位置').fontSize(12).height(25).margin({ right: 8, bottom: 6 })
              .backgroundColor(this.colors().PRIMARY_SOFT).fontColor(this.colors().PRIMARY_DEEP)
              .onClick(async () => {
                if (!this.box) return;
                const key = 'space:' + this.box.spaceId;
                if (this.parentSpace?.isLocked === 1 && !PrivacyLockPrefsService.unlocked(key) &&
                  !await PrivacyLockPrefsService.verify(this.getUIContext().getHostContext(), '解锁收纳处', [key])) return;
                const params: RouteParams = { spaceId: this.box.spaceId, focusBoxId: this.box.id };
                this.getUIContext().getRouter().pushUrl({ url: 'pages/SpaceMapPage', params: params })
                  .catch(() => {
                    try { this.getUIContext().getPromptAction().showToast({ message: '无法打开实景地图' }); } catch {}
                  });
              })
          }
          if (this.parentSpace !== null && this.parentSpace.nfcBoundAt > 0) {
            Text('上级已绑 NFC')
              .fontSize(11.5)
              .fontColor(this.colors().GREEN)
              .backgroundColor(this.colors().GREEN_SOFT)
              .borderRadius(999)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .margin({ right: 8, bottom: 6 })
          }
          if (this.box.alertCount > 0) {
            Text(`${this.box.alertCount} 临期`)
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().BRICK)
              .backgroundColor(this.colors().BRICK_SOFT)
              .borderRadius(999)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .margin({ right: 8, bottom: 6 })
          }
        }
        .width('100%')
        .margin({ top: 12, bottom: -6 })
      }
    }
    .width('100%')
    .padding(18)
    .borderRadius(22)
    .backgroundColor(this.colors().CARD_BG)
    .border({ width: 1, color: this.colors().CARD_STROKE })
    .shadow({ radius: 12, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 4 })
  }

  private onPrivacyChanged(): void {
    this.syncKnock();
    if (!this.privacyCovered && this.pageVisible && !this.loaded && !this.loadInFlight) this.load();
  }

  private privateKeys(): string[] {
    const keys: string[] = [];
    if (this.box?.isLocked === 1) keys.push('box:' + this.boxId);
    if (this.parentSpace?.isLocked === 1) keys.push('space:' + this.parentSpace.id);
    return keys;
  }

  @StorageProp('privacyCovered') @Watch('onPrivacyChanged') privacyCovered: boolean = false;

  build() {
    Stack() {
      this.pageBody()
      if (this.privacyCovered) {
        PrivacyLockOverlay({ unlockKeys: this.privateKeys() })
      }
    }.width('100%').height('100%')
  }

  @Builder
  private pageBody() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column() {
      if (this.loaded && this.box === null) {
        Column({ space: 14 }) {
          Text(this.missingMessage)
            .fontSize(15)
            .fontColor(this.colors().TEXT_SUB)
          Text('返回空间')
            .height(42)
            .padding({ left: 24, right: 24 })
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.colors().PRIMARY)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(21)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.getUIContext().getRouter().back();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Scroll(this.detailScroller) {
          Column({ space: 16 }) {
            this.HeaderCard()
            if (this.loaded && this.box) {
              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
                if (!this.selecting && FeatureGate.isEnabled(FeatureKeys.BATCH_INTAKE)) {
                  Button('批量入库').fontSize(13).margin(3).backgroundColor(this.colors().PRIMARY_SOFT)
                    .fontColor(this.colors().PRIMARY_DEEP).onClick(() => { this.addItem(true); })
                }
                if (this.items.length && FeatureGate.isEnabled(FeatureKeys.BATCH_OPS_INVENTORY)) {
                  Button(this.selecting ? '取消多选' : '多选').fontSize(13).margin(3).backgroundColor(this.colors().CHIP_BG)
                    .fontColor(this.colors().TEXT_MAIN).onClick(() => {
                      if (this.selecting) this.closeInventory();
                      else this.startInventory(false);
                    })
                  if (this.selecting) {
                    Button(this.selectedIds.length === this.items.length ? '取消全选' : '全选 · ' + this.selectedIds.length)
                      .fontSize(13).margin(3).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
                      .onClick(() => {
                        this.selectedIds = this.selectedIds.length === this.items.length ? [] : this.items.map((it: ItemEntity) => it.id);
                        if (!this.selectedIds.length) this.batchPanel = '';
                      })
                  } else {
                    Button('开始盘点').fontSize(13).margin(3).fontColor(this.colors().TEXT_MAIN)
                      .backgroundColor(this.colors().CHIP_BG).onClick(() => this.startInventory(true))
                  }
                }
              }.enabled(!this.batchBusy)
            }

            Row() {
              Text(`物品 (${this.loaded ? this.items.length : (this.box !== null ? this.box.itemCount : 0)})`)
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_MAIN)
              Blank()
              if (!this.selecting && this.pageWidth >= 760) {
                Text('+ 添加物品')
                  .height(34)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .textAlign(TextAlign.Center)
                  .padding({ left: 14, right: 14 })
                  .backgroundColor(this.colors().PRIMARY)
                  .fontColor(this.colors().ON_PRIMARY)
                  .borderRadius(17)
                  .hoverEffect(HoverEffect.Highlight)
                  .clickEffect(Motion.pressEffect())
                  .onClick(() => {
                    this.addItem();
                  })
              }
            }
            .width('100%')

            if (!this.loaded) {
              // 入场转场期间保持与空态等高的占位，不提交异步明细，转场结束后再展示贴纸网格
              Column() {
                Text(' ')
                  .fontSize(14)
                  .fontColor(this.colors().TEXT_AUX)
              }
              .width('100%')
              .padding({ top: 56, bottom: 56 })
              .borderRadius(20)
              .backgroundColor(this.colors().SURFACE_ELEVATED)
              .border({ width: 1, color: this.colors().CARD_STROKE, style: BorderStyle.Dashed })
            } else if (this.items.length === 0) {
              Column() {
                Text('暂无物品')
                  .fontSize(14)
                  .fontColor(this.colors().TEXT_AUX)
              }
              .width('100%')
              .padding({ top: 56, bottom: 56 })
              .borderRadius(20)
              .backgroundColor(this.colors().SURFACE_ELEVATED)
              .border({ width: 1, color: this.colors().CARD_STROKE, style: BorderStyle.Dashed })
            } else {
              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                ForEach(this.items, (item: ItemEntity, index: number) => {
                  Column() {
                    StickerCardItem({
                      selectedMode: this.selecting, selected: this.selectedIds.includes(item.id),
                      inventoryText: inventoryBadge(item, DateUtil.todayStart()),
                      overdue: isLoanOverdue(item, DateUtil.todayStart()),
                      cardElementId: `item_card_${item.id}`,
                      stickerUri: this.stickerUri(item.stickerPath),
                      itemName: item.name,
                      quantity: item.quantity,
                      level: DateUtil.levelOf(effectiveExpiryDate(item), item.remindDays),
                      badgeText: DateUtil.itemDaysText(item),
                      tilt: IdUtil.stickerTilt(item.id),
                      hasImage: item.stickerPath.length > 0,
                      enterOrder: this.playStickerEntrance ? index : -1,
                      sharedHidden: this.cardMenuPreviewReady && this.cardMenuTarget !== null &&
                        this.cardMenuTarget.kind === CardKinds.ITEM && this.cardMenuTarget.id === item.id,
                      onTap: () => {
                        if (this.selecting) this.toggleId(item.id);
                        else this.openItem(item);
                      },
                      onLongPressCard: (rect: CardRect, trigger: CardTriggerInfo): void => {
                        if (!this.selecting) this.openItemMenu(item, rect, trigger);
                      }
                    })
                  }
                  .width(this.stickerCardWidth())
                  .margin({ right: '1.5%', bottom: 14 })
                }, (item: ItemEntity): string =>
                  `${this.themeRev}_${item.id}_${item.updatedAt}_${item.name}_${item.quantity}_${effectiveExpiryDate(item)}_${item.remindDays}_${item.stickerPath}_${item.category}_${item.note}_${item.sortOrder}_${this.dayKey}_${this.selecting}_${this.selectedIds.includes(item.id)}_${inventoryBadge(item, DateUtil.todayStart())}`)
              }
              .width('100%')
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 1040 })
          .padding({
            left: this.pageWidth >= 760 ? 24 : 18,
            right: this.pageWidth >= 760 ? 24 : 18,
            top: this.safeTopVp + 14,
            bottom: this.pageWidth >= 760 ? Math.max(28, this.safeBottomVp + 20) : 20
          })
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onScroll((_xOffset: number, _yOffset: number) => {
          this.recordDetailScroll();
        })

        if (this.selecting) {
          this.BatchBar()
        } else if (this.pageWidth < 760) {
          Column() {
            Text('+ 添加物品')
              .width('100%')
              .height(46)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.colors().PRIMARY)
              .fontColor(this.colors().ON_PRIMARY)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .borderRadius(23)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.addItem();
              })
          }
          .width('100%')
          .padding({
            left: 18,
            right: 18,
            top: 10,
            bottom: Math.max(14, this.safeBottomVp + 8)
          })
          .backgroundColor(this.colors().SURFACE_ELEVATED)
          .border({ width: { top: 1 }, color: this.colors().CARD_STROKE })
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().PAGE_BG)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

    if (this.auditing) {
      InventoryAuditSheet({ items: this.auditItems, filesDir: this.filesDir, targets: this.destinations,
        busy: this.batchBusy, onCancel: () => this.closeInventory(),
        onDetail: (item: ItemEntity) => this.showItemDetail(item),
        onApply: (ops: InventoryChange[]) => { this.changeInventory('audit', '', 0, ops); } })
    }
    if (this.batchSignatures.length) {
      DeleteConfirmDialog({ title: '批量删除', targetName: '共 ' + this.batchSignatures.length + ' 件物品',
        lines: this.batchNames, hint: '删除后可在最近删除中逐件恢复。', busy: this.batchBusy,
        dangerColor: this.colors().BRICK, onCancel: () => { this.batchSignatures = []; },
        onConfirm: () => { this.changeInventory('batchDelete'); } })
    }
    if (this.textDetail !== null) {
      TextDetailOverlay({
        badge: this.textDetail.badge,
        titleText: this.textDetail.title,
        subtitleText: this.textDetail.subtitle,
        metaText: this.textDetail.metaLine,
        accentColor: this.textDetail.accentColor,
        onClose: () => {
          this.textDetail = null;
        }
      })
    }

    if (this.cardMenuTarget !== null) {
      CardContextMenuOverlay({
        open: this.cardMenuOpen,
        target: this.cardMenuTarget,
        screenW: this.pageWidth,
        screenH: this.pageHeight,
        safeTopVp: this.safeTopVp,
        safeBottomVp: this.safeBottomVp,
        onPreviewReady: (): void => {
          this.cardMenuPreviewReady = true;
        },
        onAction: (actionId: string): void => {
          this.onCardMenuAction(actionId);
        },
        onClosed: (): void => {
          this.closeCardMenuNow();
        }
      })
    }

    if (this.moveItemId.length > 0) {
      MoveItemDialog({
        itemName: this.moveItemName,
        currentSpaceId: this.box !== null ? this.box.spaceId : '',
        currentBoxId: this.moveItemSourceBoxId,
        spaces: this.moveSpaces,
        busy: this.moveBusy,
        errorText: this.moveError,
        onCancel: (): void => {
          this.cancelMoveItem();
        },
        onConfirm: (targetBoxId: string): void => {
          this.confirmMoveItem(targetBoxId);
        }
      })
    }

    if (this.sortActive) {
      SortModeOverlay({
        items: this.sortItems,
        title: this.sortTitle,
        busy: this.sortBusy,
        errorText: this.sortError,
        safeTopVp: this.safeTopVp,
        safeBottomVp: this.safeBottomVp,
        onCancel: (): void => {
          this.cancelSort();
        },
        onDone: (orderedIds: Array<string>): void => {
          this.commitItemSort(orderedIds);
        }
      })
    }

    if (this.showDeleteConfirm && this.deletePreview !== null) {
      DeleteConfirmDialog({
        title: this.deletePreview.title,
        targetName: this.deletePreview.targetName,
        lines: this.deletePreview.lines,
        hint: '删除后可在「最近删除」中恢复。',
        confirmLabel: '确认删除',
        dangerColor: this.colors().BRICK,
        busy: this.deleteBusy,
        errorText: this.deleteError,
        onCancel: (): void => {
          this.cancelItemDelete();
        },
        onConfirm: (): void => {
          this.confirmItemDelete();
        }
      })
    }

    if (this.undoRecordId.length > 0 && this.undoMessage.length > 0) {
      UndoSnackBar({
        message: this.undoMessage,
        busy: this.undoBusy,
        bottomOffset: this.undoBottomOffset(),
        onUndo: () => {
          this.performUndo();
        },
        onDismiss: () => {
          this.dismissUndo();
        }
      })
    }

    // 二级帮助半屏弹层：位于所有弹窗 / 面板之上
    if (this.helpTopicId.length > 0) {
      HelpOverlay({
        topicId: this.helpTopicId,
        isWide: this.pageWidth >= 760,
        onClose: () => {
          HelpCenter.close();
        }
      })
    }
    }
    .width('100%')
    .height('100%')
    .focusable(true)
    .defaultFocus(true)
    .onKeyEvent((event: KeyEvent) => {
      this.handleKeyEvent(event);
    })
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const w: number = Number(newValue.width);
      if (!Number.isNaN(w) && w > 0) {
        this.pageWidth = w;
      }
      const h: number = Number(newValue.height);
      if (!Number.isNaN(h) && h > 0) {
        this.pageHeight = h;
      }
    })
    .visibility(this.privacyCovered ? Visibility.Hidden : Visibility.Visible)
  }
}
