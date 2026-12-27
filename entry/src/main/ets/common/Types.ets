export enum ExpiryLevel {
  NONE = 0,
  SAFE = 1,
  SOON = 2,
  EXPIRED = 3
}

export enum TagTargetType {
  SPACE = 0,
  BOX = 1
}

export enum ScanOutcomeStatus {
  SUCCESS = 0,
  CANCELLED = 1,
  UNAVAILABLE = 2,
  INVALID_CODE = 3
}

export interface ScanBoxOutcome {
  status: ScanOutcomeStatus;
  targetType: TagTargetType;
  boxId: string;
  spaceId: string;
  message: string;
}

export interface RouteTarget {
  targetType: TagTargetType;
  boxId: string;
  spaceId: string;
}

export interface NfcBindingTarget {
  targetType: TagTargetType;
  id: string;
  name: string;
  subtitle: string;
  codeLabel: string;
  accentColor: string;
  nfcUid: string;
  nfcBoundAt: number;
  itemCount: number;
  boxCount: number;
}

export interface NfcBindOutcome {
  migratedFromName: string;
  migratedFromType: number;
}

export interface CategoryEntity {
  id: string;
  name: string;
  color: string;
  iconKey: string;
  defaultRemindDays: number;
  isBuiltin: number;
  sortOrder: number;
  createdAt: number;
  updatedAt: number;
}

export type AttachmentKind = 'original' | 'manual' | 'invoice' | 'warranty' | 'other';

export interface AttachmentMeta {
  id: string;
  path: string;
  kind: AttachmentKind;
  caption: string;
  createdAt: number;
  width: number;
  height: number;
  sizeBytes: number;
}

export interface SpaceEntity {
  isLocked?: number;
  mapImagePath?: string;
  id: string;
  name: string;
  iconKey: string;
  accentColor: string;
  sortOrder: number;
  nfcUid: string;
  nfcBoundAt: number;
  createdAt: number;
  updatedAt: number;
}

export interface BoxEntity {
  isLocked?: number;
  iconKey?: string;
  mapX?: number;
  mapY?: number;
  id: string;
  spaceId: string;
  name: string;
  codeLabel: string;
  colorTag: string;
  locationNote: string;
  nfcUid: string;
  nfcBoundAt: number;
  sortOrder: number;
  createdAt: number;
  updatedAt: number;
}

export interface ExpiryInput {
  expiryDate: number;
  openedAt?: number;
  paoMonths?: number;
}

export interface ItemEntity extends ExpiryInput {
  tagsJson?: string;
  attachmentsJson?: string;
  stickerStyleJson?: string;
  stickerSourcePath?: string;
  id: string;
  boxId: string;
  name: string;
  category: string;
  quantity: number;
  stickerPath: string;
  isFallbackSticker: number;
  minQuantity?: number;
  loanStatus?: number;
  loanTo?: string;
  loanDueAt?: number;
  remindDays: number;
  note: string;
  sortOrder: number;
  createdAt: number;
  updatedAt: number;
}

export interface FormBindingEntity {
  formName?: string;
  targetBoxId?: string;
  targetSpaceId?: string;
  formId: string;
  dimension: string;
  updatedAt: number;
}

export interface BoxSummary extends BoxEntity {
  spaceName: string;
  itemCount: number;
  alertCount: number;
  previewStickers: Array<string>;
}

export interface SpaceWithBoxes extends SpaceEntity {
  boxes: Array<BoxSummary>;
  totalItems: number;
}

export interface SearchHitItem {
  item: ItemEntity;
  boxId: string;
  boxName: string;
  boxCode: string;
  spaceId: string;
  spaceName: string;
  expiryLevel: ExpiryLevel;
  daysLeft: number;
}

export interface WidgetAlertRow {
  itemId: string;
  boxId: string;
  name: string;
  boxName: string;
  daysText: string;
  isExpired: boolean;
}

export interface WidgetFormData {
  expiredCount: number;
  soonCount: number;
  totalTracked: number;
  updatedLabel: string;
  alerts: Array<WidgetAlertRow>;
  formDimension: string;
}

export interface StickerProcessResult {
  stickerSourceRelPath?: string;
  styleJson?: string;
  stagedStickerPath?: string;
  stagedSourcePath?: string;
  usedSegmentation?: boolean;
  stickerRelPath: string;
  isFallback: boolean;
  message: string;
}

export interface BackupManifest {
  categories?: CategoryEntity[];
  attachmentFiles?: string[];
  mapFiles?: string[];
  stickerSourceFiles?: string[];
  schemaVersion: number;
  appVersion: string;
  exportedAt: number;
  spaces: Array<SpaceEntity>;
  boxes: Array<BoxEntity>;
  items: Array<ItemEntity>;
  stickerFiles: Array<string>;
}

