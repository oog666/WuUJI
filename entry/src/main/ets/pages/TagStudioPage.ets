import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';
import { ThemePalette } from '../common/ThemeCatalog';
import { KeyCode } from '@kit.InputKit';
import { Context, Want } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { tag } from '@kit.ConnectivityKit';
import { image } from '@kit.ImageKit';
import { AppColors, AppConstants } from '../common/Constants';
import { Motion } from '../common/Motion';
import { PageEntryGate } from '../common/PageEntryGate';
import { DataChangeSignal } from '../common/DataChangeSignal';
import {
  BoxSummary,
  RouteParams,
  SpaceWithBoxes,
  TagTargetType
} from '../common/Types';
import { RouteDispatcher } from '../common/RouteDispatcher';
import { TextDetailPayload } from '../common/TextPreviewUtil';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { NfcTagService } from '../services/NfcTagService';
import { LabelRenderService, LabelTargetData } from '../services/LabelRenderService';
import { LabelOptionsPanel } from '../components/LabelOptionsPanel';
import { LabelSizeId, LabelSizeSpec, LabelTemplateId, LabelColorMode, LABEL_SIZE_SPECS,
  getLabelSizeSpec } from '../common/LabelLayoutRules';
import { canEnableReadOnlyLock } from '../common/NfcBatchRules';
import { TextDetailOverlay, createTextDetail } from '../components/TextDetailOverlay';
import { HelpEntry } from '../components/HelpEntry';
import { HelpCenter, HelpOverlay } from '../components/HelpOverlay';
import { HelpTopicIds } from '../common/HelpCatalog';

