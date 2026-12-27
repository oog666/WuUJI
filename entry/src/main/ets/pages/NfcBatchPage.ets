import { isBoxEffectivelyLocked } from '../common/PrivacyLockRules';
import { PrivacyLockOverlay } from '../components/PrivacyLockOverlay';
import { Context } from '@kit.AbilityKit';
import { KeyCode } from '@kit.InputKit';
import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { BoxSummary, SpaceWithBoxes, RouteParams } from '../common/Types';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { tag } from '@kit.ConnectivityKit';
import { Motion } from '../common/Motion';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { NfcTagService } from '../services/NfcTagService';
import { NfcBatchEntry, NfcBatchItemStatus, buildNfcBatchQueue, summarizeNfcBatch, applyBatchEntryResult,
  canEnableReadOnlyLock, isDuplicateSessionUid, findNextPendingIndex } from '../common/NfcBatchRules';

@Entry
@Component
struct NfcBatchPage {
  @StorageProp('themeRev') themeRev: number = 0;
  @StorageProp('safeTopVp') safeTopVp: number = 0;
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;
  @State spaces: Array<SpaceWithBoxes> = [];
  @State boxes: Array<BoxSummary> = [];
  @State spaceId: string = '';
  @State selected: Array<string> = [];
  @State status: string = '正在加载收纳盒…';
  private ctx: Context | undefined = undefined;
  private disposed: boolean = false;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    this.ctx = this.getUIContext().getHostContext();
    const params = this.getUIContext().getRouter().getParams() as RouteParams;
    this.load(params ?? {});
  }

  private async load(params: RouteParams): Promise<void> {
    if (!this.ctx) {
      this.status = '无法获取应用环境';
      return;
    }
    try {
      const snapshot = await SpotBoxRepository.loadHomeSnapshot(this.ctx);
      if (this.disposed) {
        return;
      }
      this.spaces = snapshot.spaces.filter((s: SpaceWithBoxes) => s.isLocked !== 1);
      this.boxes = snapshot.allBoxes.filter((b: BoxSummary) => !isBoxEffectivelyLocked(b, snapshot.spaces));
      const initial = params.initialBatchSpaceId ?? params.spaceId ?? '';
      this.spaceId = this.spaces.some((s: SpaceWithBoxes): boolean => s.id === initial) ? initial : '';
      this.status = this.boxes.length ? '' : '暂无收纳盒，请先添加收纳盒';
      this.filterSpace(this.spaceId);
    } catch {
      this.status = '收纳盒加载失败，请返回重试';
    }
  }

  private async resetRound(): Promise<void> {
    if (this.writing || !this.queue.length) {
      return;
    }
    this.pause();
    this.queue = [];
    this.current = -1;
    this.writtenUids = [];
    this.lockReadOnly = false;
    this.includeBound = false;
    this.selected = [];
    this.spaces = [];
    this.boxes = [];
    this.status = '正在刷新绑定状态…';
    await this.load({ initialBatchSpaceId: this.spaceId });
  }

  private toggle(id: string): void {
    this.selected = this.selected.includes(id) ? this.selected.filter((v: string): boolean => v !== id) :
      this.selected.concat([id]);
  }

  @Builder
  SpacePicker() {
    Scroll() {
      Row({ space: 6 }) {
        Button('全部').fontSize(13).height(36)
          .backgroundColor(!this.spaceId ? this.colors().PRIMARY : this.colors().INPUT_BG)
          .fontColor(!this.spaceId ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
          .onClick(() => this.filterSpace(''))
        ForEach(this.spaces, (space: SpaceWithBoxes) => {
          Button(space.name).height(36).fontSize(13).constraintSize({ maxWidth: 190 })
            .backgroundColor(this.spaceId === space.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
            .fontColor(this.spaceId === space.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
            .onClick(() => this.filterSpace(space.id))
        }, (s: SpaceWithBoxes): string => JSON.stringify([this.themeRev, s.id, s.name, this.spaceId]))
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
  }

  @State includeBound: boolean = false;
  @State lockReadOnly: boolean = false;
  @State queue: Array<NfcBatchEntry> = [];
  @State current: number = -1;
  @State reading: boolean = false;
  @State writing: boolean = false;
  @State pulse: number = 1;
  private timer: number = -1;
  private visible: boolean = true;
  private writtenUids: Array<string> = [];

  private candidates(): Array<NfcBatchEntry> {
    return buildNfcBatchQueue(this.boxes, this.spaceId, this.includeBound);
  }

  private filterSpace(id: string): void {
    this.spaceId = id;
    this.selected = this.candidates().map((entry: NfcBatchEntry): string => entry.id);
    this.status = this.selected.length ? '' : '没有符合条件的收纳盒';
  }

  onPageShow(): void {
    this.visible = true;
  }

  onPageHide(): void {
    this.visible = false;
    this.pause();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.visible = false;
    this.pause();
  }

  private pause(): void {
    NfcTagService.stopReader();
    this.reading = false;
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    this.pulse = 1;
  }

  private confirmLock(start: boolean): void {
    if (!start && this.lockReadOnly) {
      this.lockReadOnly = false;
      return;
    }
    if (start && !this.lockReadOnly) {
      this.begin();
      return;
    }
    this.getUIContext().showAlertDialog({
      title: start ? `确认永久锁定 ${this.selected.length} 张贴纸？` : '开启写后永久只读？',
      message: '物理不可逆，锁定后该贴纸永久无法擦写或改绑到其他收纳盒。请确认目标与贴纸一一对应。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: start ? '确认锁定并开始' : '确认开启', fontColor: this.colors().BRICK,
        action: () => {
          if (!this.visible || this.queue.length) {
            return;
          }
          if (start) {
            this.begin();
          } else {
            this.lockReadOnly = canEnableReadOnlyLock(true, true);
          }
        } }
    });
  }

  private begin(): void {
    if (!this.visible || this.writing || this.queue.length || !this.selected.length) {
      return;
    }
    const ids = new Set<string>(this.selected);
    this.queue = this.candidates().filter((item: NfcBatchEntry): boolean => ids.has(item.id));
    this.current = findNextPendingIndex(this.queue, -1);
    this.writtenUids = [];
    this.resume();
  }

  private resume(): void {
    if (!this.visible || this.reading || this.writing || this.current < 0) {
      return;
    }
    if (!NfcTagService.isSupported() || !NfcTagService.isNfcOpen()) {
      this.status = NfcTagService.isSupported() ? '请开启 NFC 后继续' : '设备不支持 NFC';
      return;
    }
    NfcTagService.startReader((info: tag.TagInfo) => {
      this.handleTag(info);
    });
    this.reading = NfcTagService.readerActive();
    this.status = this.reading ? '请贴近一张新贴纸' : '读卡器启动失败，请重试';
    if (this.reading && !Motion.reduced()) {
      this.timer = setInterval(() => {
        if (this.reading && this.visible) {
          this.getUIContext().animateTo({ duration: 720, curve: Curve.EaseInOut }, () => {
            this.pulse = this.pulse === 1 ? 1.3 : 1;
          });
        }
      }, 800);
    }
  }

  private advance(): void {
    this.current = findNextPendingIndex(this.queue, this.current);
    if (this.current < 0) {
      if (this.reading) {
        this.pause();
      }
      this.status = '本轮已完成';
    }
  }

  private finishCurrent(status: NfcBatchItemStatus, message: string): void {
    if (this.writing || this.current < 0) {
      return;
    }
    const item = this.queue[this.current];
    this.queue = applyBatchEntryResult(this.queue, this.current, status, item.uidHex, item.locked, message);
    this.status = message;
    this.advance();
  }

  private async handleTag(info: tag.TagInfo): Promise<void> {
    if (!this.visible || !this.reading || this.writing || this.current < 0 || !this.ctx) {
      return;
    }
    const uid = NfcTagService.tagUid(info);
    if (!uid || isDuplicateSessionUid(uid, this.writtenUids)) {
      NfcTagService.triggerWriteHaptic(false);
      this.status = uid ? '本轮已写过这张贴纸，请换下一张空白贴纸' : '无法识别 UID，请更换贴纸';
      return;
    }
    const index = this.current;
    const item = this.queue[index];
    this.writing = true;
    this.status = '正在写入，请勿移动贴纸';
    let written = false;
    let locked = false;
    let message = '';
    try {
      const result = await NfcTagService.writeTargetUri(info, item.targetType, item.id, this.lockReadOnly);
      written = result.success;
      if (!written) {
        message = result.message;
      } else {
        this.writtenUids.push(uid);
        locked = result.locked === true;
        message = result.lockMessage ?? '已写入，未锁定';
        await SpotBoxRepository.bindTargetNfc(this.ctx, item.targetType, item.id, uid, Date.now());
        DataChangeSignal.markNfcChanged();
        NfcTagService.triggerWriteHaptic(true);
        if (!this.disposed) {
          this.queue = applyBatchEntryResult(this.queue, index, 'success', uid, locked, message);
          this.status = message + '，请换下一张贴纸';
          this.advance();
        }
        return;
      }
    } catch {
      message = written ? message + ' · 本地绑定失败，请核对贴纸' : '写入异常，请检查贴纸';
    } finally {
      this.writing = false;
    }
    NfcTagService.triggerWriteHaptic(false);
    if (!this.disposed) {
      this.queue = applyBatchEntryResult(this.queue, index, written ? 'failed' : 'pending', uid, locked, message);
      this.status = written ? message : message + '，可直接重贴';
      if (written) {
        if (this.reading) {
          this.pause();
        }
        this.advance();
      }
    }
  }

  private summary(): string {
    const s = summarizeNfcBatch(this.queue);
    return `成功 ${s.success}  ·  已锁 ${s.lockedCount}  ·  跳过 ${s.skipped}  ·  失败 ${s.failed}`;
  }

  private record(item: NfcBatchEntry): string {
    const state = item.status === 'success' ? '成功' : item.status === 'failed' ? '失败' :
      item.status === 'skipped' ? '跳过' : '待写';
    return [state, item.spaceName, item.uidHex, item.message].filter((v: string): boolean => v.length > 0).join(' · ');
  }

  @Builder
  Setup() {
    Column({ space: 12 }) {
      this.SpacePicker()
      Row() {
        Text('包含已绑定（重新覆写）').layoutWeight(1).fontColor(this.colors().TEXT_MAIN).fontSize(14)
        Toggle({ type: ToggleType.Switch, isOn: this.includeBound }).selectedColor(this.colors().PRIMARY)
          .onChange((value: boolean) => {
            this.includeBound = value;
            this.filterSpace(this.spaceId);
          })
      }
      Row() {
        Text('写入同时永久只读锁定').layoutWeight(1).fontSize(14)
          .fontColor(this.lockReadOnly ? this.colors().BRICK : this.colors().TEXT_MAIN)
        Toggle({ type: ToggleType.Switch, isOn: this.lockReadOnly })
          .selectedColor(this.colors().BRICK).hitTestBehavior(HitTestMode.None).focusable(false)
      }.width('100%').onClick(() => this.confirmLock(false))
      Button(`开始批量连写 · ${this.selected.length} 个`).width('100%').height(46)
        .fontColor(this.colors().ON_PRIMARY).backgroundColor(this.lockReadOnly ? this.colors().BRICK : this.colors().PRIMARY)
        .enabled(this.selected.length > 0).onClick(() => this.confirmLock(true))
      ForEach(this.candidates(), (item: NfcBatchEntry) => {
        Row({ space: 10 }) {
          Text(this.selected.includes(item.id) ? '✓' : '○').fontColor(this.colors().PRIMARY).width(20)
          Column({ space: 4 }) {
            Text(item.codeLabel + '  ' + item.name).fontColor(this.colors().TEXT_MAIN).fontSize(15)
            Text(item.spaceName + (item.alreadyBound ? ' · 已绑定' : '')).fontSize(12).fontColor(this.colors().TEXT_SUB)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        }.width('100%').padding(12).borderRadius(12)
        .backgroundColor(this.selected.includes(item.id) ? this.colors().PRIMARY_SOFT : this.colors().INPUT_BG)
        .onClick(() => this.toggle(item.id))
      }, (item: NfcBatchEntry): string => JSON.stringify([this.themeRev, item.id, item.name,
        item.spaceName, item.codeLabel, item.alreadyBound, this.selected.includes(item.id)]))
    }.width('100%').padding(14).backgroundColor(this.colors().CARD_BG).borderRadius(18)
  }

  @Builder
  Workbench() {
    Column({ space: 12 }) {
      Text(`第 ${this.current + 1} / ${this.queue.length} 个 · 已完成 ${summarizeNfcBatch(this.queue).completed} 个`)
        .fontSize(14).fontColor(this.colors().TEXT_SUB)
      Stack() {
        Column().width(60).height(60).borderRadius(30).backgroundColor(this.colors().PRIMARY_SOFT)
          .scale({ x: this.pulse, y: this.pulse })
        SymbolGlyph($r('sys.symbol.nfc_fill')).fontSize(30).fontColor([this.colors().PRIMARY])
      }.height(82)
      Text(this.queue[this.current].codeLabel + '  ' + this.queue[this.current].name)
        .fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
      Text(this.queue[this.current].spaceName).fontSize(14).fontColor(this.colors().TEXT_SUB)
      if (this.lockReadOnly) {
        Text('写入后将尝试永久只读锁定').fontColor(this.colors().BRICK).fontSize(14)
      }
      Row({ space: 8 }) {
        Button(this.reading ? '暂停' : '继续').layoutWeight(1).fontColor(this.colors().ON_PRIMARY)
          .backgroundColor(this.colors().PRIMARY).onClick(() => {
            if (this.reading) {
              this.pause();
              this.status = '已暂停读卡';
            } else {
              this.resume();
            }
          })
        Button('跳过此盒').layoutWeight(1).fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().INPUT_BG)
          .onClick(() => this.finishCurrent('skipped', '已跳过'))
      }.enabled(!this.writing)
      if (this.queue[this.current].message.length > 0) {
        Button('记为失败并继续').backgroundColor(this.colors().BRICK_SOFT).fontColor(this.colors().BRICK)
          .enabled(!this.writing).onClick(() => this.finishCurrent('failed', this.queue[this.current].message))
      }
    }.width('100%').padding(16).backgroundColor(this.colors().CARD_BG).borderRadius(18)
  }

  @StorageProp('privacyCovered') privacyCovered: boolean = false;

  onBackPress(): boolean {
    return this.privacyCovered;
  }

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
    Column() {
      Row({ space: 12 }) {
        Button('返回').fontSize(14).backgroundColor(this.colors().INPUT_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => this.getUIContext().getRouter().back())
        Text('NFC 批量连写').fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
      }.width('100%').padding(16).constraintSize({ maxWidth: 760 })
      Scroll() {
        Column({ space: 14 }) {
          if (this.queue.length > 0 && this.current >= 0 && !this.reading) {
            Text('读卡已暂停').fontColor(this.colors().AMBER).fontSize(14)
          }
          if (this.status.length > 0) {
            Text(this.status).fontSize(15).fontColor(this.colors().TEXT_MAIN)
          }
          if (!this.queue.length) {
            this.Setup()
          } else {
            if (this.current >= 0) {
              this.Workbench()
            }
            Text(this.summary()).fontSize(14).fontColor(this.colors().TEXT_MAIN)
            Button(this.current < 0 ? '再来一轮' : '结束并重选')
              .width('100%').fontColor(this.colors().PRIMARY).backgroundColor(this.colors().PRIMARY_SOFT)
              .enabled(!this.writing).onClick(() => this.resetRound())
            ForEach(this.queue, (item: NfcBatchEntry, index: number) => {
              Column({ space: 5 }) {
                Text(item.codeLabel + '  ' + item.name).fontColor(this.colors().TEXT_MAIN).fontSize(15)
                Text(this.record(item)).fontSize(13)
                  .fontColor(item.status === 'failed' ? this.colors().BRICK : this.colors().TEXT_SUB)
              }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(14)
              .backgroundColor(this.current === index ? this.colors().PRIMARY_SOFT : this.colors().CARD_BG)
              .onClick(() => {
                if (!this.writing && item.status === 'pending') {
                  this.current = index;
                  this.status = this.reading ? '目标已切换，请贴近新贴纸' : '目标已切换，等待继续';
                }
              })
            }, (item: NfcBatchEntry, index: number): string => JSON.stringify([this.themeRev, index, item.id,
              item.codeLabel, item.name, item.spaceName, item.uidHex, item.status, item.locked, item.message,
              this.current === index]))
          }
        }.width('100%').constraintSize({ maxWidth: 760 }).padding({ left: 16, right: 16, bottom: 24 })
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
    }.width('100%').height('100%').backgroundColor(this.colors().PAGE_BG)
    .padding({ top: this.safeTopVp, bottom: this.safeBottomVp })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .focusable(true).onKeyEvent((event: KeyEvent) => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.getUIContext().getRouter().back();
        return true;
      }
      return false;
    })
    .visibility(this.privacyCovered ? Visibility.Hidden : Visibility.Visible)
  }
}
