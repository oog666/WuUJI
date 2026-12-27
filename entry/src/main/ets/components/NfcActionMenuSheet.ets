import { ThemePalette } from '../common/ThemeCatalog';
import { Context } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { tag } from '@kit.ConnectivityKit';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import {
  BoxSummary,
  NfcBindOutcome,
  NfcBindingTarget,
  NfcWriteResult,
  SpaceWithBoxes,
  TagTargetType
} from '../common/Types';
import { RouteDispatcher } from '../common/RouteDispatcher';
import { TextDetailPayload } from '../common/TextPreviewUtil';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { NfcTagService } from '../services/NfcTagService';
import { TextDetailOverlay, createTextDetail } from './TextDetailOverlay';
import { HelpEntry } from './HelpEntry';
import { HelpTopicIds } from '../common/HelpCatalog';

@Component
export struct NfcActionMenuSheet {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop spaces: Array<SpaceWithBoxes> = [];
  @Prop boxes: Array<BoxSummary> = [];
  @Prop safeBottomVp: number = 0;
  @Prop isWide: boolean = false;
  onClose: () => void = () => {
  };
  onSimulateTarget: (targetType: TagTargetType, targetId: string, name: string) => void = () => {
  };
  onOpenLabelBatch: () => void = () => {};
  onOpenNfcBatch: () => void = () => {};
  onOpenTagStudio: (targetType: TagTargetType, targetId: string, tagMode: number) => void = () => {
  };
  onOpenTarget: (targetType: TagTargetType, targetId: string) => void = () => {
  };
  onWriteSuccess: () => void = () => {
  };
  onCreateSpace: () => void = () => {
  };

  @State panelView: number = 0;
  @State targetFilter: number = 0;
  @State simFilter: number = 0;
  @State selectedTarget: NfcBindingTarget | null = null;
  @State listening: boolean = false;
  @State writing: boolean = false;
  @State writeDone: boolean = false;
  @State writeUid: string = '';
  @State migratedHint: string = '';
  @State statusMessage: string = '';
  @State nfcSupported: boolean = false;
  @State nfcOpen: boolean = false;
  @State panelOpacity: number = 1;
  @State panelOffsetX: number = 0;
  @State pulseScale: number = 1.0;
  @State pulseOpacity: number = 0;
  @State textDetail: TextDetailPayload | null = null;
  private ctx: Context | null = null;
  private pulseTimer: number = -1;
  private panelSwitchTimer: number = -1;
  private panelEpoch: number = 0;

  aboutToAppear(): void {
    const host: Context | undefined = this.getUIContext().getHostContext();
    this.ctx = host !== undefined ? host : null;
    this.refreshNfcState();
  }

  aboutToDisappear(): void {
    // 销毁时作废待执行的面板切换回调，清理动画定时器并释放 NFC 读卡监听
    this.panelEpoch++;
    this.clearPanelSwitchTimer();
    this.stopWriting();
  }