@Entry
@Component
struct TagStudioPage {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @State sizeId: LabelSizeId = 'classic_card';
  @State templateId: LabelTemplateId = 'classic';
  @State colorMode: LabelColorMode = 'color';
  @State boxStickers: Array<string> = [];
  @State labelFilePath: string = '';
  @State printing: boolean = false;
  @State lockReadOnly: boolean = false;
  private labelSeq: number = 0;
  @State mode: number = 0;
  @State modeDir: number = 1;
  @State targetType: TagTargetType = TagTargetType.BOX;
  @State box: BoxSummary | null = null;
  @State space: SpaceWithBoxes | null = null;
  @State loaded: boolean = false;
  @State nfcStatus: string = '';
  @State qrStatus: string = '';
  @State listening: boolean = false;
  @State writing: boolean = false;
  @State generating: boolean = false;
  @State labelUri: string = '';
  @State segmentWidth: number = 0;
  @State segmentX: number = 0;
  @State pulseScale: number = 1.0;
  @State pulseOpacity: number = 0;
  @State textDetail: TextDetailPayload | null = null;
  /** 二级帮助当前主题（全局唯一，HelpEntry 写入，本页 HelpOverlay 渲染） */
  @StorageLink('helpTopicId') helpTopicId: string = '';
  @StorageProp('safeTopVp') safeTopVp: number = 0;
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;
  private labelPixelMap: image.PixelMap | null = null;
  private ctx: Context | null = null;
  private targetId: string = '';
  private pulseTimer: number = -1;
  private pageVisible: boolean = false;
  private firstShowHandled: boolean = false;
  private loadSeq: number = 0;
  private labelTimer: number = -1;
  private entryGate: PageEntryGate = new PageEntryGate();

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
    const rawParams: Object | undefined = this.getUIContext().getRouter().getParams();
    const params: RouteParams = rawParams !== undefined ? (rawParams as RouteParams) : {};
    if (params.targetType === TagTargetType.SPACE ||
      (params.spaceId !== undefined && params.spaceId.length > 0 && (params.boxId === undefined || params.boxId.length === 0))) {
      this.targetType = TagTargetType.SPACE;
      this.targetId = params.spaceId !== undefined ? params.spaceId : '';
    } else {
      this.targetType = TagTargetType.BOX;
      this.targetId = params.boxId !== undefined ? params.boxId : '';
    }
    if (params.tagMode !== undefined && (params.tagMode === 0 || params.tagMode === 1)) {
      this.mode = params.tagMode;
    }
    this.pageVisible = true;
    this.entryGate.begin(Motion.pageEnterSettleMs());
    // 首帧使用目标快照，异步补取四张贴纸，二维码生成延后到转场结束。
    let hasPreview: boolean = false;
    if (this.targetType === TagTargetType.SPACE) {
      const spacePreview: SpaceWithBoxes | undefined = params.spacePreview;
      if (spacePreview !== undefined && spacePreview.id === this.targetId) {
        this.space = spacePreview;
        this.box = null;
        hasPreview = true;
      }
    } else {
      const boxPreview: BoxSummary | undefined = params.boxPreview;
      if (boxPreview !== undefined && boxPreview.id === this.targetId) {
        this.box = boxPreview;
        this.space = null;
        hasPreview = true;
      }
    }
    if (hasPreview) {
      this.loaded = true;
      this.loadStickers();
      this.scheduleLabelAfterEntry();
    } else {
      this.loadTarget();
    }
  }

  aboutToDisappear(): void {
    this.pageVisible = false;
    this.labelSeq++;
    this.lockReadOnly = false;
    this.loadSeq++;
    this.entryGate.cancel();
    this.cancelLabelTimer();
    this.stopReader(false);
    this.releaseLabel();
  }

  onPageHide(): void {
    this.pageVisible = false;
    this.labelSeq++;
    this.lockReadOnly = false;
    this.cancelLabelTimer();
    this.stopReader(false);
    HelpCenter.close();
  }

  onPageShow(): void {
    this.pageVisible = true;
    if (!this.firstShowHandled) {
      this.firstShowHandled = true;
      return;
    }
    if (this.mode === 0 && !this.writing) {
      this.loadTarget();
      return;
    }
    if (this.mode === 1 && this.loaded && this.boxStickers.length === 0) {
      this.loadStickers();
    }
    if (!this.loaded) {
      // 首屏加载在隐藏期间被跳过时，返回后等返回转场结束再补齐
      this.entryGate.begin(Motion.pageRefreshDelayMs());
      this.loadTarget();
    } else if (this.mode === 1 && this.labelUri.length === 0 && this.labelPixelMap === null &&
      !this.generating && this.hasTarget()) {
      this.scheduleGenerateLabel(Motion.pageRefreshDelayMs());
    }
  }

  /** 预览直接渲染后，将二维码生成延后到进场转场结束，避免编码与保存缓存阻塞转场帧 */
  private scheduleLabelAfterEntry(): void {
    if (this.mode !== 1) {
      return;
    }
    this.entryGate.wait().then(() => {
      if (this.pageVisible && this.hasTarget() && this.mode === 1) {
        this.generateLabel();
      }
    });
  }

  private cancelLabelTimer(): void {
    if (this.labelTimer >= 0) {
      clearTimeout(this.labelTimer);
      this.labelTimer = -1;
    }
  }

  /** 延迟生成二维码：避开 NFC/二维码面板切换动画，避免图像编码与解码阻塞动画帧 */
  private scheduleGenerateLabel(delayMs: number): void {
    this.cancelLabelTimer();
    if (delayMs <= 0) {
      if (this.pageVisible && this.loaded && this.mode === 1 && this.hasTarget()) {
        this.generateLabel();
      }
      return;
    }
    this.labelTimer = setTimeout(() => {
      this.labelTimer = -1;
      if (this.pageVisible && this.loaded && this.mode === 1 && this.hasTarget()) {
        this.generateLabel();
      }
    }, delayMs);
  }

  private startPulse(): void {
    this.stopPulse();
    if (Motion.reduced()) {
      // 减弱动效：不播放呼吸扩散动画，仅保留静态提示
      return;
    }
    this.pulseTimer = setInterval(() => {
      this.pulseScale = 0.92;
      this.pulseOpacity = 0.72;
      this.getUIContext().animateTo({ duration: 860, curve: Curve.EaseOut }, () => {
        this.pulseScale = 1.48;
        this.pulseOpacity = 0;
      });
    }, 920);
  }

  private stopPulse(): void {
    if (this.pulseTimer >= 0) {
      clearInterval(this.pulseTimer);
      this.pulseTimer = -1;
    }
    this.pulseScale = 1.0;
    this.pulseOpacity = 0;
  }

  private releaseLabel(): void {
    if (this.labelPixelMap !== null) {
      this.labelPixelMap.release();
      this.labelPixelMap = null;
    }
    this.labelUri = '';
    this.labelFilePath = '';
  }

  private async loadTarget(): Promise<void> {
    if (this.ctx === null || this.targetId.length === 0) {
      this.loaded = true;
      return;
    }
    const seq: number = ++this.loadSeq;
    let loadedSpace: SpaceWithBoxes | null = null;
    let loadedBox: BoxSummary | null = null;
    if (this.targetType === TagTargetType.SPACE) {
      loadedSpace = await SpotBoxRepository.getSpaceWithBoxes(this.ctx, this.targetId);
    } else {
      loadedBox = await SpotBoxRepository.getBox(this.ctx, this.targetId);
    }
    if (seq !== this.loadSeq) {
      return;
    }
    // 转场期间只查询不提交 @State，等入场转场结束后再一次性渲染
    await this.entryGate.wait();
    if (seq !== this.loadSeq) {
      return;
    }
    if (!this.pageVisible) {
      return;
    }
    this.space = loadedSpace;
    this.box = loadedBox;
    this.loaded = true;
    this.loadStickers();
    if (this.mode === 1 && !(loadedSpace !== null && this.templateId === 'visual_grid4')) {
      await this.generateLabel();
    }
  }

  private hasTarget(): boolean {
    return this.targetType === TagTargetType.SPACE ? this.space !== null : this.box !== null;
  }

  private targetName(): string {
    if (this.targetType === TagTargetType.SPACE && this.space !== null) {
      return this.space.name;
    }
    if (this.box !== null) {
      return this.box.name;
    }
    return '';
  }

  private targetCode(): string {
    if (this.targetType === TagTargetType.SPACE) {
      return '收纳处';
    }
    return this.box !== null ? this.box.codeLabel : '';
  }

  private targetSubtitle(): string {
    if (this.targetType === TagTargetType.SPACE && this.space !== null) {
      return `${this.space.boxes.length} 盒 · ${this.space.totalItems} 件`;
    }
    if (this.box !== null) {
      const loc: string = this.box.locationNote.length > 0 ? ` · ${this.box.locationNote}` : '';
      return `${this.box.spaceName}${loc}`;
    }
    return '';
  }

  private targetColor(): string {
    if (this.targetType === TagTargetType.SPACE && this.space !== null) {
      return this.space.accentColor;
    }
    return this.box !== null ? this.box.colorTag : this.colors().PRIMARY;
  }

  private targetNfcUid(): string {
    if (this.targetType === TagTargetType.SPACE && this.space !== null) {
      return this.space.nfcUid;
    }
    return this.box !== null ? this.box.nfcUid : '';
  }

  private isNfcBound(): boolean {
    if (this.targetType === TagTargetType.SPACE && this.space !== null) {
      return this.space.nfcBoundAt > 0;
    }
    return this.box !== null && this.box.nfcBoundAt > 0;
  }

  private targetUri(): string {
    if (!this.hasTarget()) {
      return '—';
    }
    return RouteDispatcher.urlForTarget(this.targetType, this.targetId);
  }

  private async copyText(text: string, label: string): Promise<void> {
    if (text.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({ message: `已复制${label}` });
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: '复制失败，请长按文字手动复制' });
    }
  }

  private showTargetDetail(badge: string): void {
    this.textDetail = createTextDetail(
      badge,
      this.targetName(),
      this.targetSubtitle(),
      `链接：${RouteDispatcher.urlForTarget(this.targetType, this.targetId)}`,
      this.targetColor()
    );
  }

  private showUidDetail(): void {
    this.textDetail = createTextDetail(
      'NFC 标签绑定详情',
      `${this.targetCode()} · ${this.targetName()}`,
      `贴纸 UID：${this.targetNfcUid()}`,
      `写入 URI：${RouteDispatcher.urlForTarget(this.targetType, this.targetId)}`,
      this.colors().GREEN
    );
  }

  private async loadStickers(): Promise<void> {
    if (this.targetType === TagTargetType.SPACE && this.space !== null) {
      const paths: Array<string> = [];
      for (const box of this.space.boxes) {
        if (box.isLocked === 1) continue;
        for (const raw of box.previewStickers) {
          const path = raw.trim();
          if (path.length > 0 && !paths.includes(path)) {
            paths.push(path);
          }
          if (paths.length === 4) {
            break;
          }
        }
        if (paths.length === 4) {
          break;
        }
      }
      this.boxStickers = paths;
      if (this.mode === 1 && this.templateId === 'visual_grid4') {
        this.generateLabel();
      }
      return;
    }
    if (!this.ctx || this.targetType !== TagTargetType.BOX) {
      return;
    }
    const seq = this.loadSeq;
    try {
      const paths = await SpotBoxRepository.listBoxPreviewStickers(this.ctx, this.targetId, 4);
      if (seq === this.loadSeq && this.pageVisible) {
        this.boxStickers = paths;
        if (this.mode === 1 && this.templateId === 'visual_grid4') {
          this.generateLabel();
        }
      }
    } catch {
      // 贴纸缺失时保留占位框。
    }
  }

  // 串行生成缓存，避免较早请求的清理动作删掉更新的预览。
  private async generateLabel(): Promise<void> {
    this.labelSeq++;
    this.releaseLabel();
    if (!this.ctx || !this.hasTarget() || this.generating) {
      return;
    }
    this.generating = true;
    try {
      while (this.pageVisible && this.mode === 1) {
        const seq = this.labelSeq;
        this.qrStatus = '';
        const target: LabelTargetData = {
          uri: this.targetUri(), badgeText: this.targetCode(), title: this.targetName(),
          subtitle: this.targetSubtitle(), accentHex: this.targetColor(), stickerPaths: this.boxStickers,
          footerText: this.box ? '物迹 扫码透视开箱' : '物迹 扫码直达收纳处'
        };
        const result = await LabelRenderService.renderLabelToCache(this.ctx, target,
          { sizeId: this.sizeId, templateId: this.templateId, colorMode: this.colorMode });
        if (seq !== this.labelSeq || !this.pageVisible || this.mode !== 1) {
          if (result) {
            await result.pixelMap.release();
          }
          continue;
        }
        if (result) {
          this.labelPixelMap = result.pixelMap;
          this.labelUri = result.fileUri;
          this.labelFilePath = result.filePath;
        } else {
          this.qrStatus = '标签生成失败，请重试';
        }
        break;
      }
    } finally {
      this.generating = false;
    }
  }

  private async printLabel(): Promise<void> {
    if (!this.ctx || !this.labelFilePath || this.printing) {
      return;
    }
    this.printing = true;
    try {
      const outcome = await LabelRenderService.printFiles(this.ctx, [this.labelFilePath]);
      this.qrStatus = outcome.message;
    } finally {
      this.printing = false;
    }
  }

  private openBatch(url: string): void {
    if (this.writing) {
      return;
    }
    this.stopReader(false);
    const spaceId = this.box?.spaceId ?? this.space?.id ?? '';
    const params: RouteParams = { spaceId: spaceId, initialBatchSpaceId: spaceId, initialLabelTemplate: this.templateId };
    this.getUIContext().getRouter().pushUrl({ url: url, params: params }).catch(() => {
      this.getUIContext().getPromptAction().showToast({ message: '页面打开失败' });
    });
  }

  private toggleLock(): void {
    if (this.lockReadOnly) {
      this.lockReadOnly = false;
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '确认永久只读？',
      message: '物理不可逆，锁定后该贴纸永久无法擦写或改绑到其他收纳盒。解绑也无法解除锁定。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '确认开启', fontColor: this.colors().BRICK, action: () => {
        this.lockReadOnly = canEnableReadOnlyLock(true, this.pageVisible && !this.listening);
      } }
    });
  }

  private syncSegmentPosition(animated: boolean): void {
    if (this.segmentWidth <= 0) {
      return;
    }
    const halfW: number = (this.segmentWidth - 6) / 2;
    const nextX: number = this.mode === 0 ? 0 : halfW;
    if (animated && !Motion.reduced()) {
      // 指示条平滑滑动：约 220ms，FastOutSlowIn
      this.getUIContext().animateTo({
        duration: Motion.d(Motion.SEGMENT_MS),
        curve: Curve.FastOutSlowIn
      }, () => {
        this.segmentX = nextX;
      });
    } else {
      this.segmentX = nextX;
    }
  }

  private switchMode(next: number): void {
    if (this.writing || this.mode === next) {
      return;
    }
    // 切换前立即释放 NFC 读卡器，避免监听泄漏
    this.stopReader();
    this.labelSeq++;
    this.lockReadOnly = false;
    this.modeDir = next > this.mode ? 1 : -1;
    this.mode = next;
    this.syncSegmentPosition(true);
    if (next === 1) {
      this.scheduleGenerateLabel(Motion.reduced() ? 0 : Motion.d(Motion.PANEL_ENTER_MS) + 40);
    } else {
      this.cancelLabelTimer();
    }
  }

  /** NFC 监听面板的展开/收起用 200ms 布局过渡，业务状态同步更新不变 */
  private setListening(next: boolean, animated: boolean = true): void {
    if (this.listening === next) {
      return;
    }
    if (!animated || Motion.reduced()) {
      this.listening = next;
      return;
    }
    this.getUIContext().animateTo({
      duration: Motion.d(Motion.EXPAND_MS),
      curve: Curve.FastOutSlowIn
    }, () => {
      this.listening = next;
    });
  }

  private startReader(): void {
    if (!this.hasTarget()) {
      return;
    }
    if (!NfcTagService.isSupported()) {
      this.nfcStatus = '设备不支持 NFC';
      return;
    }
    if (!NfcTagService.isNfcOpen()) {
      this.nfcStatus = '请先开启 NFC';
      return;
    }
    if (this.listening) {
      return;
    }
    this.setListening(true);
    this.nfcStatus = '';
    this.startPulse();
    NfcTagService.startReader((info: tag.TagInfo) => {
      this.handleTag(info);
    });
    if (!NfcTagService.readerActive()) {
      this.stopReader();
      this.nfcStatus = '读卡器启动失败，请重试';
    }
  }

  private async handleTag(info: tag.TagInfo): Promise<void> {
    if (!this.pageVisible || !this.listening || this.writing || !this.ctx || !this.hasTarget()) {
      return;
    }
    this.writing = true;
    this.nfcStatus = '正在写入中';
    let lockStatus = '';
    let written = false;
    try {
      const result = await NfcTagService.writeTargetUri(info, this.targetType, this.targetId, this.lockReadOnly);
      written = result.success;
      NfcTagService.triggerWriteHaptic(written);
      if (!written) {
        this.nfcStatus = result.message;
        return;
      }
      lockStatus = result.lockMessage ?? '未锁定';
      const binding = await SpotBoxRepository.bindTargetNfc(this.ctx, this.targetType, this.targetId,
        result.uidHex, Date.now());
      DataChangeSignal.markNfcChanged();
      const migrated = binding.migratedFromName ? ' · 已从「' + binding.migratedFromName + '」迁移' : '';
      this.nfcStatus = `写入成功 · ${lockStatus} · UID ${result.uidHex}${migrated}`;
      if (this.pageVisible) {
        await this.loadTarget().catch(() => {});
      }
    } catch {
      this.nfcStatus = written ? '已写入 · ' + lockStatus + ' · 本地绑定失败' : '写入失败，请重新贴近';
    } finally {
      this.writing = false;
      this.lockReadOnly = false;
      if (this.pageVisible) {
        this.stopReader();
      }
    }
  }

  private stopReader(animated: boolean = true): void {
    NfcTagService.stopReader();
    this.setListening(false, animated);
    this.stopPulse();
  }

  private confirmUnbind(): void {
    if (!this.isNfcBound()) {
      return;
    }
    const kind: string = this.targetType === TagTargetType.SPACE ? '收纳处' : '收纳盒';
    this.getUIContext().showAlertDialog({
      title: '解绑 NFC 贴纸',
      message: `解绑后，${kind}「${this.targetName()}」不再显示 NFC 标记，永久只读贴纸仍无法改写。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认解绑',
        fontColor: this.colors().BRICK,
        action: () => {
          this.doUnbind();
        }
      }
    });
  }

  private async doUnbind(): Promise<void> {
    if (this.ctx === null || !this.hasTarget()) {
      return;
    }
    await SpotBoxRepository.unbindTargetNfc(this.ctx, this.targetType, this.targetId);
    DataChangeSignal.markNfcChanged();
    this.nfcStatus = '已解绑，永久只读贴纸仍无法改写';
    await this.loadTarget();
    this.getUIContext().getPromptAction().showToast({ message: '已解绑 NFC 贴纸' });
  }

  private async simulateTap(): Promise<void> {
    if (!this.hasTarget()) {
      return;
    }
    const name: string = this.targetName();
    const kind: string = this.targetType === TagTargetType.SPACE ? '收纳处' : '收纳盒';
    const want: Want = {
      action: AppConstants.ACTION_TAG_FOUND,
      uri: RouteDispatcher.urlForTarget(this.targetType, this.targetId)
    };
    this.getUIContext().getRouter().back();
    await RouteDispatcher.dispatchFromWant(want);
    this.getUIContext().getPromptAction().showToast({ message: `已模拟碰一碰${kind}：${name}` });
  }

  private async saveLabel(): Promise<void> {
    if (this.ctx === null || !this.labelFilePath) {
      return;
    }
    const result: string = await LabelRenderService.saveFileToAlbum(this.ctx, this.labelFilePath);
    if (result.startsWith('ERR:')) {
      this.getUIContext().getPromptAction().showToast({ message: `保存失败：${result.substring(4)}` });
    } else {
      this.qrStatus = '已保存到相册';
      this.getUIContext().getPromptAction().showToast({ message: '已保存到相册' });
    }
  }

  @Builder
  TargetSummaryCard() {
    Row({ space: 12 }) {
      Column() {
        SymbolGlyph(this.targetType === TagTargetType.SPACE ? $r('sys.symbol.house_fill') : $r('sys.symbol.archivebox_fill'))
          .fontSize(20)
          .fontColor([this.targetColor()])
      }
      .width(44)
      .height(44)
      .borderRadius(14)
      .backgroundColor(this.colors().CHIP_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.targetCode())
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.targetColor())
            .backgroundColor(this.colors().CHIP_BG)
            .borderRadius(6)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .flexShrink(0)
          Text(this.targetName())
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
            .lineHeight(21)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .layoutWeight(1)
            .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
              this.showTargetDetail(`${this.targetCode()} · 标签目标`);
            }))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.targetSubtitle())
          .fontSize(12)
          .lineHeight(17)
          .fontColor(this.colors().TEXT_AUX)
          .wordBreak(WordBreak.BREAK_ALL)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
            this.showTargetDetail(`${this.targetCode()} · 位置与统计`);
          }))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(this.isNfcBound() ? 'NFC 已绑' : '未贴 NFC')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isNfcBound() ? this.colors().GREEN : this.colors().TEXT_AUX)
        .backgroundColor(this.isNfcBound() ? this.colors().GREEN_SOFT : this.colors().INPUT_BG)
        .borderRadius(999)
        .padding({ left: 9, right: 9, top: 4, bottom: 4 })
        .maxLines(1)
        .flexShrink(0)
    }
    .width('100%')
    .padding(14)
    .borderRadius(18)
    .backgroundColor(this.colors().CARD_BG)
    .border({ width: 1, color: this.colors().CARD_STROKE })
  }

  @Builder
  NfcPanel() {
    Column({ space: 14 }) {
      // 目标名称与编号已由上方 TargetSummaryCard 展示，此处不再重复
      Column({ space: 10 }) {
        Row() {
          Text('NFC 能力')
            .fontSize(13)
            .fontColor(this.colors().TEXT_MAIN)
          Blank()
          Text(NfcTagService.isSupported() ? '支持' : '不可用')
            .fontSize(12)
            .fontColor(NfcTagService.isSupported() ? this.colors().GREEN : this.colors().TEXT_AUX)
        }
        .width('100%')

        Row() {
          Text('NFC 开关')
            .fontSize(13)
            .fontColor(this.colors().TEXT_MAIN)
          Blank()
          Text(NfcTagService.isNfcOpen() ? '已开启' : '未开启')
            .fontSize(12)
            .fontColor(NfcTagService.isNfcOpen() ? this.colors().GREEN : this.colors().AMBER)
        }
        .width('100%')

        Column({ space: 8 }) {
          Row() {
            Text('绑定状态')
              .fontSize(13)
              .fontColor(this.colors().TEXT_MAIN)
            Blank()
            Text(this.isNfcBound() ? '已绑定' : '未绑定')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.isNfcBound() ? this.colors().GREEN : this.colors().TEXT_AUX)
          }
          .width('100%')

          if (this.isNfcBound()) {
            Row({ space: 8 }) {
              Text(`UID ${this.targetNfcUid()}`)
                .fontSize(12)
                .lineHeight(18)
                .fontColor(this.colors().GREEN)
                .wordBreak(WordBreak.BREAK_ALL)
                .layoutWeight(1)
                .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                  this.showUidDetail();
                }))
              Text('复制 UID')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().GREEN)
                .backgroundColor(this.colors().GREEN_SOFT)
                .borderRadius(999)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .maxLines(1)
                .flexShrink(0)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.copyText(this.targetNfcUid(), ' UID');
                })
            }
            .width('100%')
            .padding({ left: 10, right: 8, top: 8, bottom: 8 })
            .borderRadius(10)
            .backgroundColor(this.colors().GREEN_SOFT)
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
      }
      .width('100%')
      .padding(16)
      .borderRadius(20)
      .backgroundColor(this.colors().CARD_BG)
      .border({ width: 1, color: this.colors().CARD_STROKE })

      Row() {
        Text('写后只读锁定（防误擦写）').layoutWeight(1).fontSize(14)
          .fontColor(this.lockReadOnly ? this.colors().BRICK : this.colors().TEXT_MAIN)
        Toggle({ type: ToggleType.Switch, isOn: this.lockReadOnly })
          .selectedColor(this.colors().BRICK).hitTestBehavior(HitTestMode.None).focusable(false)
      }.width('100%').padding(10).backgroundColor(this.colors().CARD_BG).borderRadius(16)
      .enabled(!this.listening && !this.writing).onClick(() => this.toggleLock())
      Button('批量连写').width('100%').fontColor(this.colors().PRIMARY).backgroundColor(this.colors().PRIMARY_SOFT)
        .enabled(!this.writing).onClick(() => this.openBatch('pages/NfcBatchPage'))

      if (this.listening) {
        Column({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width(74)
              .height(74)
              .borderRadius(37)
              .backgroundColor(this.colors().PRIMARY_BORDER)
              .scale({ x: this.pulseScale, y: this.pulseScale })
              .opacity(this.pulseOpacity)
            Column() {
              SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
                .fontSize(26)
                .fontColor([this.colors().ON_PRIMARY])
            }
            .width(52)
            .height(52)
            .borderRadius(26)
            .backgroundColor(this.colors().PRIMARY)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }
          .width(88)
          .height(88)

          Text('贴近手机感应区')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
        }
        .width('100%')
        .padding({ top: 18, bottom: 18 })
        .borderRadius(20)
        .backgroundColor(this.colors().PRIMARY_SOFT)
        .transition(Motion.expandTransition())
      }

      if (this.nfcStatus.length > 0) {
        Text(this.nfcStatus)
          .fontSize(12)
          .fontColor(this.colors().TEXT_SUB)
          .width('100%')
          .textAlign(TextAlign.Center)
      }

      Text(this.listening ? '停止写卡' : (this.isNfcBound() ? '重新写入 · 换贴' : '开始写入'))
        .width('100%')
        .height(46)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center)
        .backgroundColor(this.listening ? this.colors().INPUT_BG : this.colors().PRIMARY)
        .fontColor(this.listening ? this.colors().TEXT_SUB : this.colors().ON_PRIMARY)
        .borderRadius(23)
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(Motion.pressEffect())
        .enabled(!this.writing)
        .onClick(() => {
          if (this.listening) {
            this.stopReader();
            this.nfcStatus = '';
          } else {
            this.startReader();
          }
        })

      Row({ space: 10 }) {
        Text('模拟碰一碰')
          .layoutWeight(1)
          .height(42)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.colors().GREEN_SOFT)
          .fontColor(this.colors().GREEN)
          .borderRadius(21)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.simulateTap();
          })

        if (this.isNfcBound()) {
          Text('解绑贴纸')
            .width(106)
            .height(42)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.colors().BRICK_SOFT)
            .fontColor(this.colors().BRICK)
            .borderRadius(21)
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.confirmUnbind();
            })
        }
      }
      .width('100%')
    }
    .width('100%')
    // NFC ↔ 二维码：按方向轻微横移淡入，旧内容快速淡出
    .transition(Motion.modePanelTransition(this.modeDir))
  }

  @Builder
  QrPanel() {
    Column({ space: 14 }) {
      Column({ space: 8 }) {
        Row({ space: 3 }) {
          ForEach(LABEL_SIZE_SPECS, (spec: LabelSizeSpec) => {
            Button(spec.shortLabel).layoutWeight(1).height(36).fontSize(12).padding(0)
              .backgroundColor(this.sizeId === spec.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
              .fontColor(this.sizeId === spec.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
              .onClick(() => {
                this.sizeId = spec.id;
                this.colorMode = spec.isThermal ? 'thermal_bw' : 'color';
                this.generateLabel();
              })
          }, (spec: LabelSizeSpec): string => `${this.themeRev}_${spec.id}_${this.sizeId}`)
        }
        LabelOptionsPanel({
          templateId: this.templateId, colorMode: this.colorMode,
          onTemplate: (id: LabelTemplateId) => {
            this.templateId = id;
            this.generateLabel();
          },
          onColor: (mode: LabelColorMode) => {
            this.colorMode = mode;
            this.generateLabel();
          }
        })
      }.enabled(!this.printing)
      Column() {
        if (this.generating) {
          LoadingProgress()
            .width(36)
            .height(36)
            .color(this.colors().PRIMARY)
        } else if (this.labelUri.length > 0) {
          Image(this.labelUri)
            .width('86%')
            .constraintSize({ maxWidth: 320 })
            .aspectRatio(getLabelSizeSpec(this.sizeId).widthPx / getLabelSizeSpec(this.sizeId).heightPx)
            .objectFit(ImageFit.Contain)
            .borderRadius(getLabelSizeSpec(this.sizeId).isCircular ? '50%' : 16)
            // 生成完成后二维码预览轻微淡入（0.98→1 缩放）
            .transition(Motion.qrImageTransition())
        } else {
          Text('二维码尚未生成')
            .fontSize(13)
            .fontColor(this.colors().TEXT_AUX)
        }
        // 目标名称与编号已由上方 TargetSummaryCard 展示，二维码区域不再重复
      }
      .width('100%')
      .padding({ top: 20, bottom: 20 })
      .borderRadius(20)
      .backgroundColor(this.colors().SURFACE_ELEVATED)
      .border({ width: 1, color: this.colors().CARD_STROKE })

      Row({ space: 10 }) {
        Button(this.printing ? '正在调起…' : '系统打印').layoutWeight(1)
          .backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
          .enabled(!this.printing && this.labelFilePath.length > 0).onClick(() => this.printLabel())
        Button('A4 拼版').layoutWeight(1).backgroundColor(this.colors().PRIMARY_SOFT)
          .fontColor(this.colors().PRIMARY).onClick(() => this.openBatch('pages/LabelBatchPage'))
      }
      if (this.qrStatus.length > 0) {
        Text(this.qrStatus)
          .fontSize(12)
          .fontColor(this.colors().GREEN)
          .width('100%')
          .textAlign(TextAlign.Center)
      }

      Row({ space: 10 }) {
        Column() {
          SaveButton({
            icon: SaveIconStyle.FULL_FILLED,
            text: SaveDescription.SAVE_IMAGE,
            buttonType: ButtonType.Capsule
          })
            .width('100%')
            .height(44)
            .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
              if (result === SaveButtonOnClickResult.SUCCESS) {
                this.saveLabel();
              }
            })
        }
        .layoutWeight(1)

        Text('重新生成')
          .height(44)
          .padding({ left: 18, right: 18 })
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.colors().INPUT_BG)
          .fontColor(this.colors().TEXT_SUB)
          .borderRadius(22)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.generateLabel();
          })
      }
      .width('100%')
    }
    .width('100%')
    .transition(Motion.modePanelTransition(this.modeDir))
  }

  onBackPress(): boolean {
    if (this.privacyCovered) return true;
    if (this.helpTopicId.length > 0) {
      HelpCenter.close();
      return true;
    }
    if (this.textDetail !== null) {
      this.textDetail = null;
      return true;
    }
    return false;
  }

  @StorageProp('privacyCovered') privacyCovered: boolean = false;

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
    Stack() {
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
        Text('NFC 与贴纸')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().TEXT_MAIN)
          .margin({ left: 6 })
        HelpEntry({ topicId: HelpTopicIds.NFC_TAGGING, iconSize: 17, hitSize: 34 })
        Blank()
      }
      .width('100%')
      .constraintSize({ maxWidth: 760 })
      .padding({ left: 14, right: 20, top: this.safeTopVp + 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (this.loaded && !this.hasTarget()) {
        Column({ space: 14 }) {
          Text('未找到对应收纳位置')
            .fontSize(14)
            .fontColor(this.colors().TEXT_SUB)
          Text('返回')
            .height(40)
            .padding({ left: 24, right: 24 })
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.colors().PRIMARY)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(20)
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
        Stack({ alignContent: Alignment.Start }) {
          if (this.segmentWidth > 6) {
            Column()
              .width((this.segmentWidth - 6) / 2)
              .height(34)
              .borderRadius(9)
              .backgroundColor(this.colors().CARD_BG)
              .shadow({ radius: 5, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 })
              .translate({ x: this.segmentX })
          }
          Row() {
            Text('NFC')
              .fontSize(13)
              .fontWeight(this.mode === 0 ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.mode === 0 ? this.colors().PRIMARY : this.colors().TEXT_SUB)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(34)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.switchMode(0);
              })
            Text('二维码')
              .fontSize(13)
              .fontWeight(this.mode === 1 ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.mode === 1 ? this.colors().PRIMARY : this.colors().TEXT_SUB)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(34)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.switchMode(1);
              })
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 600 })
        .height(40)
        .padding(3)
        .margin({ left: 20, right: 20, bottom: 14 })
        .backgroundColor(this.colors().SURFACE_TRAY)
        .borderRadius(12)
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const w: number = Number(newArea.width);
          if (!Number.isNaN(w) && w > 0 && Math.abs(w - this.segmentWidth) > 0.5) {
            this.segmentWidth = w;
            this.syncSegmentPosition(false);
          }
        })

        Scroll() {
          Column({ space: 14 }) {
            if (this.hasTarget()) {
              this.TargetSummaryCard()
            }
            // Stack 让 NFC / 二维码面板在切换时重叠交叉过渡，不互相挤压布局
            Stack({ alignContent: Alignment.TopStart }) {
              if (this.mode === 0) {
                this.NfcPanel()
              } else {
                this.QrPanel()
              }
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxWidth: 760 })
          .padding({ left: 20, right: 20, bottom: Math.max(24, this.safeBottomVp + 18) })
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.colors().PAGE_BG)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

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

    // 二级帮助半屏弹层：位于详情弹层之上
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
    .focusable(true)
    .defaultFocus(true)
    .onKeyEvent((event: KeyEvent) => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        if (this.helpTopicId.length > 0) {
          HelpCenter.close();
          return;
        }
        if (this.textDetail !== null) {
          this.textDetail = null;
          return;
        }
        this.getUIContext().getRouter().back();
      }
    })
    .visibility(this.privacyCovered ? Visibility.Hidden : Visibility.Visible)
  }
}
