import { FeatureGate, FeatureKeys } from '../common/FeatureGate';
import { RestockUpdate, suggestedRestockAmount, isLoanOverdue } from '../common/InventoryRules';
import { effectiveExpiryDate } from '../common/InventoryRules';
import { WideBoxInspectorPanel } from '../components/WideBoxInspectorPanel';
import { canMoveDraggedItem, columnCount, decodeItemDrag, publicBox } from '../common/WideLayoutRules';
import { KnockShareService } from '../services/KnockShareService';
import { filterIntentHits } from '../common/IntentRules';
import { PrivacyLockPrefsService } from '../services/PrivacyLockPrefsService';
import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';
import { CategoryManagerSheet } from '../components/CategoryManagerSheet';
import { CategoryEntity } from '../common/Types';
import { TagCount, decodeTagsJson } from '../common/CategoryTagRules';
import { ThemePalette } from '../common/ThemeCatalog';
import { AppearanceSettingsSheet, modeName } from '../components/AppearanceSettingsSheet';
import { getThemeMeta, ColorModePref, ThemeId } from '../common/ThemeCatalog';
import { router } from '@kit.ArkUI';
import { KeyCode } from '@kit.InputKit';
import { Context, Want } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import {
  AppColors,
  AppConstants,
  StorageKeys
} from '../common/Constants';
import {
  BackupIssue,
  BackupPreviewInfo,
  BoxEntity,
  BoxSummary,
  CardKinds,
  CardMenuTarget,
  CardRect,
  CardTriggerInfo,
  DeleteAttemptReasons,
  DeleteAttemptResult,
  DeleteKinds,
  DeletePreview,
  DeletedRecordEntity,
  ExpiryLevel,
  HardwareCapability,
  ImportPreparation,
  ItemEntity,
  MoveOutcome,
  RestoreOutcome,
  RestoreStage,
  RouteParams,
  ScanBoxOutcome,
  ScanOutcomeStatus,
  SearchHitItem,
  SnapshotInfo,
  SortableCardData,
  SpaceEntity,
  SpaceWithBoxes,
  TagTargetType
} from '../common/Types';
import { DateUtil } from '../common/DateUtil';
import { IdUtil } from '../common/IdUtil';
import { Motion } from '../common/Motion';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { AsyncCommitRules, AsyncRequestGuard } from '../common/AsyncRequestRules';
import { CardMenuActionIds, DockAlignmentRules } from '../common/CardMenuRules';
import { CardRefreshRules } from '../common/CardRefreshRules';
import { CollapseRules } from '../common/CollapseRules';
import { BoxCardModel, SpaceCardModel } from '../common/HomeCardModels';
import { RouteDispatcher } from '../common/RouteDispatcher';
import { TextDetailPayload } from '../common/TextPreviewUtil';
import { HomeSnapshot, SpotBoxRepository } from '../data/SpotBoxRepository';
import { ExpirySyncCoordinator } from '../services/ExpirySyncCoordinator';
import { ExpiryReminderService } from '../services/ExpiryReminderService';
import { CalendarExportService } from '../services/CalendarExportService';
import { StartupMaintenance } from '../services/StartupMaintenance';
import { QrLabelService } from '../services/QrLabelService';
import { NfcTagService } from '../services/NfcTagService';
import { ArchiveBackupService } from '../services/ArchiveBackupService';
import { stageLabel } from '../services/BackupRules';
import { undoAfterRestoreAction } from '../services/DeletionRules';
import { OnboardingPrefsService } from '../services/OnboardingPrefsService';
import { HomeViewPrefsService } from '../services/HomeViewPrefsService';
import { ExpiryBadge } from '../components/ExpiryBadge';
import { SpaceCardItem } from '../components/SpaceCardItem';
import { SpaceEditDialog } from '../components/SpaceEditDialog';
import { BoxEditDialog } from '../components/BoxEditDialog';
import { SPLASH_BRAND_ICON_ID, SPLASH_BRAND_TITLE_ID, WujiSplashOverlay } from '../components/WujiSplashOverlay';
import { NfcActionMenuSheet } from '../components/NfcActionMenuSheet';
import { OnboardingOverlay } from '../components/OnboardingOverlay';
import { TextDetailOverlay, createTextDetail } from '../components/TextDetailOverlay';
import { DeleteConfirmDialog } from '../components/DeleteConfirmDialog';
import { RecentDeletedOverlay } from '../components/RecentDeletedOverlay';
import { UndoSnackBar } from '../components/UndoSnackBar';
import { CardContextMenuOverlay } from '../components/CardContextMenuOverlay';
import { SortModeOverlay } from '../components/SortModeOverlay';
import { MoveBoxDialog } from '../components/MoveBoxDialog';
import { HelpEntry } from '../components/HelpEntry';
import { HelpCenter, HelpOverlay } from '../components/HelpOverlay';
import { ReminderSettingsSheet, reminderSummary } from '../components/ReminderSettingsSheet';
import { ReminderPrefsService } from '../services/ReminderPrefsService';
import { HelpTopicIds } from '../common/HelpCatalog';
import {
  parseVoiceCommand,
  VoiceCommandEvaluation,
  VoiceIntentKind
} from '../common/VoiceCommandRules';
import { VoiceSearchPanel } from '../components/VoiceSearchPanel';
import { VoiceListeningOverlay } from '../components/VoiceListeningOverlay';
import { VoiceCommandService, VoiceExecutionOutcome } from '../services/VoiceCommandService';
import { VoicePrefsService } from '../services/VoicePrefsService';
import { VoiceSpeechService } from '../services/VoiceSpeechService';

const DOCK_CENTER_SLOT_W: number = 66;
const SIDEBAR_ITEM_STRIDE: number = 48;

@Entry
@Component
struct Index {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @State @Watch('syncBackupKnock') currentTab: number = 0;
  private knock: KnockShareService = new KnockShareService();

  private syncBackupKnock(): void {
    if (this.pageVisible && this.currentTab === 3 && !this.privacyCovered && !PrivacyLockPrefsService.isBackground()) {
      this.knock.listen(this.getUIContext(), null);
    } else {
      this.knock.stop();
    }
  }
  @State isWide: boolean = false;
  @State spaces: Array<SpaceWithBoxes> = [];
  /** 首页折叠卡片响应式模型：稳定 ID 复用，子盒变化仅局部刷新 */
  @State spaceModels: Array<SpaceCardModel> = [];
  @State allBoxes: Array<BoxSummary> = [];
  @State expiryItems: Array<SearchHitItem> = [];
  @State expiredList: Array<SearchHitItem> = [];
  @State soonList: Array<SearchHitItem> = [];
  @State safeList: Array<SearchHitItem> = [];
  @State searchKeyword: string = '';
  @State searchHits: Array<SearchHitItem> = [];
  @State busy: boolean = false;
  @State filesDir: string = '';
  @State backupStatus: string = '';
  @State importPreview: BackupPreviewInfo | null = null;
  @State importTaskId: string = '';
  @State importIssues: Array<BackupIssue> = [];
  @State restoreStage: number = RestoreStage.IDLE;
  @State restoreStageVisible: boolean = false;
  @State restoreDataState: string = '';
  @State restoreFailed: boolean = false;
  @State snapshotInfo: SnapshotInfo | null = null;
  @State showAdvancedTools: boolean = false;
  @State showSplash: boolean = false;
  @State splashChromeOpacity: number = 0;
  @State splashContentOpacity: number = 0;
  @State focusedSpaceId: string = '';
  @State capability: HardwareCapability = {
    subjectSegmentation: false, ocr: false, nfcTag: false, scanCode: false, nfcOpen: false, reminderAgent: false, notificationEnabled: false, calendarExport: false
  };
  @State showSpaceEdit: boolean = false;
  @State editingSpaceId: string = '';
  @State editSpaceName: string = '';
  @State editSpaceIcon: string = 'home';
  @State editSpaceColor: string = AppColors.PRIMARY;
  @State showBoxEdit: boolean = false;
  @State editingBoxId: string = '';
  @State editingBoxSpaceId: string = '';
  @State editBoxName: string = '';
  @State editBoxCode: string = '';
  @State editBoxLocation: string = '';
  @State editBoxIcon: string = 'box';
  @State editBoxColor: string = AppColors.PRIMARY;
  @State showScanPicker: boolean = false;
  @State showNfcMenu: boolean = false;
  @State showOnboarding: boolean = false;
  @State onboardingIsReplay: boolean = false;
  @State onboardingStep: number = 0;
  @State textDetail: TextDetailPayload | null = null;
  /** 二级帮助当前主题（全局唯一，HelpEntry 写入，本页 HelpOverlay 渲染） */
  @StorageLink('helpTopicId') helpTopicId: string = '';
  @State showReminders: boolean = false;
  @State voiceListening: boolean = false;
  @State voiceEvaluating: boolean = false;
  @State voiceOverlayPhase: string = '';
  @State voiceLiveTranscript: string = '';
  @State voiceErrorText: string = '';
  @State voiceNeedPermissionSetting: boolean = false;
  @State voiceEvaluation: VoiceCommandEvaluation | null = null;
  @State voiceOutcome: VoiceExecutionOutcome | null = null;
  @State remindersEnabled: boolean = false;
  @State syncSummary: string = '尚未同步';

  // P0-2 删除数据保护状态
  @State showDeleteConfirm: boolean = false;
  @State deletePreview: DeletePreview | null = null;
  @State deleteBusy: boolean = false;
  @State deleteError: string = '';
  @StorageProp('themeId') themeId: ThemeId = 'warm_cream';
  @StorageProp('colorModePref') colorModePref: ColorModePref = 'system';
  @State showCategories: boolean = false;
  @State searchChoices: string[] = [];
  @State showAppearance: boolean = false;
  @State showAppearanceBinding: boolean = false;
  @State showRecentDeleted: boolean = false;
  @State deletedRecords: Array<DeletedRecordEntity> = [];
  @State recentBusyId: string = '';
  @State purgeTarget: DeletedRecordEntity | null = null;
  @State purgeBusy: boolean = false;
  @State purgeError: string = '';
  @State undoBusy: boolean = false;
  @State legacyMigrationWarning: string = '';
  @StorageLink('pendingUndoRecordId') @Watch('onUndoSignal') undoRecordId: string = '';
  @StorageLink('pendingUndoMessage') undoMessage: string = '';

  // Dock & tab silky animation states
  @State dockInnerWidth: number = 0;
  /** 基于实际按钮测量得到的轨道局部坐标（vp） */
  @State dockNavCenters: Array<number> = [];
  @State dockPillCenterY: number = 0;
  @State dockPillWidthState: number = 0;
  @State dockLeftPaneWidth: number = 0;
  @State dockRightPaneWidth: number = 0;
  @State dockRightPaneX: number = 0;
  // 双层裁剪窗格：左侧窗格承载 Tab 0/1，右侧窗格承载 Tab 2/3，中央 NFC 区域不放任何指示器图层
  @State dockLeftPillX: number = 8;
  @State dockRightPillX: number = 8;
  /** 左右窗格各自独立的胶囊动画状态，避免共享 scale 造成未选中区域残影 */
  @State dockLeftPillScaleX: number = 1.0;
  @State dockRightPillScaleX: number = 0.62;
  @State dockLeftPillOpacity: number = 1.0;
  @State dockRightPillOpacity: number = 0.0;
  @State pressedNavIndex: number = -1;
  @State centerPressed: boolean = false;
  @State tabDirection: number = 1;
  @State sidebarIndicatorY: number = 0;

  // 首页可折叠卡片状态（按唯一 ID 保存，持久化到界面偏好）
  @State expandedSpaceIds: Array<string> = [];
  @State expandedBoxIds: Array<string> = [];
  private dockTrackRect: CardRect = { x: 0, y: 0, width: 0, height: 0 };
  private dockCenterRect: CardRect = { x: 0, y: 0, width: 0, height: 0 };
  private dockNavRects: Array<CardRect> = [
    { x: 0, y: 0, width: 0, height: 0 },
    { x: 0, y: 0, width: 0, height: 0 },
    { x: 0, y: 0, width: 0, height: 0 },
    { x: 0, y: 0, width: 0, height: 0 }
  ];

  // 页面根尺寸（vp）：供卡片长按二级菜单计算预览与菜单布局
  @State rootWidth: number = 360;
  @State inspectorId: string = '';
  @State inspectorRevision: number = 0;
  private activeDrag: string = '';
  private dropping: boolean = false;

  private inspectorBox(): BoxSummary | null {
    const box = this.findBoxSummary(this.inspectorId);
    return box && !this.privacyCovered && publicBox(box, this.spaces) ? box : null;
  }

