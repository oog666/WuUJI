import { ExpiryInput } from '../common/Types';
import { effectiveExpiryDate, effectiveExpirySource } from '../common/InventoryRules';
import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';
import { AttachmentsCard, AttachmentPreview } from '../components/AttachmentsCard';
import { AttachmentDraft, AttachmentService } from '../services/AttachmentService';
import { decodeAttachmentsJson, encodeAttachmentsJson, remainingAttachmentQuota } from '../common/AttachmentRules';
import { AttachmentMeta } from '../common/Types';
import { StickerStudioSheet } from '../components/StickerStudioSheet';
import { FeatureGate, FeatureKeys } from '../common/FeatureGate';
import { StickerProcessResult } from '../common/Types';
import { decodeStickerStyle } from '../common/StickerStyleRules';
import { CategoryEntity } from '../common/Types';
import { TagCount, normalizeTags, decodeTagsJson, encodeTagsJson } from '../common/CategoryTagRules';
import { ThemePalette } from '../common/ThemeCatalog';
import { KeyCode } from '@kit.InputKit';
import { Context } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileUri } from '@kit.CoreFileKit';
import { AppColors, BackupLimits, CategoryCatalog, PathConstants } from '../common/Constants';
import { DeleteAttemptReasons, DeleteAttemptResult, DeletePreview, ItemEntity, RouteParams } from '../common/Types';
import { DateUtil } from '../common/DateUtil';
import { IdUtil } from '../common/IdUtil';
import { Motion } from '../common/Motion';
import { ExpiryReminderRules as Rules } from '../services/ExpiryReminderRules';
import { ReminderPrefsService } from '../services/ReminderPrefsService';
import { CalendarExportService } from '../services/CalendarExportService';
import { PageEntryGate } from '../common/PageEntryGate';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { StickerPipelineService } from '../services/StickerPipelineService';
import { ExpiryOcrService } from '../services/ExpiryOcrService';
import { ExpirySyncCoordinator } from '../services/ExpirySyncCoordinator';
import { DeleteConfirmDialog } from '../components/DeleteConfirmDialog';
import { HelpEntry } from '../components/HelpEntry';
import { HelpCenter, HelpOverlay } from '../components/HelpOverlay';
import { HelpTopicIds } from '../common/HelpCatalog';

@Entry
@Component
struct ItemEditPage {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @State itemName: string = '';
  @State categories: CategoryEntity[] = [];
  @State tags: string[] = [];
  @State popular: TagCount[] = [];
  @State tagDraft: string = '';
  @State categoryName: string = CategoryCatalog.UNIT_CATEGORY;
  @State minQuantity: number = 0;
  @State loanStatus: number = 0;
  @State loanTo: string = '';
  @State loanDueAt: number = 0;
  @State quantity: number = 1;
  @State noteText: string = '';
  @State attachments: AttachmentDraft[] = [];
  @State attachmentPreview: string = '';
  @State stickerSourceRelPath: string = '';
  @State stickerStyleJson: string = '';
  @State stagedStickerPath: string = '';
  @State stagedSourcePath: string = '';
  @State showStudio: boolean = false;
  @State saving: boolean = false;
  private disposed: boolean = false;
  @State stickerRelPath: string = '';
  @State isFallbackSticker: number = 0;
  @State sourceUri: string = '';
  @State previewUri: string = '';
  @State openedAt: number = 0;
  @State paoMonths: number = 0;
  @State names: string[] = [];
  @State suggestedMonths: number = 0;

  private expiryInput(): ExpiryInput {
    return { expiryDate: this.expiryEnabled ? this.expiryDate : 0, openedAt: this.openedAt, paoMonths: this.paoMonths };
  }

  @State expiryEnabled: boolean = false;
  @State expiryDate: number = 0;
  @State remindDaysValue: number = 30;
  @State remindDaysTouched: boolean = false;
  @State showCustomRemindInput: boolean = false;
  @State customRemindDraft: string = '';
  private boxNameCache: string = '';
  private spaceNameCache: string = '';
  private boxCodeCache: string = '';
  private readonly calendarSupported: boolean = CalendarExportService.isSupported();
  private exporting: boolean = false;
  @State working: boolean = false;
  @State statusText: string = '';
  @State filesDir: string = '';
  @State showDatePicker: boolean = false;
  @State showDeleteConfirm: boolean = false;
  @State deletePreview: DeletePreview | null = null;
  @State deleteBusy: boolean = false;
  @State deleteError: string = '';
  @StorageProp('safeTopVp') safeTopVp: number = 0;
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;
  /** 二级帮助当前主题（全局唯一，HelpEntry 写入，本页 HelpOverlay 渲染） */
  @StorageLink('helpTopicId') helpTopicId: string = '';
  private ctx: Context | null = null;
  private boxId: string = '';
  private itemId: string = '';
  private editing: boolean = false;
  private createdAt: number = 0;
  private loadedItemTime: number = -1;
  @State picking: boolean = false;
  private entryGate: PageEntryGate = new PageEntryGate();

  private toggleDatePicker(): void {
    const next: boolean = !this.showDatePicker;
    if (Motion.reduced()) {
      this.showDatePicker = next;
      return;
    }
    this.getUIContext().animateTo({
      duration: Motion.d(Motion.EXPAND_MS),
      curve: Curve.FastOutSlowIn
    }, () => {
      this.showDatePicker = next;
    });
  }

  private setExpiryEnabled(isOn: boolean): void {
    if (Motion.reduced()) {
      this.expiryEnabled = isOn;
      if (isOn && this.expiryDate <= 0) {
        this.expiryDate = DateUtil.addMonths(Date.now(), 3);
      }
      return;
    }
    this.getUIContext().animateTo({
      duration: Motion.d(Motion.EXPAND_MS),
      curve: Curve.FastOutSlowIn
    }, () => {
      this.expiryEnabled = isOn;
      if (isOn && this.expiryDate <= 0) {
        this.expiryDate = DateUtil.addMonths(Date.now(), 3);
      }
    });
  }