export interface RestoreSummary {
  cancelled: boolean;
  spaceCount: number;
  boxCount: number;
  itemCount: number;
  stickerCount: number;
}

export enum RestoreProgress {
  NONE = 0,
  PREPARING = 1,
  STICKERS_READY = 2,
  DB_COMMITTED = 3,
  COMPLETED = 4,
  ABORTED = 5
}

export enum RestoreStage {
  IDLE = 0,
  CHECKING = 1,
  SNAPSHOT = 2,
  STICKERS = 3,
  DATA = 4,
  FINISHING = 5
}

export interface RestoreJobEntity {
  taskId: string;
  createdAt: number;
  updatedAt: number;
  snapshotDir: string;
  sourceLabel: string;
  newStickerPaths: Array<string>;
  cleanupCandidates: Array<string>;
  progress: number;
  errorMessage: string;
}

export interface BackupPreviewInfo {
  schemaVersion: number;
  appVersion: string;
  exportedAt: number;
  spaceCount: number;
  boxCount: number;
  itemCount: number;
  stickerCount: number;
}

export interface BackupIssue {
  code: string;
  message: string;
}

export interface ImportPreparation {
  taskId: string;
  cancelled: boolean;
  ok: boolean;
  issues: Array<BackupIssue>;
  preview: BackupPreviewInfo | null;
}

export interface RestoreOutcome {
  success: boolean;
  cancelled: boolean;
  message: string;
  failedStage: number;
  dataState: string;
  cleanupPending: boolean;
  summary: RestoreSummary;
  taskId: string;
}

export interface SnapshotInfo {
  taskId: string;
  createdAt: number;
  spaceCount: number;
  boxCount: number;
  itemCount: number;
  stickerCount: number;
}

export interface ExpiryStat {
  expiredCount: number;
  soonCount: number;
  safeCount: number;
  noneCount: number;
  totalTracked: number;
}

export interface OcrExpiryResult {
  expirySource?: 'explicit' | 'mfg_plus_shelf' | 'fallback' | 'none';
  mfgTimestamp?: number;
  shelfLifeLabel?: string;
  suggestedPaoMonths?: number;
  candidateNames?: string[];
  rawText: string;
  timestamp: number;
  message: string;
}

export interface HardwareCapability {
  subjectSegmentation: boolean;
  ocr: boolean;
  nfcTag: boolean;
  scanCode: boolean;
  nfcOpen: boolean;
  reminderAgent: boolean;
  notificationEnabled: boolean;
  calendarExport: boolean;
}

export interface NfcWriteResult {
  locked?: boolean;
  lockMessage?: string;
  success: boolean;
  uidHex: string;
  message: string;
}

export interface RouteParams {
  unlockKeys?: string[];
  initialLabelTemplate?: string;
  initialBatchSpaceId?: string;
  focusBoxId?: string;
  boxId?: string;
  spaceId?: string;
  itemId?: string;
  tagMode?: number;
  targetType?: number;
  /** 跳转前已有数据的轻量预览：用于首帧直接渲染完整布局，避免路由转场中途异步回填导致整页重建停顿 */
  boxPreview?: BoxSummary;
  spacePreview?: SpaceWithBoxes;
  itemPreview?: ItemEntity;
}

// ---------------------------------------------------------------------------
// P0-2 删除数据保护：最近删除、删除影响预览、恢复/永久删除结果
// ---------------------------------------------------------------------------

export class DeleteKinds {
  static readonly SPACE: string = 'space';
  static readonly BOX: string = 'box';
  static readonly ITEM: string = 'item';
}

export interface DeletedPayload {
  spaces: Array<SpaceEntity>;
  boxes: Array<BoxEntity>;
  items: Array<ItemEntity>;
}

export interface DeletedRecordEntity {
  id: string;
  deleteType: string;
  targetId: string;
  targetName: string;
  parentSpaceId: string;
  parentBoxId: string;
  deletedAt: number;
  boxCount: number;
  itemCount: number;
  quantityTotal: number;
  stickerPaths: Array<string>;
  payload: DeletedPayload;
}

export interface DeletePreview {
  kind: string;
  targetId: string;
  title: string;
  targetName: string;
  lines: Array<string>;
  signature: string;
}

export interface DeleteConfirmState {
  visible: boolean;
  preview: DeletePreview | null;
  busy: boolean;
  errorText: string;
}

export interface DeletedRestoreOutcome {
  success: boolean;
  code: string;
  message: string;
  recordId: string;
}

export interface PermanentDeleteDependent {
  recordId: string;
  deleteType: string;
  targetName: string;
  reason: string;
}

export interface PermanentDeleteOutcome {
  success: boolean;
  recordExisted: boolean;
  deletedRecord: boolean;
  cleanedFiles: number;
  keptReferencedFiles: number;
  failedFiles: number;
  message: string;
  blocked: boolean;
  dependents: Array<PermanentDeleteDependent>;
}

