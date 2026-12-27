import { Context } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { formInfo, formProvider } from '@kit.FormKit';
import { dimensionFromFormParam } from '../common/FormMatrixRules';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { ThemePalette } from '../common/ThemeCatalog';
import { FormBindingEntity, BoxEntity, SpaceEntity } from '../common/Types';
import { SpotBoxRepository as Repo } from '../data/SpotBoxRepository';
import { FormSyncService } from '../services/FormSyncService';

@Component
export struct WidgetBindingSheet {
  @StorageProp('themeRev') themeRev: number = 0;
  @StorageProp('safeBottomVp') bottom: number = 0;
  @State cards: FormBindingEntity[] = [];
  @State boxes: BoxEntity[] = [];
  @State spaces: SpaceEntity[] = [];
  @State selected: string = '';
  @State notice: string = '正在读取桌面卡片…';
  @State loading: boolean = true;
  @State retryable: boolean = false;
  @State busy: boolean = false;
  private request: number = 0;
  private active: boolean = true;
  private pendingRefreshId: string = '';
  onClose: () => void = () => {};

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    this.active = true;
    this.load();
  }

  aboutToDisappear(): void {
    this.active = false;
    this.request++;
  }

  private async fallbackCards(local: FormBindingEntity[]): Promise<FormBindingEntity[]> {
    const cards: FormBindingEntity[] = [];
    for (const card of local) {
      if (card.formName !== 'box_peek_widget') continue;
      try {
        const form = await formProvider.getPublishedRunningFormInfoById(card.formId);
        if (form.formName === 'box_peek_widget') cards.push(card);
      } catch (err) {
        const error = err as BusinessError;
        // 整机恢复可能留下其他设备的记录。系统明确拒绝或找不到的实例不显示。
        if (error.code === 16501001 || error.code === 16501003) continue;
        try {
          const form = await formProvider.getPublishedFormInfoById(card.formId);
          if (form.name === 'box_peek_widget') cards.push(card);
        } catch (legacyErr) {
          const legacyError = legacyErr as BusinessError;
          if (legacyError.code === 16501001 || legacyError.code === 16501003) continue;
          // 系统服务暂不可用时保留由卡片生命周期维护的本地记录，界面提供重试并提示核对状态。
          cards.push(card);
        }
      }
    }
    return cards;
  }

  private async readRunningCards(ctx: Context, local: FormBindingEntity[],
    running: formInfo.RunningFormInfo[]): Promise<FormBindingEntity[]> {
    const live = new Set<string>();
    for (const form of running) {
      if (form.formName !== 'box_peek_widget' || !form.formId) continue;
      live.add(form.formId);
      const dimension = dimensionFromFormParam(form.dimension);
      if (!local.some((card: FormBindingEntity) => card.formId === form.formId &&
        card.formName === form.formName && card.dimension === dimension)) {
        await Repo.saveFormBinding(ctx, form.formId, dimension, form.formName);
      }
    }
    const cards = await Repo.listFormBindingEntities(ctx);
    return cards.filter((card: FormBindingEntity) => card.formName === 'box_peek_widget' && live.has(card.formId));
  }

  private async load(retryRefresh: boolean = false): Promise<void> {
    const request = ++this.request;
    this.loading = true;
    this.retryable = false;
    this.selected = '';
    this.notice = '正在读取桌面卡片…';
    try {
      const ctx = this.getUIContext().getHostContext();
      if (!ctx) throw new Error('宿主上下文不可用');
      if (!canIUse('SystemCapability.Ability.Form')) {
        this.cards = [];
        this.notice = '当前设备不支持桌面卡片';
        return;
      }
      const local = await Repo.listFormBindingEntities(ctx);
      let running: formInfo.RunningFormInfo[] | undefined;
      try {
        running = await formProvider.getPublishedRunningFormInfos();
      } catch (err) {
        const error = err as BusinessError;
        console.warn(`桌面卡片列表查询失败，错误码 ${error.code}`);
      }
      if (request !== this.request) return;
      const cards = running === undefined ? await this.fallbackCards(local) :
        await this.readRunningCards(ctx, local, running);
      const spaces = cards.length ? await Repo.listSpaces(ctx) : [];
      const boxes = cards.length ? await Repo.listUnlockedBoxes(ctx) : [];
      if (request !== this.request) return;
      this.cards = cards;
      this.spaces = spaces;
      this.boxes = boxes;
      this.retryable = running === undefined || !cards.length;
      if (!cards.length) {
        this.notice = running === undefined ? '暂未读取到「收纳盒一览」。请先在桌面添加该卡片，已添加可点击重试。' :
          '尚未添加「收纳盒一览」。请先在桌面添加该卡片，再回来绑定。';
      } else if (running === undefined) {
        this.notice = boxes.length ? '系统卡片列表暂不可用，已显示本地记录。可选择卡片和非私密收纳盒。' :
          '已显示本地卡片记录，暂无可绑定的非私密收纳盒。可重试核对卡片。';
      } else {
        this.notice = boxes.length ? '选择桌面卡片，再选择收纳盒。仅列出非私密收纳盒。' : '暂无可绑定的非私密收纳盒';
      }
      if (retryRefresh && this.pendingRefreshId &&
        cards.some((card: FormBindingEntity) => card.formId === this.pendingRefreshId)) {
        const refreshed = await FormSyncService.refreshSingleForm(ctx, this.pendingRefreshId);
        if (request !== this.request) return;
        if (refreshed) {
          this.pendingRefreshId = '';
        } else {
          this.showRefreshFailure(this.pendingRefreshId);
        }
      }
    } catch (err) {
      const error = err as BusinessError;
      console.warn(`卡片绑定数据读取失败，错误码 ${error.code}`);
      if (request === this.request) {
        this.cards = [];
        this.boxes = [];
        this.notice = '暂时无法读取卡片绑定数据，请重试';
        this.retryable = true;
      }
    } finally {
      if (request === this.request) this.loading = false;
    }
  }

  private label(id: string): string {
    const box = this.boxes.find((b: BoxEntity) => b.id === id);
    if (!box) return id ? '目标已锁定或已删除' : '未绑定';
    const space = this.spaces.find((s: SpaceEntity) => s.id === box.spaceId);
    return (space?.name ?? '') + ' · ' + box.name + '  ' + box.codeLabel;
  }

  private showRefreshFailure(id: string): void {
    this.pendingRefreshId = id;
    this.notice = '绑定已保存，桌面卡片暂未刷新。请核对卡片是否仍在桌面后重试。';
    this.retryable = true;
  }

  private async bind(box?: BoxEntity): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx || this.busy || this.loading || !this.selected) return;
    this.busy = true;
    const id = this.selected;
    try {
      await Repo.updateFormBindingTarget(ctx, id, box?.id ?? '', box?.spaceId ?? '');
      const refreshed = await FormSyncService.refreshSingleForm(ctx, id);
      if (!this.active) return;
      await this.load();
      if (this.active && !refreshed) {
        this.showRefreshFailure(id);
      } else {
        this.pendingRefreshId = '';
      }
    } catch {
      if (this.active) {
        this.notice = '绑定未完成，请确认卡片仍在桌面且收纳盒未锁定或删除';
        this.retryable = true;
      }
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Text('收纳盒一览').fontWeight(FontWeight.Bold).fontSize(21).fontColor(this.colors().TEXT_MAIN)
        Blank()
        Button('完成').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
          .clickEffect(Motion.pressEffect())
          .onClick(() => this.onClose())
      }.width('100%')
      Text(this.notice).fontSize(14).fontColor(this.colors().TEXT_SUB).width('100%')
      if (this.retryable) {
        Button('重试').fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
          .enabled(!this.loading && !this.busy).onClick(() => this.load(true))
      }
      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.cards, (card: FormBindingEntity, i: number) => {
            Column({ space: 6 }) {
              Text('卡片 ' + (i + 1) + '  ·  ' + card.dimension).fontSize(13).fontColor(this.colors().TEXT_SUB)
              Text(this.label(card.targetBoxId ?? '')).fontSize(16).fontColor(this.colors().TEXT_MAIN)
            }.alignItems(HorizontalAlign.Start).padding(14).width('100%').borderRadius(16)
            .backgroundColor(this.colors().CARD_BG)
            .border({ width: 2, color: this.selected === card.formId ? this.colors().PRIMARY : this.colors().CARD_STROKE })
            .onClick(() => { this.selected = card.formId; })
          }, (card: FormBindingEntity, i: number) => JSON.stringify(card) + i + this.selected +
            this.themeRev + this.label(card.targetBoxId ?? ''))
          if (this.selected) {
            Button('解除绑定').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().BRICK)
              .onClick(() => this.bind())
            ForEach(this.boxes, (box: BoxEntity) => {
              Text(this.label(box.id)).fontColor(this.colors().TEXT_MAIN).fontSize(15).width('100%')
                .padding(14).borderRadius(12).backgroundColor(this.colors().CARD_BG)
                .onClick(() => this.bind(box))
            }, (box: BoxEntity) => box.id + '_' + this.label(box.id) + this.selected + this.themeRev)
          }
        }.width('100%').enabled(!this.busy && !this.loading)
      }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
    }.width('100%').height('88%').constraintSize({ maxWidth: 520, maxHeight: 590 })
    .padding({ top: 18, bottom: this.bottom + 16, left: 18, right: 18 })
    .backgroundColor(this.colors().PAGE_BG).borderRadius({ topLeft: 24, topRight: 24 })
    .transition(Motion.sheetTransition(false))
  }
}