  pageTransition() {
    // 转场只做轻量位移，避免整页透明度触发离屏合成造成掉帧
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

  aboutToAppear(): void {
    const host: Context | undefined = this.getUIContext().getHostContext();
    this.ctx = host !== undefined ? host : null;
    this.filesDir = this.ctx !== null ? this.ctx.filesDir : '';
    const rawParams: Object | undefined = this.getUIContext().getRouter().getParams();
    const params: RouteParams = rawParams !== undefined ? (rawParams as RouteParams) : {};
    this.boxId = params.boxId !== undefined ? params.boxId : '';
    this.unlockKeys = params.unlockKeys ?? [];
    this.itemId = params.itemId !== undefined ? params.itemId : '';
    this.editing = this.itemId.length > 0;
    this.selectCategory(this.categoryName);
    this.loadChoices();
    this.entryGate.begin(Motion.pageEnterSettleMs());
    if (this.editing) {
      const preview: ItemEntity | undefined = params.itemPreview;
      if (preview !== undefined && preview.id === this.itemId) {
        // 列表页已带入物品快照：首帧直接填充表单，不发起异步读取，避免转场中途提交 @State 重建页面
        this.applyItem(preview);
      } else {
        this.loadExisting();
      }
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.discardAttachments();
    StickerPipelineService.discardStagedFiles([this.stagedStickerPath, this.stagedSourcePath]);
    this.entryGate.cancel();
    HelpCenter.close();
  }

  /** 离开页面（含跳转、切后台）时清理帮助状态，避免返回后残留帮助面板 */
  onPageHide(): void {
    HelpCenter.close();
  }


  private async loadChoices(): Promise<void> {
    if (!this.ctx) return;
    try {
      const categories = await SpotBoxRepository.listCategories(this.ctx);
      if (this.disposed) return;
      this.categories = categories;
      if (!this.editing) {
        const fallback = this.categories.find((c: CategoryEntity) => c.id === 'builtin_5');
        this.selectCategory(this.categories.some((c: CategoryEntity) => c.name === this.categoryName) ?
          this.categoryName : (fallback?.name ?? '其他'));
      }
      const tags = await SpotBoxRepository.listAllTags(this.ctx);
      if (!this.disposed) this.popular = tags;
    } catch {
      this.toast('分类与标签读取失败');
    }
  }

  private addTag(value: string): void {
    const tag = normalizeTags([value])[0];
    if (!tag || this.tags.length >= 10 || this.tags.includes(tag)) {
      this.toast('标签需为 1–20 字，最多 10 个且不能重复');
      return;
    }
    this.tags = this.tags.concat([tag]);
    this.tagDraft = '';
  }

  @Builder
  Tags() {
    Column({ space: 8 }) {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.tags, (tag: string) => {
          Button('#' + tag + ' ×').fontSize(13).margin(3)
            .fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
            .onClick(() => { this.tags = this.tags.filter((v: string) => v !== tag); })
        }, (tag: string): string => tag + '_' + this.themeRev)
      }
      Row({ space: 8 }) {
        TextInput({ text: this.tagDraft, placeholder: '添加标签，最多 10 个' }).layoutWeight(1)
          .fontColor(this.colors().TEXT_MAIN).placeholderColor(this.colors().TEXT_AUX)
            .caretColor(this.colors().PRIMARY).backgroundColor(this.colors().INPUT_BG)
          .onChange((s: string) => { this.tagDraft = s; }).onSubmit(() => this.addTag(this.tagDraft))
        Button('添加').backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
          .onClick(() => this.addTag(this.tagDraft))
      }.width('100%')
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.popular, (t: TagCount) => {
            if (!this.tags.includes(t.tag)) {
              Button('#' + t.tag).fontSize(13).fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().CHIP_BG)
                .onClick(() => this.addTag(t.tag))
            }
          }, (t: TagCount): string => t.tag + '_' + this.tags.includes(t.tag) + this.themeRev)
        }
      }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
    }.width('100%')
  }

  private selectCategory(category: string): void {
    const changed = this.categoryName !== category;
    this.categoryName = category;
    if ((!this.editing || changed) && !this.remindDaysTouched && this.ctx) {
      this.remindDaysValue = Rules.defaultRemindDaysForCategory(ReminderPrefsService.loadSettings(this.ctx, this.categories), category,
        this.categories.find((c: CategoryEntity) => c.name === category)?.defaultRemindDays);
    }
  }

  private setDays(days: number): void {
    this.remindDaysTouched = true;
    this.remindDaysValue = Rules.clampRemindDays(days);
    this.customRemindDraft = String(this.remindDaysValue);
  }

  private toggleCustom(open: boolean): void {
    this.getUIContext().animateTo({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.EaseOut }, () => {
      this.showCustomRemindInput = open;
    });
  }

  private reminderHint(): string {
    const start = Rules.computeRemindStartDate(effectiveExpiryDate(this.expiryInput()), this.remindDaysValue);
    const label = effectiveExpiryDate(this.expiryInput()) < DateUtil.todayStart() ? '已过期' :
      start <= DateUtil.todayStart() ? '已进入临期' : DateUtil.formatDate(start) + ' 起提醒';
    return `提前 ${this.remindDaysValue} 天 · ${label}`;
  }

  private async exportCalendar(): Promise<void> {
    if (!this.ctx || this.exporting) {
      return;
    }
    if (!this.itemName.trim() || effectiveExpiryDate(this.expiryInput()) <= 0) {
      this.toast(!this.itemName.trim() ? '请先填写物品名称' : '请先选择到期日期');
      return;
    }
    this.exporting = true;
    try {
      const box = await SpotBoxRepository.getBox(this.ctx, this.boxId);
      if (!box) {
        this.toast('未找到收纳盒，请重新打开物品');
        return;
      }
      this.boxNameCache = box.name;
      this.spaceNameCache = box.spaceName;
      this.boxCodeCache = box.codeLabel;
      const item: ItemEntity = {
        id: this.itemId, boxId: this.boxId, name: this.itemName.trim(), category: this.categoryName, tagsJson: encodeTagsJson(this.tags),
        quantity: this.quantity, note: this.noteText, expiryDate: effectiveExpiryDate(this.expiryInput()), remindDays: this.remindDaysValue,
        stickerPath: this.stickerRelPath, isFallbackSticker: this.isFallbackSticker,
        sortOrder: 0, createdAt: this.createdAt, updatedAt: Date.now()
      };
      const result = await CalendarExportService.exportItemExpiry(this.ctx, item, this.spaceNameCache,
        this.boxNameCache, this.boxCodeCache);
      this.toast(result.message);
    } catch {
      this.toast('暂时无法添加日程，请稍后重试');
    } finally {
      this.exporting = false;
    }
  }

  private applyItem(item: ItemEntity): void {
    this.boxId = item.boxId;
    this.itemName = item.name;
    this.attachments = decodeAttachmentsJson(item.attachmentsJson);
    this.tags = decodeTagsJson(item.tagsJson);
    this.categoryName = item.category;
    this.quantity = item.quantity;
    this.minQuantity = item.minQuantity ?? 0;
    this.loanStatus = item.loanStatus ?? 0;
    this.loanTo = item.loanTo ?? '';
    this.loanDueAt = item.loanDueAt ?? 0;
    this.openedAt = item.openedAt ?? 0;
    this.paoMonths = item.paoMonths ?? 0;
    this.noteText = item.note;
    this.stickerSourceRelPath = item.stickerSourcePath ?? '';
    this.stickerStyleJson = item.stickerStyleJson ?? '';
    this.stickerRelPath = item.stickerPath;
    this.isFallbackSticker = item.isFallbackSticker;
    this.expiryDate = item.expiryDate;
    this.expiryEnabled = item.expiryDate > 0;
    this.remindDaysValue = item.remindDays > 0 ? item.remindDays : 30;
    this.createdAt = item.createdAt;
    this.loadedItemTime = item.updatedAt;
    if (item.stickerPath.length > 0) {
      this.previewUri = `file://${this.filesDir}/${item.stickerPath}`;
    }
  }

  private async loadExisting(): Promise<void> {
    if (this.ctx === null) {
      return;
    }
    this.working = true;
    try {
      const item = await SpotBoxRepository.getItem(this.ctx, this.itemId);
      await this.entryGate.wait();
      if (item && !this.disposed) this.applyItem(item);
    } finally {
      if (!this.disposed) this.working = false;
    }
  }

  private toast(message: string): void {
    if (this.disposed) return;
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch {
      this.statusText = message;
    }
  }

  private studioSource(): string {
    if (this.stagedSourcePath) return this.stagedSourcePath;
    const rel = this.stickerSourceRelPath || this.stickerRelPath;
    return rel ? this.filesDir + '/' + rel : '';
  }

  private adoptPreview(result: StickerProcessResult): void {
    const png = result.stagedStickerPath ?? '';
    const jpg = result.stagedSourcePath ?? '';
    if (this.disposed || !png) {
      StickerPipelineService.discardStagedFiles([png, jpg]);
      return;
    }
    StickerPipelineService.discardStagedFiles([this.stagedStickerPath, jpg ? this.stagedSourcePath : '']);
    this.stagedStickerPath = png;
    if (jpg) {
      this.stagedSourcePath = jpg;
      this.sourceUri = jpg;
    }
    this.stickerStyleJson = result.styleJson ?? '';
    this.isFallbackSticker = result.isFallback ? 1 : 0;
    this.previewUri = 'file://' + png;
    this.names = [];
    this.suggestedMonths = 0;
    this.statusText = result.message;
  }

  private async applySource(uri: string): Promise<void> {
    if (!this.ctx || this.disposed || this.working || this.saving || this.showStudio) return;
    this.working = true;
    this.statusText = '正在生成贴纸';
    try {
      const style = decodeStickerStyle(this.stickerStyleJson);
      style.seed = Math.floor(Math.random() * 2147483645) + 1;
      this.adoptPreview(await StickerPipelineService.processImageToStage(this.ctx, uri, style));
    } catch (err) {
      if (!this.disposed) this.statusText = err instanceof Error ? err.message : '贴纸生成失败';
    } finally {
      if (!this.disposed) this.working = false;
    }
  }

  private async pickCamera(): Promise<void> {
    if (!this.ctx || this.picking || this.working) return;
    this.picking = true;
    let tempPath = '';
    try {
      tempPath = StickerPipelineService.createCameraTarget(this.ctx);
      const profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK,
        saveUri: fileUri.getUriFromPath(tempPath)
      };
      const result: cameraPicker.PickerResult = await cameraPicker.pick(
        this.ctx, [cameraPicker.PickerMediaType.PHOTO], profile);
      if (result.resultUri !== undefined && result.resultUri.length > 0) {
        await this.applySource(result.resultUri);
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.toast(`拍照不可用：${error.message}`);
    } finally {
      StickerPipelineService.discardStagedFiles([tempPath]);
      if (!this.disposed) this.picking = false;
    }
  }

  private async pickAlbum(): Promise<void> {
    if (this.picking || this.working) return;
    this.picking = true;
    try {
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const options: photoAccessHelper.PhotoSelectOptions = {
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      };
      const result: photoAccessHelper.PhotoSelectResult = await photoPicker.select(options);
      if (result.photoUris.length > 0) {
        await this.applySource(result.photoUris[0]);
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.toast(`相册不可用：${error.message}`);
    } finally {
      if (!this.disposed) this.picking = false;
    }
  }

  private async runOcr(): Promise<void> {
    if (this.working || this.saving) return;
    const uri = this.stagedSourcePath || this.sourceUri || (this.stickerSourceRelPath ? this.studioSource() : '');
    if (!uri) {
      this.toast('请先拍照或选图');
      return;
    }
    this.working = true;
    this.statusText = '正在识别包装日期中';
    const result = await ExpiryOcrService.recognizeFromUri(uri);
    if (this.disposed) return;
    this.names = result.candidateNames ?? [];
    this.suggestedMonths = result.suggestedPaoMonths ?? 0;
    if (result.timestamp > 0) {
      this.expiryDate = result.timestamp;
      this.expiryEnabled = true;
    }
    this.statusText = result.message;
    this.toast(result.message);
    this.working = false;
  }

  private applyQuickExpiry(months: number): void {
    this.expiryDate = DateUtil.addMonths(Date.now(), months);
    this.expiryEnabled = true;
  }

  private discardAttachments(): void {
    AttachmentService.discardStagedFiles(this.attachments.map((a: AttachmentDraft) => a.stagedPath ?? ''));
  }

  private async addAttachments(cameraMode: boolean): Promise<void> {
    if (!this.ctx || this.picking || this.working || this.saving || !remainingAttachmentQuota(this.attachments.length)) return;
    this.picking = true;
    try {
      const drafts = await AttachmentService.pick(this.ctx, cameraMode, this.attachments.length);
      if (this.disposed) {
        AttachmentService.discardStagedFiles(drafts.map((a: AttachmentDraft) => a.stagedPath ?? ''));
      } else {
        this.attachments = this.attachments.concat(drafts);
      }
    } catch {
      this.toast('附件添加失败，请重新选择照片');
    } finally {
      if (!this.disposed) this.picking = false;
    }
  }

  private async releaseMedia(context: Context, rel: string): Promise<void> {
    if (!rel) return;
    try {
      await SpotBoxRepository.releaseStickerIfUnreferenced(context, rel);
    } catch {
      console.warn('贴纸清理暂未完成');
    }
  }

  private async save(): Promise<void> {
    if (this.attachmentPreview || this.picking || this.saving || this.working || this.showStudio || this.disposed) return;
    if (this.tagDraft.trim()) {
      this.addTag(this.tagDraft);
      if (this.tagDraft.trim()) return;
    }
    if (this.remindDaysTouched) {
      this.setDays(this.remindDaysValue);
    }
    if (this.ctx === null) {
      return;
    }
    const trimmed: string = this.itemName.trim();
    if (trimmed.length === 0) {
      this.toast('请填写物品名称');
      return;
    }
    if (trimmed.length > BackupLimits.MAX_NAME_LENGTH) {
      this.toast(`物品名称不能超过 ${BackupLimits.MAX_NAME_LENGTH} 个字符`);
      return;
    }
    if (this.noteText.length > BackupLimits.MAX_TEXT_LENGTH) {
      this.toast(`备注不能超过 ${BackupLimits.MAX_TEXT_LENGTH} 个字符`);
      return;
    }
    const ctx = this.ctx;
    this.saving = true;
    let newSticker = '';
    let newSource = '';
    const added: string[] = [];
    const stored: AttachmentMeta[] = [];
    let saved = false;
    try {
      const current = this.editing ? await SpotBoxRepository.getItem(ctx, this.itemId) : null;
      if (this.disposed) return;
      if (this.editing && !current) throw new Error('物品不存在');
      if (current && (current.boxId !== this.boxId || current.updatedAt !== this.loadedItemTime)) {
        throw new Error('物品已变更，请重新打开核对');
      }
      if (this.stagedStickerPath) {
        newSticker = StickerPipelineService.commitStagedMedia(ctx, this.stagedStickerPath,
          PathConstants.STICKER_DIR, 'item_', '.png', added);
      }
      if (this.stagedSourcePath) {
        newSource = StickerPipelineService.commitStagedMedia(ctx, this.stagedSourcePath,
          PathConstants.STICKER_SOURCE_DIR, 'src_', '.jpg', added);
      }
      for (const a of this.attachments) {
        let path = a.path;
        if (a.stagedPath) {
          path = AttachmentService.commitStagedAttachment(ctx, a.stagedPath);
          added.push(path);
        }
        stored.push({ id: a.id, path: path, kind: a.kind, caption: a.caption, createdAt: a.createdAt,
          width: a.width, height: a.height, sizeBytes: a.sizeBytes });
      }
      const json = encodeAttachmentsJson(stored);
      if (decodeAttachmentsJson(json).length !== stored.length) throw new Error('附件信息无效，请重新添加');
      const now = Date.now();
      const entity: ItemEntity = {
        id: current?.id ?? IdUtil.uuid(), boxId: current?.boxId ?? this.boxId, name: trimmed,
        category: this.categoryName, tagsJson: encodeTagsJson(this.tags), quantity: this.quantity,
        stickerPath: newSticker || (current?.stickerPath ?? ''),
        stickerSourcePath: newSource || (current?.stickerSourcePath ?? ''),
        stickerStyleJson: newSticker ? this.stickerStyleJson : (current?.stickerStyleJson ?? ''),
        attachmentsJson: json,
        minQuantity: this.minQuantity, loanStatus: this.loanStatus, loanTo: this.loanStatus ? this.loanTo.trim() : '',
        loanDueAt: this.loanStatus ? this.loanDueAt : 0, openedAt: this.openedAt, paoMonths: this.paoMonths,
        isFallbackSticker: this.isFallbackSticker, expiryDate: this.expiryEnabled ? this.expiryDate : 0,
        remindDays: this.remindDaysValue, note: this.noteText, sortOrder: current?.sortOrder ?? 0,
        createdAt: current?.createdAt ?? (this.createdAt > 0 ? this.createdAt : now), updatedAt: now
      };
      if (current) {
        await SpotBoxRepository.updateItem(ctx, entity, this.loadedItemTime);
      } else {
        await SpotBoxRepository.insertItem(ctx, entity);
      }
      saved = true;
      this.discardAttachments();
      for (const old of decodeAttachmentsJson(current?.attachmentsJson)) {
        if (!stored.some((a: AttachmentMeta) => a.path === old.path)) await this.releaseMedia(ctx, old.path);
      }
      StickerPipelineService.discardStagedFiles([this.stagedStickerPath, this.stagedSourcePath]);
      DataChangeSignal.markItemSaved(entity.boxId, entity.id);
      if (current && current.stickerPath !== entity.stickerPath) await this.releaseMedia(ctx, current.stickerPath);
      if (current && current.stickerSourcePath !== entity.stickerSourcePath) {
        await this.releaseMedia(ctx, current.stickerSourcePath ?? '');
      }
    } catch (err) {
      if (!saved) {
        for (const rel of added) {
          if (!rel) continue;
          await this.releaseMedia(ctx, rel);
        }
        if (!this.disposed) this.toast(err instanceof Error ? err.message : '保存失败，请重试');
        return;
      }
    } finally {
      if (!saved && !this.disposed) this.saving = false;
    }
    ExpirySyncCoordinator.syncAll(ctx);
    if (this.disposed) return;
    this.toast('已保存');
    this.getUIContext().getRouter().back();
  }

  private async requestDeleteItem(): Promise<void> {
    if (this.ctx === null || !this.editing) {
      return;
    }
    try {
      const preview: DeletePreview | null = await SpotBoxRepository.getItemDeletePreview(this.ctx, this.itemId);
      if (preview === null) {
        this.toast('目标不存在或已被删除');
        return;
      }
      this.deletePreview = preview;
      this.deleteError = '';
      this.showDeleteConfirm = true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.toast(`读取删除影响范围失败：${error.message}`);
    }
  }

  private cancelDeleteConfirm(): void {
    if (this.deleteBusy) {
      return;
    }
    this.showDeleteConfirm = false;
    this.deletePreview = null;
    this.deleteError = '';
  }

  private async confirmDeleteItem(): Promise<void> {
    if (this.ctx === null || this.deletePreview === null || this.deleteBusy) {
      return;
    }
    this.deleteBusy = true;
    this.deleteError = '';
    const targetId: string = this.deletePreview.targetId;
    try {
      const fresh: DeletePreview | null = await SpotBoxRepository.getItemDeletePreview(this.ctx, targetId);
      if (fresh === null) {
        this.showDeleteConfirm = false;
        this.deletePreview = null;
        this.toast('目标已不存在或已被删除，未执行任何操作');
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
          this.toast(attempt.message);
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
      this.getUIContext().getRouter().back();
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.deleteError = `删除失败：${error.message}`;
    } finally {
      this.deleteBusy = false;
    }
  }

  onBackPress(): boolean {
    if (this.privacyCovered) return true;
    if (this.attachmentPreview) {
      this.attachmentPreview = '';
      return true;
    }
    if (this.saving) return true;
    if (this.showStudio) {
      this.showStudio = false;
      return true;
    }
    if (this.helpTopicId.length > 0) {
      HelpCenter.close();
      return true;
    }
    if (this.showDeleteConfirm) {
      if (!this.deleteBusy) {
        this.cancelDeleteConfirm();
      }
      return true;
    }
    return false;
  }

  private handleKeyEvent(event: KeyEvent): void {
    if (this.attachmentPreview) {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) this.attachmentPreview = '';
      return;
    }
    if (this.saving) return;
    if (this.showStudio) {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) this.showStudio = false;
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
    if (this.showDeleteConfirm) {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && !this.deleteBusy) {
        this.cancelDeleteConfirm();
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
    if (hasCtrl && event.keyCode === KeyCode.KEYCODE_S) {
      this.save();
    } else if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      this.getUIContext().getRouter().back();
    }
  }

  @Builder
  SectionLabel(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.colors().TEXT_SUB)
      .alignSelf(ItemAlign.Start)
      .margin({ top: 18, bottom: 8 })
  }

  @State unlockKeys: string[] = [];
  @StorageProp('privacyCovered') privacyCovered: boolean = false;

  build() {
    Stack() {
      this.pageBody()
      if (this.privacyCovered) {
        PrivacyLockOverlay({ unlockKeys: this.unlockKeys })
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
        Text(this.editing ? '编辑物品' : '添加物品')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().TEXT_MAIN)
          .margin({ left: 6 })
        Blank()
        if (this.editing) {
          Text('删除')
            .fontSize(13)
            .fontColor(this.colors().BRICK)
            .padding({ left: 10, right: 4, top: 4, bottom: 4 })
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.requestDeleteItem();
            })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({ left: 14, right: 20, top: this.safeTopVp + 10, bottom: 10 })

      Scroll() {
        Column() {
          Column() {
            // 贴纸区域标题 + 问号帮助：生成原理 / 离线 AI / 设备能力与降级统一收入帮助
            Row({ space: 2 }) {
              Text('贴纸')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_SUB)
              HelpEntry({ topicId: HelpTopicIds.ITEM_STICKER, iconSize: 15, hitSize: 30 })
              Blank()
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .margin({ bottom: 8 })

            if (this.previewUri.length > 0) {
              Image(this.previewUri)
                .width(172)
                .height(172)
                .objectFit(ImageFit.Contain)
            } else {
              Column() {
                Text('暂无贴纸')
                  .fontSize(13)
                  .fontColor(this.colors().TEXT_AUX)
              }
              .width('100%')
              .height(148)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.colors().SURFACE_SOFT)
              .borderRadius(16)
            }
            if (FeatureGate.isEnabled(FeatureKeys.STICKER_STUDIO) && this.studioSource().length > 0) {
              Button('贴纸样式 / 重切').fontSize(14).margin({ top: 8 }).enabled(!this.working)
                .fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
                .onClick(() => { this.showStudio = true; })
            }
            Row({ space: 8 }) {
              Button('拍照').enabled(!this.working)
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .backgroundColor(this.colors().PRIMARY)
                .fontColor(this.colors().ON_PRIMARY)
                .borderRadius(12)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.pickCamera();
                })
              Button('相册').enabled(!this.working)
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .backgroundColor(this.colors().PRIMARY_SOFT)
                .fontColor(this.colors().PRIMARY)
                .borderRadius(12)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.pickAlbum();
                })
            }
            .width('100%')
            .margin({ top: 12 })
            if (this.working) {
              LoadingProgress()
                .width(24)
                .height(24)
                .color(this.colors().PRIMARY)
                .margin({ top: 10 })
            }
            if (this.statusText.length > 0) {
              Text(this.statusText)
                .fontSize(12)
                .fontColor(this.colors().TEXT_SUB)
                .margin({ top: 8 })
                .textAlign(TextAlign.Center)
            }
          }
          .width('100%')
          .padding(16)
          .borderRadius(20)
          .backgroundColor(this.colors().CARD_BG)
          .border({ width: 1, color: this.colors().CARD_STROKE })

          if (FeatureGate.isEnabled(FeatureKeys.ATTACHMENTS)) {
            AttachmentsCard({
              drafts: $attachments, filesDir: this.filesDir,
              onAdd: (cameraMode: boolean) => { this.addAttachments(cameraMode); },
              onPreview: (uri: string) => { this.attachmentPreview = uri; },
              onSticker: (path: string) => { this.applySource(path); }
            }).enabled(!this.working)
          }
          this.SectionLabel('名称')
          TextInput({ text: this.itemName, placeholder: '物品名称' })
            .maxLength(BackupLimits.MAX_NAME_LENGTH)
            .height(46)
            .backgroundColor(this.colors().CHIP_BG)
            .borderRadius(14)
            .fontColor(this.colors().TEXT_MAIN)
            .placeholderColor(this.colors().TEXT_AUX)
            .caretColor(this.colors().PRIMARY)
            .onChange((value: string) => {
              this.itemName = value;
            })

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.names, (name: string) => {
              Button(name).fontSize(13).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
                .margin(3).onClick(() => { this.itemName = name; })
            }, (name: string) => name + this.themeRev)
          }
          this.SectionLabel('分类')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.categories.map((c: CategoryEntity) => c.name), (cat: string) => {
              Text(cat)
                .fontSize(13)
                .fontWeight(this.categoryName === cat ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.categoryName === cat ? this.colors().ON_PRIMARY : this.colors().TEXT_SUB)
                .backgroundColor(this.categoryName === cat ? this.colors().PRIMARY : this.colors().INPUT_BG)
                .borderRadius(999)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.selectCategory(cat);
                })
            }, (cat: string): string => this.themeRev + '_' + (`${cat}_${this.categoryName === cat ? 'on' : 'off'}`))
          }
          .width('100%')

          this.SectionLabel('标签')
          this.Tags()
          this.SectionLabel('数量')
          Row() {
            Button('-')
              .width(40)
              .height(40)
              .backgroundColor(this.colors().INPUT_BG)
              .fontColor(this.colors().TEXT_MAIN)
              .borderRadius(12)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                if (this.quantity > 0) {
                  this.quantity = this.quantity - 1;
                }
              })
            Text(`${this.quantity}`)
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
              .width(56)
              .textAlign(TextAlign.Center)
            Button('+')
              .width(40)
              .height(40)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .fontColor(this.colors().PRIMARY)
              .borderRadius(12)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                if (this.quantity < BackupLimits.MAX_QUANTITY) {
                  this.quantity = this.quantity + 1;
                }
              })
          }
          .alignSelf(ItemAlign.Start)

          if (FeatureGate.isEnabled(FeatureKeys.RESTOCK_LIST)) {
            this.SectionLabel('安全库存下限')
            TextInput({ text: this.minQuantity ? String(this.minQuantity) : '', placeholder: '0 关闭低库存提醒' })
              .type(InputType.Number).maxLength(6).fontColor(this.colors().TEXT_MAIN)
              .backgroundColor(this.colors().INPUT_BG).placeholderColor(this.colors().TEXT_AUX)
              .onChange((v: string) => { this.minQuantity = Math.min(BackupLimits.MAX_QUANTITY, Number(v) || 0); })
          }
          if (FeatureGate.isEnabled(FeatureKeys.LOAN_TRACKING)) {
            this.SectionLabel('借出 / 临时取出')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(['在位', '临时取出', '借出'], (label: string, index: number) => {
                Button(label).fontSize(14).margin(3)
                  .backgroundColor(this.loanStatus === index ? this.colors().PRIMARY : this.colors().CHIP_BG)
                  .fontColor(this.loanStatus === index ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
                  .onClick(() => { this.loanStatus = index; })
              }, (label: string) => label + this.loanStatus + '_' + this.themeRev)
            }
            if (this.loanStatus) {
              TextInput({ text: this.loanTo, placeholder: '借给谁 / 去向备注' }).maxLength(64)
                .fontColor(this.colors().TEXT_MAIN).placeholderColor(this.colors().TEXT_AUX)
                .backgroundColor(this.colors().INPUT_BG).onChange((s: string) => { this.loanTo = s; })
              Flex({ wrap: FlexWrap.Wrap }) {
                Button(this.loanDueAt ? DateUtil.formatDate(this.loanDueAt) : '预计归还日')
                  .fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().CHIP_BG).onClick(() => {
                    this.getUIContext().showDatePickerDialog({ selected: new Date(this.loanDueAt || Date.now()),
                      onDateAccept: (d: Date) => { this.loanDueAt = DateUtil.startOfDay(d.getTime()); } });
                  })
                Button('清除').fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().CHIP_BG)
                  .onClick(() => { this.loanDueAt = 0; })
                Button('归还').fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
                  .onClick(() => { this.loanStatus = 0; this.loanDueAt = 0; this.loanTo = ''; })
              }
            }
          }
          this.SectionLabel('备注')
          TextInput({ text: this.noteText, placeholder: '选填' })
            .maxLength(BackupLimits.MAX_TEXT_LENGTH)
            .height(46)
            .backgroundColor(this.colors().CHIP_BG)
            .borderRadius(14)
            .fontColor(this.colors().TEXT_MAIN)
            .placeholderColor(this.colors().TEXT_AUX)
            .caretColor(this.colors().PRIMARY)
            .onChange((value: string) => {
              this.noteText = value;
            })

          Row({ space: 2 }) {
            Text('包装有效期')
              .fontSize(14)
              .fontColor(this.colors().TEXT_MAIN)
            HelpEntry({ topicId: HelpTopicIds.ITEM_EXPIRY, iconSize: 16, hitSize: 32 })
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.expiryEnabled })
              .selectedColor(this.colors().PRIMARY)
              .onChange((isOn: boolean) => {
                // 200ms 布局过渡：下方到期设置区域淡入下滑/收起
                this.setExpiryEnabled(isOn);
              })
          }
          .width('100%')
          .margin({ top: 18 })

          if (FeatureGate.isEnabled(FeatureKeys.OCR_V2)) {
            Button('识别包装信息').backgroundColor(this.colors().GREEN_SOFT).fontColor(this.colors().GREEN)
              .onClick(() => { this.runOcr(); })
            if (this.suggestedMonths > 0) {
              Button('采纳开封后 ' + this.suggestedMonths + 'M').backgroundColor(this.colors().PRIMARY_SOFT)
                .fontColor(this.colors().PRIMARY_DEEP).onClick(() => { this.paoMonths = this.suggestedMonths; })
            }
          }
          Text('开封后保质期（PAO）' + (this.paoMonths ? ' · ' + this.paoMonths + 'M' : ''))
            .fontSize(14).fontColor(this.colors().TEXT_MAIN)
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach([0, 3, 6, 12, 18, 24], (n: number) => {
              Button(n ? n + 'M' : '关闭').fontSize(13).padding(8).margin(2)
                .fontColor(this.paoMonths === n ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
                .backgroundColor(this.paoMonths === n ? this.colors().PRIMARY : this.colors().CHIP_BG)
                .onClick(() => { this.paoMonths = n; })
            }, (n: number) => n + '_' + this.paoMonths + '_' + this.themeRev)
          }
          if (this.paoMonths > 0 || this.openedAt > 0) {
            Flex({ wrap: FlexWrap.Wrap }) {
              Button('今日开封').backgroundColor(this.colors().PRIMARY_SOFT).fontColor(this.colors().PRIMARY_DEEP)
                .onClick(() => { this.openedAt = DateUtil.todayStart(); })
              Button(this.openedAt ? DateUtil.formatDate(this.openedAt) : '选日期')
                .backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
                .onClick(() => {
                  this.getUIContext().showDatePickerDialog({ selected: new Date(this.openedAt || Date.now()), end: new Date(),
                    onDateAccept: (d: Date) => { this.openedAt = DateUtil.startOfDay(d.getTime()); } });
                })
              Button('清除').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
                .onClick(() => { this.openedAt = 0; })
            }
          }
          if (effectiveExpiryDate(this.expiryInput()) > 0) {
            Text((effectiveExpirySource(this.expiryInput()) === 'pao' ? '开封后到期 ' : '包装到期 ') +
              DateUtil.formatDate(effectiveExpiryDate(this.expiryInput()))).fontColor(this.colors().PRIMARY_DEEP)
          }
          if (this.expiryEnabled) {
            Column() {
            Row() {
              Text(this.expiryDate > 0 ? `到期日 ${DateUtil.formatDate(this.expiryDate)}` : '选择日期')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().PRIMARY)
              Blank()
              Text(this.showDatePicker ? '收起' : '修改')
                .fontSize(12)
                .fontColor(this.colors().TEXT_SUB)
            }
            .width('100%')
            .padding({ top: 12, bottom: 4 })
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.toggleDatePicker();
            })

            if (this.showDatePicker) {
              DatePicker({
                start: new Date(2020, 0, 1),
                end: new Date(2040, 11, 31),
                selected: new Date(this.expiryDate > 0 ? this.expiryDate : Date.now())
              })
                .onDateChange((value: Date) => {
                  this.expiryDate = DateUtil.startOfDay(value.getTime());
                })
                .transition(Motion.expandTransition())
            }

            Flex({ wrap: FlexWrap.Wrap }) {
              Text('+3 个月')
                .fontSize(13)
                .fontColor(this.colors().TEXT_SUB)
                .backgroundColor(this.colors().INPUT_BG)
                .borderRadius(999)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.applyQuickExpiry(3);
                })
              Text('+6 个月')
                .fontSize(13)
                .fontColor(this.colors().TEXT_SUB)
                .backgroundColor(this.colors().INPUT_BG)
                .borderRadius(999)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.applyQuickExpiry(6);
                })
              Text('+1 年')
                .fontSize(13)
                .fontColor(this.colors().TEXT_SUB)
                .backgroundColor(this.colors().INPUT_BG)
                .borderRadius(999)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.applyQuickExpiry(12);
                })
              Text('+2 年')
                .fontSize(13)
                .fontColor(this.colors().TEXT_SUB)
                .backgroundColor(this.colors().INPUT_BG)
                .borderRadius(999)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.applyQuickExpiry(24);
                })
            }
            .width('100%')
            .margin({ top: 10 })

            }.width('100%').alignItems(HorizontalAlign.Start).transition(Motion.expandTransition())
          }
          if (effectiveExpiryDate(this.expiryInput()) > 0) {
            Column() {
            Row({ space: 8 }) {
              Text('提前提醒').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN).flexShrink(0)
              Text(this.reminderHint()).layoutWeight(1).textAlign(TextAlign.End).fontSize(12)
                .lineHeight(18).fontColor(this.colors().TEXT_SUB)
            }.width('100%').margin({ top: 14, bottom: 8 })
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(Rules.PRESET_REMIND_DAYS, (days: number) => {
                Text(days + ' 天').fontSize(12).fontColor(this.remindDaysValue === days && !this.showCustomRemindInput ?
                  this.colors().CARD_BG : this.colors().TEXT_SUB)
                  .backgroundColor(this.remindDaysValue === days && !this.showCustomRemindInput ? this.colors().PRIMARY : this.colors().INPUT_BG)
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 }).margin({ right: 6, bottom: 6 }).borderRadius(16).flexShrink(0)
                  .onClick(() => {
                    this.setDays(days);
                    this.toggleCustom(false);
                  })
              }, (days: number): string => this.themeRev + '_' + (`${days}_${this.remindDaysValue === days}_${this.showCustomRemindInput}`))
              Text('自定义').fontSize(12).fontColor(this.showCustomRemindInput ||
                !Rules.PRESET_REMIND_DAYS.includes(this.remindDaysValue) ? this.colors().CARD_BG : this.colors().TEXT_SUB)
                .backgroundColor(this.showCustomRemindInput || !Rules.PRESET_REMIND_DAYS.includes(this.remindDaysValue) ?
                  this.colors().PRIMARY : this.colors().DIVIDER)
                .padding({ left: 10, right: 10, top: 8, bottom: 8 }).borderRadius(16).flexShrink(0)
                .onClick(() => {
                  this.remindDaysTouched = true;
                  this.customRemindDraft = String(this.remindDaysValue);
                  this.toggleCustom(!this.showCustomRemindInput);
                })
            }.width('100%')
            if (this.showCustomRemindInput) {
              Row({ space: 8 }) {
                Button('−').width(36).height(36).flexShrink(0).fontColor(this.colors().PRIMARY_DEEP)
                  .backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.setDays(this.remindDaysValue - 1))
                TextInput({ text: this.customRemindDraft, placeholder: '1–365' }).type(InputType.Number)
                  .width(78).height(36).textAlign(TextAlign.Center).maxLength(3).fontSize(15)
                  .backgroundColor(this.colors().CHIP_BG)
                  .borderRadius(10)
                  .fontColor(this.colors().TEXT_MAIN)
                  .placeholderColor(this.colors().TEXT_AUX)
                  .caretColor(this.colors().PRIMARY)
                  .onChange((value: string) => {
                    this.customRemindDraft = value;
                    const parsed = Number(value);
                    if (Number.isInteger(parsed) && parsed > 0) {
                      this.remindDaysTouched = true;
                      this.remindDaysValue = Rules.clampRemindDays(parsed);
                    }
                  })
                  .onBlur(() => { this.setDays(this.remindDaysValue); })
                Button('+').width(36).height(36).flexShrink(0).fontColor(this.colors().PRIMARY_DEEP)
                  .backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.setDays(this.remindDaysValue + 1))
                Text('天').fontSize(13).fontColor(this.colors().TEXT_SUB)
              }.width('100%').margin({ bottom: 8 }).transition(Motion.expandTransition())
            }
            Row({ space: 8 }) {

              if (this.calendarSupported) {
                Button('添加到系统日历').layoutWeight(1).flexShrink(0).height(40).fontSize(13)
                  .padding({ left: 4, right: 4 }).backgroundColor(this.colors().PRIMARY_SOFT)
                  .fontColor(this.colors().PRIMARY_DEEP).borderRadius(12).margin({ top: 4 })
                  .clickEffect(Motion.pressEffect()).onClick(() => { this.exportCalendar(); })
              }
            }.width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .transition(Motion.expandTransition())
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 680 })
        .padding({ left: 20, right: 20, top: 4, bottom: 24 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)

      Column() {
        Button(this.editing ? '保存修改' : '保存入箱').enabled(!this.working && !this.saving)
          .width('100%')
          .constraintSize({ maxWidth: 640 })
          .height(46)
          .backgroundColor(this.colors().PRIMARY)
          .fontColor(this.colors().ON_PRIMARY)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .borderRadius(23)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.save();
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: 20,
        right: 20,
        top: 10,
        bottom: Math.max(14, this.safeBottomVp + 8)
      })
      .backgroundColor(this.colors().SURFACE_ELEVATED)
      .border({ width: { top: 1 }, color: this.colors().CARD_STROKE })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.colors().PAGE_BG)
    .enabled(!this.saving && !this.showStudio && !this.picking && !this.attachmentPreview)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      if (this.attachmentPreview) {
        AttachmentPreview({ uri: this.attachmentPreview, onClose: () => { this.attachmentPreview = ''; } })
      }
      if (this.showStudio) {
        StickerStudioSheet({
          sourcePath: this.studioSource(), initialUri: this.previewUri, initialStyle: this.stickerStyleJson,
          legacy: !this.stagedSourcePath && !this.stickerSourceRelPath,
          onCancel: () => { this.showStudio = false; },
          onUse: (result: StickerProcessResult) => {
            this.adoptPreview(result);
            this.showStudio = false;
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
            this.confirmDeleteItem();
          }
        })
      }

      // 二级帮助半屏弹层：位于删除确认弹窗之上
      if (this.helpTopicId.length > 0) {
        HelpOverlay({
          topicId: this.helpTopicId,
          onClose: () => {
            HelpCenter.close();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .onKeyEvent((event: KeyEvent) => {
      this.handleKeyEvent(event);
    })
    .visibility(this.privacyCovered ? Visibility.Hidden : Visibility.Visible)
  }
}