export class DeleteAttemptReasons {
  static readonly OK: string = 'ok';
  static readonly SIGNATURE_MISMATCH: string = 'signature_mismatch';
  static readonly NOT_FOUND: string = 'not_found';
}

export interface DeleteAttemptResult {
  success: boolean;
  reason: string;
  message: string;
  record: DeletedRecordEntity | null;
  preview: DeletePreview | null;
}

export interface StickerCleanupResult {
  cleaned: number;
  keptReferenced: number;
  failed: number;
}

export interface RestoreValidation {
  ok: boolean;
  code: string;
  message: string;
}

// ---------------------------------------------------------------------------
// 阶段二：统一卡片长按菜单、拖拽排序、移动位置
// ---------------------------------------------------------------------------

export class CardKinds {
  static readonly SPACE: string = 'space';
  static readonly BOX: string = 'box';
  static readonly ITEM: string = 'item';
}

export interface CardRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** 长按/右键菜单触发来源：用于决定共享元素起始缩放，避免未按压的右键从 0.965 跳变 */
export class CardTriggerSources {
  static readonly TOUCH_LONG_PRESS: string = 'touch_long_press';
  static readonly MOUSE_RIGHT: string = 'mouse_right';
  static readonly KEYBOARD: string = 'keyboard';
  static readonly OTHER: string = 'other';
}

/**
 * 卡片手势触发快照：
 * - layoutRect 为未施加按压缩放的布局矩形；
 * - visualRect 为按当前实际缩放后的视觉矩形；
 * - scale 为触发瞬间原卡片实际显示缩放（触摸长按=当前按压比例，右键/键盘=1.0）。
 */
export interface CardTriggerInfo {
  source: string;
  layoutRect: CardRect;
  visualRect: CardRect;
  scale: number;
}

/**
 * 长按卡片后交给全屏二级菜单的上下文数据：
 * 既包含预览卡片渲染所需字段，也包含业务操作所需标识与卡片原始屏幕矩形（vp，相对窗口）。
 */
export interface CardMenuTarget {
  loanActive?: boolean;
  iconKey?: string;
  kind: string;
  id: string;
  parentId: string;
  spaceName: string;
  boxName: string;
  title: string;
  subtitle: string;
  accentColor: string;
  codeLabel: string;
  locationNote: string;
  metaText: string;
  nfcBound: boolean;
  itemCount: number;
  alertCount: number;
  stickerUri: string;
  hasImage: boolean;
  /** 贴纸图片是否已经在当前页面呈现/缓存：true 立即复用，false 延迟到浮起动画结束后再加载 */
  imageWarm: boolean;
  quantity: number;
  badgeText: string;
  badgeLevel: number;
  tilt: number;
  rect: CardRect;
  /** 图片根目录：共享视觉组件复用收纳盒贴纸预览时解析 file:// 路径 */
  filesDir: string;
  /** 触发长按时的真实展开/折叠状态，悬浮副本与源卡片保持同一视觉状态 */
  expandedState: boolean;
  /** 收纳处摘要的收纳盒数量（悬浮摘要视觉复用） */
  boxCount: number;
  /** 收纳盒完整数据快照（悬浮层直接复用 BoxCardVisual） */
  boxSnapshot: BoxSummary | null;
  /** 触发时原卡片的真实聚焦状态（保留绿色聚焦边框，与列表一致） */
  focusedState: boolean;
  /** 触发瞬间原卡片实际视觉矩形（含按压缩放等变换） */
  visualRect: CardRect;
  /** 触发来源：touch_long_press / mouse_right / keyboard / other */
  triggerSource: string;
  /** 触发瞬间原卡片实际显示缩放（0.965 按压态或 1.0 常规态） */
  triggerScale: number;
}

export interface MoveOutcome {
  success: boolean;
  code: string;
  message: string;
}

export interface SortableCardData {
  id: string;
  title: string;
  subtitle: string;
  badgeText: string;
  accentColor: string;
  leadingText: string;
  imageUri: string;
  hasImage: boolean;
}

export enum ReminderNodePolicy {
  SOON_ONLY = 0,
  SOON_AND_DUE = 1,
  THREE_STAGE = 2
}

export interface ReminderSettings {
  enabled: boolean;
  notifyHour: number;
  notifyMinute: number;
  nodePolicy: ReminderNodePolicy;
  categoryDefaults: Record<string, number>;
}

export interface ReminderScheduleSlot {
  dayKey: string;
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  triggerAt: number;
  notificationId: number;
  title: string;
  content: string;
  itemCount: number;
  targetBoxId: string;
  targetUri: string;
}

export interface ReminderSyncReport {
  status: string;
  scheduledCount: number;
  nextTriggerAt: number;
  message: string;
  updatedAt: number;
}

export interface CalendarExportResult {
  success: boolean;
  cancelled: boolean;
  eventId: number;
  message: string;
}