  private async dropItem(raw: string, target: BoxSummary): Promise<void> {
    const drag = decodeItemDrag(raw);
    if (!this.ctx || this.dropping || !drag || !this.pageVisible || this.currentTab !== 0 ||
      columnCount(this.rootWidth) !== 3 || this.privacyCovered || PrivacyLockPrefsService.isBackground() ||
      raw !== this.activeDrag || drag.sourceBoxId !== this.inspectorId ||
      !canMoveDraggedItem(raw, target, this.allBoxes, this.spaces)) return;
    this.activeDrag = '';
    this.dropping = true;
    let message = '移动失败，请稍后重试';
    try {
      const outcome = await SpotBoxRepository.moveItemToBox(this.ctx, drag.itemId, target.id, true, drag.sourceBoxId);
      if (outcome.success) {
        DataChangeSignal.markItemMoved(drag.sourceBoxId, target.id);
        ExpirySyncCoordinator.syncAll(this.ctx);
        await this.reloadAll();
      }
      message = outcome.success ? '物品已移动' : outcome.message;
    } catch {
      console.warn('跨盒拖放失败');
    } finally {
      this.dropping = false;
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch {
      console.warn('移动反馈不可用');
    }
  }
  @State rootHeight: number = 760;

  // 统一卡片长按二级菜单状态
  @State cardMenuTarget: CardMenuTarget | null = null;
  @State cardMenuOpen: boolean = false;
  /** 悬浮预览已就绪并完成视觉交接后才隐藏源卡片，避免准备阶段原卡提前消失或双卡 */
  @State cardMenuPreviewReady: boolean = false;
  @State pressedSpaceId: string = '';

  // 首页排序模式（收纳处 / 收纳盒）状态
  @State sortScope: string = '';
  @State sortTitle: string = '';
  @State sortItems: Array<SortableCardData> = [];
  @State sortBusy: boolean = false;
  @State sortError: string = '';

  // 移动收纳盒弹窗状态
  @State moveBoxId: string = '';
  @State moveBoxName: string = '';
  @State moveBoxSourceSpaceId: string = '';
  @State moveBoxBusy: boolean = false;
  @State moveBoxError: string = '';

  @StorageProp('safeTopVp') safeTopVp: number = 0;
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;
  @StorageProp('keyboardHeightVp') keyboardHeightVp: number = 0;
  @StorageProp('holdingHandSide') holdingHandSide: string = 'left';
  @StorageProp('foregroundPulse') @Watch('onForegroundPulse') foregroundPulse: number = 0;
  @StorageProp('backgroundPulse') @Watch('onBackgroundPulse') backgroundPulse: number = 0;
  @StorageLink('routeNonce') @Watch('onRouteSignal') routeNonce: number = 0;
  private readonly isDesktopDevice: boolean = deviceInfo.deviceType === '2in1';
  private ctx: Context | null = null;
  private dockStretchTimer: number = -1;
  private dockAlignmentCheckTimer: number = -1;
  private tabMotionSeq: number = 0;
  private lastRootWidth: number = -1;
  private reloadGuard: AsyncRequestGuard = new AsyncRequestGuard();
  private expiryGuard: AsyncRequestGuard = new AsyncRequestGuard();
  private searchGuard: AsyncRequestGuard = new AsyncRequestGuard();
  private voiceEvalSeq: number = 0;
  private pendingFirstLaunchGuide: boolean = false;
  private onboardingOriginTab: number = 0;
  private undoHideTimer: number = -1;
  private refreshTimer: number = -1;
  private midnightTimer: number = -1;
  private homeScrollRestoreTimer: number = -1;
  private collapseFlushTimer: number = -1;
  private homeScroller: Scroller = new Scroller();
  private homeScrollY: number = 0;
  private pageVisible: boolean = false;
  private firstShowHandled: boolean = false;
  private bootDone: boolean = false;
  /** 仅在首页完整数据快照成功提交后置 true，避免启动/前台恢复时用空列表误清展开状态 */
  private homeSnapshotLoaded: boolean = false;
  private backupDirty: boolean = true;
  private searchDirty: boolean = true;
  private expiryDirty: boolean = true;
  private lastHomeVer: number = -1;
  private lastExpiryVer: number = -1;
  private lastSearchVer: number = -1;
  private lastDeletedVer: number = -1;
  private lastSnapshotVer: number = -1;
  private lastDayKey: string = DateUtil.localDayKey();
  private syncDayKey: string = DateUtil.localDayKey();
  private lastExpiryDayKey: string = '';
  private lastSearchDayKey: string = '';
  private sortParentId: string = '';
  private spaceRects: Map<string, CardRect> = new Map<string, CardRect>();
  private spaceTouchX: number = 0;
  private spaceTouchY: number = 0;
  private spaceMoved: boolean = false;

  aboutToAppear(): void {
    const host: Context | undefined = this.getUIContext().getHostContext();
    this.ctx = host !== undefined ? host : null;
    this.filesDir = this.ctx !== null ? this.ctx.filesDir : '';
    // 恢复上次使用的收纳处/收纳盒折叠状态（仅界面展示状态）
    if (this.ctx !== null) {
      this.expandedSpaceIds = HomeViewPrefsService.loadExpandedSpaces(this.ctx);
      this.expandedBoxIds = HomeViewPrefsService.loadExpandedBoxes(this.ctx);
    }
    const pendingBox: string = AppStorage.get<string>(StorageKeys.PENDING_BOX_ID) ?? '';
    const pendingSpace: string = AppStorage.get<string>(StorageKeys.PENDING_SPACE_ID) ?? '';
    const pendingTab: number = AppStorage.get<number>(StorageKeys.PENDING_TAB) ?? -1;
    const pendingQuick: string = AppStorage.get<string>(StorageKeys.QUICK_ACTION) ?? '';
    const played: boolean = AppStorage.get<boolean>('wujiSplashPlayed') === true;
    // NFC / 二维码 / 桌面卡片 / 语音快捷方式冷启动直达（任意待消费路由）跳过开屏
    const hasColdRoute: boolean = pendingBox.length > 0 || pendingSpace.length > 0 || pendingTab >= 0 || pendingQuick.length > 0;
    if (!played && !hasColdRoute) {
      AppStorage.setOrCreate<boolean>('wujiSplashPlayed', true);
      this.showSplash = true;
    }
    this.refreshCapability();
    this.bootstrap();
  }

  aboutToDisappear(): void {
    this.pageVisible = false;
    this.knock.stop();
    this.stopVoiceRuntime();
    this.cancelRefreshTimer();
    this.cancelMidnightTimer();
    this.cancelHomeScrollRestore();
    this.cancelCollapseFlushTimer();
    this.flushCollapsePrefs();
    this.tabMotionSeq++;
    if (this.dockStretchTimer >= 0) {
      clearTimeout(this.dockStretchTimer);
      this.dockStretchTimer = -1;
    }
    if (this.dockAlignmentCheckTimer >= 0) {
      clearTimeout(this.dockAlignmentCheckTimer);
      this.dockAlignmentCheckTimer = -1;
    }
    if (this.undoHideTimer >= 0) {
      clearTimeout(this.undoHideTimer);
      this.undoHideTimer = -1;
    }
  }

  private cancelRefreshTimer(): void {
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
  }

  private cancelMidnightTimer(): void {
    if (this.midnightTimer >= 0) {
      clearTimeout(this.midnightTimer);
      this.midnightTimer = -1;
    }
  }

  private cancelHomeScrollRestore(): void {
    if (this.homeScrollRestoreTimer >= 0) {
      clearTimeout(this.homeScrollRestoreTimer);
      this.homeScrollRestoreTimer = -1;
    }
  }

  private cancelCollapseFlushTimer(): void {
    if (this.collapseFlushTimer >= 0) {
      clearTimeout(this.collapseFlushTimer);
      this.collapseFlushTimer = -1;
    }
  }

  /** 页面隐藏：取消尚未执行的延迟刷新并让过期异步请求失效，返回时优先展示现有内容 */
  onPageHide(): void {
    this.pageVisible = false;
    this.knock.stop();
    this.stopVoiceRuntime();
    HelpCenter.close();
    this.cancelRefreshTimer();
    this.cancelMidnightTimer();
    this.cancelHomeScrollRestore();
    this.scheduleDeferredCollapseFlush();
    this.reloadGuard.invalidate();
    this.expiryGuard.invalidate();
    this.searchGuard.invalidate();
  }

  private flushCollapsePrefs(): void {
    if (this.ctx !== null) {
      HomeViewPrefsService.flushNow(this.ctx);
    }
  }

  /**
   * 页面隐藏（进入二级页）时，Preferences 同步写入若恰好有脏数据会阻塞转场起始帧；
   * 延后到页面转场结束再落盘，应用进后台仍由 onBackgroundPulse / aboutToDisappear 兜底立即写入。
   */
  private scheduleDeferredCollapseFlush(): void {
    this.cancelCollapseFlushTimer();
    const delay: number = Motion.pageEnterSettleMs();
    if (delay <= 0) {
      this.flushCollapsePrefs();
      return;
    }
    this.collapseFlushTimer = setTimeout(() => {
      this.collapseFlushTimer = -1;
      if (!this.pageVisible) {
        this.flushCollapsePrefs();
      }
    }, delay);
  }

  private onBackgroundPulse(): void {
    this.activeDrag = '';
    this.knock.stop();
    this.stopVoiceRuntime();
    this.closeCardMenuNow();
    if (this.sortScope && !this.sortBusy) this.cancelSort();
    const editedSpace = this.findSpacePreview(this.editingSpaceId);
    const editedBox = this.findBoxSummary(this.editingBoxId);
    if (editedSpace?.isLocked === 1) this.showSpaceEdit = false;
    if (editedBox?.isLocked === 1 || this.findSpacePreview(this.editingBoxSpaceId)?.isLocked === 1) {
      this.showBoxEdit = false;
    }
    this.textDetail = null;
    this.syncSpaceModelsFromSpaces();
    // 应用进入后台：立即落盘尚未执行的折叠偏好防抖写入
    this.flushCollapsePrefs();
  }

  private dayRolledOver(): boolean {
    return this.lastDayKey.length > 0 && this.lastDayKey !== DateUtil.localDayKey();
  }

  private syncOnDayChange(): void {
    const today = DateUtil.localDayKey();
    if (this.bootDone && this.ctx !== null && this.syncDayKey !== today) {
      this.syncDayKey = today;
      ExpirySyncCoordinator.syncAll(this.ctx);
    }
  }

  private scheduleMidnightTimer(): void {
    this.syncOnDayChange();
    this.cancelMidnightTimer();
    if (!this.pageVisible) {
      return;
    }
    this.midnightTimer = setTimeout(() => {
      this.midnightTimer = -1;
      if (!this.pageVisible) {
        return;
      }
      if (this.bootDone && this.dayRolledOver()) {
        this.expiryDirty = true;
        this.searchDirty = true;
        // 应用持续前台跨越午夜：刷新首页临期统计、Dock 角标、临期/搜索剩余天数
        this.reloadAll();
      }
      this.scheduleMidnightTimer();
    }, DateUtil.nextLocalMidnightDelayMs());
  }

  private onForegroundPulse(): void {
    this.syncBackupKnock();
    this.refreshCapability();
    this.consumePendingRoute();
    if (!this.pageVisible) {
      return;
    }
    if (this.homeSnapshotLoaded) {
      this.reconcileCollapseState();
    }
    this.scheduleMidnightTimer();
    if (this.bootDone && this.dayRolledOver()) {
      this.expiryDirty = true;
      this.searchDirty = true;
      this.reloadAll();
    } else if (this.bootDone && this.lastHomeVer < 0) {
      this.reloadAll();
    }
  }

  private recordHomeScroll(): void {
    try {
      this.homeScrollY = this.homeScroller.currentOffset().yOffset;
    } catch (err) {
      // Scroller 尚未挂载时忽略
    }
  }

  /**
   * 全局页面转场（Index / BoxDetail / ItemEdit / TagStudio 四个 @Entry 页面共用同一规范）：
   * - 正向进入：新页面从右侧整页滑入（100%→0），240ms；原页面同步向左视差 30%，与入场页同长；
   * - 返回：顶层页面从当前位置整页向右滑出屏幕（0→100%），下层页面从左侧视差 30% 复位，两侧同为 200ms；
   * - 退场页必须完整移出屏幕，不能只移十几/几十 vp 后停下等待页面被移除，否则会先停住再闪切；
   * - 只做位移，不叠加整页透明度，避免离屏合成与阴影/圆角逐帧重绘；统一 FastOutSlowIn；系统减弱动效时 0ms 瞬时切换。
   */
  pageTransition() {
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

  /**
   * 首页显示时的刷新策略：
   * - 首次显示：bootstrap 已经全量加载，不再重复查询（修复首次 onPageShow 双加载）；
   * - 从二级页面返回：只在数据变更信号（版本号）确实变化时才刷新，并延迟到返回转场结束后执行，
   *   避免数据库查询/列表重建与返回转场争抢主线程造成卡顿；
   * - 无变化时直接复用现有列表状态，保留滚动位置，不重建卡片。
   */
  onPageShow(): void {
    AppStorage.setOrCreate('privateRoute', false);
    if (this.lastHomeVer !== DataChangeSignal.homeVersion()) this.clearPublicLists();
    this.syncSpaceModelsFromSpaces();
    this.pageVisible = true;
    this.syncBackupKnock();
    if (AppStorage.get<string>(StorageKeys.QUICK_ACTION)) this.consumePendingRoute();
    this.cancelCollapseFlushTimer();
    this.scheduleMidnightTimer();
    if (!this.firstShowHandled) {
      this.firstShowHandled = true;
      if (this.bootDone && (this.lastHomeVer < 0 || this.dayRolledOver())) {
        this.scheduleReturnRefresh();
      }
      if (this.undoRecordId.length > 0) {
        this.restartUndoTimer();
      }
      return;
    }
    this.scheduleReturnRefresh();
    if (this.undoRecordId.length > 0) {
      this.restartUndoTimer();
    }
  }

  /** 返回首页后按版本号/本地自然日差异做定向刷新，并与返回转场错峰 */
  private scheduleReturnRefresh(): void {
    if (!this.bootDone) {
      return;
    }
    const today: string = DateUtil.localDayKey();
    const dayChanged: boolean = this.dayRolledOver();
    const vHome: number = DataChangeSignal.homeVersion();
    const vItem: number = DataChangeSignal.itemGlobalVersion();
    const vDeleted: number = DataChangeSignal.deletedVersion();
    const vSnapshot: number = DataChangeSignal.snapshotVersion();
    const needHome: boolean = dayChanged || vHome !== this.lastHomeVer;
    const needActiveExpiry: boolean = this.currentTab === 1 &&
      (dayChanged || this.expiryDirty || vItem !== this.lastExpiryVer || this.lastExpiryDayKey !== today);
    const needActiveSearch: boolean = this.currentTab === 2 &&
      (dayChanged || this.searchDirty || vItem !== this.lastSearchVer || this.lastSearchDayKey !== today);
    const needBackup: boolean = this.currentTab === 3 &&
      (this.backupDirty || vDeleted !== this.lastDeletedVer || vSnapshot !== this.lastSnapshotVer);
    if (!needHome && !needActiveExpiry && !needActiveSearch && !needBackup) {
      return;
    }
    this.cancelRefreshTimer();
    this.refreshTimer = setTimeout(() => {
      this.refreshTimer = -1;
      if (!this.pageVisible) {
        return;
      }
      this.runReturnRefresh(needHome, needActiveExpiry, needActiveSearch, needBackup);
    }, Motion.pageRefreshDelayMs());
  }

  private async runReturnRefresh(needHome: boolean, needActiveExpiry: boolean,
    needActiveSearch: boolean, needBackup: boolean): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    try {
      if (needHome) {
        // 首页数据变化/跨日：一次批量快照 + 刷新临期查询（Dock 角标），当前在搜索页时补搜索
        await this.reloadAll();
      } else {
        if (needActiveExpiry) {
          await this.loadExpiryData();
        }
        if (needActiveSearch) {
          await this.loadSearchData(this.searchKeyword);
        }
      }
      if (needBackup) {
        this.backupDirty = false;
        await this.refreshDeletedRecords();
        await this.refreshSnapshotInfo();
      }
    } catch (err) {
      // 页面返回后的后台刷新失败不打断用户操作，保留现有数据
    }
  }

  onBackPress(): boolean {
    if (this.privacyCovered) return true;
    if (this.showSplash) {
      return true;
    }
    if (this.helpTopicId.length > 0) {
      HelpCenter.close();
      return true;
    }
    if (this.isVoiceOverlayActive()) {
      this.stopVoiceRuntime();
      return true;
    }
    if (this.showReminders) {
      this.closeReminders();
      return true;
    }
    if (this.cardMenuTarget !== null) {
      // 返回键只发起一次关闭；悬浮层关闭动画结束后通过 onClosed 清理目标
      if (this.cardMenuOpen) {
        this.cardMenuOpen = false;
      }
      return true;
    }
    if (this.sortScope.length > 0) {
      if (!this.sortBusy) {
        this.cancelSort();
      }
      return true;
    }
    if (this.moveBoxId.length > 0) {
      if (!this.moveBoxBusy) {
        this.cancelMoveBox();
      }
      return true;
    }
    if (this.showDeleteConfirm) {
      if (!this.deleteBusy) {
        this.cancelDeleteConfirm();
      }
      return true;
    }
    if (this.purgeTarget !== null) {
      if (!this.purgeBusy) {
        this.purgeTarget = null;
        this.purgeError = '';
      }
      return true;
    }
    if (this.showCategories) {
      this.showCategories = false;
      return true;
    }
    if (this.showAppearance) {
      this.closeAppearanceLayer();
      return true;
    }
    if (this.showRecentDeleted) {
      if (this.recentBusyId.length === 0) {
        this.showRecentDeleted = false;
      }
      return true;
    }
    if (this.textDetail !== null) {
      this.textDetail = null;
      return true;
    }
    if (this.showOnboarding) {
      this.closeOnboarding(true);
      return true;
    }
    if (this.showNfcMenu) {
      this.closeNfcMenu();
      return true;
    }
    if (this.showSpaceEdit) {
      this.showSpaceEdit = false;
      return true;
    }
    if (this.showBoxEdit) {
      this.showBoxEdit = false;
      return true;
    }
    if (this.showScanPicker) {
      this.showScanPicker = false;
      return true;
    }
    if (this.focusedSpaceId.length > 0) {
      this.clearFocusedSpace();
      return true;
    }
    return false;
  }

  onRouteSignal(): void {
    this.showSplash = false;
    this.pendingFirstLaunchGuide = false;
    this.showOnboarding = false;
    this.consumePendingRoute();
  }

  private openNfcMenu(): void {
    this.showNfcMenu = true;
  }

  /**
   * 统一关闭 NFC 面板：先同步停止读卡器，再移除面板走同一退出转场，
   * 覆盖点遮罩 / 返回键 / Esc / 切换 Tab 等所有关闭入口。
   */
  private closeNfcMenu(): void {
    if (this.showNfcMenu) {
      NfcTagService.stopReader();
    }
    this.showNfcMenu = false;
  }

  private toggleNfcMenu(): void {
    if (this.showNfcMenu) {
      this.closeNfcMenu();
    } else {
      this.openNfcMenu();
    }
  }

  private toggleAdvancedTools(): void {
    const next: boolean = !this.showAdvancedTools;
    if (next) {
      this.refreshCapability();
    }
    if (Motion.reduced()) {
      this.showAdvancedTools = next;
      return;
    }
    this.getUIContext().animateTo({
      duration: Motion.d(Motion.EXPAND_MS),
      curve: Curve.FastOutSlowIn
    }, () => {
      this.showAdvancedTools = next;
    });
  }

  private openOnboarding(isReplay: boolean): void {
    this.closeNfcMenu();
    this.showScanPicker = false;
    this.showSpaceEdit = false;
    this.showBoxEdit = false;
    this.onboardingOriginTab = this.currentTab;
    this.onboardingIsReplay = isReplay;
    this.onboardingStep = 0;
    this.showOnboarding = true;
  }

  private onOnboardingStepChange(step: number, linkedTab: number): void {
    this.onboardingStep = step;
    if (linkedTab >= 0 && linkedTab !== this.currentTab) {
      this.selectTab(linkedTab);
    }
  }

  private closeOnboarding(markDone: boolean): void {
    const wasReplay: boolean = this.onboardingIsReplay;
    const targetTab: number = wasReplay ? this.onboardingOriginTab : 0;
    this.showOnboarding = false;
    this.onboardingStep = 0;
    this.pendingFirstLaunchGuide = false;
    if (markDone && this.ctx !== null) {
      OnboardingPrefsService.markCompleted(this.ctx);
    }
    if (targetTab !== this.currentTab) {
      this.selectTab(targetTab);
    }
  }

  private async bootstrap(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    try {
      const pendingBox: string = AppStorage.get<string>(StorageKeys.PENDING_BOX_ID) ?? '';
      const pendingSpace: string = AppStorage.get<string>(StorageKeys.PENDING_SPACE_ID) ?? '';
      const pendingTab: number = AppStorage.get<number>(StorageKeys.PENDING_TAB) ?? -1;
      const pendingQuick: string = AppStorage.get<string>(StorageKeys.QUICK_ACTION) ?? '';
      const hasDeepLink: boolean = pendingBox.length > 0 || pendingSpace.length > 0 || pendingTab >= 0 || pendingQuick.length > 0;

      await StartupMaintenance.run(this.ctx);
      // 不阻塞首屏，等后台同步写入报告后再更新诊断。
      StartupMaintenance.whenSynced().then(() => {
        this.refreshCapability();
      });
      this.legacyMigrationWarning = ArchiveBackupService.getLegacyMigrationWarning();
      await this.reloadAll();
      this.backupDirty = true;
      this.bootDone = true;
      await this.consumePendingRoute();
      if (this.currentTab !== 0) {
        this.ensureTabData(this.currentTab);
      }

      if (!hasDeepLink && !OnboardingPrefsService.isCompleted(this.ctx)) {
        if (this.showSplash) {
          this.pendingFirstLaunchGuide = true;
        } else {
          this.openOnboarding(false);
        }
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.getUIContext().getPromptAction().showToast({ message: `初始化失败：${error.message}` });
    }
  }

  /**
   * 首页全量刷新（仅在数据确实发生变更时调用）：
   * - loadHomeSnapshot 固定 4 条 SQL 批量加载收纳处 / 收纳盒 / 统计 / 贴纸预览，取代原 N+1 查询与重复查询；
   * - 临期数据仍刷新一次用于 Dock 角标；搜索页只在当前处于搜索 Tab 时才查询；
   * - 记录各维度已见版本号，之后返回首页可据此跳过无变化的刷新。
   */
  private async reloadAll(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const seq: number = this.reloadGuard.begin();
    const homeVer: number = DataChangeSignal.homeVersion();
    const dayKey: string = DateUtil.localDayKey();
    try {
      const snapshot: HomeSnapshot = await SpotBoxRepository.loadHomeSnapshot(this.ctx);
      if (!this.reloadGuard.isCurrent(seq)) {
        return;
      }
      if (DataChangeSignal.homeVersion() !== homeVer) {
        // 查询期间首页数据又发生变化：丢弃旧快照，由后续变更/显示事件重新刷新
        return;
      }
      if (DateUtil.localDayKey() !== dayKey) {
        this.expiryDirty = true;
        this.searchDirty = true;
        this.reloadAll();
        return;
      }
      this.spaces = snapshot.spaces;
      this.allBoxes = snapshot.allBoxes;
      this.inspectorRevision++;
      // 有效完整快照已提交：允许清理失效展开 ID，并同步响应式卡片模型
      this.homeSnapshotLoaded = true;
      this.reconcileCollapseState();
      this.syncSpaceModelsFromSpaces();
      if (this.focusedSpaceId.length > 0 && !this.hasSpace(this.focusedSpaceId)) {
        this.focusedSpaceId = '';
      }
      this.pressedSpaceId = '';
      this.lastHomeVer = homeVer;
      this.lastDayKey = DateUtil.localDayKey();

      // 通过临期数据域统一请求版本加载（包含本地自然日与物品数据版本校验）
      await this.loadExpiryData();
      if (!this.reloadGuard.isCurrent(seq)) {
        return;
      }
      if (this.currentTab === 2) {
        await this.loadSearchData(this.searchKeyword);
      } else {
        this.searchDirty = true;
      }
    } catch (err) {
      if (!this.reloadGuard.isCurrent(seq)) {
        return;
      }
      const error: BusinessError = err as BusinessError;
      this.getUIContext().getPromptAction().showToast({ message: `读取失败：${error.message}` });
    }
  }

  private applyExpiry(nextExpiry: Array<SearchHitItem>): void {
    this.expiryItems = nextExpiry;
    this.expiredList = nextExpiry.filter((hit: SearchHitItem): boolean => hit.expiryLevel === ExpiryLevel.EXPIRED);
    this.soonList = nextExpiry.filter((hit: SearchHitItem): boolean => hit.expiryLevel === ExpiryLevel.SOON);
    this.safeList = nextExpiry.filter((hit: SearchHitItem): boolean => hit.expiryLevel === ExpiryLevel.SAFE);
  }

  /** 仅刷新临期列表（切换至临期 Tab 或数据变更后） */
  private async loadExpiryData(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const seq: number = this.expiryGuard.begin();
    this.expiryDirty = true;
    const itemVer: number = DataChangeSignal.itemGlobalVersion();
    const dayKey: string = DateUtil.localDayKey();
    try {
      const next: Array<SearchHitItem> = await SpotBoxRepository.listExpiryItems(this.ctx);
      const stock = await SpotBoxRepository.listPublicRestockItems(this.ctx);
      const loans = await SpotBoxRepository.listPublicLoanItems(this.ctx);
      const latest: boolean = this.expiryGuard.isCurrent(seq);
      if (!latest) {
        // 过期请求不得修改加载状态或清除新请求的刷新标记
        return;
      }
      if (!AsyncCommitRules.canCommitExpiry(latest, itemVer, DataChangeSignal.itemGlobalVersion(),
        dayKey, DateUtil.localDayKey())) {
        // 查询期间物品数据或自然日变化：结果作废并保留脏标记，下一次刷新重新加载
        this.expiryDirty = true;
        return;
      }
      this.restock = filterIntentHits(stock, this.spaces, this.allBoxes);
      this.loans = filterIntentHits(loans, this.spaces, this.allBoxes);
      this.purchased = this.purchased.filter((id: string) => this.restock.some((h: SearchHitItem) => h.item.id === id));
      this.applyExpiry(filterIntentHits(next, this.spaces, this.allBoxes));
      this.lastExpiryVer = itemVer;
      this.lastExpiryDayKey = dayKey;
      this.lastDayKey = dayKey;
      this.expiryDirty = false;
    } catch (err) {
      // 保留已有列表，不阻塞切换；仅当前请求可标记为待刷新
      if (this.expiryGuard.isCurrent(seq)) {
        this.expiryDirty = true;
      }
    }
  }

  /** 仅刷新搜索结果（切换至搜索 Tab 或物品数据变更后） */
  private async loadSearchData(keyword: string): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const seq: number = this.searchGuard.begin();
    this.searchDirty = true;
    const itemVer: number = DataChangeSignal.itemGlobalVersion();
    const dayKey: string = DateUtil.localDayKey();
    try {
      if (this.lastSearchVer !== itemVer || this.searchChoices.length === 0) {
        const names = (await SpotBoxRepository.listCategories(this.ctx)).map((c: CategoryEntity) => c.name);
        const tags = (await SpotBoxRepository.listAllTags(this.ctx)).slice(0, 20).map((t: TagCount) => '#' + t.tag);
        if (this.searchGuard.isCurrent(seq)) this.searchChoices = names.concat(tags);
      }
      const hits: Array<SearchHitItem> = await SpotBoxRepository.searchItems(this.ctx, keyword);
      const latest: boolean = this.searchGuard.isCurrent(seq);
      if (!latest) {
        // 过期请求不清理新请求的刷新标记，也不改动当前搜索结果
        return;
      }
      // 提交前同时校验当前关键词、当前页面、数据版本与自然日
      const canCommit: boolean = AsyncCommitRules.canCommitSearch(latest, keyword, this.searchKeyword,
        itemVer, DataChangeSignal.itemGlobalVersion(), dayKey, DateUtil.localDayKey(), this.currentTab === 2);
      if (!canCommit) {
        if (keyword === this.searchKeyword && this.currentTab === 2) {
          this.searchDirty = true;
        }
        return;
      }
      this.searchHits = filterIntentHits(hits, this.spaces, this.allBoxes);
      this.lastSearchVer = itemVer;
      this.lastSearchDayKey = dayKey;
      this.searchDirty = false;
    } catch (err) {
      if (this.searchGuard.isCurrent(seq) && keyword === this.searchKeyword) {
        this.searchHits = [];
      }
    }
  }

  /** 切换 Tab 时按需懒加载：只在首次进入或数据版本/自然日变化时查询，不再每次切 Tab 全量 reload */
  private ensureTabData(index: number): void {
    if (this.ctx === null) {
      return;
    }
    const today: string = DateUtil.localDayKey();
    if (index === 1) {
      if (this.expiryDirty || DataChangeSignal.itemGlobalVersion() !== this.lastExpiryVer ||
        this.lastExpiryDayKey !== today) {
        this.loadExpiryData();
      }
    } else if (index === 2) {
      if (this.searchDirty || DataChangeSignal.itemGlobalVersion() !== this.lastSearchVer ||
        this.lastSearchDayKey !== today) {
        this.loadSearchData(this.searchKeyword);
      }
    } else if (index === 3) {
      const vDeleted: number = DataChangeSignal.deletedVersion();
      const vSnapshot: number = DataChangeSignal.snapshotVersion();
      if (this.backupDirty || vDeleted !== this.lastDeletedVer || vSnapshot !== this.lastSnapshotVer) {
        this.backupDirty = false;
        this.refreshDeletedRecords();
        this.refreshSnapshotInfo();
      }
    }
  }

  private isSpaceExpanded(spaceId: string): boolean {
    return CollapseRules.isExpanded(this.expandedSpaceIds, spaceId);
  }

  private isBoxExpanded(boxId: string): boolean {
    return CollapseRules.isExpanded(this.expandedBoxIds, boxId);
  }

  /** 仅调度发生变化的那一类折叠状态；实际写入由服务端 380ms 防抖合并 */
  private persistSpaceCollapseState(): void {
    if (this.ctx !== null) {
      HomeViewPrefsService.scheduleExpandedSpaces(this.ctx, this.expandedSpaceIds);
    }
  }

  private persistBoxCollapseState(): void {
    if (this.ctx !== null) {
      HomeViewPrefsService.scheduleExpandedBoxes(this.ctx, this.expandedBoxIds);
    }
  }

  /** 将最新首页快照同步到稳定 ID 复用的响应式模型；已有组件不销毁，只局部更新字段 */
  private spaceMasked(space: SpaceEntity): boolean {
    return space.isLocked === 1 && !PrivacyLockPrefsService.unlocked('space:' + space.id);
  }

  private boxMasked(box: BoxSummary): boolean {
    return box.isLocked === 1 && !PrivacyLockPrefsService.unlocked('box:' + box.id);
  }

  private async allowSpace(spaceId: string, box?: BoxSummary): Promise<boolean> {
    if (this.privacyCovered) return false;
    const space = this.findSpacePreview(spaceId);
    if (!space) return false;
    const keys: string[] = [];
    if (this.spaceMasked(space)) keys.push('space:' + space.id);
    if (box && this.boxMasked(box)) keys.push('box:' + box.id);
    if (!keys.length) return true;
    if (!await PrivacyLockPrefsService.verify(this.ctx ?? undefined, '解锁私密收纳', keys)) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '未通过验证，请重试' });
      } catch {
        console.warn('解锁提示暂不可用');
      }
      return false;
    }
    this.syncSpaceModelsFromSpaces();
    return true;
  }

  private async allowBox(boxId: string): Promise<boolean> {
    const box = this.findBoxSummary(boxId);
    return box !== null && await this.allowSpace(box.spaceId, box);
  }

  private syncSpaceModelsFromSpaces(): void {
    const existing: Map<string, SpaceCardModel> = new Map<string, SpaceCardModel>();
    for (let i = 0; i < this.spaceModels.length; i++) {
      existing.set(this.spaceModels[i].id, this.spaceModels[i]);
    }
    const nextModels: Array<SpaceCardModel> = [];
    for (let i = 0; i < this.spaces.length; i++) {
      const space: SpaceWithBoxes = this.spaces[i];
      const expanded: boolean = CollapseRules.isExpanded(this.expandedSpaceIds, space.id);
      const old: SpaceCardModel | undefined = existing.get(space.id);
      let model: SpaceCardModel;
      if (old !== undefined) {
        old.sync(space, expanded, this.expandedBoxIds);
        model = old;
      } else {
        model = new SpaceCardModel(space, expanded, this.expandedBoxIds);
      }
      model.masked = this.spaceMasked(space);
      if (model.masked) model.expanded = false;
      for (const child of model.boxes) {
        child.masked = model.masked || this.boxMasked(child.box);
        if (child.masked) child.expanded = false;
      }
      nextModels.push(model);
    }
    this.spaceModels = nextModels;
  }

  private applyExpandedStateToModels(): void {
    for (let i = 0; i < this.spaceModels.length; i++) {
      const model: SpaceCardModel = this.spaceModels[i];
      const nextExpanded: boolean = !model.masked && CollapseRules.isExpanded(this.expandedSpaceIds, model.id);
      if (model.expanded !== nextExpanded) {
        model.expanded = nextExpanded;
      }
      for (let b = 0; b < model.boxes.length; b++) {
        const boxModel: BoxCardModel = model.boxes[b];
        const nextBoxExpanded: boolean = !boxModel.masked && CollapseRules.isExpanded(this.expandedBoxIds, boxModel.id);
        if (boxModel.expanded !== nextBoxExpanded) {
          boxModel.expanded = nextBoxExpanded;
        }
      }
    }
  }

  private setSpaceModelExpanded(spaceId: string, expanded: boolean): void {
    for (let i = 0; i < this.spaceModels.length; i++) {
      if (this.spaceModels[i].id === spaceId) {
        this.spaceModels[i].expanded = expanded;
        return;
      }
    }
  }

  private setBoxModelExpanded(boxId: string, expanded: boolean): void {
    for (let i = 0; i < this.spaceModels.length; i++) {
      const boxes: Array<BoxCardModel> = this.spaceModels[i].boxes;
      for (let b = 0; b < boxes.length; b++) {
        if (boxes[b].id === boxId) {
          boxes[b].expanded = expanded;
          return;
        }
      }
    }
  }

  private visibleSpaceModels(): Array<SpaceCardModel> {
    if (this.focusedSpaceId.length === 0) {
      return this.spaceModels;
    }
    for (let i = 0; i < this.spaceModels.length; i++) {
      if (this.spaceModels[i].id === this.focusedSpaceId) {
        return [this.spaceModels[i]];
      }
    }
    return this.spaceModels;
  }

  /** 清理已删除/被备份替换后不再存在的展开 ID，兼容删除恢复与备份恢复；仅完整快照提交后允许执行 */
  private reconcileCollapseState(): void {
    if (this.ctx === null || !this.homeSnapshotLoaded) {
      return;
    }
    const validSpaces: Array<string> = [];
    const validBoxes: Array<string> = [];
    for (let i = 0; i < this.spaces.length; i++) {
      const space: SpaceWithBoxes = this.spaces[i];
      validSpaces.push(space.id);
      for (let b = 0; b < space.boxes.length; b++) {
        validBoxes.push(space.boxes[b].id);
      }
    }
    for (let i = 0; i < this.allBoxes.length; i++) {
      validBoxes.push(this.allBoxes[i].id);
    }
    const nextSpaces: Array<string> = CollapseRules.pruneWhenSnapshotLoaded(
      this.expandedSpaceIds, validSpaces, this.homeSnapshotLoaded);
    if (!CollapseRules.sameIds(this.expandedSpaceIds, nextSpaces)) {
      this.expandedSpaceIds = nextSpaces;
      this.persistSpaceCollapseState();
    }
    const nextBoxes: Array<string> = CollapseRules.pruneWhenSnapshotLoaded(
      this.expandedBoxIds, validBoxes, this.homeSnapshotLoaded);
    if (!CollapseRules.sameIds(this.expandedBoxIds, nextBoxes)) {
      this.expandedBoxIds = nextBoxes;
      this.persistBoxCollapseState();
    }
    this.applyExpandedStateToModels();
  }

  private async toggleSpaceExpanded(spaceId: string): Promise<void> {
    const wasMasked = this.spaceModels.some((m: SpaceCardModel) => m.id === spaceId && m.masked);
    if (!await this.allowSpace(spaceId)) return;
    const next: Array<string> = wasMasked ? CollapseRules.expand(this.expandedSpaceIds, spaceId) : CollapseRules.toggle(this.expandedSpaceIds, spaceId);
    const nextExpanded: boolean = CollapseRules.isExpanded(next, spaceId);
    const apply = (): void => {
      this.expandedSpaceIds = next;
      this.setSpaceModelExpanded(spaceId, nextExpanded);
    };
    if (Motion.reduced()) {
      apply();
    } else {
      this.getUIContext().animateTo(Motion.collapseAnimation(), apply);
    }
    this.persistSpaceCollapseState();
  }

  private async toggleBoxExpanded(boxId: string): Promise<void> {
    const box = this.findBoxSummary(boxId);
    const wasMasked = box !== null && this.boxMasked(box);
    if (!await this.allowBox(boxId)) return;
    const next: Array<string> = wasMasked ? CollapseRules.expand(this.expandedBoxIds, boxId) : CollapseRules.toggle(this.expandedBoxIds, boxId);
    const nextExpanded: boolean = CollapseRules.isExpanded(next, boxId);
    const apply = (): void => {
      this.expandedBoxIds = next;
      this.setBoxModelExpanded(boxId, nextExpanded);
    };
    if (Motion.reduced()) {
      apply();
    } else {
      this.getUIContext().animateTo(Motion.collapseAnimation(), apply);
    }
    this.persistBoxCollapseState();
  }

  private onSpaceRectMeasured(spaceId: string, rect: CardRect): void {
    if (rect.width > 0 && rect.height > 0) {
      this.spaceRects.set(spaceId, rect);
    }
  }

  private boxRenderKey(box: BoxSummary, prefix: string): string {
    return CardRefreshRules.boxKey(box, prefix);
  }

  private spaceRenderKey(space: SpaceWithBoxes): string {
    // 外层 Key 必须覆盖子收纳盒快照与顺序：盒数/物品总数不变但改名、排序、贴纸或临期变化时也会刷新；
    // 未变化收纳处的 Key 保持稳定，仅受影响卡片重建，展开状态仍由 expandedSpaceIds/expandedBoxIds 独立保留。
    return CardRefreshRules.spaceKey(space, this.focusedSpaceId === space.id);
  }

  private hitRenderKey(hit: SearchHitItem): string {
    const item: ItemEntity = hit.item;
    return `${item.id}_${item.updatedAt}_${item.name}_${item.quantity}_${effectiveExpiryDate(item)}_${item.remindDays}_${item.stickerPath}_${item.category}_${item.tagsJson ?? ''}_${hit.boxId}_${hit.boxName}_${hit.boxCode}_${hit.spaceName}_${hit.expiryLevel}_${hit.daysLeft}`;
  }

  private hasSpace(spaceId: string): boolean {
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].id === spaceId) {
        return true;
      }
    }
    return false;
  }

  private findSpace(spaceId: string): SpaceWithBoxes | null {
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].id === spaceId) {
        return this.spaces[i];
      }
    }
    return null;
  }

  private focusedSpaceName(): string {
    const found: SpaceWithBoxes | null = this.findSpace(this.focusedSpaceId);
    return found !== null ? found.name : '';
  }

  private async showBoxDetail(box: BoxSummary): Promise<void> {
    if (!await this.allowSpace(box.spaceId, box)) return;
    this.textDetail = createTextDetail(
      `收纳盒 · ${box.codeLabel}`,
      box.name,
      box.locationNote.length > 0 ? box.locationNote : `所属收纳处：${box.spaceName}`,
      `${box.itemCount} 件物品 · 所属收纳处：${box.spaceName}${box.nfcBoundAt > 0 ? ' · 已贴 NFC' : ''}`,
      box.colorTag
    );
  }

  private async showBoxLocationDetail(box: BoxSummary): Promise<void> {
    if (!await this.allowSpace(box.spaceId, box)) return;
    this.textDetail = createTextDetail(
      `位置说明 · ${box.codeLabel}`,
      box.name,
      box.locationNote.length > 0 ? box.locationNote : '未填写位置说明',
      `所属收纳处：${box.spaceName}`,
      box.colorTag
    );
  }

  private showSpaceDetail(space: SpaceWithBoxes): void {
    this.textDetail = createTextDetail(
      '收纳处名称',
      space.name,
      `共包含 ${space.boxes.length} 个收纳盒 · ${space.totalItems} 件物品`,
      space.nfcBoundAt > 0 ? `已贴 NFC · UID ${space.nfcUid}` : '暂未绑定 NFC',
      space.accentColor
    );
  }

  private showFocusedSpaceDetail(): void {
    const found: SpaceWithBoxes | null = this.findSpace(this.focusedSpaceId);
    if (found !== null) {
      this.textDetail = createTextDetail(
        '已定位收纳处',
        found.name,
        'NFC / 扫码定位',
        `共包含 ${found.boxes.length} 个收纳盒 · ${found.totalItems} 件物品`,
        this.colors().GREEN
      );
    }
  }

  private showHitDetail(hit: SearchHitItem, badge: string): void {
    this.textDetail = createTextDetail(
      badge,
      hit.item.name,
      `位置：${hit.spaceName} · ${hit.boxName} (${hit.boxCode})${hit.item.note.length > 0 ? `\n备注：${hit.item.note}` : ''}`,
      `数量：×${hit.item.quantity} · ${DateUtil.itemDaysText(hit.item)}`,
      this.colors().PRIMARY
    );
  }

  private showHitLocationDetail(hit: SearchHitItem): void {
    this.textDetail = createTextDetail(
      '物品存放位置',
      hit.item.name,
      `${hit.spaceName} · ${hit.boxName} (${hit.boxCode})`,
      `数量：×${hit.item.quantity} · ${DateUtil.itemDaysText(hit.item)}`,
      this.colors().PRIMARY
    );
  }

  // ———————————————— 统一卡片长按菜单 / 移动位置 / 持久化排序 ————————————————

  private findBoxSummary(boxId: string): BoxSummary | null {
    for (let i = 0; i < this.allBoxes.length; i++) {
      if (this.allBoxes[i].id === boxId) {
        return this.allBoxes[i];
      }
    }
    for (let s = 0; s < this.spaces.length; s++) {
      const boxes: Array<BoxSummary> = this.spaces[s].boxes;
      for (let b = 0; b < boxes.length; b++) {
        if (boxes[b].id === boxId) {
          return boxes[b];
        }
      }
    }
    return null;
  }

  private findSpacePreview(spaceId: string): SpaceWithBoxes | null {
    for (let s = 0; s < this.spaces.length; s++) {
      if (this.spaces[s].id === spaceId) {
        return this.spaces[s];
      }
    }
    return null;
  }

  private spaceRect(spaceId: string): CardRect {
    const cached: CardRect | undefined = this.spaceRects.get(spaceId);
    if (cached !== undefined && cached.width > 0 && cached.height > 0) {
      return cached;
    }
    try {
      const ui = this.getUIContext();
      const info = ui.getComponentUtils().getRectangleById(`space_summary_${spaceId}`);
      const rect: CardRect = {
        x: ui.px2vp(info.windowOffset.x),
        y: ui.px2vp(info.windowOffset.y),
        width: ui.px2vp(info.size.width),
        height: ui.px2vp(info.size.height)
      };
      if (rect.width > 0 && rect.height > 0) {
        return rect;
      }
    } catch (err) {
      // 忽略测量失败，退回缓存值
    }
    const fallback: CardRect = cached !== undefined ? cached : { x: 0, y: 0, width: this.rootWidth, height: 120 };
    return fallback;
  }

  private spaceAlertCount(space: SpaceWithBoxes): number {
    let count: number = 0;
    for (let i = 0; i < space.boxes.length; i++) {
      count += space.boxes[i].alertCount;
    }
    return count;
  }

  /**
   * 打开收纳处长按菜单：直接采用 SpaceCardItem 响应式模型的最新统计、聚焦与展开态快照，
   * 不再从旧 space.boxes 重算临期数量；携带真实触发来源与视觉矩形。
   */
  private async openSpaceMenu(space: SpaceWithBoxes, rect: CardRect, trigger: CardTriggerInfo,
    boxCount: number, totalItems: number, alertCount: number, focused: boolean, expanded: boolean): Promise<void> {
    if (!await this.allowSpace(space.id)) return;
    this.pressedSpaceId = '';
    this.cardMenuPreviewReady = false;
    const target: CardMenuTarget = {
      kind: CardKinds.SPACE,
      id: space.id,
      parentId: '',
      spaceName: space.name,
      boxName: '',
      title: space.name,
      subtitle: `${boxCount} 个收纳盒 · ${totalItems} 件物品`,
      iconKey: space.iconKey, accentColor: space.accentColor,
      codeLabel: '',
      locationNote: '',
      metaText: space.nfcBoundAt > 0 ? '已贴 NFC 标签' : '暂未绑定 NFC 标签',
      nfcBound: space.nfcBoundAt > 0,
      itemCount: totalItems,
      alertCount: alertCount,
      stickerUri: '',
      hasImage: false,
      imageWarm: false,
      quantity: 1,
      badgeText: '',
      badgeLevel: 0,
      tilt: 0,
      rect: rect,
      filesDir: this.filesDir,
      expandedState: expanded,
      boxCount: boxCount,
      boxSnapshot: null,
      focusedState: focused,
      visualRect: trigger.visualRect,
      triggerSource: trigger.source,
      triggerScale: trigger.scale
    };
    this.cardMenuTarget = target;
    this.cardMenuOpen = true;
  }

  private async openBoxMenu(box: BoxSummary, rect: CardRect, trigger: CardTriggerInfo): Promise<void> {
    if (!await this.allowSpace(box.spaceId, box)) return;
    this.pressedSpaceId = '';
    this.cardMenuPreviewReady = false;
    let firstSticker: string = '';
    let hasSticker: boolean = false;
    if (box.previewStickers.length > 0) {
      firstSticker = this.stickerUri(box.previewStickers[0]);
      hasSticker = firstSticker.length > 0;
    }
    const target: CardMenuTarget = {
      kind: CardKinds.BOX,
      id: box.id,
      parentId: box.spaceId,
      spaceName: box.spaceName,
      boxName: box.name,
      title: box.name,
      subtitle: `${box.itemCount} 件物品 · ${box.spaceName}`,
      accentColor: box.colorTag,
      codeLabel: box.codeLabel,
      locationNote: box.locationNote,
      metaText: `所属收纳处：${box.spaceName}${box.nfcBoundAt > 0 ? ' · 已贴 NFC' : ''}`,
      nfcBound: box.nfcBoundAt > 0,
      itemCount: box.itemCount,
      alertCount: box.alertCount,
      stickerUri: firstSticker,
      hasImage: hasSticker,
      // 悬浮层直接复用 BoxCardVisual 与当前展开态，贴纸沿用已渲染的同一 URI 缓存
      imageWarm: true,
      quantity: 1,
      badgeText: '',
      badgeLevel: 0,
      tilt: 0,
      rect: rect,
      filesDir: this.filesDir,
      expandedState: this.isBoxExpanded(box.id),
      boxCount: 0,
      boxSnapshot: box,
      focusedState: false,
      visualRect: trigger.visualRect,
      triggerSource: trigger.source,
      triggerScale: trigger.scale
    };
    this.cardMenuTarget = target;
    this.cardMenuOpen = true;
  }

  private closeCardMenuNow(): void {
    this.cardMenuOpen = false;
    this.cardMenuPreviewReady = false;
    this.cardMenuTarget = null;
  }

  private onCardMenuAction(actionId: string): void {
    const target: CardMenuTarget | null = this.cardMenuTarget;
    this.cardMenuOpen = false;
    this.cardMenuPreviewReady = false;
    this.cardMenuTarget = null;
    if (target === null) {
      return;
    }
    if (target.kind === CardKinds.SPACE) {
      this.handleSpaceMenuAction(target, actionId);
    } else if (target.kind === CardKinds.BOX) {
      this.handleBoxMenuAction(target, actionId);
    }
  }

  private handleSpaceMenuAction(target: CardMenuTarget, actionId: string): void {
    if (actionId === CardMenuActionIds.EDIT) {
      const space: SpaceWithBoxes | null = this.findSpace(target.id);
      if (space !== null) {
        this.openEditSpace(space);
      }
    } else if (actionId === CardMenuActionIds.SORT) {
      this.openSpaceSort();
    } else if (actionId === CardMenuActionIds.TOP) {
      this.runSpaceEdge(target.id, true);
    } else if (actionId === CardMenuActionIds.BOTTOM) {
      this.runSpaceEdge(target.id, false);
    } else if (actionId === CardMenuActionIds.INSPECT) {
      const space: SpaceWithBoxes | null = this.findSpace(target.id);
      if (space !== null) {
        this.showSpaceDetail(space);
      }
    } else if (actionId === CardMenuActionIds.DELETE) {
      this.editingSpaceId = target.id;
      this.requestDeleteSpace();
    }
  }

  private handleBoxMenuAction(target: CardMenuTarget, actionId: string): void {
    if (actionId === CardMenuActionIds.EDIT) {
      const box: BoxSummary | null = this.findBoxSummary(target.id);
      if (box !== null) {
        this.openEditBox(box);
      }
    } else if (actionId === CardMenuActionIds.MOVE) {
      this.moveBoxId = target.id;
      this.moveBoxName = target.title;
      this.moveBoxSourceSpaceId = target.parentId;
      this.moveBoxBusy = false;
      this.moveBoxError = '';
    } else if (actionId === CardMenuActionIds.SORT) {
      this.openBoxSort(target.parentId);
    } else if (actionId === CardMenuActionIds.TOP) {
      this.runBoxEdge(target.parentId, target.id, true);
    } else if (actionId === CardMenuActionIds.BOTTOM) {
      this.runBoxEdge(target.parentId, target.id, false);
    } else if (actionId === CardMenuActionIds.TAGS) {
      this.openTagStudio(TagTargetType.BOX, target.id, 0);
    } else if (actionId === CardMenuActionIds.INSPECT) {
      const box: BoxSummary | null = this.findBoxSummary(target.id);
      if (box !== null) {
        this.showBoxDetail(box);
      }
    } else if (actionId === CardMenuActionIds.DELETE) {
      this.editingBoxId = target.id;
      this.editingBoxSpaceId = target.parentId;
      this.requestDeleteBox();
    }
  }

  private async runSpaceEdge(spaceId: string, toTop: boolean): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    try {
      const outcome: MoveOutcome = await SpotBoxRepository.moveSpaceToEdge(this.ctx, spaceId, toTop);
      if (outcome.success) {
        DataChangeSignal.markOrderSaved('space', '');
        await this.reloadAll();
      }
      this.getUIContext().getPromptAction().showToast({ message: outcome.message });
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: `调整顺序失败：${this.errorMessage(err)}` });
    }
  }

  private async runBoxEdge(spaceId: string, boxId: string, toTop: boolean): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    try {
      const outcome: MoveOutcome = await SpotBoxRepository.moveBoxToEdge(this.ctx, spaceId, boxId, toTop);
      if (outcome.success) {
        DataChangeSignal.markOrderSaved('box', spaceId);
        await this.reloadAll();
      }
      this.getUIContext().getPromptAction().showToast({ message: outcome.message });
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: `调整顺序失败：${this.errorMessage(err)}` });
    }
  }

  private buildSortableSpaces(): Array<SortableCardData> {
    const list: Array<SortableCardData> = [];
    for (let i = 0; i < this.spaces.length; i++) {
      const s: SpaceWithBoxes = this.spaces[i];
      const row: SortableCardData = {
        id: s.id,
        title: s.name,
        subtitle: `${s.boxes.length} 个收纳盒 · ${s.totalItems} 件物品`,
        badgeText: s.nfcBoundAt > 0 ? '已贴 NFC' : '',
        accentColor: s.accentColor,
        leadingText: s.name.length > 0 ? s.name.substring(0, 1) : '处',
        imageUri: '',
        hasImage: false
      };
      list.push(row);
    }
    return list;
  }

  private buildSortableBoxes(boxes: Array<BoxSummary>): Array<SortableCardData> {
    const list: Array<SortableCardData> = [];
    for (let i = 0; i < boxes.length; i++) {
      const b: BoxSummary = boxes[i];
      let uri: string = '';
      let hasImage: boolean = false;
      if (!this.boxMasked(b) && b.previewStickers.length > 0) {
        uri = this.stickerUri(b.previewStickers[0]);
        hasImage = uri.length > 0;
      }
      const row: SortableCardData = {
        id: b.id,
        title: b.name,
        subtitle: b.locationNote.length > 0 ? b.locationNote : `${b.itemCount} 件物品`,
        badgeText: b.codeLabel,
        accentColor: b.colorTag,
        leadingText: b.codeLabel.length > 0 ? b.codeLabel.substring(0, 1) : '盒',
        imageUri: uri,
        hasImage: hasImage
      };
      list.push(row);
    }
    return list;
  }

  private openSpaceSort(): void {
    if (this.spaces.length === 0) {
      return;
    }
    this.sortScope = CardKinds.SPACE;
    this.sortParentId = '';
    this.sortTitle = '调整收纳处排序';
    this.sortItems = this.buildSortableSpaces();
    this.sortBusy = false;
    this.sortError = '';
  }

  private openBoxSort(spaceId: string): void {
    const space: SpaceWithBoxes | null = this.findSpace(spaceId);
    if (space === null) {
      this.getUIContext().getPromptAction().showToast({ message: '目标不存在或已被删除' });
      return;
    }
    if (space.boxes.length === 0) {
      return;
    }
    this.sortScope = CardKinds.BOX;
    this.sortParentId = spaceId;
    this.sortTitle = `调整「${space.name}」内收纳盒排序`;
    this.sortItems = this.buildSortableBoxes(space.boxes);
    this.sortBusy = false;
    this.sortError = '';
  }

  private cancelSort(): void {
    if (this.sortBusy) {
      return;
    }
    // 取消不改动底层数据，直接关闭排序模式即恢复原有顺序
    this.sortScope = '';
    this.sortParentId = '';
    this.sortTitle = '';
    this.sortItems = [];
    this.sortError = '';
  }

  private async commitSort(orderedIds: Array<string>): Promise<void> {
    if (this.ctx === null || this.sortBusy || this.sortScope.length === 0) {
      return;
    }
    this.sortBusy = true;
    this.sortError = '';
    const scope: string = this.sortScope;
    const parentId: string = this.sortParentId;
    try {
      let outcome: MoveOutcome;
      if (scope === CardKinds.SPACE) {
        outcome = await SpotBoxRepository.reorderSpaces(this.ctx, orderedIds);
      } else {
        outcome = await SpotBoxRepository.reorderBoxes(this.ctx, parentId, orderedIds);
      }
      if (outcome.success) {
        DataChangeSignal.markOrderSaved(scope, scope === CardKinds.BOX ? parentId : '');
        this.sortBusy = false;
        this.sortScope = '';
        this.sortParentId = '';
        this.sortTitle = '';
        this.sortItems = [];
        this.sortError = '';
        await this.reloadAll();
        this.getUIContext().getPromptAction().showToast({ message: '排序已保存' });
      } else {
        this.sortBusy = false;
        this.sortError = `${outcome.message}，已保留当前排序草稿，请点击“重试保存”。`;
        if (outcome.code === 'parent_missing' || outcome.code === 'invalid_order') {
          this.sortError = outcome.message;
          // 底层数据已变化：刷新列表并保留排序层错误提示，由用户取消后查看最新顺序
          await this.reloadAll();
        }
      }
    } catch (err) {
      this.sortBusy = false;
      // 保存失败保留排序草稿与排序层，由用户点击“重试保存”再次提交
      this.sortError = `保存排序失败：${this.errorMessage(err)}。已保留当前排序草稿，请点击“重试保存”。`;
    }
  }

  private cancelMoveBox(): void {
    if (this.moveBoxBusy) {
      return;
    }
    this.moveBoxId = '';
    this.moveBoxName = '';
    this.moveBoxSourceSpaceId = '';
    this.moveBoxError = '';
  }

  private async confirmMoveBox(targetSpaceId: string): Promise<void> {
    if (this.ctx === null || this.moveBoxBusy || this.moveBoxId.length === 0) {
      return;
    }
    this.moveBoxBusy = true;
    this.moveBoxError = '';
    const movingId: string = this.moveBoxId;
    try {
      const outcome: MoveOutcome = await SpotBoxRepository.moveBoxToSpace(this.ctx, movingId, targetSpaceId);
      if (outcome.success) {
        this.clearPublicLists();
        DataChangeSignal.markBoxMoved();
        ExpirySyncCoordinator.syncAll(this.ctx);
        this.moveBoxBusy = false;
        this.moveBoxId = '';
        this.moveBoxName = '';
        this.moveBoxSourceSpaceId = '';
        this.moveBoxError = '';
        await this.reloadAll();
        this.getUIContext().getPromptAction().showToast({ message: outcome.message });
      } else {
        if (outcome.code === 'not_found') {
          this.moveBoxBusy = false;
          this.moveBoxId = '';
          this.moveBoxName = '';
          this.moveBoxError = '';
          await this.reloadAll();
          this.getUIContext().getPromptAction().showToast({ message: outcome.message });
          return;
        }
        this.moveBoxBusy = false;
        this.moveBoxError = outcome.message;
        if (outcome.code === 'target_missing') {
          await this.reloadAll();
        }
      }
    } catch (err) {
      this.moveBoxBusy = false;
      this.moveBoxError = `移动失败：${this.errorMessage(err)}`;
    }
  }

  private visibleSpaces(): Array<SpaceWithBoxes> {
    if (this.focusedSpaceId.length === 0) {
      return this.spaces;
    }
    const found: SpaceWithBoxes | null = this.findSpace(this.focusedSpaceId);
    if (found !== null) {
      return [found];
    }
    return this.spaces;
  }

  private async runSearch(keyword: string): Promise<void> {
    this.searchKeyword = keyword;
    await this.loadSearchData(keyword);
  }

  private closeReminders(): void {
    this.showReminders = false;
    this.refreshCapability();
  }

  private refreshCapability(): void {
    if (this.ctx) {
      this.remindersEnabled = ReminderPrefsService.loadSettings(this.ctx).enabled;
      this.syncSummary = reminderSummary(ReminderPrefsService.loadLastSyncReport(this.ctx));
    }
    const cap: HardwareCapability = {
      subjectSegmentation: canIUse('SystemCapability.AI.Vision.SubjectSegmentation'),
      ocr: canIUse('SystemCapability.AI.OCR.TextRecognition'),
      nfcTag: canIUse('SystemCapability.Communication.NFC.Tag'),
      scanCode: canIUse('SystemCapability.Multimedia.Scan.ScanBarcode'),
      nfcOpen: NfcTagService.isNfcOpen(),
      reminderAgent: ExpiryReminderService.isAgentSupported(),
      notificationEnabled: ExpiryReminderService.isNotificationEnabled(),
      calendarExport: CalendarExportService.isSupported()
    };
    this.capability = cap;
  }

  private dismissActiveKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch {
      // 忽略失焦异常
    }
  }

  private isVoiceOverlayActive(): boolean {
    return this.voiceOverlayPhase.length > 0 || this.voiceListening;
  }

  private stopVoiceRuntime(): void {
    this.voiceEvalSeq++;
    this.voiceListening = false;
    this.voiceEvaluating = false;
    this.voiceOverlayPhase = '';
    this.voiceLiveTranscript = '';
    VoiceSpeechService.stopAll().catch(() => {});
  }

  private clearVoicePanelState(): void {
    this.voiceEvalSeq++;
    this.voiceEvaluation = null;
    this.voiceOutcome = null;
    this.voiceErrorText = '';
    this.voiceNeedPermissionSetting = false;
  }

  private isVoiceCommandInput(): boolean {
    const trimmed: string = this.searchKeyword.trim();
    if (trimmed.length < 2) {
      return false;
    }
    return parseVoiceCommand(trimmed, Date.now()).intent !== VoiceIntentKind.UNRECOGNIZED;
  }

  private shouldShowSmartGripVoiceFab(): boolean {
    if (this.isWide || !FeatureGate.isEnabled(FeatureKeys.VOICE_COMMAND)) {
      return false;
    }
    if (this.showSplash || this.privacyCovered || this.keyboardHeightVp > 0 || this.isVoiceOverlayActive()) {
      return false;
    }
    if (this.showNfcMenu || this.showOnboarding || this.showScanPicker || this.showReminders ||
        this.showAppearance || this.showCategories || this.showRecentDeleted ||
        this.showSpaceEdit || this.showBoxEdit || this.showDeleteConfirm ||
        this.sortScope.length > 0 || this.moveBoxId.length > 0 ||
        this.cardMenuTarget !== null || this.textDetail !== null || this.helpTopicId.length > 0) {
      return false;
    }
    return true;
  }

  private smartGripFabOffsetX(): number {
    if (this.holdingHandSide !== 'right') {
      return 0;
    }
    return Math.max(0, this.rootWidth - 32 - 52);
  }

  private async finishVoiceListening(): Promise<void> {
    if (!this.voiceListening) {
      return;
    }
    this.voiceOverlayPhase = 'finishing';
    await VoiceSpeechService.stopListening();
  }

  private async onSmartGripVoiceFabClick(): Promise<void> {
    if (!FeatureGate.isEnabled(FeatureKeys.VOICE_COMMAND) ||
        this.privacyCovered || PrivacyLockPrefsService.isBackground()) {
      return;
    }
    if (this.voiceListening) {
      await this.finishVoiceListening();
      return;
    }
    this.closeNfcMenu();
    this.showScanPicker = false;
    this.showReminders = false;
    this.setAppearanceVisible(false);
    if (this.currentTab !== 2) {
      this.selectTab(2);
    }
    await this.startVoiceSearch();
  }

  private async startVoiceSearch(): Promise<void> {
    if (this.ctx === null || this.privacyCovered || PrivacyLockPrefsService.isBackground()) {
      return;
    }
    this.dismissActiveKeyboard();
    this.voiceErrorText = '';
    this.voiceNeedPermissionSetting = false;
    this.voiceOutcome = null;
    this.voiceLiveTranscript = '';
    if (!VoiceSpeechService.isAsrSupported()) {
      this.voiceErrorText = '当前设备不支持离线语音';
      return;
    }
    const hotwords: Array<string> = await VoiceCommandService.collectPublicHotwords(this.ctx);
    if (this.privacyCovered || PrivacyLockPrefsService.isBackground() || !this.pageVisible) {
      return;
    }
    const started: boolean = await VoiceSpeechService.startListening(this.ctx, {
      onPreparing: (): void => {
        this.voiceOverlayPhase = 'preparing';
        this.voiceLiveTranscript = '';
      },
      onReady: (): void => {
        this.voiceOverlayPhase = 'listening';
      },
      onPartial: (text: string): void => {
        this.voiceLiveTranscript = text;
        this.searchKeyword = text;
      },
      onFinal: (text: string): void => {
        this.voiceListening = false;
        this.voiceOverlayPhase = '';
        const trimmed: string = text.trim();
        this.voiceLiveTranscript = '';
        if (trimmed.length > 0) {
          this.searchKeyword = trimmed;
          this.runUnifiedSearchOrCommand(trimmed, true);
        } else {
          this.voiceErrorText = '未听清，请重试';
        }
      },
      onPermissionDenied: (message: string): void => {
        this.voiceListening = false;
        this.voiceOverlayPhase = '';
        this.voiceLiveTranscript = '';
        this.voiceErrorText = message;
        this.voiceNeedPermissionSetting = true;
      },
      onError: (message: string): void => {
        this.voiceListening = false;
        this.voiceOverlayPhase = '';
        this.voiceLiveTranscript = '';
        this.voiceErrorText = message;
        this.voiceNeedPermissionSetting = false;
      },
      onStateChange: (active: boolean): void => {
        this.voiceListening = active;
      }
    }, hotwords);
    if (!started) {
      this.voiceListening = false;
      this.voiceOverlayPhase = '';
    }
  }

  private async openVoicePermissionSetting(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const granted: boolean = await VoiceSpeechService.openMicrophonePermissionSetting(this.ctx);
    if (granted) {
      this.voiceErrorText = '';
      this.voiceNeedPermissionSetting = false;
      await this.startVoiceSearch();
    }
  }

  private async runUnifiedSearchOrCommand(textOverride?: string, fromVoice: boolean = false): Promise<void> {
    if (this.ctx === null || this.privacyCovered || PrivacyLockPrefsService.isBackground()) {
      return;
    }
    this.dismissActiveKeyboard();
    const text: string = (textOverride !== undefined ? textOverride : this.searchKeyword).trim();
    if (text.length === 0) {
      this.clearVoicePanelState();
      this.runSearch('');
      return;
    }
    if (this.voiceListening) {
      await VoiceSpeechService.cancelListening();
      this.voiceListening = false;
    }
    const seq: number = ++this.voiceEvalSeq;
    this.voiceEvaluating = true;
    this.voiceErrorText = '';
    this.voiceNeedPermissionSetting = false;
    this.voiceOutcome = null;
    try {
      const result: VoiceCommandEvaluation = await VoiceCommandService.evaluateText(this.ctx, text);
      if (seq !== this.voiceEvalSeq) {
        return;
      }
      if (result.parsed.intent === VoiceIntentKind.UNRECOGNIZED) {
        // 非自然口语指令自动转为搜索页关键词检索，做到“搜索与语音合一”
        this.voiceEvaluation = null;
        this.runSearch(text);
        return;
      }
      this.voiceEvaluation = result;
    } catch {
      if (seq !== this.voiceEvalSeq) {
        return;
      }
      this.voiceErrorText = '解析失败，已切换关键词搜索';
      this.voiceEvaluation = null;
      this.runSearch(text);
    } finally {
      if (seq === this.voiceEvalSeq) {
        this.voiceEvaluating = false;
      }
    }
  }

  private async consumePendingRoute(): Promise<void> {
    if (this.privacyCovered || !this.bootDone || PrivacyLockPrefsService.isBackground()) return;
    const quick = AppStorage.get<string>(StorageKeys.QUICK_ACTION) ?? '';
    if (quick) {
      if (!this.pageVisible) {
        this.getUIContext().getRouter().back({ url: 'pages/Index' });
        return;
      }
      const keyword = AppStorage.get<string>(StorageKeys.SEARCH_KEYWORD) ?? '';
      const rawAutoListen = AppStorage.get<boolean>(StorageKeys.VOICE_AUTO_LISTEN) === true;
      AppStorage.setOrCreate(StorageKeys.QUICK_ACTION, '');
      AppStorage.setOrCreate(StorageKeys.SEARCH_KEYWORD, '');
      AppStorage.setOrCreate<boolean>(StorageKeys.VOICE_AUTO_LISTEN, false);
      this.setAppearanceVisible(false);
      this.showReminders = false;
      if (quick === 'voice') {
        AppStorage.setOrCreate<number>(StorageKeys.PENDING_TAB, -1);
        this.selectTab(2);
        this.clearVoicePanelState();
        const allowAuto: boolean = this.ctx !== null
          ? VoicePrefsService.load(this.ctx).autoListenFromShortcut
          : true;
        if (rawAutoListen && allowAuto) {
          this.startVoiceSearch();
        }
        return;
      }
      if (quick === 'search') {
        this.searchKeyword = keyword;
        this.searchDirty = true;
        if (this.currentTab === 2) this.loadSearchData(keyword);
      }
    }
    const boxId: string = AppStorage.get<string>(StorageKeys.PENDING_BOX_ID) ?? '';
    const spaceId: string = AppStorage.get<string>(StorageKeys.PENDING_SPACE_ID) ?? '';
    const tab: number = AppStorage.get<number>(StorageKeys.PENDING_TAB) ?? -1;
    if (tab >= 0 || boxId.length > 0 || spaceId.length > 0) {
      this.showReminders = false;
    }
    if (tab >= 0) {
      AppStorage.setOrCreate<number>(StorageKeys.PENDING_TAB, -1);
      if (tab === 1) this.inventoryTab = 0;
      this.selectTab(tab);
    }
    if (quick === 'scan') {
      await this.onScanTap();
      return;
    }
    if (boxId.length === 0 && spaceId.length === 0) {
      return;
    }
    if (boxId.length > 0) {
      AppStorage.setOrCreate<string>(StorageKeys.PENDING_BOX_ID, '');
      if (this.ctx !== null) {
        const existing: BoxSummary | null = await SpotBoxRepository.getBox(this.ctx, boxId);
        if (existing === null) {
          let message: string = '目标不存在或已被删除';
          if (this.ctx !== null && await SpotBoxRepository.isTargetRecentlyDeleted(this.ctx, DeleteKinds.BOX, boxId)) {
            message = '目标不存在或已被删除，可在「备份 - 最近删除」中恢复后重新访问';
          }
          this.getUIContext().getPromptAction().showToast({ message: message });
          return;
        }
      }
      this.openBox(boxId);
      return;
    }
    if (spaceId.length > 0) {
      AppStorage.setOrCreate<string>(StorageKeys.PENDING_SPACE_ID, '');
      await this.focusSpaceById(spaceId);
    }
  }

  private async focusSpaceById(spaceId: string): Promise<void> {
    if (this.ctx !== null) {
      const existing: SpaceEntity | null = await SpotBoxRepository.getSpace(this.ctx, spaceId);
      if (existing === null) {
        let message: string = '目标不存在或已被删除';
        if (this.ctx !== null && await SpotBoxRepository.isTargetRecentlyDeleted(this.ctx, DeleteKinds.SPACE, spaceId)) {
          message = '目标不存在或已被删除，可在「备份 - 最近删除」中恢复后重新访问';
        }
        this.getUIContext().getPromptAction().showToast({ message: message });
        return;
      }
      await this.reloadAll();
    }
    if (!await this.allowSpace(spaceId)) return;
    this.closeNfcMenu();
    this.showScanPicker = false;
    this.showSpaceEdit = false;
    this.showBoxEdit = false;
    try {
      const routerInst = this.getUIContext().getRouter();
      const stackLen: number = Number.parseInt(routerInst.getLength(), 10);
      if (!Number.isNaN(stackLen) && stackLen > 1) {
        routerInst.back({ url: 'pages/Index' });
      }
    } catch (e) {
      // 已在首页或路由不可回退时忽略
    }
    if (this.currentTab !== 0) {
      this.selectTab(0);
    }
    // NFC/扫码定位收纳处时自动展开，直接展示所属收纳盒
    if (!this.isSpaceExpanded(spaceId)) {
      this.expandedSpaceIds = CollapseRules.expand(this.expandedSpaceIds, spaceId);
      this.setSpaceModelExpanded(spaceId, true);
      this.persistSpaceCollapseState();
    }
    if (Motion.reduced()) {
      this.focusedSpaceId = spaceId;
      return;
    }
    this.getUIContext().animateTo({ curve: Motion.indicatorCurve() }, () => {
      this.focusedSpaceId = spaceId;
    });
  }

  private clearFocusedSpace(): void {
    if (this.focusedSpaceId.length === 0) {
      return;
    }
    if (Motion.reduced()) {
      this.focusedSpaceId = '';
      return;
    }
    this.getUIContext().animateTo({ curve: Motion.indicatorCurve() }, () => {
      this.focusedSpaceId = '';
    });
  }

  // ———————————————— Dock 指示器（双层裁剪窗格 + 独立弹簧） ————————————————

  private dockSlotWidth(): number {
    if (this.dockPillWidthState > 0 && this.dockNavRects[0].width > 0) {
      let minWidth: number = this.dockNavRects[0].width;
      for (let i = 1; i < 4; i++) {
        if (this.dockNavRects[i].width > 0 && this.dockNavRects[i].width < minWidth) {
          minWidth = this.dockNavRects[i].width;
        }
      }
      return minWidth;
    }
    if (this.dockInnerWidth <= DOCK_CENTER_SLOT_W) {
      return 0;
    }
    return (this.dockInnerWidth - DOCK_CENTER_SLOT_W) / 4;
  }

  private dockPillWidth(): number {
    if (this.dockPillWidthState > 0) {
      return this.dockPillWidthState;
    }
    const slotW: number = this.dockSlotWidth();
    if (slotW <= 0) {
      return 0;
    }
    return DockAlignmentRules.pillWidthForSlot(slotW, Motion.dockMaxStretch());
  }

  private dockPaneWidth(): number {
    if (this.dockLeftPaneWidth > 0) {
      return this.dockLeftPaneWidth;
    }
    return this.dockSlotWidth() * 2;
  }

  private dockRightPaneWidthValue(): number {
    if (this.dockRightPaneWidth > 0) {
      return this.dockRightPaneWidth;
    }
    return this.dockPaneWidth();
  }

  private dockRightPaneXValue(): number {
    if (this.dockRightPaneX > 0) {
      return this.dockRightPaneX;
    }
    return this.dockPaneWidth() + DOCK_CENTER_SLOT_W;
  }

  private hasMeasuredDock(): boolean {
    return this.dockNavCenters.length === 4 && this.dockPillWidthState > 0;
  }

  /** 胶囊垂直位置：容器为 TopStart 左上角原点，顶部坐标 = 实测按钮垂直中心 - 胶囊高度/2 */
  private dockPillTopY(): number {
    const pillH: number = Motion.dockPillHeight();
    if (this.dockPillCenterY > 0) {
      return DockAlignmentRules.pillTop(this.dockPillCenterY, pillH);
    }
    return (66 - pillH) / 2;
  }

  /** 单个裁剪窗格内的胶囊局部 X：以实际测量按钮中心对齐；未测量时退回等分槽位估算 */
  private dockLocalPillX(index: number): number {
    const pillW: number = this.dockPillWidth();
    if (this.hasMeasuredDock() && index >= 0 && index < 4) {
      return DockAlignmentRules.localPillLeft(index, this.dockNavCenters[index],
        this.dockRightPaneXValue(), pillW);
    }
    const slotW: number = this.dockSlotWidth();
    const inset: number = Math.max(0, (slotW - pillW) / 2);
    return (index % 2) * slotW + inset;
  }

  private recordDockTrackArea(area: Area): void {
    const w: number = Number(area.width);
    const h: number = Number(area.height);
    const gx: number = Number(area.globalPosition.x);
    const gy: number = Number(area.globalPosition.y);
    if (Number.isNaN(w) || Number.isNaN(h) || w <= 0 || h <= 0) {
      return;
    }
    const next: CardRect = {
      x: Number.isNaN(gx) ? 0 : gx,
      y: Number.isNaN(gy) ? 0 : gy,
      width: w,
      height: h
    };
    const changed: boolean = Math.abs(next.x - this.dockTrackRect.x) > 0.5 ||
      Math.abs(next.y - this.dockTrackRect.y) > 0.5 ||
      Math.abs(next.width - this.dockTrackRect.width) > 0.5 ||
      Math.abs(next.height - this.dockTrackRect.height) > 0.5;
    this.dockTrackRect = next;
    if (Math.abs(w - this.dockInnerWidth) > 0.5) {
      this.dockInnerWidth = w;
    }
    if (changed) {
      this.applyDockMetrics();
    }
  }

  private recordDockNavArea(index: number, area: Area): void {
    if (index < 0 || index >= 4) {
      return;
    }
    const w: number = Number(area.width);
    const h: number = Number(area.height);
    const gx: number = Number(area.globalPosition.x);
    const gy: number = Number(area.globalPosition.y);
    if (Number.isNaN(w) || Number.isNaN(h) || w <= 0 || h <= 0) {
      return;
    }
    this.dockNavRects[index] = {
      x: Number.isNaN(gx) ? 0 : gx,
      y: Number.isNaN(gy) ? 0 : gy,
      width: w,
      height: h
    };
    this.applyDockMetrics();
  }

  private recordDockCenterArea(area: Area): void {
    const w: number = Number(area.width);
    const h: number = Number(area.height);
    const gx: number = Number(area.globalPosition.x);
    const gy: number = Number(area.globalPosition.y);
    if (Number.isNaN(w) || Number.isNaN(h) || w <= 0 || h <= 0) {
      return;
    }
    this.dockCenterRect = {
      x: Number.isNaN(gx) ? 0 : gx,
      y: Number.isNaN(gy) ? 0 : gy,
      width: w,
      height: h
    };
    this.applyDockMetrics();
  }

  /** 基于轨道与 4 个按钮实际测量结果统一更新胶囊中心、窗格宽度与垂直中心；窗口尺寸变化后自动重算 */
  private applyDockMetrics(): void {
    if (this.dockTrackRect.width <= 0 || this.dockTrackRect.height <= 0) {
      return;
    }
    let minWidth: number = 0;
    let sumCenterY: number = 0;
    const centers: Array<number> = [];
    for (let i = 0; i < 4; i++) {
      const rect: CardRect = this.dockNavRects[i];
      if (rect.width <= 0 || rect.height <= 0) {
        return;
      }
      const localX: number = rect.x - this.dockTrackRect.x;
      const localY: number = rect.y - this.dockTrackRect.y;
      centers.push(DockAlignmentRules.centerX({ x: localX, y: localY, width: rect.width, height: rect.height }));
      sumCenterY += DockAlignmentRules.centerY({ x: localX, y: localY, width: rect.width, height: rect.height });
      if (minWidth <= 0 || rect.width < minWidth) {
        minWidth = rect.width;
      }
    }
    const centerY: number = sumCenterY / 4;
    let centerSlotX: number = this.dockTrackRect.width / 2 - DOCK_CENTER_SLOT_W / 2;
    let centerSlotW: number = DOCK_CENTER_SLOT_W;
    if (this.dockCenterRect.width > 0 && this.dockCenterRect.height > 0) {
      centerSlotX = this.dockCenterRect.x - this.dockTrackRect.x;
      centerSlotW = this.dockCenterRect.width;
    }
    const rightPaneX: number = Math.max(0, centerSlotX + centerSlotW);
    const leftPaneW: number = Math.max(0, centerSlotX);
    const rightPaneW: number = Math.max(0, this.dockTrackRect.width - rightPaneX);
    const pillW: number = DockAlignmentRules.pillWidthForSlot(minWidth, Motion.dockMaxStretch());
    if (pillW <= 0) {
      return;
    }
    let changed: boolean = Math.abs(centerY - this.dockPillCenterY) > 0.5 ||
      Math.abs(pillW - this.dockPillWidthState) > 0.5 ||
      Math.abs(leftPaneW - this.dockLeftPaneWidth) > 0.5 ||
      Math.abs(rightPaneW - this.dockRightPaneWidth) > 0.5 ||
      Math.abs(rightPaneX - this.dockRightPaneX) > 0.5 ||
      this.dockNavCenters.length !== 4;
    if (!changed) {
      for (let i = 0; i < 4; i++) {
        if (Math.abs(centers[i] - this.dockNavCenters[i]) > 0.5) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) {
      return;
    }
    this.dockNavCenters = centers;
    this.dockPillCenterY = centerY;
    this.dockPillWidthState = pillW;
    this.dockLeftPaneWidth = leftPaneW;
    this.dockRightPaneWidth = rightPaneW;
    this.dockRightPaneX = rightPaneX;
    this.syncDockIndicator(false, this.currentTab, this.currentTab);
    this.scheduleDockRenderAlignmentCheck();
  }

  /**
   * 实际渲染位置校验：在布局完成后读取胶囊与对应按钮的渲染矩形，
   * 确认中心偏差不超过 1vp；仅用于诊断日志，轻微首帧误差不打断动画。
   */
  private scheduleDockRenderAlignmentCheck(): void {
    if (this.dockAlignmentCheckTimer >= 0) {
      clearTimeout(this.dockAlignmentCheckTimer);
      this.dockAlignmentCheckTimer = -1;
    }
    this.dockAlignmentCheckTimer = setTimeout(() => {
      this.dockAlignmentCheckTimer = -1;
      if (!this.pageVisible || this.currentTab < 0 || this.currentTab > 3) {
        return;
      }
      try {
        const ui = this.getUIContext();
        const pillId: string = this.currentTab <= 1 ? 'dock_pill_left' : 'dock_pill_right';
        const pillInfo = ui.getComponentUtils().getRectangleById(pillId);
        const navInfo = ui.getComponentUtils().getRectangleById(`dock_nav_${this.currentTab}`);
        const pillCenterX: number = ui.px2vp(pillInfo.windowOffset.x) + ui.px2vp(pillInfo.size.width) / 2;
        const pillCenterY: number = ui.px2vp(pillInfo.windowOffset.y) + ui.px2vp(pillInfo.size.height) / 2;
        const navCenterX: number = ui.px2vp(navInfo.windowOffset.x) + ui.px2vp(navInfo.size.width) / 2;
        const navCenterY: number = ui.px2vp(navInfo.windowOffset.y) + ui.px2vp(navInfo.size.height) / 2;
        if (!DockAlignmentRules.withinAlignmentTolerance(navCenterX, navCenterY,
          pillCenterX, pillCenterY, Motion.dockAlignmentTolerance())) {
          console.warn(`Dock pill alignment drift: dx=${(pillCenterX - navCenterX).toFixed(2)} ` +
            `dy=${(pillCenterY - navCenterY).toFixed(2)}`);
        }
      } catch (err) {
        // 首次布局或组件尚未挂载时忽略诊断
      }
    }, 32);
  }

  /**
   * Dock 指示器同步（左右窗格独立胶囊状态）：
   * - 左侧窗格（Tab 0/1）与右侧窗格（Tab 2/3）分别维护位置/横向缩放/透明度，
   *   任何一侧的拉伸或回收都不会影响另一侧，避免未选中区域边缘残影；
   * - 同侧切换：胶囊在当前窗格内连续弹簧滑动并短暂拉伸后回落；
   * - 跨中央 NFC 切换：原胶囊原地收缩淡出，目标窗格胶囊从当前状态自然出现并拉伸；
   * - 快速连续切换：所有状态均从当前视觉值继续动画，旧回落定时器按令牌失效。
   */
  private syncDockIndicator(animated: boolean, fromTab: number, toTab: number): void {
    const slotW: number = this.dockSlotWidth();
    const targetSidebarY: number = toTab * SIDEBAR_ITEM_STRIDE;
    const seq: number = ++this.tabMotionSeq;
    if (this.dockStretchTimer >= 0) {
      clearTimeout(this.dockStretchTimer);
      this.dockStretchTimer = -1;
    }
    if (slotW <= 0) {
      this.sidebarIndicatorY = targetSidebarY;
      return;
    }
    const localX: number = this.dockLocalPillX(toTab);
    const toLeft: boolean = toTab <= 1;
    const hiddenScale: number = Motion.dockHiddenScale();
    const ui = this.getUIContext();
    if (!animated || Motion.reduced()) {
      // 减弱动效 / 窗口尺寸变化：立即校准（0ms 动画同时中断仍在进行的旧弹簧）
      ui.animateTo({ duration: 0 }, () => {
        this.sidebarIndicatorY = targetSidebarY;
        if (toLeft) {
          this.dockLeftPillX = localX;
          this.dockLeftPillScaleX = 1.0;
          this.dockLeftPillOpacity = 1.0;
          this.dockRightPillX = this.dockLocalPillX(2);
          this.dockRightPillScaleX = hiddenScale;
          this.dockRightPillOpacity = 0.0;
        } else {
          this.dockRightPillX = localX;
          this.dockRightPillScaleX = 1.0;
          this.dockRightPillOpacity = 1.0;
          this.dockLeftPillX = this.dockLocalPillX(0);
          this.dockLeftPillScaleX = hiddenScale;
          this.dockLeftPillOpacity = 0.0;
        }
      });
      return;
    }
    const fromLeft: boolean = fromTab <= 1;
    const crossing: boolean = fromLeft !== toLeft;
    const stretch: number = Motion.dockStretch(Math.abs(toTab - fromTab));
    ui.animateTo({ curve: Motion.dockPillMoveCurve() }, () => {
      this.sidebarIndicatorY = targetSidebarY;
      if (crossing) {
        if (toLeft) {
          // 右 → 左：右侧胶囊原地收缩淡出；左侧胶囊到目标槽位自然出现并拉伸
          this.dockRightPillScaleX = hiddenScale;
          this.dockRightPillOpacity = 0.0;
          this.dockLeftPillX = localX;
          this.dockLeftPillScaleX = stretch;
          this.dockLeftPillOpacity = 1.0;
        } else {
          // 左 → 右：左侧胶囊原地收缩淡出；右侧胶囊到目标槽位自然出现并拉伸
          this.dockLeftPillScaleX = hiddenScale;
          this.dockLeftPillOpacity = 0.0;
          this.dockRightPillX = localX;
          this.dockRightPillScaleX = stretch;
          this.dockRightPillOpacity = 1.0;
        }
      } else if (toLeft) {
        // 同侧：仅左侧胶囊连续滑动，右侧保持隐藏
        this.dockRightPillScaleX = hiddenScale;
        this.dockRightPillOpacity = 0.0;
        this.dockLeftPillX = localX;
        this.dockLeftPillScaleX = stretch;
        this.dockLeftPillOpacity = 1.0;
      } else {
        this.dockLeftPillScaleX = hiddenScale;
        this.dockLeftPillOpacity = 0.0;
        this.dockRightPillX = localX;
        this.dockRightPillScaleX = stretch;
        this.dockRightPillOpacity = 1.0;
      }
    });
    this.dockStretchTimer = setTimeout(() => {
      this.dockStretchTimer = -1;
      if (seq !== this.tabMotionSeq) {
        // 过期回调：期间已切换 Tab 或发生窗口尺寸变化
        return;
      }
      ui.animateTo({ curve: Motion.dockPillStretchCurve() }, () => {
        if (toLeft) {
          this.dockLeftPillScaleX = 1.0;
        } else {
          this.dockRightPillScaleX = 1.0;
        }
      });
    }, Motion.DOCK_STRETCH_HOLD_MS);
  }

  /**
   * 首页 Tab 内容切换转场：新内容按方向自 ±Motion.TAB_OFFSET_X(14vp) 轻移淡入（220ms），
   * 旧内容快速淡出（160ms）；内容切换与 Dock 指示器弹簧完全分离，避免所有动画同时结束产生机械感。
   * 通过 TransitionEffect 交给 ArkUI 原生转场引擎，连续快速切换可自然接管，不会残留旧页或卡住点击。
   * 低性能设备：旧内容不保留退出动画（立即卸载），仅新内容做轻量淡入，减少新旧页面同时渲染。
   */
  private tabTransition(): TransitionEffect {
    if (Motion.reduced()) {
      return TransitionEffect.IDENTITY;
    }
    if (Motion.lite()) {
      const enterLite: TransitionEffect = TransitionEffect.opacity(0)
        .animation({ duration: Motion.d(Motion.TAB_ENTER_MS), curve: Curve.FastOutSlowIn });
      return TransitionEffect.asymmetric(enterLite, TransitionEffect.IDENTITY);
    }
    const enter: TransitionEffect = TransitionEffect.opacity(0)
      .combine(TransitionEffect.translate({ x: this.tabDirection * Motion.TAB_OFFSET_X }))
      .animation({ duration: Motion.d(Motion.TAB_ENTER_MS), curve: Curve.FastOutSlowIn });
    const exit: TransitionEffect = TransitionEffect.opacity(0)
      .animation({ duration: Motion.d(Motion.TAB_EXIT_MS), curve: Curve.FastOutSlowIn });
    return TransitionEffect.asymmetric(enter, exit);
  }

  private selectTab(index: number): void {
    if (index === this.currentTab) {
      if (index === 0 && this.focusedSpaceId.length > 0) {
        this.clearFocusedSpace();
      }
      return;
    }
    const prev: number = this.currentTab;
    // 离开临期/搜索页或页面隐藏时使在途过期请求失效；进行中的请求保持脏标记，返回时自动重载
    if (prev === 1 && index !== 1) {
      this.expiryGuard.invalidate();
    }
    if (prev === 2 && index !== 2) {
      this.searchGuard.invalidate();
    }
    const dir: number = index > prev ? 1 : -1;
    // 先写入方向，再切换 currentTab，使新内容分支按本次方向构建入场转场（内容立即切换，220ms 淡入位移）
    this.tabDirection = dir;
    this.currentTab = index;
    // 指示器使用独立弹簧节奏与拉伸回落，不复位也不与内容转场共用时钟
    this.syncDockIndicator(true, prev, index);
    // 进入临期/搜索页时检查本地自然日；跨午夜一次性刷新首页统计、Dock 角标与当前列表
    if (this.bootDone && this.dayRolledOver() && index !== 3) {
      this.expiryDirty = true;
      this.searchDirty = true;
      this.reloadAll();
      return;
    }
    // 按需懒加载：只在首次进入或数据版本/自然日变化时查询，不再每次切 Tab 全量 reload
    this.ensureTabData(index);
  }

  private handleKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down || this.showSplash) {
      return;
    }
    if (this.helpTopicId.length > 0) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        HelpCenter.close();
      }
      return;
    }
    if (this.isVoiceOverlayActive()) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.stopVoiceRuntime();
      }
      return;
    }
    if (this.showReminders) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.closeReminders();
      }
      return;
    }
    if (this.cardMenuOpen || this.cardMenuTarget !== null) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && this.cardMenuOpen) {
        this.cardMenuOpen = false;
      }
      return;
    }
    if (this.sortScope.length > 0) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.sortBusy) {
        this.cancelSort();
      }
      return;
    }
    if (this.moveBoxId.length > 0) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.moveBoxBusy) {
        this.cancelMoveBox();
      }
      return;
    }
    if (this.textDetail !== null) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.textDetail = null;
      }
      return;
    }
    if (this.showOnboarding) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.closeOnboarding(true);
      }
      return;
    }
    if (this.showDeleteConfirm) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.deleteBusy) {
        this.cancelDeleteConfirm();
      }
      return;
    }
    if (this.purgeTarget !== null) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.purgeBusy) {
        this.purgeTarget = null;
        this.purgeError = '';
      }
      return;
    }
    if (this.showCategories) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) this.showCategories = false;
      return;
    }
    if (this.showAppearance) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.closeAppearanceLayer();
      }
      return;
    }
    if (this.showRecentDeleted) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && this.recentBusyId.length === 0) {
        this.showRecentDeleted = false;
      }
      return;
    }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      if (this.showNfcMenu) {
        this.closeNfcMenu();
      } else if (this.showSpaceEdit) {
        this.showSpaceEdit = false;
      } else if (this.showBoxEdit) {
        this.showBoxEdit = false;
      } else if (this.showScanPicker) {
        this.showScanPicker = false;
      } else if (this.focusedSpaceId.length > 0) {
        this.clearFocusedSpace();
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
    if (!hasCtrl) {
      return;
    }
    if (event.keyCode === KeyCode.KEYCODE_1) {
      this.selectTab(0);
    } else if (event.keyCode === KeyCode.KEYCODE_2) {
      this.selectTab(1);
    } else if (event.keyCode === KeyCode.KEYCODE_3 || event.keyCode === KeyCode.KEYCODE_K ||
      event.keyCode === KeyCode.KEYCODE_F) {
      this.selectTab(2);
    } else if (event.keyCode === KeyCode.KEYCODE_4) {
      this.selectTab(3);
    } else if (event.keyCode === KeyCode.KEYCODE_N) {
      this.openCreateSpace();
    } else if (event.keyCode === KeyCode.KEYCODE_T) {
      this.toggleNfcMenu();
    } else if (event.keyCode === KeyCode.KEYCODE_J) {
      this.onSmartGripVoiceFabClick();
    }
  }

  private async openBox(boxId: string, preview?: BoxSummary): Promise<void> {
    const params: RouteParams = { boxId: boxId };
    // 带入当前已有摘要：详情页首帧即可绘制完整头部，避免转场中途异步回填触发整页重建停顿
    const boxPreview: BoxSummary | null = preview !== undefined ? preview : this.findBoxSummary(boxId);
    if (!boxPreview || !await this.allowSpace(boxPreview.spaceId, boxPreview)) return;
    AppStorage.setOrCreate('privateRoute', boxPreview.isLocked === 1 ||
      this.findSpacePreview(boxPreview.spaceId)?.isLocked === 1);
    if (boxPreview !== null) {
      params.boxPreview = boxPreview;
      const spacePreview: SpaceWithBoxes | null = this.findSpacePreview(boxPreview.spaceId);
      if (spacePreview !== null) {
        params.spacePreview = spacePreview;
      }
    }
    const options: router.RouterOptions = { url: 'pages/BoxDetailPage', params: params };
    this.getUIContext().getRouter().pushUrl(options, router.RouterMode.Single).catch((err: BusinessError) => {
      this.getUIContext().getPromptAction().showToast({ message: `打开失败：${err.message}` });
    });
  }

  /**
   * 路由跳转前统一校验目标收纳盒仍存在；若已被删除（含随空间级联删除）给出最近删除恢复引导。
   */
  private async openBoxChecked(boxId: string): Promise<void> {
    if (this.ctx !== null) {
      const existing: BoxSummary | null = await SpotBoxRepository.getBox(this.ctx, boxId);
      if (existing === null) {
        let message: string = '目标不存在或已被删除';
        if (await SpotBoxRepository.isTargetRecentlyDeleted(this.ctx, DeleteKinds.BOX, boxId)) {
          message = '目标不存在或已被删除，可在「备份 - 最近删除」中恢复后重新访问';
        }
        this.getUIContext().getPromptAction().showToast({ message: message });
        return;
      }
      this.openBox(boxId, existing);
      return;
    }
    this.openBox(boxId);
  }

  private openTagStudio(targetType: TagTargetType, targetId: string, tagMode: number): void {
    const target = targetType === TagTargetType.BOX ? this.findBoxSummary(targetId) : null;
    const parent = this.findSpacePreview(target?.spaceId ?? targetId);
    if (!parent || parent.isLocked === 1 || target?.isLocked === 1) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '私密内容不支持生成分享标签' });
      } catch {
        console.warn('标签提示暂不可用');
      }
      return;
    }
    const params: RouteParams = targetType === TagTargetType.SPACE
      ? { spaceId: targetId, targetType: TagTargetType.SPACE, tagMode: tagMode }
      : { boxId: targetId, targetType: TagTargetType.BOX, tagMode: tagMode };
    // 带入目标预览，避免转场中途异步加载提交状态导致停顿
    if (targetType === TagTargetType.SPACE) {
      const spacePreview: SpaceWithBoxes | null = this.findSpacePreview(targetId);
      if (spacePreview !== null) {
        params.spacePreview = spacePreview;
      }
    } else {
      const boxPreview: BoxSummary | null = this.findBoxSummary(targetId);
      if (boxPreview !== null) {
        params.boxPreview = boxPreview;
        const spacePreview: SpaceWithBoxes | null = this.findSpacePreview(boxPreview.spaceId);
        if (spacePreview !== null) {
          params.spacePreview = spacePreview;
        }
      }
    }
    const options: router.RouterOptions = { url: 'pages/TagStudioPage', params: params };
    this.getUIContext().getRouter().pushUrl(options).catch((err: BusinessError) => {
      this.getUIContext().getPromptAction().showToast({ message: `打开失败：${err.message}` });
    });
  }

  private openLabelBatch(): void {
    this.getUIContext().getRouter().pushUrl({ url: 'pages/LabelBatchPage' }).catch(() => {
      this.getUIContext().getPromptAction().showToast({ message: '无法打开 A4 拼版' });
    });
  }

  private openNfcBatch(): void {
    this.getUIContext().getRouter().pushUrl({ url: 'pages/NfcBatchPage' }).catch(() => {
      this.getUIContext().getPromptAction().showToast({ message: '无法打开 NFC 批量连写' });
    });
  }

  private stickerUri(rel: string): string {
    if (rel.length === 0) {
      return '';
    }
    return `file://${this.filesDir}/${rel}`;
  }

  private alertBadgeCount(): number {
    return this.expiredList.length + this.soonList.length;
  }

  private boundSpaceNfcCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].nfcBoundAt > 0) {
        count++;
      }
    }
    return count;
  }

  private boundBoxNfcCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.allBoxes.length; i++) {
      if (this.allBoxes[i].nfcBoundAt > 0) {
        count++;
      }
    }
    return count;
  }

  private totalBoundNfcCount(): number {
    return this.boundSpaceNfcCount() + this.boundBoxNfcCount();
  }

  private async onScanTap(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const outcome: ScanBoxOutcome = await QrLabelService.scanBoxId(this.ctx);
    if (outcome.status === ScanOutcomeStatus.SUCCESS) {
      if (outcome.targetType === TagTargetType.SPACE && outcome.spaceId.length > 0) {
        await this.focusSpaceById(outcome.spaceId);
      } else if (outcome.boxId.length > 0) {
        await this.openBoxChecked(outcome.boxId);
      }
    } else if (outcome.status === ScanOutcomeStatus.CANCELLED) {
      return;
    } else if (outcome.status === ScanOutcomeStatus.INVALID_CODE) {
      this.getUIContext().getPromptAction().showToast({ message: outcome.message });
    } else {
      this.showScanPicker = true;
    }
  }

  private openCreateSpace(): void {
    this.editingSpaceId = '';
    this.editSpaceName = '';
    this.editSpaceIcon = 'home';
    this.editSpaceColor = this.colors().PRIMARY;
    this.showSpaceEdit = true;
  }

  private async openEditSpace(space: SpaceWithBoxes): Promise<void> {
    if (!await this.allowSpace(space.id)) return;
    this.editingSpaceId = space.id;
    this.editSpaceName = space.name;
    this.editSpaceIcon = space.iconKey ?? 'home';
    this.editSpaceColor = space.accentColor;
    this.showSpaceEdit = true;
  }

  private async commitSpace(name: string, color: string, icon: string, locked: boolean): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const now: number = Date.now();
    if (this.editingSpaceId.length === 0) {
      const entity: SpaceEntity = {
        isLocked: locked ? 1 : 0, id: IdUtil.uuid(), name: name, iconKey: icon, accentColor: color,
        sortOrder: this.spaces.length, nfcUid: '', nfcBoundAt: 0, createdAt: now, updatedAt: now
      };
      await SpotBoxRepository.insertSpace(this.ctx, entity);
    } else {
      const current: SpaceEntity | null = await SpotBoxRepository.getSpace(this.ctx, this.editingSpaceId);
      if (current !== null) {
        current.isLocked = locked ? 1 : 0;
        current.name = name;
        current.iconKey = icon;
        current.accentColor = color;
        current.updatedAt = now;
        await SpotBoxRepository.updateSpace(this.ctx, current);
      }
    }
    this.showSpaceEdit = false;
    this.searchGuard.invalidate();
    this.searchChoices = [];
    this.searchHits = [];
    this.searchDirty = true;
    ExpirySyncCoordinator.syncAll(this.ctx);
    PrivacyLockPrefsService.forget('space:' + this.editingSpaceId);
    this.clearPublicLists();
    DataChangeSignal.markSpaceSaved();
    await this.reloadAll();
    this.getUIContext().getPromptAction().showToast({ message: '收纳处已保存' });
  }

  // ---- P0-2 删除确认 / 撤销 / 最近删除 ----

  private async refreshDeletedRecords(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const ver: number = DataChangeSignal.deletedVersion();
    try {
      const next: DeletedRecordEntity[] = await SpotBoxRepository.listDeletedRecords(this.ctx);
      this.lastDeletedVer = ver;
      if (this.showRecentDeleted && !Motion.reduced()) {
        // 最近删除弹层打开时，记录的新增/移除在动画闭包内完成，列表平滑补位
        this.getUIContext().animateTo({
          duration: Motion.d(Motion.EXPAND_MS),
          curve: Curve.FastOutSlowIn
        }, () => {
          this.deletedRecords = next;
        });
      } else {
        this.deletedRecords = next;
      }
    } catch (err) {
      // 读取失败时保留已有列表，不阻塞主流程
    }
  }

  private async requestDeleteSpace(): Promise<void> {
    if (this.ctx === null || this.editingSpaceId.length === 0) {
      return;
    }
    const preview: DeletePreview | null = await SpotBoxRepository.getSpaceDeletePreview(this.ctx, this.editingSpaceId);
    if (preview === null) {
      this.showSpaceEdit = false;
      await this.reloadAll();
      this.getUIContext().getPromptAction().showToast({ message: '目标不存在或已被删除' });
      return;
    }
    this.deletePreview = preview;
    this.deleteError = '';
    this.showDeleteConfirm = true;
  }

  private async requestDeleteBox(): Promise<void> {
    if (this.ctx === null || this.editingBoxId.length === 0) {
      return;
    }
    const preview: DeletePreview | null = await SpotBoxRepository.getBoxDeletePreview(this.ctx, this.editingBoxId);
    if (preview === null) {
      this.showBoxEdit = false;
      await this.reloadAll();
      this.getUIContext().getPromptAction().showToast({ message: '目标不存在或已被删除' });
      return;
    }
    this.deletePreview = preview;
    this.deleteError = '';
    this.showDeleteConfirm = true;
  }

  private async refreshDeletePreview(kind: string, targetId: string): Promise<DeletePreview | null> {
    if (this.ctx === null) {
      return null;
    }
    if (kind === DeleteKinds.SPACE) {
      return SpotBoxRepository.getSpaceDeletePreview(this.ctx, targetId);
    }
    if (kind === DeleteKinds.BOX) {
      return SpotBoxRepository.getBoxDeletePreview(this.ctx, targetId);
    }
    return SpotBoxRepository.getItemDeletePreview(this.ctx, targetId);
  }

  private cancelDeleteConfirm(): void {
    if (this.deleteBusy) {
      return;
    }
    this.showDeleteConfirm = false;
    this.deletePreview = null;
    this.deleteError = '';
  }

  private async confirmDelete(): Promise<void> {
    if (this.ctx === null || this.deletePreview === null || this.deleteBusy) {
      return;
    }
    this.deleteBusy = true;
    this.deleteError = '';
    const kind: string = this.deletePreview.kind;
    const targetId: string = this.deletePreview.targetId;
    try {
      // 确认期间目标可能被修改、移动或删除：重新读取并校验影响范围，保证确认对象与实际删除目标一致
      const fresh: DeletePreview | null = await this.refreshDeletePreview(kind, targetId);
      if (fresh === null) {
        this.showDeleteConfirm = false;
        this.deletePreview = null;
        this.showSpaceEdit = false;
        this.showBoxEdit = false;
        await this.reloadAll();
        this.getUIContext().getPromptAction().showToast({ message: '目标已不存在或已被删除，未执行任何操作' });
        return;
      }
      if (fresh.signature !== this.deletePreview.signature) {
        this.deletePreview = fresh;
        this.deleteError = '确认期间数据已发生变化，已更新影响范围，请核对后再次确认';
        return;
      }
      // 把确认时的签名传入仓储层，在正式删除事务内重新读取实体并原子比对
      const expectedSignature: string = this.deletePreview.signature;
      let attempt: DeleteAttemptResult;
      if (kind === DeleteKinds.SPACE) {
        attempt = await SpotBoxRepository.deleteSpaceCascade(this.ctx, targetId, expectedSignature);
      } else if (kind === DeleteKinds.BOX) {
        attempt = await SpotBoxRepository.deleteBoxCascade(this.ctx, targetId, expectedSignature);
      } else {
        return;
      }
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
          this.showSpaceEdit = false;
          this.showBoxEdit = false;
          await this.reloadAll();
          await this.refreshDeletedRecords();
          this.getUIContext().getPromptAction().showToast({ message: attempt.message });
          return;
        }
        this.deleteError = attempt.message;
        return;
      }
      const record: DeletedRecordEntity | null = attempt.record;
      if (record === null) {
        this.deleteError = '删除失败：未生成删除记录';
        return;
      }
      if (kind === DeleteKinds.SPACE) {
        if (this.focusedSpaceId === targetId) {
          this.focusedSpaceId = '';
        }
        this.showSpaceEdit = false;
        DataChangeSignal.markSpaceDeleted();
      } else if (kind === DeleteKinds.BOX) {
        this.showBoxEdit = false;
        DataChangeSignal.markBoxDeleted();
      }
      this.showDeleteConfirm = false;
      this.deletePreview = null;
      await this.reloadAll();
      await this.refreshDeletedRecords();
      ExpirySyncCoordinator.syncAll(this.ctx);
      this.showUndo(record);
    } catch (err) {
      this.deleteError = `删除失败：${this.errorMessage(err)}`;
    } finally {
      this.deleteBusy = false;
    }
  }

  private showUndo(record: DeletedRecordEntity): void {
    AppStorage.setOrCreate<string>('pendingUndoRecordId', record.id);
    AppStorage.setOrCreate<string>('pendingUndoMessage', `已删除「${record.targetName}」`);
    this.restartUndoTimer();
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
   * 仅关闭属于 expectedRecordId 的当前提示条；如果期间已产生新的撤销记录则绝不清除。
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
        // 恢复成功：不受 undoBusy 限制立即关闭当前提示条并清理计时器与 AppStorage
        this.clearUndoFor(targetRecordId);
      } else if (this.undoRecordId === targetRecordId) {
        // 失败：保留提示条与重试能力
        this.restartUndoTimer();
      }
      if (outcome.success) {
        DataChangeSignal.markDeletedChanged();
      }
      await this.reloadAll();
      await this.refreshDeletedRecords();
      if (outcome.success) {
        ExpirySyncCoordinator.syncAll(this.ctx);
      }
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: `撤销失败：${this.errorMessage(err)}` });
      if (this.undoRecordId === targetRecordId) {
        this.restartUndoTimer();
      }
    } finally {
      this.undoBusy = false;
    }
  }

  private undoBottomOffset(): number {
    if (this.isWide) {
      return Math.max(24, this.safeBottomVp + 16);
    }
    return Math.max(96, this.safeBottomVp + 88);
  }

  private async openRecentDeleted(): Promise<void> {
    await this.refreshDeletedRecords();
    this.showRecentDeleted = true;
  }

  private setAppearanceVisible(visible: boolean): void {
    if (this.showAppearance === visible) return;
    this.getUIContext().animateTo(Motion.sheetAnimation(visible), () => {
      if (visible) this.showAppearanceBinding = false;
      this.showAppearance = visible;
    });
  }

  private closeAppearanceLayer(): void {
    if (this.showAppearanceBinding) {
      this.getUIContext().animateTo(Motion.sheetAnimation(false), () => {
        this.showAppearanceBinding = false;
      });
    } else {
      this.setAppearanceVisible(false);
    }
  }

  private closeRecentDeleted(): void {
    if (this.recentBusyId.length > 0) {
      return;
    }
    this.showRecentDeleted = false;
  }

  private async restoreFromDeleted(recordId: string): Promise<void> {
    if (this.ctx === null || this.recentBusyId.length > 0) {
      return;
    }
    this.recentBusyId = recordId;
    try {
      const outcome = await SpotBoxRepository.restoreDeletedRecord(this.ctx, recordId);
      this.getUIContext().getPromptAction().showToast({ message: outcome.message });
      if (outcome.success) {
        this.clearUndoFor(recordId);
        DataChangeSignal.markDeletedChanged();
      }
      await this.refreshDeletedRecords();
      if (outcome.success) {
        await this.reloadAll();
        ExpirySyncCoordinator.syncAll(this.ctx);
      }
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: `恢复失败：${this.errorMessage(err)}` });
    } finally {
      this.recentBusyId = '';
    }
  }

  private askPermanentDelete(recordId: string): void {
    for (let i = 0; i < this.deletedRecords.length; i++) {
      if (this.deletedRecords[i].id === recordId) {
        this.purgeTarget = this.deletedRecords[i];
        this.purgeError = '';
        return;
      }
    }
  }

  private cancelPermanentDelete(): void {
    if (this.purgeBusy) {
      return;
    }
    this.purgeTarget = null;
    this.purgeError = '';
  }

  private async confirmPermanentDelete(): Promise<void> {
    if (this.ctx === null || this.purgeTarget === null || this.purgeBusy) {
      return;
    }
    this.purgeBusy = true;
    this.purgeError = '';
    const targetRecordId: string = this.purgeTarget.id;
    try {
      const outcome = await SpotBoxRepository.permanentlyDeleteRecord(this.ctx, targetRecordId);
      if (!outcome.success && outcome.blocked) {
        // 阻止永久删除：保留确认弹窗并展示受影响的子级记录与处理方式
        this.purgeError = outcome.message;
        this.getUIContext().getPromptAction().showToast({ message: outcome.message });
        await this.refreshDeletedRecords();
        return;
      }
      this.getUIContext().getPromptAction().showToast({ message: outcome.message });
      this.purgeTarget = null;
      if (this.undoRecordId === targetRecordId) {
        this.clearUndoFor(targetRecordId);
      }
      DataChangeSignal.markDeletedChanged();
      await this.refreshDeletedRecords();
    } catch (err) {
      this.purgeError = `永久删除失败：${this.errorMessage(err)}`;
    } finally {
      this.purgeBusy = false;
    }
  }

  private async openCreateBox(spaceId: string): Promise<void> {
    if (!await this.allowSpace(spaceId)) return;
    this.editingBoxId = '';
    this.editingBoxSpaceId = spaceId;
    this.editBoxName = '';
    this.editBoxCode = '';
    this.editBoxLocation = '';
    this.editBoxIcon = 'box';
    this.editBoxColor = this.colors().PRIMARY;
    this.showBoxEdit = true;
  }

  private async openEditBox(box: BoxSummary): Promise<void> {
    if (!await this.allowSpace(box.spaceId, box)) return;
    this.editingBoxId = box.id;
    this.editingBoxSpaceId = box.spaceId;
    this.editBoxName = box.name;
    this.editBoxCode = box.codeLabel;
    this.editBoxLocation = box.locationNote;
    this.editBoxIcon = box.iconKey ?? 'box';
    this.editBoxColor = box.colorTag;
    this.showBoxEdit = true;
  }

  private async commitBox(name: string, code: string, location: string, color: string, icon: string, locked: boolean): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const now: number = Date.now();
    if (this.editingBoxId.length === 0) {
      const entity: BoxEntity = {
        isLocked: locked ? 1 : 0, id: IdUtil.uuid(), spaceId: this.editingBoxSpaceId, name: name,
        codeLabel: code.length > 0 ? code : 'B-01', iconKey: icon, colorTag: color, locationNote: location,
        nfcUid: '', nfcBoundAt: 0, sortOrder: 0, createdAt: now, updatedAt: now
      };
      await SpotBoxRepository.insertBox(this.ctx, entity);
    } else {
      const current: BoxSummary | null = await SpotBoxRepository.getBox(this.ctx, this.editingBoxId);
      if (current !== null) {
        const entity: BoxEntity = {
          isLocked: locked ? 1 : 0, id: current.id, spaceId: this.editingBoxSpaceId, name: name,
          codeLabel: code.length > 0 ? code : current.codeLabel, iconKey: icon, colorTag: color,
          locationNote: location, nfcUid: current.nfcUid, nfcBoundAt: current.nfcBoundAt,
          sortOrder: current.sortOrder, createdAt: current.createdAt, updatedAt: now
        };
        await SpotBoxRepository.updateBox(this.ctx, entity);
      }
    }
    this.showBoxEdit = false;
    this.searchGuard.invalidate();
    this.searchChoices = [];
    this.searchHits = [];
    this.searchDirty = true;
    ExpirySyncCoordinator.syncAll(this.ctx);
    PrivacyLockPrefsService.forget('box:' + this.editingBoxId);
    this.clearPublicLists();
    DataChangeSignal.markBoxSaved();
    await this.reloadAll();
    this.getUIContext().getPromptAction().showToast({ message: '收纳盒已保存' });
  }

  private purgeConfirmLines(): Array<string> {
    return ['删除后无法恢复。', '对应贴纸文件仅在不再被任何对象引用时才会清理。'];
  }

  private async refreshSnapshotInfo(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    const ver: number = DataChangeSignal.snapshotVersion();
    try {
      this.snapshotInfo = await ArchiveBackupService.getLatestSnapshotInfo(this.ctx);
      this.lastSnapshotVer = ver;
    } catch (err) {
      this.snapshotInfo = null;
      this.lastSnapshotVer = ver;
    }
  }

  private errorMessage(err: Object | null | undefined): string {
    if (err instanceof Error) {
      return err.message;
    }
    if (err === null || err === undefined) {
      return '未知错误';
    }
    return `${err}`;
  }

  private async onExport(): Promise<void> {
    if (this.ctx === null || this.busy) {
      return;
    }
    this.busy = true;
    this.backupStatus = '正在导出中';
    this.restoreStageVisible = false;
    this.restoreDataState = '';
    this.restoreFailed = false;
    try {
      const status: string = await ArchiveBackupService.exportBackup(this.ctx);
      this.backupStatus = status;
      if (status.startsWith('导出失败')) {
        this.restoreFailed = true;
      }
    } catch (err) {
      this.backupStatus = `导出失败：${this.errorMessage(err)}`;
      this.restoreFailed = true;
    } finally {
      this.busy = false;
    }
  }

  private async onImport(): Promise<void> {
    if (this.ctx === null || this.busy) {
      return;
    }
    this.busy = true;
    this.importPreview = null;
    this.importTaskId = '';
    this.importIssues = [];
    this.restoreDataState = '';
    this.restoreFailed = false;
    this.restoreStage = RestoreStage.CHECKING;
    this.restoreStageVisible = true;
    this.backupStatus = stageLabel(RestoreStage.CHECKING);
    try {
      const prep: ImportPreparation = await ArchiveBackupService.prepareImport(this.ctx);
      if (prep.cancelled) {
        this.backupStatus = '已取消导入，原有数据保持不变';
      } else if (!prep.ok) {
        this.importIssues = prep.issues;
        this.backupStatus = `备份校验未通过（共 ${prep.issues.length} 项），未修改任何现有数据`;
        this.restoreDataState = '当前数据状态：原有收纳处、收纳盒、物品与贴纸完整保留，可正常使用。';
      } else if (prep.preview !== null) {
        this.importTaskId = prep.taskId;
        this.importPreview = prep.preview;
        this.backupStatus = '备份校验通过，请确认是否覆盖当前全部数据';
      }
    } catch (err) {
      this.backupStatus = `检查备份文件失败：${this.errorMessage(err)}`;
      this.restoreDataState = '当前数据状态：原有收纳处、收纳盒、物品与贴纸完整保留，可正常使用。';
    } finally {
      this.busy = false;
      this.restoreStageVisible = false;
    }
  }

  private async cancelImportPreview(): Promise<void> {
    if (this.busy) {
      return;
    }
    const taskId: string = this.importTaskId;
    this.importPreview = null;
    this.importTaskId = '';
    this.importIssues = [];
    this.restoreDataState = '';
    this.restoreFailed = false;
    this.backupStatus = '已取消导入，原有数据保持不变';
    if (taskId.length > 0) {
      await ArchiveBackupService.discardPreparedImport(taskId);
    }
  }

  private async confirmImportRestore(): Promise<void> {
    if (this.ctx === null || this.busy || this.importTaskId.length === 0) {
      return;
    }
    const taskId: string = this.importTaskId;
    this.busy = true;
    this.restoreFailed = false;
    this.restoreDataState = '';
    this.restoreStageVisible = true;
    this.restoreStage = RestoreStage.SNAPSHOT;
    this.backupStatus = stageLabel(RestoreStage.SNAPSHOT);
    try {
      const outcome: RestoreOutcome = await ArchiveBackupService.commitPreparedImport(this.ctx, taskId,
        (stage: number) => {
          this.restoreStage = stage;
          this.backupStatus = stageLabel(stage);
        });
      await this.applyRestoreOutcome(outcome);
    } catch (err) {
      this.restoreFailed = true;
      this.backupStatus = `恢复失败：${this.errorMessage(err)}`;
      this.restoreDataState = '当前数据状态：请以刷新后的页面内容为准，可重新进入本页查看。';
      await this.reloadAll();
    } finally {
      this.busy = false;
      this.restoreStageVisible = false;
      this.importPreview = null;
      this.importTaskId = '';
    }
  }

  private async applyRestoreOutcome(outcome: RestoreOutcome): Promise<void> {
    this.restoreDataState = outcome.dataState;
    // 备份恢复 / 快照回滚后数据可能被整体替换：先广播所有维度变更，再刷新首页
    PrivacyLockPrefsService.clearSessionUnlocks();
    this.searchGuard.invalidate();
    this.searchChoices = [];
    this.searchHits = [];
    this.clearPublicLists();
    DataChangeSignal.markDataRestored();
    if (outcome.success) {
      this.restoreFailed = false;
      this.backupStatus = outcome.message;
      this.focusedSpaceId = '';
      if (this.ctx !== null) {
        await this.reloadAll();
        ExpirySyncCoordinator.syncAll(this.ctx);
        await this.refreshSnapshotInfo();
        await this.refreshDeletedRecords();
      }
    } else {
      this.restoreFailed = true;
      const stageText: string = outcome.failedStage !== RestoreStage.IDLE ? `（${stageLabel(outcome.failedStage)}阶段）` : '';
      this.backupStatus = `恢复失败${stageText}：${outcome.message}`;
      if (this.ctx !== null) {
        await this.reloadAll();
        await this.refreshSnapshotInfo();
      }
    }
  }

  private onRestoreSnapshot(): void {
    if (this.ctx === null || this.busy || this.snapshotInfo === null) {
      return;
    }
    const info: SnapshotInfo = this.snapshotInfo;
    const when: string = info.createdAt > 0 ? DateUtil.formatDateTime(info.createdAt) : '上次恢复前';
    AlertDialog.show({
      title: '恢复到最近恢复前快照',
      message: `将把当前数据回滚到 ${when} 的恢复前状态（${info.spaceCount} 个收纳处 · ${info.boxCount} 个收纳盒 · ${info.itemCount} 件物品）。当前数据会先另存为新的恢复前快照，是否继续？`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认恢复',
        fontColor: this.colors().BRICK,
        action: () => {
          this.doRestoreSnapshot(info.taskId);
        }
      }
    });
  }

  private async doRestoreSnapshot(snapshotTaskId: string): Promise<void> {
    if (this.ctx === null || this.busy) {
      return;
    }
    this.busy = true;
    this.restoreFailed = false;
    this.restoreDataState = '';
    this.importPreview = null;
    this.importIssues = [];
    this.importTaskId = '';
    this.restoreStage = RestoreStage.CHECKING;
    this.restoreStageVisible = true;
    this.backupStatus = '正在检查备份文件';
    try {
      const outcome: RestoreOutcome = await ArchiveBackupService.restoreFromSnapshot(this.ctx, snapshotTaskId,
        (stage: number) => {
          this.restoreStage = stage;
          this.backupStatus = stageLabel(stage);
        });
      await this.applyRestoreOutcome(outcome);
    } catch (err) {
      this.restoreFailed = true;
      this.backupStatus = `恢复失败：${this.errorMessage(err)}`;
      this.restoreDataState = '当前数据状态：请以刷新后的页面内容为准。';
      await this.reloadAll();
    } finally {
      this.busy = false;
      this.restoreStageVisible = false;
    }
  }

  private async onSelfCheck(): Promise<void> {
    if (this.ctx === null || this.busy) {
      return;
    }
    this.busy = true;
    this.backupStatus = '正在自检中';
    this.restoreStageVisible = false;
    this.restoreDataState = '';
    this.restoreFailed = false;
    try {
      const status: string = await ArchiveBackupService.selfCheck(this.ctx);
      this.backupStatus = status;
      if (status.startsWith('自检失败')) {
        this.restoreFailed = true;
      }
    } catch (err) {
      this.backupStatus = `自检失败：${this.errorMessage(err)}`;
      this.restoreFailed = true;
    } finally {
      this.busy = false;
    }
  }

  private async simulateNfcTarget(targetType: TagTargetType, targetId: string, name: string): Promise<void> {
    const kind: string = targetType === TagTargetType.SPACE ? '收纳处' : '收纳盒';
    const want: Want = {
      action: AppConstants.ACTION_TAG_FOUND,
      uri: RouteDispatcher.urlForTarget(targetType, targetId)
    };
    await RouteDispatcher.dispatchFromWant(want);
    this.getUIContext().getPromptAction().showToast({ message: `已模拟碰一碰${kind}：${name}` });
  }

  private capText(value: boolean): string {
    return value ? '支持' : '不可用';
  }

  @Builder
  BrandMark() {
    Row({ space: 10 }) {
      Image($r('app.media.app_icon'))
        .id(SPLASH_BRAND_ICON_ID)
        .width(this.isWide ? 38 : 36)
        .height(this.isWide ? 38 : 36)
        .borderRadius(this.isWide ? 11 : 10)
        .objectFit(ImageFit.Cover)
        .border({ width: 0.6, color: this.colors().PRIMARY_BORDER })

      Text('物迹')
        .id(SPLASH_BRAND_TITLE_ID)
        .fontSize(this.isWide ? 21 : 20)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors().TEXT_MAIN)
        .letterSpacing(1.0)
    }
    .alignItems(VerticalAlign.Center)
    .opacity(this.showSplash ? 0 : 1)
  }

  @Builder
  NavItem(index: number, icon: Resource, activeIcon: Resource, label: string) {
    Column({ space: 3 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.currentTab === index ? activeIcon : icon)
          .fontSize(21)
          .fontColor([this.currentTab === index ? this.colors().PRIMARY : this.colors().TEXT_AUX])
          .scale({
            x: this.pressedNavIndex === index ? Motion.pressScale() : Motion.dockIconScale(this.currentTab === index),
            y: this.pressedNavIndex === index ? Motion.pressScale() : Motion.dockIconScale(this.currentTab === index)
          })
          .translate({ y: this.currentTab === index ? -1.5 : 0 })
          .animation(this.pressedNavIndex === index ? Motion.navPressAnimation() : Motion.navColorAnimation())

        if (index === 1 && this.alertBadgeCount() > 0) {
          Column()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.colors().BRICK)
            .offset({ x: 9, y: -7 })
        }
      }
      .width(28)
      .height(24)

      // 文字双层交叉淡化 + 轻微位移：选中态 Medium/Primary 淡入，未选中态 Normal/辅助色淡出，避免字重突变
      Stack({ alignContent: Alignment.Center }) {
        Text(label)
          .fontSize(10.5)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.colors().TEXT_AUX)
          .opacity(this.currentTab === index ? 0 : 1)
          .translate({ y: this.currentTab === index ? 2 : 0 })
          .animation(Motion.navLabelAnimation())
        Text(label)
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().PRIMARY)
          .opacity(this.currentTab === index ? 1 : 0)
          .translate({ y: this.currentTab === index ? 0 : -2 })
          .animation(Motion.navLabelAnimation())
      }
      .height(15)
      .constraintSize({ minWidth: 28 })
    }
    .id(`dock_nav_${index}`)
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      this.recordDockNavArea(index, newArea);
    })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressedNavIndex = index;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        if (this.pressedNavIndex === index) {
          this.pressedNavIndex = -1;
        }
      }
    })
    .onClick(() => {
      this.closeNfcMenu();
      this.selectTab(index);
    })
  }

  @Builder
  FloatingBottomDock() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.dockSlotWidth() > 0) {
          // 左侧裁剪窗格（Tab 0/1）：TopStart 左上角为坐标原点，胶囊使用测量局部坐标定位
          Stack({ alignContent: Alignment.TopStart }) {
            Column()
              .id('dock_pill_left')
              .width(this.dockPillWidth())
              .height(Motion.dockPillHeight())
              .borderRadius(Motion.dockPillRadius())
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .border({ width: 0.8, color: this.colors().PRIMARY_BORDER })
              .scale({
                x: this.dockLeftPillScaleX,
                y: 1.0,
                centerX: '50%',
                centerY: '50%'
              })
              .opacity(this.dockLeftPillOpacity)
              .translate({ x: this.dockLeftPillX, y: this.dockPillTopY() })
              .hitTestBehavior(HitTestMode.None)
          }
          .width(this.dockPaneWidth())
          .height('100%')
          .clip(true)
          .hitTestBehavior(HitTestMode.None)
          .position({ x: 0, y: 0 })

          // 右侧裁剪窗格（Tab 2/3）：独立动画状态，左边缘紧贴实际测量的中央 NFC 槽右侧
          Stack({ alignContent: Alignment.TopStart }) {
            Column()
              .id('dock_pill_right')
              .width(this.dockPillWidth())
              .height(Motion.dockPillHeight())
              .borderRadius(Motion.dockPillRadius())
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .border({ width: 0.8, color: this.colors().PRIMARY_BORDER })
              .scale({
                x: this.dockRightPillScaleX,
                y: 1.0,
                centerX: '50%',
                centerY: '50%'
              })
              .opacity(this.dockRightPillOpacity)
              .translate({ x: this.dockRightPillX, y: this.dockPillTopY() })
              .hitTestBehavior(HitTestMode.None)
          }
          .width(this.dockRightPaneWidthValue())
          .height('100%')
          .clip(true)
          .hitTestBehavior(HitTestMode.None)
          .position({ x: this.dockRightPaneXValue(), y: 0 })
        }

        Row() {
          this.NavItem(0, $r('sys.symbol.house'), $r('sys.symbol.house_fill'), '空间')
          this.NavItem(1, $r('sys.symbol.clock'), $r('sys.symbol.clock_fill'), '临期')

          Column() {
            Stack({ alignContent: Alignment.TopEnd }) {
              Column() {
                SymbolGlyph(this.showNfcMenu ? $r('sys.symbol.xmark') : $r('sys.symbol.nfc'))
                  .fontSize(this.showNfcMenu ? 18 : 22)
                  .fontColor([this.colors().ON_PRIMARY])
                  .rotate({ angle: this.showNfcMenu ? 90 : 0 })
                  .animation(Motion.nfcButtonAnimation())
              }
              .width(48)
              .height(48)
              .borderRadius(24)
              .backgroundColor(this.showNfcMenu ? this.colors().TEXT_MAIN : this.colors().PRIMARY)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .border({
                width: (this.showOnboarding && this.onboardingStep === 2) ? 2.5 : 0,
                color: this.colors().CARD_BG
              })
              .scale({
                x: this.centerPressed ? Motion.pressScale() : ((this.showOnboarding && this.onboardingStep === 2) ? 1.06 : 1.0),
                y: this.centerPressed ? Motion.pressScale() : ((this.showOnboarding && this.onboardingStep === 2) ? 1.06 : 1.0)
              })
              .animation(Motion.pressAnimation())

              if (!this.showNfcMenu && this.totalBoundNfcCount() > 0) {
                Column()
                  .width(10)
                  .height(10)
                  .borderRadius(5)
                  .backgroundColor(this.colors().GREEN)
                  .border({ width: 1.8, color: this.colors().SURFACE_ELEVATED })
                  .offset({ x: 1, y: -1 })
              }
            }
          }
          .id('dock_center_slot')
          .width(DOCK_CENTER_SLOT_W)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .onAreaChange((_oldArea: Area, newArea: Area) => {
            this.recordDockCenterArea(newArea);
          })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.centerPressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.centerPressed = false;
            }
          })
          .onClick(() => {
            this.toggleNfcMenu();
          })

          this.NavItem(2, $r('sys.symbol.magnifyingglass'), $r('sys.symbol.magnifyingglass'), '搜索')
          this.NavItem(3, $r('sys.symbol.externaldrive'), $r('sys.symbol.externaldrive_fill'), '备份')
        }
        .width('100%')
        .height('100%')
      }
      .id('dock_track_area')
      .width('100%')
      .height('100%')
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        this.recordDockTrackArea(newArea);
      })
    }
    .width('100%')
    .height(66)
    .padding({ left: 8, right: 8 })
    .borderRadius(33)
    .backgroundColor(this.colors().SURFACE_ELEVATED)
    .border({ width: 1, color: this.colors().CARD_STROKE })
  }

  @Builder
  SidebarNavItem(index: number, icon: Resource, activeIcon: Resource, label: string) {
    Row({ space: 10 }) {
      SymbolGlyph(this.currentTab === index ? activeIcon : icon)
        .fontSize(18)
        .fontColor([this.currentTab === index ? this.colors().PRIMARY : this.colors().TEXT_SUB])
        .animation(Motion.sidebarItemAnimation())
      Text(label)
        .fontSize(14)
        .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.currentTab === index ? this.colors().PRIMARY : this.colors().TEXT_MAIN)
        .layoutWeight(1)
        .animation(Motion.sidebarItemAnimation())
      if (index === 1 && this.alertBadgeCount() > 0) {
        Text(`${this.alertBadgeCount()}`)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().BRICK)
          .backgroundColor(this.colors().BRICK_SOFT)
          .borderRadius(999)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
      }
    }
    .width('100%')
    .height(42)
    .padding({ left: 14, right: 12 })
    .borderRadius(12)
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(Motion.pressEffect())
    .onClick(() => {
      this.selectTab(index);
    })
  }

  @Builder
  DesktopSidebar() {
    Column() {
      Column() {
        this.BrandMark()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 6, top: this.safeTopVp + 6, bottom: 20 })

      Stack({ alignContent: Alignment.TopStart }) {
        Row() {
          Column()
            .width(3.5)
            .height(20)
            .borderRadius(2)
            .backgroundColor(this.colors().PRIMARY)
        }
        .width('100%')
        .height(42)
        .padding({ left: 2 })
        .alignItems(VerticalAlign.Center)
        .borderRadius(12)
        .backgroundColor(this.colors().PRIMARY_SOFT)
        .translate({ y: this.sidebarIndicatorY })

        Column({ space: 6 }) {
          this.SidebarNavItem(0, $r('sys.symbol.house'), $r('sys.symbol.house_fill'), '空间')
          this.SidebarNavItem(1, $r('sys.symbol.clock'), $r('sys.symbol.clock_fill'), '临期')
          this.SidebarNavItem(2, $r('sys.symbol.magnifyingglass'), $r('sys.symbol.magnifyingglass'), '搜索')
          this.SidebarNavItem(3, $r('sys.symbol.externaldrive'), $r('sys.symbol.externaldrive_fill'), '备份')
        }
        .width('100%')
      }
      .width('100%')

      Blank()

      Column({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.nfc'))
            .fontSize(16)
            .fontColor([this.colors().PRIMARY])
          Text(this.totalBoundNfcCount() > 0 ? `NFC 与贴纸 · ${this.totalBoundNfcCount()}` : 'NFC 与贴纸')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().PRIMARY)
        }
        .width('100%')
        .height(40)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundColor(this.colors().PRIMARY_SOFT)
        .borderRadius(20)
        .border({
          width: (this.showOnboarding && this.onboardingStep === 2) ? 1.5 : 0,
          color: this.colors().PRIMARY
        })
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.openNfcMenu();
        })

        Text('+ 新建收纳处')
          .width('100%')
          .height(40)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.colors().PRIMARY)
          .fontColor(this.colors().ON_PRIMARY)
          .borderRadius(20)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.openCreateSpace();
          })

        Row({ space: 2 }) {
          HelpEntry({ topicId: HelpTopicIds.KEYBOARD_SHORTCUTS, iconSize: 15, hitSize: 28 })
          Text('快捷键')
            .fontSize(11.5)
            .fontColor(this.colors().TEXT_AUX)
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .margin({ top: 2 })
        .onClick(() => {
          HelpCenter.open(HelpTopicIds.KEYBOARD_SHORTCUTS);
        })
      }
      .width('100%')
    }
    .width(224)
    .height('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: Math.max(18, this.safeBottomVp + 12) })
    .backgroundColor(this.colors().SURFACE_ELEVATED)
    .border({ width: { right: 1 }, color: this.colors().CARD_STROKE })
    .opacity(this.showSplash ? this.splashChromeOpacity : 1)
  }

  @Builder
  SpaceTab() {
    Scroll(this.homeScroller) {
      Column({ space: 16 }) {
        if (!this.isWide) {
          Row({ space: 6 }) {
            this.BrandMark()
            HelpEntry({ topicId: HelpTopicIds.HOME_SPACE, iconSize: 16, hitSize: 30 })
            Blank()
            Text('扫码')
              .height(32)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .padding({ left: 13, right: 13 })
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .fontColor(this.colors().PRIMARY)
              .borderRadius(16)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onScanTap();
              })
            Text('+ 收纳处')
              .height(32)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .padding({ left: 13, right: 13 })
              .backgroundColor(this.colors().PRIMARY)
              .fontColor(this.colors().ON_PRIMARY)
              .borderRadius(16)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.openCreateSpace();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .opacity(this.showSplash ? this.splashChromeOpacity : 1)
        } else {
          Row({ space: 2 }) {
            Text('空间')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors().TEXT_MAIN)
            HelpEntry({ topicId: HelpTopicIds.HOME_SPACE, iconSize: 16, hitSize: 32 })
            Blank()
            Text('扫码定位')
              .height(34)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .padding({ left: 14, right: 14 })
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .fontColor(this.colors().PRIMARY)
              .borderRadius(17)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onScanTap();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .opacity(this.showSplash ? this.splashChromeOpacity : 1)
        }

        Column({ space: 16 }) {
          if (this.focusedSpaceId.length > 0 && this.focusedSpaceName().length > 0) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.nfc'))
                .fontSize(16)
                .fontColor([this.colors().GREEN])
              Text(`已定位收纳处 · ${this.focusedSpaceName()}`)
                .fontSize(13)
                .lineHeight(19)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().GREEN)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .wordBreak(WordBreak.BREAK_ALL)
                .layoutWeight(1)
                .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                  this.showFocusedSpaceDetail();
                }))
              Text('显示全部')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_MAIN)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(12)
                .backgroundColor(this.colors().CARD_BG)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.clearFocusedSpace();
                })
            }
            .width('100%')
            .padding({ left: 14, right: 10, top: 10, bottom: 10 })
            .borderRadius(16)
            .backgroundColor(this.colors().GREEN_SOFT)
            .border({ width: 1, color: this.colors().SUCCESS_BORDER })
          }
  
          if (this.spaces.length === 0) {
            Column({ space: 14 }) {
              Column() {
                SymbolGlyph($r('sys.symbol.archivebox_fill'))
                  .fontSize(26)
                  .fontColor([this.colors().PRIMARY])
              }
              .width(56)
              .height(56)
              .borderRadius(18)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
  
              Text('暂无收纳处')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_SUB)
              Text('+ 新建收纳处')
                .height(40)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .textAlign(TextAlign.Center)
                .padding({ left: 24, right: 24 })
                .backgroundColor(this.colors().PRIMARY)
                .fontColor(this.colors().ON_PRIMARY)
                .borderRadius(20)
                .margin({ top: 2 })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.openCreateSpace();
                })
            }
            .width('100%')
            .padding({ left: 20, right: 20, top: 48, bottom: 48 })
            .borderRadius(22)
            .backgroundColor(this.colors().SURFACE_ELEVATED)
            .border({ width: 1, color: this.colors().CARD_STROKE })
            .alignItems(HorizontalAlign.Center)
          } else {
            ForEach(this.visibleSpaceModels(), (model: SpaceCardModel) => {
              SpaceCardItem({
                workspace: columnCount(this.rootWidth) === 3 && !this.privacyCovered,
                selectedId: this.inspectorId,
                onItemDrop: (raw: string, target: BoxSummary) => { this.dropItem(raw, target); },
                onOpenMap: async (space: SpaceWithBoxes) => {
                  if (!await this.allowSpace(space.id)) return;
                  AppStorage.setOrCreate('privateRoute', space.isLocked === 1);
                  const params: RouteParams = { spaceId: space.id };
                  this.getUIContext().getRouter().pushUrl({ url: 'pages/SpaceMapPage', params: params })
                    .catch(() => {
                      try { this.getUIContext().getPromptAction().showToast({ message: '无法打开实景地图' }); } catch {}
                    });
                },
                model: model,
                focused: this.focusedSpaceId === model.id,
                filesDir: this.filesDir,
                sharedHidden: this.cardMenuPreviewReady && this.cardMenuTarget !== null &&
                  this.cardMenuTarget.kind === CardKinds.SPACE && this.cardMenuTarget.id === model.id,
                liftedBoxId: this.cardMenuPreviewReady && this.cardMenuTarget !== null &&
                  this.cardMenuTarget.kind === CardKinds.BOX ? this.cardMenuTarget.id : '',
                onOpenBox: (target: BoxSummary): void => {
                  if (columnCount(this.rootWidth) === 3 && publicBox(target, this.spaces) && this.inspectorId !== target.id) {
                    this.inspectorId = target.id;
                    return;
                  }
                  this.openBox(target.id);
                },
                onEditBox: (target: BoxSummary): void => {
                  this.openEditBox(target);
                },
                onToggleBox: (target: BoxSummary): void => {
                  this.toggleBoxExpanded(target.id);
                },
                onLongPressBox: (target: BoxSummary, rect: CardRect, trigger: CardTriggerInfo): void => {
                  this.openBoxMenu(target, rect, trigger);
                },
                onEditSpace: (target: SpaceWithBoxes): void => {
                  this.openEditSpace(target);
                },
                onCreateBox: (target: SpaceWithBoxes): void => {
                  this.openCreateBox(target.id);
                },
                onOpenNfc: (target: SpaceWithBoxes): void => {
                  this.openTagStudio(TagTargetType.SPACE, target.id, 0);
                },
                onToggleSpace: (target: SpaceWithBoxes): void => {
                  this.toggleSpaceExpanded(target.id);
                },
                onLongPressSpace: (target: SpaceWithBoxes, rect: CardRect, trigger: CardTriggerInfo,
                  boxCount: number, totalItems: number, alertCount: number, focused: boolean,
                  expanded: boolean): void => {
                  this.openSpaceMenu(target, rect, trigger, boxCount, totalItems, alertCount, focused, expanded);
                },
                onRectChange: (spaceId: string, rect: CardRect): void => {
                  this.onSpaceRectMeasured(spaceId, rect);
                }
              })
            }, (model: SpaceCardModel): string => this.themeRev + '_' + (`${model.id}_${model.masked}_${this.focusedSpaceId === model.id ? 'f' : 'n'}`))
          }
        }
        .width('100%')
        .opacity(this.showSplash ? this.splashContentOpacity : 1)
        .translate({ y: this.showSplash ? 12 * (1 - this.splashContentOpacity) : 0 })
      }
      .width('100%')
      .constraintSize({ maxWidth: 1080 })
      .padding({
        left: this.isWide ? 28 : 18,
        right: this.isWide ? 28 : 18,
        top: this.isWide ? 22 : (this.safeTopVp + 12),
        bottom: this.isWide ? Math.max(28, this.safeBottomVp + 20) : Math.max(98, this.safeBottomVp + 90)
      })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .onScroll((_xOffset: number, _yOffset: number) => {
      this.recordHomeScroll();
    })
    .onAppear(() => {
      this.restoreHomeScroll();
    })
    .transition(this.tabTransition())
  }

  private restoreHomeScroll(): void {
    const target: number = this.homeScrollY;
    if (target <= 0) {
      return;
    }
    this.cancelHomeScrollRestore();
    this.homeScrollRestoreTimer = setTimeout(() => {
      this.homeScrollRestoreTimer = -1;
      if (!this.pageVisible) {
        return;
      }
      try {
        this.homeScroller.scrollTo({ xOffset: 0, yOffset: target, animation: false });
      } catch (err) {
        // Scroller 尚未挂载时忽略，下次进入再恢复
      }
    }, 0);
  }

  @Builder
  EmptyHint(text: string) {
    Column({ space: 8 }) {
      Text(text)
        .fontSize(13)
        .fontColor(this.colors().TEXT_AUX)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 56, bottom: 56 })
  }

  @Builder
  ExpiryRow(hit: SearchHitItem) {
    Row() {
      if (hit.item.stickerPath.length > 0) {
        Image(this.stickerUri(hit.item.stickerPath))
          .width(44)
          .height(44)
          .borderRadius(12)
          .backgroundColor(this.colors().SURFACE_SOFT)
          .objectFit(ImageFit.Contain)
      } else {
        Column() {
          Text('无图')
            .fontSize(10)
            .fontColor(this.colors().TEXT_AUX)
        }
        .width(44)
        .height(44)
        .borderRadius(12)
        .backgroundColor(this.colors().SURFACE_SOFT)
        .justifyContent(FlexAlign.Center)
      }
      Column({ space: 3 }) {
        Text(hit.item.name)
          .fontSize(14)
          .lineHeight(20)
          .fontColor(this.colors().TEXT_MAIN)
          .fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Start)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)
          .width('100%')
          .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
            this.showHitDetail(hit, `临期物品 · ${hit.item.category}`);
          }))
        Row({ space: 6 }) {
          Text(`${hit.spaceName} · ${hit.boxName}`)
            .fontSize(11)
            .lineHeight(15)
            .fontColor(this.colors().TEXT_AUX)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .layoutWeight(1)
            .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
              this.showHitLocationDetail(hit);
            }))
          if (hit.item.quantity > 1) {
            Text(`×${hit.item.quantity}`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_SUB)
              .backgroundColor(this.colors().INPUT_BG)
              .borderRadius(999)
              .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 12 })

      ExpiryBadge({
        level: hit.expiryLevel,
        labelText: DateUtil.itemDaysText(hit.item)
      })
        .flexShrink(0)
    }
    .width('100%')
    .padding(12)
    .borderRadius(16)
    .backgroundColor(this.colors().CARD_BG)
    .border({ width: 1, color: this.colors().CARD_STROKE })
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(Motion.pressEffect())
    .onClick(() => {
      this.openBox(hit.boxId);
    })
  }

  @State inventoryTab: number = 0;
  @State restock: SearchHitItem[] = [];
  @State loans: SearchHitItem[] = [];
  @State purchased: string[] = [];
  @State inventorySaving: boolean = false;

  private clearPublicLists(): void {
    this.restock = [];
    this.loans = [];
    this.purchased = [];
    this.searchHits = [];
    this.searchDirty = true;
    this.expiryDirty = true;
    this.applyExpiry([]);
    this.expiryGuard.invalidate();
    this.searchGuard.invalidate();
    this.searchChoices = [];
    this.textDetail = null;
  }

  private async finishInventory(id: string = ''): Promise<void> {
    if (!this.ctx || this.inventorySaving) return;
    this.inventorySaving = true;
    try {
      if (id) await SpotBoxRepository.updateItemLoan(this.ctx, id, 0, '', 0, true);
      else {
        const updates: RestockUpdate[] = [];
        for (const h of this.restock) {
          if (this.purchased.includes(h.item.id)) updates.push({ itemId: h.item.id,
            addQuantity: suggestedRestockAmount(h.item.quantity, h.item.minQuantity ?? 0) });
        }
        await SpotBoxRepository.batchRestockItems(this.ctx, updates);
        this.purchased = [];
      }
      ExpirySyncCoordinator.syncAll(this.ctx);
      await this.reloadAll();
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: err instanceof Error ? err.message : '操作失败' });
      await this.loadExpiryData();
    } finally { this.inventorySaving = false; }
  }

  private inventoryDetail(item: ItemEntity): string {
    if (this.inventoryTab === 1) return (item.quantity ? '剩余 ' + item.quantity : '已用完') +
      ' · 下限 ' + (item.minQuantity ?? 0) + ' · 回补 +' + suggestedRestockAmount(item.quantity, item.minQuantity ?? 0);
    return (isLoanOverdue(item, DateUtil.todayStart()) ? '逾期 · ' : '') +
      (item.loanStatus === 2 ? '借出 ' : '取出 ') + (item.loanTo ?? '') +
      (item.loanDueAt ? ' · ' + DateUtil.formatDate(item.loanDueAt) + ' 归还' : '');
  }

  @Builder
  InventoryList() {
    if (this.inventoryTab === 1) {
      Button('回补库存 · 已选 ' + this.purchased.length).enabled(!!this.purchased.length && !this.inventorySaving)
        .backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY).onClick(() => this.finishInventory())
    }
    if (!(this.inventoryTab === 1 ? this.restock : this.loans).length) {
      Text(this.inventoryTab === 1 ? '暂无待补货物品' : '暂无取出或借出的物品').fontColor(this.colors().TEXT_SUB)
    }
    ForEach(this.inventoryTab === 1 ? this.restock : this.loans, (h: SearchHitItem) => {
      Row({ space: 8 }) {
        Column({ space: 5 }) {
          Text(h.item.name).fontColor(this.colors().TEXT_MAIN).fontWeight(FontWeight.Medium)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
          Text(h.spaceName + ' · ' + h.boxName).fontColor(this.colors().TEXT_SUB).fontSize(13)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
          Text(this.inventoryDetail(h.item)).fontSize(13).maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
            .fontColor(this.inventoryTab === 2 && isLoanOverdue(h.item, DateUtil.todayStart()) ?
              this.colors().BRICK : this.colors().PRIMARY_DEEP)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1).onClick(() => this.openBox(h.boxId))
          .gesture(LongPressGesture().onAction(() => { this.showHitDetail(h, this.inventoryDetail(h.item)); }))
        if (this.inventoryTab === 1) {
          Checkbox().select(this.purchased.includes(h.item.id)).selectedColor(this.colors().PRIMARY)
            .enabled(!this.inventorySaving).onChange((v: boolean) => {
              if (v !== this.purchased.includes(h.item.id)) this.purchased = v ? this.purchased.concat([h.item.id]) :
                this.purchased.filter((id: string) => id !== h.item.id);
            })
        } else {
          Button('标记归还').fontSize(13).flexShrink(0).enabled(!this.inventorySaving)
            .fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
            .onClick(() => this.finishInventory(h.item.id))
        }
      }.width('100%').padding(14).backgroundColor(this.colors().CARD_BG).borderRadius(16)
    }, (h: SearchHitItem) => this.hitRenderKey(h) + this.inventoryDetail(h.item) + '_' + this.inventoryTab +
      '_' + this.purchased.includes(h.item.id) + '_' + this.themeRev)
  }

  @Builder
  ExpiryTab() {
    Scroll() {
      Column({ space: 16 }) {
        Row({ space: 2 }) {
          Text('临期')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
          HelpEntry({ topicId: HelpTopicIds.HOME_EXPIRY, iconSize: 16, hitSize: 32 })
          Blank()
          Row({ space: 6 }) {
            Column().width(7).height(7).borderRadius(4)
              .backgroundColor(this.remindersEnabled ? this.colors().GREEN : this.colors().TEXT_AUX)
            Text('提醒设置').fontSize(13).fontColor(this.colors().TEXT_SUB)
          }.height(34).padding({ left: 12, right: 12 }).borderRadius(17).flexShrink(0)
          .backgroundColor(this.colors().INPUT_BG).clickEffect(Motion.pressEffect())
          .accessibilityText(this.remindersEnabled ? '提醒设置，已开启' : '提醒设置，已关闭')
          .onClick(() => { this.showReminders = true; })
        }
        .width('100%').alignItems(VerticalAlign.Center)

        Row({ space: 4 }) {
          ForEach(['临期', '待补货', '已取出'], (title: string, i: number) => {
            if (!i || FeatureGate.isEnabled(i === 1 ? FeatureKeys.RESTOCK_LIST : FeatureKeys.LOAN_TRACKING)) {
              Button(title).layoutWeight(1).fontSize(14).height(34)
                .fontColor(i === this.inventoryTab ? this.colors().ON_PRIMARY : this.colors().TEXT_SUB)
                .backgroundColor(i === this.inventoryTab ? this.colors().PRIMARY : this.colors().CHIP_BG)
                .onClick(() => { this.inventoryTab = i; })
            }
          }, (title: string) => title + this.inventoryTab + '_' + this.themeRev)
        }.width('100%').padding(4).backgroundColor(this.colors().CHIP_BG).borderRadius(22)
        if (this.inventoryTab !== 0) {
          this.InventoryList()
        } else {
        // 紧凑同行数据：已过期 / 即将到期 / 全部追踪
        Row() {
          Row({ space: 5 }) {
            Text('已过期')
              .fontSize(12)
              .fontColor(this.colors().TEXT_SUB)
            Text(`${this.expiredList.length}`)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors().BRICK)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)

          Column()
            .width(1)
            .height(16)
            .backgroundColor(this.colors().CARD_STROKE)

          Row({ space: 5 }) {
            Text('即将到期')
              .fontSize(12)
              .fontColor(this.colors().TEXT_SUB)
            Text(`${this.soonList.length}`)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors().AMBER)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)

          Column()
            .width(1)
            .height(16)
            .backgroundColor(this.colors().CARD_STROKE)

          Row({ space: 5 }) {
            Text('全部追踪')
              .fontSize(12)
              .fontColor(this.colors().TEXT_SUB)
            Text(`${this.expiryItems.length}`)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors().GREEN)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .height(50)
        .padding({ left: 6, right: 6 })
        .borderRadius(16)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE })
        .alignItems(VerticalAlign.Center)

        if (this.expiryItems.length === 0) {
          this.EmptyHint('暂无有效期物品')
        } else {
          if (this.expiredList.length > 0) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                Column()
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.colors().BRICK)
                Text('已过期')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
                Text(`${this.expiredList.length}`)
                  .fontSize(12)
                  .fontColor(this.colors().TEXT_AUX)
              }
              .width('100%')

              ForEach(this.expiredList, (hit: SearchHitItem) => {
                this.ExpiryRow(hit)
              }, (hit: SearchHitItem): string => this.themeRev + '_' + (this.hitRenderKey(hit)))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          if (this.soonList.length > 0) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                Column()
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.colors().AMBER)
                Text('即将到期')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
                Text(`${this.soonList.length}`)
                  .fontSize(12)
                  .fontColor(this.colors().TEXT_AUX)
              }
              .width('100%')

              ForEach(this.soonList, (hit: SearchHitItem) => {
                this.ExpiryRow(hit)
              }, (hit: SearchHitItem): string => this.themeRev + '_' + (this.hitRenderKey(hit)))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          if (this.safeList.length > 0) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                Column()
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.colors().GREEN)
                Text('有效期充足')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
                Text(`${this.safeList.length}`)
                  .fontSize(12)
                  .fontColor(this.colors().TEXT_AUX)
              }
              .width('100%')

              ForEach(this.safeList, (hit: SearchHitItem) => {
                this.ExpiryRow(hit)
              }, (hit: SearchHitItem): string => this.themeRev + '_' + (this.hitRenderKey(hit)))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 920 })
      .padding({
        left: this.isWide ? 28 : 18,
        right: this.isWide ? 28 : 18,
        top: this.isWide ? 22 : (this.safeTopVp + 14),
        bottom: this.isWide ? Math.max(28, this.safeBottomVp + 20) : Math.max(98, this.safeBottomVp + 90)
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .transition(this.tabTransition())
  }

  @Builder
  SearchTab() {
    Column() {
      Column({ space: 12 }) {
        Row({ space: 4 }) {
          Text('搜索')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
          HelpEntry({ topicId: HelpTopicIds.HOME_SEARCH, iconSize: 16, hitSize: 32 })
          Blank()
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          TextInput({ text: this.searchKeyword, placeholder: '搜物品或说指令' })
            .layoutWeight(1)
            .height(46)
            .backgroundColor(this.colors().CHIP_BG)
            .borderRadius(14)
            .fontColor(this.colors().TEXT_MAIN)
            .placeholderColor(this.colors().TEXT_AUX)
            .caretColor(this.colors().PRIMARY)
            .enterKeyType(EnterKeyType.Search)
            .onChange((value: string) => {
              this.searchKeyword = value;
              if (!this.voiceListening) {
                this.voiceEvaluation = null;
                this.voiceOutcome = null;
                this.voiceErrorText = '';
                this.voiceNeedPermissionSetting = false;
                this.runSearch(value);
              }
            })
            .onSubmit(() => {
              this.runUnifiedSearchOrCommand();
            })

          if (this.searchKeyword.trim().length > 0 && this.isVoiceCommandInput() && !this.voiceListening) {
            Button('执行')
              .height(44)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .padding({ left: 14, right: 14 })
              .borderRadius(14)
              .backgroundColor(this.colors().PRIMARY)
              .fontColor(this.colors().ON_PRIMARY)
              .flexShrink(0)
              .enabled(!this.voiceEvaluating)
              .onClick(() => {
                this.runUnifiedSearchOrCommand();
              })
          } else if (this.searchKeyword.length > 0 && !this.voiceListening) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(13)
                .fontColor([this.colors().TEXT_SUB])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.colors().INPUT_BG)
            .flexShrink(0)
            .accessibilityText('清空搜索')
            .onClick(() => {
              this.searchKeyword = '';
              this.clearVoicePanelState();
              this.runSearch('');
            })
          }

          if (this.isWide && FeatureGate.isEnabled(FeatureKeys.VOICE_COMMAND)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.voiceListening ? $r('sys.symbol.waveform') : $r('sys.symbol.mic_fill'))
                .fontSize(18)
                .fontColor([this.voiceListening ? this.colors().ON_PRIMARY : this.colors().PRIMARY])
            }
            .width(44)
            .height(44)
            .borderRadius(14)
            .backgroundColor(this.voiceListening ? this.colors().PRIMARY : this.colors().PRIMARY_SOFT)
            .flexShrink(0)
            .accessibilityText(this.voiceListening ? '停止语音收音' : '开始离线语音收音')
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.onSmartGripVoiceFabClick();
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.voiceErrorText.length > 0) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
              .fontSize(15)
              .fontColor([this.colors().BRICK])
              .flexShrink(0)
            Text(this.voiceErrorText)
              .fontSize(12.5)
              .lineHeight(18)
              .fontColor(this.colors().BRICK)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .wordBreak(WordBreak.BREAK_ALL)
              .layoutWeight(1)
            if (this.voiceNeedPermissionSetting) {
              Text('去开启')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().ON_PRIMARY)
                .backgroundColor(this.colors().PRIMARY)
                .borderRadius(10)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .flexShrink(0)
                .onClick(() => {
                  this.openVoicePermissionSetting();
                })
            }
          }
          .width('100%')
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .borderRadius(12)
          .backgroundColor(this.colors().BRICK_SOFT)
          .alignItems(VerticalAlign.Center)
        }

        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.searchChoices, (cat: string) => {
              Text(cat)
                .fontSize(12)
                .fontWeight(this.searchKeyword === cat ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.searchKeyword === cat ? this.colors().ON_PRIMARY : this.colors().TEXT_SUB)
                .backgroundColor(this.searchKeyword === cat ? this.colors().PRIMARY : this.colors().SURFACE_TRAY)
                .borderRadius(999)
                .padding({ left: 13, right: 13, top: 6, bottom: 6 })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  const next: string = this.searchKeyword === cat ? '' : cat;
                  this.searchKeyword = next;
                  this.clearVoicePanelState();
                  this.runSearch(next);
                })
            }, (cat: string): string => this.themeRev + '_' + (`${cat}_${this.searchKeyword === cat ? 'a' : 'n'}`))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: 920 })
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: this.isWide ? 28 : 18,
        right: this.isWide ? 28 : 18,
        top: this.isWide ? 22 : (this.safeTopVp + 14),
        bottom: 8
      })

      Scroll() {
        Column({ space: 10 }) {
          if (this.voiceOutcome !== null || this.voiceEvaluation !== null) {
            VoiceSearchPanel({
              evaluation: this.voiceEvaluation,
              outcome: this.voiceOutcome,
              onOpenBox: (boxId: string) => {
                this.openBoxChecked(boxId);
              },
              onDataChanged: (_boxId: string) => {
                this.expiryDirty = true;
                this.searchDirty = true;
                this.reloadAll();
              },
              onExecuted: (res: VoiceExecutionOutcome) => {
                this.voiceOutcome = res;
                this.voiceEvaluation = null;
              },
              onDismiss: () => {
                this.clearVoicePanelState();
              }
            })
          }

          if (this.voiceOutcome === null && this.voiceEvaluation === null) {
            if (this.searchHits.length === 0) {
              this.EmptyHint('未找到物品')
            } else {
              ForEach(this.searchHits, (hit: SearchHitItem) => {
                Row() {
                  if (hit.item.stickerPath.length > 0) {
                    Image(this.stickerUri(hit.item.stickerPath))
                      .width(48)
                      .height(48)
                      .borderRadius(12)
                      .backgroundColor(this.colors().SURFACE_SOFT)
                      .objectFit(ImageFit.Contain)
                  }
                  Column({ space: 3 }) {
                    Text(hit.item.name)
                      .fontSize(14)
                      .lineHeight(20)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors().TEXT_MAIN)
                      .textAlign(TextAlign.Start)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .wordBreak(WordBreak.BREAK_ALL)
                      .width('100%')
                      .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                        this.showHitDetail(hit, `搜索结果 · ${hit.item.category}`);
                      }))
                    if (hit.item.tagsJson && hit.item.tagsJson !== '[]') {
                      Text('#' + decodeTagsJson(hit.item.tagsJson).join('  #')).fontColor(this.colors().PRIMARY_DEEP)
                        .fontSize(12).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    Row({ space: 6 }) {
                      Text(`${hit.spaceName} · ${hit.boxName} (${hit.boxCode})`)
                        .fontSize(11)
                        .lineHeight(15)
                        .fontColor(this.colors().TEXT_AUX)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .wordBreak(WordBreak.BREAK_ALL)
                        .layoutWeight(1)
                        .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                          this.showHitLocationDetail(hit);
                        }))
                      if (hit.item.quantity > 1) {
                        Text(`×${hit.item.quantity}`)
                          .fontSize(10.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.colors().TEXT_SUB)
                          .backgroundColor(this.colors().INPUT_BG)
                          .borderRadius(999)
                          .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                          .flexShrink(0)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  .margin({ left: hit.item.stickerPath.length > 0 ? 12 : 0 })

                  ExpiryBadge({
                    level: hit.expiryLevel,
                    labelText: DateUtil.itemDaysText(hit.item)
                  })
                    .flexShrink(0)
                }
                .width('100%')
                .padding(12)
                .borderRadius(16)
                .backgroundColor(this.colors().CARD_BG)
                .border({ width: 1, color: this.colors().CARD_STROKE })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.openBox(hit.boxId);
                })
              }, (hit: SearchHitItem): string => this.themeRev + '_' + (this.hitRenderKey(hit)))
            }
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 920 })
        .padding({
          left: this.isWide ? 28 : 18,
          right: this.isWide ? 28 : 18,
          top: 8,
          bottom: this.isWide ? Math.max(28, this.safeBottomVp + 20) : Math.max(158, this.safeBottomVp + 150)
        })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .transition(this.tabTransition())
  }

  private previewTimeText(): string {
    if (this.importPreview === null) {
      return '';
    }
    const ts: number = this.importPreview.exportedAt;
    return ts > 0 ? DateUtil.formatDateTime(ts) : '未知（旧版本备份未记录）';
  }

  private previewVersionText(): string {
    if (this.importPreview === null) {
      return '';
    }
    const preview: BackupPreviewInfo = this.importPreview;
    return preview.appVersion.length > 0 ? `v${preview.schemaVersion} · ${preview.appVersion}` : `v${preview.schemaVersion}`;
  }

  private previewSpaceText(): string {
    return this.importPreview === null ? '' : `${this.importPreview.spaceCount} 个`;
  }

  private previewBoxText(): string {
    return this.importPreview === null ? '' : `${this.importPreview.boxCount} 个`;
  }

  private previewItemText(): string {
    return this.importPreview === null ? '' : `${this.importPreview.itemCount} 件`;
  }

  private previewStickerText(): string {
    return this.importPreview === null ? '' : `${this.importPreview.stickerCount} 张`;
  }

  private snapshotTimeText(): string {
    if (this.snapshotInfo === null) {
      return '';
    }
    const ts: number = this.snapshotInfo.createdAt;
    return ts > 0 ? DateUtil.formatDateTime(ts) : '未知时间';
  }

  private snapshotCountText(): string {
    if (this.snapshotInfo === null) {
      return '';
    }
    const info: SnapshotInfo = this.snapshotInfo;
    return `包含 ${info.spaceCount} 个收纳处 · ${info.boxCount} 个收纳盒 · ${info.itemCount} 件物品 · ${info.stickerCount} 张贴纸`;
  }

  @Builder
  BackupTab() {
    Scroll() {
      Column({ space: 16 }) {
        Text('备份')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().TEXT_MAIN)

        Column({ space: 14 }) {
          Row({ space: 2 }) {
            Text('本地备份')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
            HelpEntry({ topicId: HelpTopicIds.HOME_BACKUP, iconSize: 15, hitSize: 30 })
          }
          .alignSelf(ItemAlign.Start)
          .alignItems(VerticalAlign.Center)

          Button('分享 .sboxzip').width('100%').fontSize(15).fontColor(this.colors().PRIMARY)
            .backgroundColor(this.colors().PRIMARY_SOFT).enabled(!this.busy)
            .onClick(() => { this.knock.manual(this.getUIContext(), null); })
          Text('归档含私密内容，请仅分享给可信方')
            .fontSize(12).fontColor(this.colors().TEXT_SUB).width('100%')

          Row({ space: 10 }) {
            Text('导出备份')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.colors().PRIMARY)
              .fontColor(this.colors().ON_PRIMARY)
              .borderRadius(14)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onExport();
              })
            Text('导入恢复')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .fontColor(this.colors().PRIMARY)
              .borderRadius(14)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onImport();
              })
          }
          .width('100%')

          if (this.legacyMigrationWarning.length > 0) {
            Text(`旧版贴纸目录已安全保留现场：${this.legacyMigrationWarning}`)
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor(this.colors().AMBER)
              .width('100%')
              .padding(10)
              .borderRadius(12)
              .backgroundColor(this.colors().AMBER_SOFT)
          }

          if (this.restoreStageVisible) {
            Row({ space: 10 }) {
              LoadingProgress()
                .width(20)
                .height(20)
                .color(this.colors().PRIMARY)
              Text(stageLabel(this.restoreStage).length > 0 ? stageLabel(this.restoreStage) : '正在处理中')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().PRIMARY)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          if (this.backupStatus.length > 0) {
            Text(this.backupStatus)
              .fontSize(12.5)
              .lineHeight(18)
              .fontColor(this.restoreFailed ? this.colors().BRICK : this.colors().TEXT_SUB)
              .alignSelf(ItemAlign.Start)
          }

          if (this.restoreDataState.length > 0) {
            Text(this.restoreDataState)
              .fontSize(12)
              .lineHeight(18)
              .fontColor(this.restoreFailed ? this.colors().BRICK : this.colors().GREEN)
              .width('100%')
              .padding(10)
              .borderRadius(12)
              .backgroundColor(this.restoreFailed ? this.colors().BRICK_SOFT : this.colors().GREEN_SOFT)
          }

          if (this.importIssues.length > 0) {
            Column({ space: 6 }) {
              Text(`校验未通过原因（共 ${this.importIssues.length} 项）`)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().BRICK)
                .alignSelf(ItemAlign.Start)
              ForEach(this.importIssues.slice(0, 8), (issue: BackupIssue, index: number) => {
                Text(`${index + 1}. ${issue.message}`)
                  .fontSize(12)
                  .lineHeight(17)
                  .fontColor(this.colors().BRICK)
                  .width('100%')
              }, (issue: BackupIssue, index: number): string => this.themeRev + '_' + (`${index}_${issue.code}_${issue.message}`))
              if (this.importIssues.length > 8) {
                Text(`… 其余 ${this.importIssues.length - 8} 项问题已省略`)
                  .fontSize(11.5)
                  .fontColor(this.colors().TEXT_AUX)
                  .alignSelf(ItemAlign.Start)
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(this.colors().BRICK_SOFT)
            .alignItems(HorizontalAlign.Start)
          }

          if (this.importPreview !== null) {
            Column({ space: 10 }) {
              Row() {
                Text('备份内容预览')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
                Blank()
                Text(this.previewVersionText())
                  .fontSize(11.5)
                  .fontColor(this.colors().PRIMARY)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(999)
                  .backgroundColor(this.colors().PRIMARY_SOFT)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Row() {
                Text('备份创建时间')
                  .fontSize(12.5)
                  .fontColor(this.colors().TEXT_SUB)
                Blank()
                Text(this.previewTimeText())
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
              }
              .width('100%')

              Row() {
                Text('收纳处数量')
                  .fontSize(12.5)
                  .fontColor(this.colors().TEXT_SUB)
                Blank()
                Text(this.previewSpaceText())
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
              }
              .width('100%')

              Row() {
                Text('收纳盒数量')
                  .fontSize(12.5)
                  .fontColor(this.colors().TEXT_SUB)
                Blank()
                Text(this.previewBoxText())
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
              }
              .width('100%')

              Row() {
                Text('物品数量')
                  .fontSize(12.5)
                  .fontColor(this.colors().TEXT_SUB)
                Blank()
                Text(this.previewItemText())
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
              }
              .width('100%')

              Row() {
                Text('贴纸数量')
                  .fontSize(12.5)
                  .fontColor(this.colors().TEXT_SUB)
                Blank()
                Text(this.previewStickerText())
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
              }
              .width('100%')

              Text('将覆盖现有数据，并自动保留恢复前快照')
                .fontSize(11.5)
                .lineHeight(17)
                .fontColor(this.colors().TEXT_AUX)
                .width('100%')

              Row({ space: 10 }) {
                Text('取消')
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .textAlign(TextAlign.Center)
                  .backgroundColor(this.colors().INPUT_BG)
                  .fontColor(this.colors().TEXT_SUB)
                  .borderRadius(12)
                  .hoverEffect(HoverEffect.Highlight)
                  .clickEffect(Motion.pressEffect())
                  .onClick(() => {
                    this.cancelImportPreview();
                  })
                Text('确认覆盖并恢复')
                  .layoutWeight(1.5)
                  .height(40)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .textAlign(TextAlign.Center)
                  .backgroundColor(this.colors().BRICK)
                  .fontColor(this.colors().ON_PRIMARY)
                  .borderRadius(12)
                  .hoverEffect(HoverEffect.Highlight)
                  .clickEffect(Motion.pressEffect())
                  .onClick(() => {
                    this.confirmImportRestore();
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(this.colors().SURFACE_SOFT)
            .border({ width: 1, color: this.colors().CARD_STROKE })
          }
        }
        .width('100%')
        .padding(16)
        .borderRadius(20)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE })

        Row({ space: 4 }) {
          Text('外观与主题')
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
          Blank()
          Text(getThemeMeta(this.themeId).name + " · " + modeName(this.colorModePref))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().PRIMARY)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(999)
            .backgroundColor(this.colors().PRIMARY_SOFT)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([this.colors().TEXT_AUX])
            .margin({ left: 2 })
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 14, bottom: 14 })
        .borderRadius(16)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE })
        .alignItems(VerticalAlign.Center)
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.setAppearanceVisible(true);
        })

        Row({ space: 4 }) {
          Text('分类与标签').fontSize(14.5).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN)
          Blank()
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([this.colors().TEXT_AUX])
        }.width('100%').padding(16).borderRadius(16).backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE }).clickEffect(Motion.pressEffect())
        .onClick(() => { this.showCategories = true; })

        // 最近删除：单行入口 + 数量 + 箭头，保留周期/恢复/备份关系收入问号帮助
        Row({ space: 4 }) {
          Text('最近删除')
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
          HelpEntry({ topicId: HelpTopicIds.RECENT_DELETED, iconSize: 15, hitSize: 30 })
          Blank()
          Text(`${this.deletedRecords.length} 条`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.deletedRecords.length > 0 ? this.colors().PRIMARY : this.colors().TEXT_AUX)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(999)
            .backgroundColor(this.deletedRecords.length > 0 ? this.colors().PRIMARY_SOFT : this.colors().INPUT_BG)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([this.colors().TEXT_AUX])
            .margin({ left: 2 })
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 14, bottom: 14 })
        .borderRadius(16)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE })
        .alignItems(VerticalAlign.Center)
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.openRecentDeleted();
        })

        if (this.snapshotInfo !== null) {
          Column({ space: 10 }) {
            Row({ space: 2 }) {
              Text('最近恢复前快照')
                .fontSize(14.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_MAIN)
              HelpEntry({ topicId: HelpTopicIds.SNAPSHOT, iconSize: 15, hitSize: 30 })
              Blank()
              Text('可回滚')
                .fontSize(11)
                .fontColor(this.colors().GREEN)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(999)
                .backgroundColor(this.colors().GREEN_SOFT)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(`创建于 ${this.snapshotTimeText()}`)
              .fontSize(12)
              .fontColor(this.colors().TEXT_SUB)
              .alignSelf(ItemAlign.Start)
            Text(this.snapshotCountText())
              .fontSize(12)
              .fontColor(this.colors().TEXT_SUB)
              .alignSelf(ItemAlign.Start)
            Text('恢复此快照')
              .width('100%')
              .height(38)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .fontColor(this.colors().PRIMARY)
              .borderRadius(12)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onRestoreSnapshot();
              })
          }
          .width('100%')
          .padding(16)
          .borderRadius(20)
          .backgroundColor(this.colors().CARD_BG)
          .border({ width: 1, color: this.colors().CARD_STROKE })
          .alignItems(HorizontalAlign.Start)
        }

        Row({ space: 10 }) {
          Column() {
            SymbolGlyph($r('sys.symbol.hand_tap'))
              .fontSize(18)
              .fontColor([this.colors().PRIMARY])
          }
          .width(34)
          .height(34)
          .borderRadius(11)
          .backgroundColor(this.colors().PRIMARY_SOFT)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Text('功能引导')
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
          HelpEntry({ topicId: HelpTopicIds.ONBOARDING, iconSize: 15, hitSize: 30 })
          Blank()
          Text('重看')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().PRIMARY)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([this.colors().PRIMARY])
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 12, bottom: 12 })
        .borderRadius(18)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE })
        .alignItems(VerticalAlign.Center)
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.openOnboarding(true);
        })

        Column({ space: 12 }) {
          Row({ space: 2 }) {
            Text('高级与诊断')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
            HelpEntry({ topicId: HelpTopicIds.ADVANCED_DIAGNOSTICS, iconSize: 15, hitSize: 30 })
            Blank()
            Text(this.showAdvancedTools ? '收起 ▴' : '展开 ▾')
              .fontSize(12)
              .fontColor(this.colors().TEXT_AUX)
          }
          .width('100%')
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.toggleAdvancedTools();
          })

          if (this.showAdvancedTools) {
            Column({ space: 12 }) {
            Divider()
              .color(this.colors().CARD_STROKE)

            Column({ space: 4 }) {
              Row() {
                Text('AI 主体分割').fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Blank()
                Text(this.capText(this.capability.subjectSegmentation))
                  .fontSize(12)
                  .fontColor(this.capability.subjectSegmentation ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').height(30)
              Row() {
                Text('离线 OCR').fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Blank()
                Text(this.capText(this.capability.ocr))
                  .fontSize(12)
                  .fontColor(this.capability.ocr ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').height(30)
              Row() {
                Text('NFC 标签').fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Blank()
                Text(this.capText(this.capability.nfcTag))
                  .fontSize(12)
                  .fontColor(this.capability.nfcTag ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').height(30)
              Row() {
                Text('NFC 开关').fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Blank()
                Text(this.capText(this.capability.nfcOpen))
                  .fontSize(12)
                  .fontColor(this.capability.nfcOpen ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').height(30)
              Row() {
                Text('扫码').fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Blank()
                Text(this.capText(this.capability.scanCode))
                  .fontSize(12)
                  .fontColor(this.capability.scanCode ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').height(30)
              Row() {
                Text('代理提醒').layoutWeight(1).fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Text(this.capText(this.capability.reminderAgent)).fontSize(12).flexShrink(0)
                  .fontColor(this.capability.reminderAgent ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').constraintSize({ minHeight: 30 })
              Row() {
                Text('系统通知').layoutWeight(1).fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Text(this.capability.notificationEnabled ? '已开启' : '未开启').fontSize(12).flexShrink(0)
                  .fontColor(this.capability.notificationEnabled ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').constraintSize({ minHeight: 30 })
              Row() {
                Text('系统日历导出').layoutWeight(1).fontSize(13).fontColor(this.colors().TEXT_MAIN)
                Text(this.capText(this.capability.calendarExport)).fontSize(12).flexShrink(0)
                  .fontColor(this.capability.calendarExport ? this.colors().GREEN : this.colors().TEXT_AUX)
              }.width('100%').constraintSize({ minHeight: 30 })
              Text('最近提醒同步 · ' + this.syncSummary).width('100%').fontSize(12).lineHeight(18)
                .fontColor(this.colors().TEXT_SUB).margin({ top: 4, bottom: 6 })
            }
            .width('100%')

            Row() {
              Text('已贴 NFC 统计')
                .fontSize(13)
                .fontColor(this.colors().TEXT_MAIN)
              Blank()
              Text(`${this.boundSpaceNfcCount()} 处收纳处 · ${this.boundBoxNfcCount()} 个收纳盒`)
                .fontSize(12)
                .fontColor(this.totalBoundNfcCount() > 0 ? this.colors().GREEN : this.colors().TEXT_AUX)
            }
            .width('100%')

            Row({ space: 10 }) {
              Text('沙盒自检')
                .layoutWeight(1)
                .height(38)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .textAlign(TextAlign.Center)
                .backgroundColor(this.colors().INPUT_BG)
                .fontColor(this.colors().TEXT_SUB)
                .borderRadius(12)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.onSelfCheck();
                })
              Text('重新探测')
                .layoutWeight(1)
                .height(38)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .textAlign(TextAlign.Center)
                .backgroundColor(this.colors().INPUT_BG)
                .fontColor(this.colors().TEXT_SUB)
                .borderRadius(12)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.refreshCapability();
                })
            }
            .width('100%')

            Text('打开 NFC 管理与模拟面板')
              .width('100%')
              .height(40)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .fontColor(this.colors().PRIMARY)
              .borderRadius(12)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.openNfcMenu();
              })
            }
            .width('100%')
            .transition(Motion.expandTransition())
          }
        }
        .width('100%')
        .padding(16)
        .borderRadius(20)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE })
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({
        left: this.isWide ? 28 : 18,
        right: this.isWide ? 28 : 18,
        top: this.isWide ? 22 : (this.safeTopVp + 14),
        bottom: this.isWide ? Math.max(28, this.safeBottomVp + 20) : Math.max(98, this.safeBottomVp + 90)
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .transition(this.tabTransition())
  }

  @Builder
  ScanPicker() {
    Stack() {
      Column()
        // 略大于屏幕，避免整框缩放/上移转场时在边缘露出缝隙
        .width('112%')
        .height('112%')
        .backgroundColor(this.colors().SCRIM)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          this.showScanPicker = false;
        })
      Column({ space: 12 }) {
        Text('选择收纳处或收纳盒')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().TEXT_MAIN)
        Scroll() {
          Column({ space: 4 }) {
            if (this.spaces.length > 0) {
              Text('收纳处')
                .fontSize(11)
                .fontColor(this.colors().TEXT_AUX)
                .margin({ top: 2, bottom: 2 })
              ForEach(this.spaces, (space: SpaceWithBoxes) => {
                Row() {
                  Text('收纳处')
                    .fontSize(11)
                    .fontColor(space.accentColor)
                    .backgroundColor(this.colors().CHIP_BG)
                    .borderRadius(6)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .flexShrink(0)
                  Text((space.isLocked === 1 ? '🔒 ' : '') + `${space.name} · ${space.boxes.length} 盒`)
                    .fontSize(13)
                    .lineHeight(18)
                    .fontColor(this.colors().TEXT_MAIN)
                    .textAlign(TextAlign.Start)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .wordBreak(WordBreak.BREAK_ALL)
                    .margin({ left: 10 })
                    .layoutWeight(1)
                    .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                      this.showSpaceDetail(space);
                    }))
                }
                .width('100%')
                .constraintSize({ minHeight: 42 })
                .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                .borderRadius(10)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.showScanPicker = false;
                  this.focusSpaceById(space.id);
                })
              }, (space: SpaceWithBoxes): string => this.themeRev + '_' + (`scan_sp_${this.spaceRenderKey(space)}`))
            }
            if (this.allBoxes.length > 0) {
              Text('收纳盒')
                .fontSize(11)
                .fontColor(this.colors().TEXT_AUX)
                .margin({ top: 8, bottom: 2 })
              ForEach(this.allBoxes, (box: BoxSummary) => {
                Row() {
                  Text(box.codeLabel)
                    .fontSize(11)
                    .fontColor(box.colorTag)
                    .backgroundColor(this.colors().CHIP_BG)
                    .borderRadius(6)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .flexShrink(0)
                  Text((box.isLocked === 1 || this.findSpacePreview(box.spaceId)?.isLocked === 1 ? '🔒 ' : '') +
                    `${box.name} · ${box.spaceName}`)
                    .fontSize(13)
                    .lineHeight(18)
                    .fontColor(this.colors().TEXT_MAIN)
                    .textAlign(TextAlign.Start)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .wordBreak(WordBreak.BREAK_ALL)
                    .margin({ left: 10 })
                    .layoutWeight(1)
                    .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                      this.showBoxDetail(box);
                    }))
                }
                .width('100%')
                .constraintSize({ minHeight: 42 })
                .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                .borderRadius(10)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.showScanPicker = false;
                  this.openBox(box.id);
                })
              }, (box: BoxSummary): string => this.themeRev + '_' + (this.boxRenderKey(box, 'scan_bx')))
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .constraintSize({ maxHeight: 320 })
      }
      .width('86%')
      .constraintSize({ maxWidth: 420 })
      .padding(20)
      .borderRadius(22)
      .backgroundColor(this.colors().CARD_BG)
      .shadow({ radius: 24, color: this.colors().SHADOW_COLOR, offsetY: 8 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    // 与普通弹窗一致：0.96→1、上移 10vp、淡入 220ms；关闭 170ms
    .transition(Motion.dialogTransition())
  }

  @Builder
  MainContent() {
    // Stack 让新旧 Tab 内容重叠交叉淡化，避免退出中的旧内容把新内容挤离视口
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.currentTab === 0) {
        this.SpaceTab()
      } else if (this.currentTab === 1) {
        this.ExpiryTab()
      } else if (this.currentTab === 2) {
        this.SearchTab()
      } else {
        this.BackupTab()
      }
    }
    .width('100%')
    .height('100%')
  }

  private privacyChanged(): void {
    this.syncBackupKnock();
    if (this.privacyCovered) {
      this.stopVoiceRuntime();
      this.clearVoicePanelState();
    }
    if (!this.privacyCovered && this.bootDone) this.consumePendingRoute();
  }

  @StorageProp('privacyCovered') @Watch('privacyChanged') privacyCovered: boolean = false;

  build() {
    Stack() {
      this.pageBody()
      if (this.privacyCovered) {
        PrivacyLockOverlay()
      }
    }.width('100%').height('100%')
  }

  @Builder
  private pageBody() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      if (this.isWide) {
        Row() {
          this.DesktopSidebar()
          Column() {
            this.MainContent()
          }
          .layoutWeight(1)
          .height('100%')
          if (this.currentTab === 0 && columnCount(this.rootWidth) === 3 && !this.privacyCovered) {
            WideBoxInspectorPanel({
              box: this.inspectorBox(), revision: this.inspectorRevision, filesDir: this.filesDir,
              onDrag: (raw: string) => { this.activeDrag = raw; },
              onDetail: (box: BoxSummary) => { this.openBox(box.id); },
              onShare: (box: BoxSummary) => { this.knock.manual(this.getUIContext(), box.id); },
              onLabels: (box: BoxSummary) => { this.openTagStudio(TagTargetType.BOX, box.id, 1); }
            })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().PAGE_BG)
      } else {
        Stack({ alignContent: Alignment.Bottom }) {
          Column() {
            this.MainContent()
          }
          .width('100%')
          .height('100%')

          if (this.shouldShowSmartGripVoiceFab()) {
            Row() {
              Stack({ alignContent: Alignment.Center }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.voiceListening ? $r('sys.symbol.waveform') : $r('sys.symbol.mic_fill'))
                    .fontSize(22)
                    .fontColor([this.voiceListening ? this.colors().ON_PRIMARY : this.colors().PRIMARY])
                }
                .width(52)
                .height(52)
                .borderRadius(26)
                .backgroundColor(this.voiceListening ? this.colors().PRIMARY : this.colors().SURFACE_ELEVATED)
                .border({ width: 1.2, color: this.voiceListening ? this.colors().PRIMARY : this.colors().PRIMARY_BORDER })
              }
              .width(52)
              .height(52)
              .translate({ x: this.smartGripFabOffsetX() })
              .animation({ duration: Motion.reduced() ? 0 : 280, curve: Curve.FastOutSlowIn })
              .accessibilityText(this.voiceListening ? '停止语音收音' : '语音搜索与指令')
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onSmartGripVoiceFabClick();
              })
            }
            .width('100%')
            .justifyContent(FlexAlign.Start)
            .padding({
              left: 16,
              right: 16,
              bottom: Math.max(10, this.safeBottomVp + 4) + 66 + 12
            })
            .hitTestBehavior(HitTestMode.Transparent)
          }

          Column() {
            this.FloatingBottomDock()
          }
          .width('100%')
          .padding({
            left: 14,
            right: 14,
            bottom: Math.max(10, this.safeBottomVp + 4)
          })
          .opacity(this.showSplash ? this.splashChromeOpacity : 1)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().PAGE_BG)
      }

      if (this.showNfcMenu) {
        NfcActionMenuSheet({
          onOpenLabelBatch: () => this.openLabelBatch(),
          onOpenNfcBatch: () => this.openNfcBatch(),
          spaces: this.spaces,
          boxes: this.allBoxes,
          safeBottomVp: this.safeBottomVp,
          isWide: this.isWide,
          onClose: () => {
            this.closeNfcMenu();
          },
          onSimulateTarget: (targetType: TagTargetType, targetId: string, name: string) => {
            this.simulateNfcTarget(targetType, targetId, name);
          },
          onOpenTagStudio: (targetType: TagTargetType, targetId: string, tagMode: number) => {
            this.openTagStudio(targetType, targetId, tagMode);
          },
          onOpenTarget: (targetType: TagTargetType, targetId: string) => {
            if (targetType === TagTargetType.SPACE) {
              this.focusSpaceById(targetId);
            } else {
              this.openBoxChecked(targetId);
            }
          },
          onWriteSuccess: () => {
            DataChangeSignal.markNfcChanged();
            this.reloadAll();
          },
          onCreateSpace: () => {
            this.openCreateSpace();
          }
        })
      }

      if (this.showSpaceEdit) {
        SpaceEditDialog({
          initialLocked: this.findSpacePreview(this.editingSpaceId)?.isLocked === 1,
          initialName: this.editSpaceName,
          initialIcon: this.editSpaceIcon, initialColor: this.editSpaceColor,
          dialogTitle: this.editingSpaceId.length > 0 ? '编辑收纳处' : '新建收纳处',
          showDelete: this.editingSpaceId.length > 0,
          onCancel: () => {
            this.showSpaceEdit = false;
          },
          onConfirm: (name: string, color: string, icon: string, locked: boolean) => {
            this.commitSpace(name, color, icon, locked);
          },
          onDelete: () => {
            this.requestDeleteSpace();
          }
        })
      }

      if (this.showBoxEdit) {
        BoxEditDialog({
          initialLocked: this.findBoxSummary(this.editingBoxId)?.isLocked === 1,
          initialName: this.editBoxName,
          initialCode: this.editBoxCode,
          initialLocation: this.editBoxLocation,
          initialIcon: this.editBoxIcon, initialColor: this.editBoxColor,
          dialogTitle: this.editingBoxId.length > 0 ? '编辑收纳盒' : '新建收纳盒',
          showDelete: this.editingBoxId.length > 0,
          onCancel: () => {
            this.showBoxEdit = false;
          },
          onConfirm: (name: string, code: string, location: string, color: string, icon: string, locked: boolean) => {
            this.commitBox(name, code, location, color, icon, locked);
          },
          onDelete: () => {
            this.requestDeleteBox();
          }
        })
      }

      if (this.showScanPicker) {
        this.ScanPicker()
      }

      // 统一卡片长按二级菜单：预览 + 背景模糊 + 快捷菜单（全屏覆盖层）
      if (this.cardMenuTarget !== null) {
        CardContextMenuOverlay({
          open: this.cardMenuOpen,
          target: this.cardMenuTarget,
          screenW: this.rootWidth,
          screenH: this.rootHeight,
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

      // 移动收纳盒：选择目标收纳处
      if (this.moveBoxId.length > 0) {
        MoveBoxDialog({
          boxName: this.moveBoxName,
          currentSpaceId: this.moveBoxSourceSpaceId,
          spaces: this.spaces,
          busy: this.moveBoxBusy,
          errorText: this.moveBoxError,
          onCancel: (): void => {
            this.cancelMoveBox();
          },
          onConfirm: (targetSpaceId: string): void => {
            this.confirmMoveBox(targetSpaceId);
          }
        })
      }

      // 持久化排序模式：收纳处 / 收纳盒
      if (this.sortScope.length > 0) {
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
            this.commitSort(orderedIds);
          }
        })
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

      if (this.showOnboarding) {
        OnboardingOverlay({
          isWide: this.isWide,
          safeTopVp: this.safeTopVp,
          safeBottomVp: this.safeBottomVp,
          isReplay: this.onboardingIsReplay,
          onStepChange: (step: number, linkedTab: number) => {
            this.onOnboardingStepChange(step, linkedTab);
          },
          onFinish: () => {
            this.closeOnboarding(true);
          },
          onSkip: () => {
            this.closeOnboarding(true);
          }
        })
      }

      if (this.showSplash) {
        WujiSplashOverlay({
          isWide: this.isWide,
          onRevealChrome: () => {
            this.getUIContext().animateTo({ duration: Motion.d(Motion.SPLASH_CHROME_ENTER_MS), curve: Curve.EaseOut }, () => {
              this.splashChromeOpacity = 1;
            });
          },
          onRevealContent: () => {
            this.getUIContext().animateTo({ duration: Motion.d(Motion.SPLASH_CONTENT_ENTER_MS), curve: Curve.EaseOut }, () => {
              this.splashContentOpacity = 1;
            });
          },
          onFinished: () => {
            this.showSplash = false;
            if (this.pendingFirstLaunchGuide) {
              this.pendingFirstLaunchGuide = false;
              this.openOnboarding(false);
            }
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

      if (this.showCategories) {
        CategoryManagerSheet({ onClose: (keyword: string) => {
          this.showCategories = false;
          this.searchDirty = true;
          if (keyword) {
            this.searchKeyword = keyword;
            this.selectTab(2);
          }
        } })
      }
      if (this.showAppearance) {
        AppearanceSettingsSheet({ binding: $showAppearanceBinding, onClose: () => this.setAppearanceVisible(false) })
      }
      if (this.showRecentDeleted) {
        RecentDeletedOverlay({
          records: this.deletedRecords,
          busyId: this.recentBusyId,
          safeTopVp: this.safeTopVp,
          safeBottomVp: this.safeBottomVp,
          onClose: () => {
            this.closeRecentDeleted();
          },
          onRestore: (recordId: string) => {
            this.restoreFromDeleted(recordId);
          },
          onAskPermanentDelete: (recordId: string) => {
            this.askPermanentDelete(recordId);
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
          onCancel: () => {
            this.cancelDeleteConfirm();
          },
          onConfirm: () => {
            this.confirmDelete();
          }
        })
      }

      if (this.purgeTarget !== null) {
        DeleteConfirmDialog({
          title: '永久删除',
          targetName: this.purgeTarget.targetName,
          lines: this.purgeConfirmLines(),
          hint: '永久删除后无法找回，请再次确认。',
          confirmLabel: '确认永久删除',
          dangerColor: this.colors().BRICK,
          busy: this.purgeBusy,
          errorText: this.purgeError,
          onCancel: () => {
            this.cancelPermanentDelete();
          },
          onConfirm: () => {
            this.confirmPermanentDelete();
          }
        })
      }

      if (this.showReminders) {
        ReminderSettingsSheet({
          isWide: this.isWide,
          onClose: () => { this.closeReminders(); },
          onChange: () => { this.refreshCapability(); },
          onBatch: () => {
            this.expiryDirty = true;
            this.searchDirty = true;
            this.reloadAll();
          }
        })
      }
      // 全屏端侧离线收音与实时字幕同步浮层
      if (this.isVoiceOverlayActive()) {
        VoiceListeningOverlay({
          phase: this.voiceOverlayPhase.length > 0 ? this.voiceOverlayPhase : 'listening',
          transcript: this.voiceLiveTranscript,
          safeTopVp: this.safeTopVp,
          safeBottomVp: this.safeBottomVp,
          isWide: this.isWide,
          onFinish: () => {
            this.finishVoiceListening();
          },
          onCancel: () => {
            this.stopVoiceRuntime();
          }
        })
      }

      // 二级帮助半屏弹层：位于所有弹窗 / 面板之上，返回键与 Esc 已在 onBackPress / handleKeyEvent 中优先关闭
      if (this.helpTopicId.length > 0) {
        HelpOverlay({
          topicId: this.helpTopicId,
          isWide: this.isWide,
          onClose: () => {
            HelpCenter.close();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().PAGE_BG)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .focusable(true)
    .defaultFocus(true)
    .onKeyEvent((event: KeyEvent) => {
      this.handleKeyEvent(event);
    })
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const w: number = Number(newValue.width);
      const h: number = Number(newValue.height);
      if (!Number.isNaN(w) && w > 0) {
        this.rootWidth = w;
        if (!Number.isNaN(h) && h > 0) {
          this.rootHeight = h;
        }
        const nextWide: boolean = columnCount(w) >= 2;
        const widthChanged: boolean = this.lastRootWidth < 0 || Math.abs(w - this.lastRootWidth) > 0.5;
        this.lastRootWidth = w;
        this.isWide = nextWide;
        if (widthChanged) {
          // 旋转 / 窗口宽度变化：立即校准导航指示器（取消进行中的旧弹簧与回弹定时器）
          this.syncDockIndicator(false, this.currentTab, this.currentTab);
        }
      }
    })
    .visibility(this.privacyCovered ? Visibility.Hidden : Visibility.Visible)
  }
}