  private refreshNfcState(): void {
    this.nfcSupported = NfcTagService.isSupported();
    this.nfcOpen = NfcTagService.isNfcOpen();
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

  private showTargetDetail(target: NfcBindingTarget, badge: string): void {
    this.textDetail = createTextDetail(
      badge,
      target.name,
      target.subtitle,
      target.nfcBoundAt > 0 ? `已贴 NFC · UID ${target.nfcUid}` : '暂未绑定 NFC',
      target.accentColor
    );
  }

  private showSelectedTargetDetail(badge: string): void {
    if (this.selectedTarget === null) {
      return;
    }
    this.textDetail = createTextDetail(
      badge,
      this.selectedTarget.name,
      this.selectedTarget.subtitle,
      `链接：${RouteDispatcher.urlForTarget(this.selectedTarget.targetType, this.selectedTarget.id)}`,
      this.selectedTarget.accentColor
    );
  }

  private showSelectedUidDetail(): void {
    if (this.selectedTarget === null) {
      return;
    }
    this.textDetail = createTextDetail(
      '已绑定 NFC 贴纸',
      `${this.selectedTarget.codeLabel} · ${this.selectedTarget.name}`,
      `UID：${this.selectedTarget.nfcUid}`,
      `写入 URI：${RouteDispatcher.urlForTarget(this.selectedTarget.targetType, this.selectedTarget.id)}`,
      this.colors().GREEN
    );
  }

  private startPulse(): void {
    this.stopPulse();
    if (Motion.reduced()) {
      // 减弱动效：不播放脉冲扩散动画，保留静态感应光圈与文案提示
      this.pulseScale = 1.0;
      this.pulseOpacity = Motion.NFC_PULSE_STATIC_OPACITY;
      return;
    }
    this.pulseTimer = setInterval(() => {
      this.pulseScale = Motion.NFC_PULSE_START_SCALE;
      this.pulseOpacity = Motion.NFC_PULSE_START_OPACITY;
      this.getUIContext().animateTo({
        duration: Motion.NFC_PULSE_GROW_MS,
        curve: Curve.EaseOut
      }, () => {
        this.pulseScale = Motion.NFC_PULSE_END_SCALE;
        this.pulseOpacity = 0;
      });
    }, Motion.NFC_PULSE_INTERVAL_MS);
  }

  private stopPulse(): void {
    if (this.pulseTimer >= 0) {
      clearInterval(this.pulseTimer);
      this.pulseTimer = -1;
    }
    this.pulseScale = 1.0;
    this.pulseOpacity = 0;
  }

  private clearPanelSwitchTimer(): void {
    if (this.panelSwitchTimer >= 0) {
      clearTimeout(this.panelSwitchTimer);
      this.panelSwitchTimer = -1;
    }
  }

  private stopWriting(): void {
    NfcTagService.stopReader();
    this.listening = false;
    this.writing = false;
    this.stopPulse();
  }

  private closeMenu(): void {
    // 业务状态立即释放；退出转场由根节点 Motion.sheetTransition() 统一完成，不阻塞释放 NFC 读卡器
    this.panelEpoch++;
    this.clearPanelSwitchTimer();
    this.stopWriting();
    this.onClose();
  }

  private goToPanel(next: number): void {
    if (next === this.panelView) {
      return;
    }
    const dir: number = next >= this.panelView ? 1 : -1;
    this.stopWriting();
    this.writeDone = false;
    this.writeUid = '';
    this.migratedHint = '';
    this.statusMessage = '';
    this.refreshNfcState();
    if (next === 0) {
      this.selectedTarget = null;
    }
    // 令牌递增 + 清理上一轮定时器：快速连续切换时以最后一次操作为准，过期回调不再生效
    const epoch: number = ++this.panelEpoch;
    this.clearPanelSwitchTimer();
    this.panelView = next;
    if (Motion.reduced()) {
      this.panelOpacity = 1;
      this.panelOffsetX = 0;
      return;
    }
    // 先以初始态（透明 + 方向偏移）渲染新内容，并中断仍在进行的旧动画
    this.getUIContext().animateTo({ duration: 0 }, () => {
      this.panelOpacity = 0;
      this.panelOffsetX = dir * Motion.PANEL_OFFSET_X;
    });
    // 下一帧再播放入场：保证新内容的初始透明度与位移真正完成一帧绘制后再过渡到终态
    this.panelSwitchTimer = setTimeout(() => {
      this.panelSwitchTimer = -1;
      if (epoch !== this.panelEpoch) {
        return;
      }
      this.getUIContext().animateTo({
        duration: Motion.d(Motion.PANEL_ENTER_MS),
        curve: Curve.FastOutSlowIn
      }, () => {
        this.panelOpacity = 1;
        this.panelOffsetX = 0;
      });
    }, 16);
  }

  private buildSpaceTargets(): Array<NfcBindingTarget> {
    const list: Array<NfcBindingTarget> = [];
    for (let i = 0; i < this.spaces.length; i++) {
      const s: SpaceWithBoxes = this.spaces[i];
      const item: NfcBindingTarget = {
        targetType: TagTargetType.SPACE,
        id: s.id,
        name: s.name,
        subtitle: `${s.boxes.length} 盒 · ${s.totalItems} 件`,
        codeLabel: '收纳处',
        accentColor: s.accentColor,
        nfcUid: s.nfcUid,
        nfcBoundAt: s.nfcBoundAt,
        itemCount: s.totalItems,
        boxCount: s.boxes.length
      };
      list.push(item);
    }
    list.sort((a: NfcBindingTarget, b: NfcBindingTarget): number => {
      const aBound: number = a.nfcBoundAt > 0 ? 1 : 0;
      const bBound: number = b.nfcBoundAt > 0 ? 1 : 0;
      return bBound - aBound;
    });
    return list;
  }

  private buildBoxTargets(): Array<NfcBindingTarget> {
    const list: Array<NfcBindingTarget> = [];
    for (let i = 0; i < this.boxes.length; i++) {
      const b: BoxSummary = this.boxes[i];
      const item: NfcBindingTarget = {
        targetType: TagTargetType.BOX,
        id: b.id,
        name: b.name,
        subtitle: `${b.spaceName} · ${b.itemCount} 件`,
        codeLabel: b.codeLabel,
        accentColor: b.colorTag,
        nfcUid: b.nfcUid,
        nfcBoundAt: b.nfcBoundAt,
        itemCount: b.itemCount,
        boxCount: 0
      };
      list.push(item);
    }
    list.sort((a: NfcBindingTarget, b: NfcBindingTarget): number => {
      const aBound: number = a.nfcBoundAt > 0 ? 1 : 0;
      const bBound: number = b.nfcBoundAt > 0 ? 1 : 0;
      return bBound - aBound;
    });
    return list;
  }

  private buildAllTargets(): Array<NfcBindingTarget> {
    const spaces: Array<NfcBindingTarget> = this.buildSpaceTargets();
    const boxes: Array<NfcBindingTarget> = this.buildBoxTargets();
    const merged: Array<NfcBindingTarget> = [];
    for (let i = 0; i < spaces.length; i++) {
      merged.push(spaces[i]);
    }
    for (let i = 0; i < boxes.length; i++) {
      merged.push(boxes[i]);
    }
    merged.sort((a: NfcBindingTarget, b: NfcBindingTarget): number => {
      const aBound: number = a.nfcBoundAt > 0 ? 1 : 0;
      const bBound: number = b.nfcBoundAt > 0 ? 1 : 0;
      if (aBound !== bBound) {
        return bBound - aBound;
      }
      return a.targetType - b.targetType;
    });
    return merged;
  }

  private filteredPickerTargets(): Array<NfcBindingTarget> {
    return this.targetFilter === 0 ? this.buildSpaceTargets() : this.buildBoxTargets();
  }

  private filteredSimulateTargets(): Array<NfcBindingTarget> {
    if (this.simFilter === 1) {
      return this.buildSpaceTargets();
    }
    if (this.simFilter === 2) {
      return this.buildBoxTargets();
    }
    return this.buildAllTargets();
  }

  private boundSpaceCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].nfcBoundAt > 0) {
        count++;
      }
    }
    return count;
  }

  private boundBoxCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.boxes.length; i++) {
      if (this.boxes[i].nfcBoundAt > 0) {
        count++;
      }
    }
    return count;
  }

  private chooseTargetForWrite(target: NfcBindingTarget): void {
    this.stopWriting();
    this.selectedTarget = target;
    this.writeDone = false;
    this.writeUid = '';
    this.migratedHint = '';
    this.statusMessage = '';
    this.refreshNfcState();
  }

  private beginWriteReader(): void {
    this.refreshNfcState();
    if (this.selectedTarget === null) {
      return;
    }
    if (!this.nfcSupported) {
      this.statusMessage = '设备不支持 NFC';
      return;
    }
    if (!this.nfcOpen) {
      this.statusMessage = '请先开启 NFC';
      return;
    }
    if (this.listening) {
      return;
    }
    this.writeDone = false;
    this.migratedHint = '';
    this.listening = true;
    this.statusMessage = '';
    this.startPulse();
    NfcTagService.startReader((info: tag.TagInfo) => {
      this.handleTagFound(info);
    });
  }

  private async handleTagFound(info: tag.TagInfo): Promise<void> {
    if (this.writing || this.ctx === null || this.selectedTarget === null) {
      return;
    }
    this.writing = true;
    this.statusMessage = '正在写入';
    const current: NfcBindingTarget = this.selectedTarget;
    const result: NfcWriteResult = await NfcTagService.writeTargetUri(info, current.targetType, current.id);
    if (result.success) {
      const boundAt: number = Date.now();
      const bindOutcome: NfcBindOutcome = await SpotBoxRepository.bindTargetNfc(
        this.ctx, current.targetType, current.id, result.uidHex, boundAt);
      const updated: NfcBindingTarget = {
        targetType: current.targetType,
        id: current.id,
        name: current.name,
        subtitle: current.subtitle,
        codeLabel: current.codeLabel,
        accentColor: current.accentColor,
        nfcUid: result.uidHex,
        nfcBoundAt: boundAt,
        itemCount: current.itemCount,
        boxCount: current.boxCount
      };
      this.selectedTarget = updated;
      this.writeDone = true;
      this.writeUid = result.uidHex;
      if (bindOutcome.migratedFromName.length > 0) {
        const oldKind: string = bindOutcome.migratedFromType === TagTargetType.SPACE ? '收纳处' : '收纳盒';
        this.migratedHint = `该贴纸已自动从原${oldKind}「${bindOutcome.migratedFromName}」迁入`;
      }
      this.statusMessage = `绑定完成 · UID ${result.uidHex}`;
      this.onWriteSuccess();
    } else {
      this.statusMessage = result.message;
    }
    this.stopWriting();
  }

  private async unbindSelected(): Promise<void> {
    if (this.ctx === null || this.selectedTarget === null) {
      return;
    }
    const current: NfcBindingTarget = this.selectedTarget;
    await SpotBoxRepository.unbindTargetNfc(this.ctx, current.targetType, current.id);
    const updated: NfcBindingTarget = {
      targetType: current.targetType,
      id: current.id,
      name: current.name,
      subtitle: current.subtitle,
      codeLabel: current.codeLabel,
      accentColor: current.accentColor,
      nfcUid: '',
      nfcBoundAt: 0,
      itemCount: current.itemCount,
      boxCount: current.boxCount
    };
    this.selectedTarget = updated;
    this.writeDone = false;
    this.writeUid = '';
    this.statusMessage = '已解绑，可重新写入';
    this.onWriteSuccess();
  }

  private currentGuideStep(): number {
    if (this.writeDone) {
      return 3;
    }
    if (this.selectedTarget !== null) {
      return 2;
    }
    return 1;
  }

  private nfcBadgeText(): string {
    if (this.nfcSupported && this.nfcOpen) {
      return 'NFC 已就绪';
    }
    if (this.nfcSupported) {
      return 'NFC 未开启';
    }
    return '无 NFC 硬件';
  }

  private nfcBadgeFg(): string {
    if (this.nfcSupported && this.nfcOpen) {
      return this.colors().GREEN;
    }
    if (this.nfcSupported) {
      return this.colors().AMBER;
    }
    return this.colors().TEXT_AUX;
  }

  private nfcBadgeBg(): string {
    if (this.nfcSupported && this.nfcOpen) {
      return this.colors().GREEN_SOFT;
    }
    if (this.nfcSupported) {
      return this.colors().AMBER_SOFT;
    }
    return this.colors().CHIP_BG;
  }

  @Builder
  SheetHeader(title: string, showBack: boolean, showNfcBadge: boolean, showHelp: boolean) {
    Row({ space: 8 }) {
      if (showBack) {
        Column() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(18)
            .fontColor([this.colors().TEXT_MAIN])
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.colors().CHIP_BG)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          if (this.panelView === 1 && this.selectedTarget !== null && !this.writeDone) {
            this.stopWriting();
            this.selectedTarget = null;
            this.statusMessage = '';
          } else {
            this.goToPanel(0);
          }
        })
      }

      Text(title)
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors().TEXT_MAIN)

      if (showHelp) {
        HelpEntry({ topicId: HelpTopicIds.NFC_TAGGING, iconSize: 17, hitSize: 34 })
      }

      if (showNfcBadge) {
        Text(this.nfcBadgeText())
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.nfcBadgeFg())
          .backgroundColor(this.nfcBadgeBg())
          .borderRadius(999)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      }

      Blank()

      Column() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(15)
          .fontColor([this.colors().TEXT_SUB])
      }
      .width(30)
      .height(30)
      .borderRadius(15)
      .backgroundColor(this.colors().CHIP_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .hoverEffect(HoverEffect.Highlight)
      .clickEffect(Motion.pressEffect())
      .onClick(() => {
        this.closeMenu();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  MenuOptionCard(icon: Resource, iconColor: string, iconBg: string, title: string, onTap: () => void) {
    Row({ space: 12 }) {
      Column() {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([iconColor])
      }
      .width(38)
      .height(38)
      .borderRadius(12)
      .backgroundColor(iconBg)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().TEXT_MAIN)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([this.colors().TEXT_AUX])
    }
    .width('100%')
    .constraintSize({ minHeight: 60 })
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .borderRadius(18)
    .backgroundColor(this.colors().PAGE_BG)
    .border({ width: 1, color: this.colors().CARD_STROKE })
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(Motion.pressEffect())
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  HomePanel() {
    Column({ space: 10 }) {
      // 入口菜单标题 + 问号帮助：三项功能说明、标签选型、粘贴位置、绑定规则统一收入二级帮助
      this.SheetHeader('NFC 与贴纸', false, true, true)

      // 仅在有已贴标签时展示实际统计；未贴状态不再堆叠引导语
      if (this.boundSpaceCount() + this.boundBoxCount() > 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.nfc'))
            .fontSize(15)
            .fontColor([this.colors().GREEN])
          Text(`已贴 NFC：${this.boundSpaceCount()} 处收纳处 · ${this.boundBoxCount()} 个收纳盒`)
            .fontSize(12)
            .lineHeight(17)
            .fontColor(this.colors().GREEN)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 9, bottom: 9 })
        .borderRadius(12)
        .backgroundColor(this.colors().GREEN_SOFT)
      }

      this.MenuOptionCard(
        $r('sys.symbol.nfc_fill'),
        this.colors().PRIMARY,
        this.colors().PRIMARY_SOFT,
        '写入 / 管理 NFC',
        () => {
          this.goToPanel(1);
        }
      )

      this.MenuOptionCard(
        $r('sys.symbol.hand_tap'),
        this.colors().GREEN,
        this.colors().GREEN_SOFT,
        '模拟碰一碰',
        () => {
          this.goToPanel(2);
        }
      )

      this.MenuOptionCard(
        $r('sys.symbol.qrcode'),
        this.colors().TEXT_MAIN,
        this.colors().DIVIDER,
        '二维码贴纸',
        () => {
          this.goToPanel(3);
        }
      )

      Row({ space: 8 }) {
        Button('A4 拼版打印').layoutWeight(1).fontSize(14)
          .backgroundColor(this.colors().PRIMARY_SOFT).fontColor(this.colors().PRIMARY)
          .onClick(() => {
            this.closeMenu();
            this.onOpenLabelBatch();
          })
        Button('NFC 批量连写').layoutWeight(1).fontSize(14)
          .backgroundColor(this.colors().GREEN_SOFT).fontColor(this.colors().GREEN)
          .onClick(() => {
            this.closeMenu();
            this.onOpenNfcBatch();
          })
      }
    }
    .width('100%')
  }

  @Builder
  PickerTargetSwitch() {
    Row({ space: 4 }) {
      Text(`收纳处 (${this.spaces.length})`)
        .layoutWeight(1)
        .height(34)
        .fontSize(13)
        .fontWeight(this.targetFilter === 0 ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.targetFilter === 0 ? this.colors().PRIMARY : this.colors().TEXT_SUB)
        .textAlign(TextAlign.Center)
        .borderRadius(9)
        .backgroundColor(this.targetFilter === 0 ? this.colors().CARD_BG : Color.Transparent)
        .shadow(this.targetFilter === 0 ? { radius: 4, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 } : { radius: 0, color: Color.Transparent })
        .animation({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.FastOutSlowIn })
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.targetFilter = 0;
        })
      Text(`收纳盒 (${this.boxes.length})`)
        .layoutWeight(1)
        .height(34)
        .fontSize(13)
        .fontWeight(this.targetFilter === 1 ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.targetFilter === 1 ? this.colors().PRIMARY : this.colors().TEXT_SUB)
        .textAlign(TextAlign.Center)
        .borderRadius(9)
        .backgroundColor(this.targetFilter === 1 ? this.colors().CARD_BG : Color.Transparent)
        .shadow(this.targetFilter === 1 ? { radius: 4, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 } : { radius: 0, color: Color.Transparent })
        .animation({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.FastOutSlowIn })
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.targetFilter = 1;
        })
    }
    .width('100%')
    .padding(3)
    .borderRadius(12)
    .backgroundColor(this.colors().SURFACE_TRAY)
  }

  @Builder
  SimulateFilterBar() {
    Row({ space: 4 }) {
      Text('全部')
        .layoutWeight(1)
        .height(32)
        .fontSize(12)
        .fontWeight(this.simFilter === 0 ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.simFilter === 0 ? this.colors().PRIMARY : this.colors().TEXT_SUB)
        .textAlign(TextAlign.Center)
        .borderRadius(9)
        .backgroundColor(this.simFilter === 0 ? this.colors().CARD_BG : Color.Transparent)
        .shadow(this.simFilter === 0 ? { radius: 4, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 } : { radius: 0, color: Color.Transparent })
        .animation({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.FastOutSlowIn })
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.simFilter = 0;
        })
      Text('收纳处')
        .layoutWeight(1)
        .height(32)
        .fontSize(12)
        .fontWeight(this.simFilter === 1 ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.simFilter === 1 ? this.colors().PRIMARY : this.colors().TEXT_SUB)
        .textAlign(TextAlign.Center)
        .borderRadius(9)
        .backgroundColor(this.simFilter === 1 ? this.colors().CARD_BG : Color.Transparent)
        .shadow(this.simFilter === 1 ? { radius: 4, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 } : { radius: 0, color: Color.Transparent })
        .animation({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.FastOutSlowIn })
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.simFilter = 1;
        })
      Text('收纳盒')
        .layoutWeight(1)
        .height(32)
        .fontSize(12)
        .fontWeight(this.simFilter === 2 ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.simFilter === 2 ? this.colors().PRIMARY : this.colors().TEXT_SUB)
        .textAlign(TextAlign.Center)
        .borderRadius(9)
        .backgroundColor(this.simFilter === 2 ? this.colors().CARD_BG : Color.Transparent)
        .shadow(this.simFilter === 2 ? { radius: 4, color: this.colors().SHADOW_COLOR_SOFT, offsetY: 1 } : { radius: 0, color: Color.Transparent })
        .animation({ duration: Motion.d(Motion.EXPAND_MS), curve: Curve.FastOutSlowIn })
        .clickEffect(Motion.pressEffect())
        .onClick(() => {
          this.simFilter = 2;
        })
    }
    .width('100%')
    .padding(3)
    .borderRadius(12)
    .backgroundColor(this.colors().SURFACE_TRAY)
  }

  @Builder
  StepDot(stepNum: number, label: string) {
    Row({ space: 5 }) {
      Text(`${stepNum}`)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.currentGuideStep() >= stepNum ? this.colors().ON_PRIMARY : this.colors().TEXT_AUX)
        .width(20)
        .height(20)
        .borderRadius(10)
        .textAlign(TextAlign.Center)
        .backgroundColor(this.currentGuideStep() >= stepNum ? this.colors().PRIMARY : this.colors().CARD_STROKE)
      Text(label)
        .fontSize(12)
        .fontWeight(this.currentGuideStep() === stepNum ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.currentGuideStep() >= stepNum ? this.colors().TEXT_MAIN : this.colors().TEXT_AUX)
    }
    .alignItems(VerticalAlign.Center)
  }

  private targetsForPanel(panelMode: number): Array<NfcBindingTarget> {
    if (panelMode === 2) {
      return this.filteredSimulateTargets();
    }
    return this.filteredPickerTargets();
  }

  private targetRenderKey(panelMode: number, target: NfcBindingTarget): string {
    return `nfc_p${panelMode}_${target.targetType}_${target.id}_${target.nfcBoundAt}_${target.name}_${target.codeLabel}_${target.subtitle}_${target.itemCount}`;
  }

  @Builder
  ReactiveTargetList(
    panelMode: number,
    actionLabel: string,
    boundActionLabel: string,
    actionColor: string,
    actionBg: string,
    onPick: (target: NfcBindingTarget) => void
  ) {
    if (this.targetsForPanel(panelMode).length === 0) {
      Column({ space: 12 }) {
        Text(this.spaces.length === 0 ? '暂无收纳处' : '该分类下暂无记录')
          .fontSize(13)
          .fontColor(this.colors().TEXT_SUB)
        if (this.spaces.length === 0) {
          Text('新建收纳处')
            .height(38)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .padding({ left: 18, right: 18 })
            .backgroundColor(this.colors().PRIMARY)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(19)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.closeMenu();
              this.onCreateSpace();
            })
        }
      }
      .width('100%')
      .padding({ top: 28, bottom: 28 })
      .alignItems(HorizontalAlign.Center)
    } else {
      Scroll() {
        Column({ space: 8 }) {
          ForEach(this.targetsForPanel(panelMode), (target: NfcBindingTarget) => {
            Row({ space: 10 }) {
              Text(target.codeLabel)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(target.accentColor)
                .backgroundColor(this.colors().CHIP_BG)
                .borderRadius(7)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .flexShrink(0)

              Column({ space: 2 }) {
                Text(target.name)
                  .fontSize(14)
                  .lineHeight(19)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
                  .textAlign(TextAlign.Start)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .wordBreak(WordBreak.BREAK_ALL)
                  .width('100%')
                  .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                    this.showTargetDetail(target, `${target.codeLabel} · 完整名称`);
                  }))
                Row({ space: 6 }) {
                  Text(target.subtitle)
                    .fontSize(11)
                    .lineHeight(15)
                    .fontColor(this.colors().TEXT_AUX)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .wordBreak(WordBreak.BREAK_ALL)
                    .layoutWeight(1)
                    .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                      this.showTargetDetail(target, `${target.codeLabel} · 位置说明`);
                    }))
                  if (target.nfcBoundAt > 0) {
                    Text('已贴 NFC')
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors().GREEN)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text(target.nfcBoundAt > 0 && boundActionLabel.length > 0 ? boundActionLabel : actionLabel)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(target.nfcBoundAt > 0 && boundActionLabel.length > 0 ? this.colors().GREEN : actionColor)
                .backgroundColor(target.nfcBoundAt > 0 && boundActionLabel.length > 0 ? this.colors().GREEN_SOFT : actionBg)
                .borderRadius(999)
                .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                .maxLines(1)
                .flexShrink(0)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(14)
            .backgroundColor(this.colors().PAGE_BG)
            .border({ width: 1, color: target.nfcBoundAt > 0 ? this.colors().SUCCESS_BORDER : this.colors().CARD_STROKE })
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              onPick(target);
            })
          }, (target: NfcBindingTarget): string => this.themeRev + '_' + (this.targetRenderKey(panelMode, target)))
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 268 })
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  WriteGuidePanel() {
    Column({ space: 12 }) {
      this.SheetHeader('写入 / 管理 NFC', true, false, true)

      Row() {
        this.StepDot(1, '选位置')
        Blank()
        this.StepDot(2, '贴近写卡')
        Blank()
        this.StepDot(3, '完成绑定')
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(12)
      .backgroundColor(this.colors().PAGE_BG)

      if (this.selectedTarget === null) {
        this.PickerTargetSwitch()

        this.ReactiveTargetList(
          1,
          '绑定',
          '管理',
          this.colors().PRIMARY,
          this.colors().PRIMARY_SOFT,
          (target: NfcBindingTarget) => {
            this.chooseTargetForWrite(target);
          }
        )
      } else {
        Row({ space: 8 }) {
          Text(this.selectedTarget.codeLabel)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.selectedTarget.accentColor)
            .backgroundColor(this.colors().CHIP_BG)
            .borderRadius(7)
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .flexShrink(0)
          Text(this.selectedTarget.name)
            .fontSize(14)
            .lineHeight(19)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
            .textAlign(TextAlign.Start)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .layoutWeight(1)
            .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
              this.showSelectedTargetDetail(`${this.selectedTarget !== null ? this.selectedTarget.codeLabel : ''} · 写入目标`);
            }))
          Text('更换')
            .fontSize(12)
            .fontColor(this.colors().PRIMARY)
            .padding({ left: 6, right: 2, top: 2, bottom: 2 })
            .maxLines(1)
            .flexShrink(0)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.stopWriting();
              this.selectedTarget = null;
              this.writeDone = false;
              this.migratedHint = '';
              this.statusMessage = '';
            })
        }
        .width('100%')
        .padding(12)
        .borderRadius(14)
        .backgroundColor(this.colors().PAGE_BG)
        .border({ width: 1, color: this.colors().CARD_STROKE })

        if (this.writeDone) {
          Column({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
              .fontSize(40)
              .fontColor([this.colors().GREEN])
            Text('NFC 贴纸写入成功')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
            Text(this.selectedTarget.name)
              .fontSize(12)
              .lineHeight(18)
              .fontColor(this.colors().TEXT_SUB)
              .textAlign(TextAlign.Center)
              .wordBreak(WordBreak.BREAK_ALL)
              .width('100%')
            if (this.migratedHint.length > 0) {
              Text(this.migratedHint)
                .fontSize(11)
                .fontColor(this.colors().PRIMARY)
                .textAlign(TextAlign.Center)
                .wordBreak(WordBreak.BREAK_ALL)
                .width('100%')
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 16, bottom: 16 })
          .borderRadius(16)
          .backgroundColor(this.colors().GREEN_SOFT)
          .transition(Motion.expandTransition())

          Row({ space: 10 }) {
            Text('继续管理')
              .layoutWeight(1)
              .height(42)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.colors().INPUT_BG)
              .fontColor(this.colors().TEXT_MAIN)
              .borderRadius(21)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.selectedTarget = null;
                this.writeDone = false;
                this.migratedHint = '';
                this.statusMessage = '';
              })
            Text(this.selectedTarget.targetType === TagTargetType.SPACE ? '定位该收纳处' : '打开收纳盒')
              .layoutWeight(1)
              .height(42)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.colors().PRIMARY)
              .fontColor(this.colors().ON_PRIMARY)
              .borderRadius(21)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                const target: NfcBindingTarget | null = this.selectedTarget;
                this.closeMenu();
                if (target !== null) {
                  this.onOpenTarget(target.targetType, target.id);
                }
              })
          }
          .width('100%')
        } else if (this.listening) {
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
              .width(54)
              .height(54)
              .borderRadius(27)
              .backgroundColor(this.colors().PRIMARY)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }
            .width(90)
            .height(90)

            Text(this.statusMessage.length > 0 ? this.statusMessage : '贴近手机感应区')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
              .textAlign(TextAlign.Center)
              .wordBreak(WordBreak.BREAK_ALL)
              .width('100%')
            Text(RouteDispatcher.urlForTarget(this.selectedTarget.targetType, this.selectedTarget.id))
              .fontSize(11)
              .fontColor(this.colors().TEXT_AUX)
              .textAlign(TextAlign.Center)
              .wordBreak(WordBreak.BREAK_ALL)
              .width('100%')
          }
          .width('100%')
          .padding({ top: 14, bottom: 16 })
          .borderRadius(16)
          .backgroundColor(this.colors().PRIMARY_SOFT)
          .transition(Motion.expandTransition())

          Text('取消等待')
            .width('100%')
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.colors().INPUT_BG)
            .fontColor(this.colors().TEXT_SUB)
            .borderRadius(22)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              this.stopWriting();
              this.statusMessage = '';
            })
        } else {
          if (this.selectedTarget.nfcBoundAt > 0) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(16)
                  .fontColor([this.colors().GREEN])
                Text('已绑定 NFC 贴纸')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().GREEN)
                  .layoutWeight(1)
                Text('复制 UID')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().GREEN)
                  .backgroundColor(this.colors().CARD_BG)
                  .borderRadius(999)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                  .maxLines(1)
                  .flexShrink(0)
                  .hoverEffect(HoverEffect.Highlight)
                  .clickEffect(Motion.pressEffect())
                  .onClick(() => {
                    if (this.selectedTarget !== null) {
                      this.copyText(this.selectedTarget.nfcUid, ' UID');
                    }
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text(`UID ${this.selectedTarget.nfcUid}`)
                .fontSize(12)
                .lineHeight(18)
                .fontColor(this.colors().GREEN)
                .wordBreak(WordBreak.BREAK_ALL)
                .width('100%')
                .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
                  this.showSelectedUidDetail();
                }))
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(12)
            .backgroundColor(this.colors().GREEN_SOFT)
          }

          if (this.statusMessage.length > 0) {
            Text(this.statusMessage)
              .fontSize(12)
              .fontColor(this.colors().AMBER)
              .width('100%')
              .textAlign(TextAlign.Center)
          }

          if (this.nfcSupported && this.nfcOpen) {
            Row({ space: 10 }) {
              Text(this.selectedTarget.nfcBoundAt > 0 ? '重新写入 / 换贴' : '开始写入')
                .layoutWeight(1)
                .height(44)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .textAlign(TextAlign.Center)
                .backgroundColor(this.colors().PRIMARY)
                .fontColor(this.colors().ON_PRIMARY)
                .borderRadius(22)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  this.beginWriteReader();
                })
              if (this.selectedTarget.nfcBoundAt > 0) {
                Text('解绑')
                  .width(84)
                  .height(44)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .textAlign(TextAlign.Center)
                  .backgroundColor(this.colors().BRICK_SOFT)
                  .fontColor(this.colors().BRICK)
                  .borderRadius(22)
                  .hoverEffect(HoverEffect.Highlight)
                  .clickEffect(Motion.pressEffect())
                  .onClick(() => {
                    this.unbindSelected();
                  })
              }
            }
            .width('100%')
          } else {
            Row({ space: 10 }) {
              Text('模拟碰一碰')
                .layoutWeight(1)
                .height(44)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .textAlign(TextAlign.Center)
                .backgroundColor(this.colors().GREEN)
                .fontColor(this.colors().ON_PRIMARY)
                .borderRadius(22)
                .hoverEffect(HoverEffect.Highlight)
                .clickEffect(Motion.pressEffect())
                .onClick(() => {
                  const target: NfcBindingTarget | null = this.selectedTarget;
                  this.closeMenu();
                  if (target !== null) {
                    this.onSimulateTarget(target.targetType, target.id, target.name);
                  }
                })
              if (this.selectedTarget.nfcBoundAt > 0) {
                Text('解绑贴纸')
                  .width(96)
                  .height(44)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .textAlign(TextAlign.Center)
                  .backgroundColor(this.colors().BRICK_SOFT)
                  .fontColor(this.colors().BRICK)
                  .borderRadius(22)
                  .hoverEffect(HoverEffect.Highlight)
                  .clickEffect(Motion.pressEffect())
                  .onClick(() => {
                    this.unbindSelected();
                  })
              } else {
                Text('改用二维码')
                  .layoutWeight(1)
                  .height(44)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .textAlign(TextAlign.Center)
                  .backgroundColor(this.colors().PRIMARY_SOFT)
                  .fontColor(this.colors().PRIMARY)
                  .borderRadius(22)
                  .hoverEffect(HoverEffect.Highlight)
                  .clickEffect(Motion.pressEffect())
                  .onClick(() => {
                    const target: NfcBindingTarget | null = this.selectedTarget;
                    this.closeMenu();
                    if (target !== null) {
                      this.onOpenTagStudio(target.targetType, target.id, 1);
                    }
                  })
              }
            }
            .width('100%')
          }
        }
      }
    }
    .width('100%')
  }

  @Builder
  SimulatePanel() {
    Column({ space: 12 }) {
      this.SheetHeader('模拟碰一碰', true, false, false)

      this.SimulateFilterBar()

      this.ReactiveTargetList(
        2,
        '碰一碰',
        '碰一碰',
        this.colors().GREEN,
        this.colors().GREEN_SOFT,
        (target: NfcBindingTarget) => {
          this.closeMenu();
          this.onSimulateTarget(target.targetType, target.id, target.name);
        }
      )
    }
    .width('100%')
  }

  @Builder
  QrPickerPanel() {
    Column({ space: 12 }) {
      this.SheetHeader('生成二维码贴纸', true, false, false)

      this.PickerTargetSwitch()

      this.ReactiveTargetList(
        3,
        '生成',
        '',
        this.colors().PRIMARY,
        this.colors().PRIMARY_SOFT,
        (target: NfcBindingTarget) => {
          this.closeMenu();
          this.onOpenTagStudio(target.targetType, target.id, 1);
        }
      )
    }
    .width('100%')
  }

  build() {
    Stack({ alignContent: this.isWide ? Alignment.Center : Alignment.Bottom }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column()
        // 略大于屏幕，避免整层上移/缩放转场时在边缘露出缝隙
        .width('120%')
        .height('120%')
        .backgroundColor(this.colors().SCRIM)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          this.closeMenu();
        })

      Column() {
        if (!this.isWide) {
          Column()
            .width(36)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.colors().CARD_STROKE)
            .margin({ bottom: 14 })
        }

        Column() {
          if (this.panelView === 0) {
            this.HomePanel()
          } else if (this.panelView === 1) {
            this.WriteGuidePanel()
          } else if (this.panelView === 2) {
            this.SimulatePanel()
          } else {
            this.QrPickerPanel()
          }
        }
        .width('100%')
        .opacity(this.panelOpacity)
        .translate({ x: this.panelOffsetX })
      }
      .width(this.isWide ? '88%' : '100%')
      .constraintSize({ maxWidth: this.isWide ? 560 : 600 })
      .padding({
        left: 20,
        right: 20,
        top: this.isWide ? 20 : 12,
        bottom: this.isWide ? 22 : Math.max(20, this.safeBottomVp + 12)
      })
      .backgroundColor(this.colors().SURFACE_ELEVATED)
      .borderRadius(this.isWide
        ? 24
        : { topLeft: 26, topRight: 26, bottomLeft: 0, bottomRight: 0 })
      .border({ width: 1, color: this.colors().CARD_STROKE })
      .shadow({ radius: 28, color: this.colors().SHADOW_COLOR, offsetY: -4 })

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
    }
    .width('100%')
    .height('100%')
    // 手机端底部上移进入 / 宽屏居中淡入缩放；退出 180ms；减弱动效时瞬时切换
    .transition(Motion.sheetTransition(this.isWide))
  }
}
