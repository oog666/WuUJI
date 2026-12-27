import { CategoryEntity } from '../common/Types';
import { ThemePalette } from '../common/ThemeCatalog';
import { common } from '@kit.AbilityKit';
import { AppColors } from '../common/Constants';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { DateUtil } from '../common/DateUtil';
import { HelpTopicIds } from '../common/HelpCatalog';
import { Motion } from '../common/Motion';
import { ReminderSettings, ReminderSyncReport, ReminderNodePolicy } from '../common/Types';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { ExpiryReminderRules as Rules } from '../services/ExpiryReminderRules';
import { ExpiryReminderService as Reminders } from '../services/ExpiryReminderService';
import { ExpirySyncCoordinator } from '../services/ExpirySyncCoordinator';
import { ReminderPrefsService as Prefs } from '../services/ReminderPrefsService';
import { HelpEntry } from './HelpEntry';

export function reminderSummary(report: ReminderSyncReport): string {
  if (report.status === 'scheduled' || report.status === 'unchanged') {
    return report.scheduledCount > 0 ?
      `已安排未来 ${report.scheduledCount} 个提醒日 · 下次 ${DateUtil.formatDateTime(report.nextTriggerAt)}` :
      '暂无待安排的提醒日';
  }
  return report.message || '尚未同步';
}

@Component
export struct ReminderSettingsSheet {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop isWide: boolean = false;
  @StorageProp('safeBottomVp') safeBottomVp: number = 0;
  @State settings: ReminderSettings = Rules.defaultSettings();
  @State status: string = '';
  @State busy: boolean = false;
  @State agentSupported: boolean = false;
  @State switchRevision: number = 0;
  @State notice: string = '';
  onClose: () => void = () => {};
  onChange: () => void = () => {};
  onBatch: () => void = () => {};
  @State categories: CategoryEntity[] = [];
  private ctx?: common.UIAbilityContext;
  private readonly times: string[] = ['08:30', '09:00', '12:00', '19:00', '20:00'];
  private readonly policies: ReminderNodePolicy[] = [ReminderNodePolicy.SOON_AND_DUE,
    ReminderNodePolicy.SOON_ONLY, ReminderNodePolicy.THREE_STAGE];
  private readonly labels: string[] = ['仅临期', '临期 + 当天', '临期 + 前 3 天 + 当天'];
  private seq: number = 0;

  private async loadCategories(ctx: common.UIAbilityContext): Promise<void> {
    try {
      const categories = await SpotBoxRepository.listCategories(ctx);
      this.settings = Prefs.loadSettings(ctx, categories);
      this.categories = categories;
    } catch {
      this.notice = '分类读取失败';
    }
  }

  aboutToAppear(): void {
    this.ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (this.ctx) {
      this.agentSupported = Reminders.isAgentSupported();
      this.settings = Prefs.loadSettings(this.ctx);
      this.loadCategories(this.ctx);
      if (!this.agentSupported) {
        this.status = '当前设备不支持代理提醒';
        return;
      }
      this.status = this.settings.enabled ? reminderSummary(Prefs.loadLastSyncReport(this.ctx)) : '关闭后仍可在临期页查看';
      if (this.settings.enabled) {
        this.refresh();
      }
    }
  }

  aboutToDisappear(): void {
    this.seq++;
  }

  private async refresh(force: boolean = false): Promise<void> {
    if (!this.ctx) {
      return;
    }
    const seq = ++this.seq;
    const report = await Reminders.syncReminders(this.ctx, force);
    if (seq === this.seq) {
      this.status = reminderSummary(report);
      this.onChange();
    }
  }

  private async save(next: ReminderSettings, sync: boolean = true): Promise<void> {
    if (!this.ctx || this.busy) {
      return;
    }
    const disabling = this.settings.enabled && !next.enabled;
    this.busy = true;
    this.notice = '';
    try {
      if (next.enabled && !this.settings.enabled) {
        this.agentSupported = Reminders.isAgentSupported();
        if (!this.agentSupported) {
          this.status = '当前设备不支持代理提醒';
          return;
        }
        if (!await Reminders.requestNotificationEnable(this.ctx)) {
          this.status = '系统通知未开启，请在系统设置中允许物迹发送通知';
          return;
        }
      }
      if (!await Prefs.saveSettings(this.ctx, next)) {
        this.notice = '设置保存失败，请重试';
        return;
      }
      this.settings = next;
      this.onChange();
      if (sync) {
        this.status = '正在同步…';
        await this.refresh(disabling);
      }
    } finally {
      // 即使授权或保存同步失败，也用已保存的开关值重建原生控件。
      if (next.enabled !== this.settings.enabled) {
        this.switchRevision++;
      }
      this.busy = false;
    }
  }

  private cycle(category: string): void {
    const next = Rules.normalizeSettings(this.settings);
    const days = Rules.PRESET_REMIND_DAYS;
    next.categoryDefaults[category] = days[(days.indexOf(next.categoryDefaults[category]) + 1) % days.length];
    this.save(next, false);
  }

  private async applyCategory(category: string): Promise<void> {
    if (!this.ctx || this.busy) {
      return;
    }
    const days = this.settings.categoryDefaults[category];
    this.busy = true;
    try {
      const answer = await this.getUIContext().getPromptAction().showDialog({
        title: '同步到已有同类物品？',
        message: `全部「${category}」物品将改为提前 ${days} 天提醒，覆盖已自定义的天数。`,
        buttons: [{ text: '取消', color: this.colors().TEXT_SUB }, { text: '确认同步', color: this.colors().PRIMARY_DEEP }]
      });
      if (answer.index !== 1) {
        return;
      }
      const count = await SpotBoxRepository.batchUpdateCategoryRemindDays(this.ctx, category, days);
      DataChangeSignal.markReminderDaysChanged();
      this.onBatch();
      this.notice = `已更新 ${count} 件${category}物品`;
      const seq = ++this.seq;
      await ExpirySyncCoordinator.syncAll(this.ctx);
      if (seq === this.seq) {
        this.status = this.agentSupported ? reminderSummary(Prefs.loadLastSyncReport(this.ctx)) : '当前设备不支持代理提醒';
        this.onChange();
      }
    } catch {
      this.notice = '未完成同步，请稍后重试';
    } finally {
      this.busy = false;
    }
  }

  private async testReminder(): Promise<void> {
    if (!this.ctx || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const result = await Reminders.sendTestReminder(this.ctx);
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      if (result.status !== 'test') {
        this.status = result.message;
      }
    } catch {
      this.status = '暂时无法发送测试提醒';
    } finally {
      this.busy = false;
    }
  }

  private timeLabel(): string {
    return DateUtil.pad2(this.settings.notifyHour) + ':' + DateUtil.pad2(this.settings.notifyMinute);
  }

  @Builder
  NotificationOptions() {
    Column({ space: 8 }) {
      Text('每日提醒时间').fontSize(14).fontColor(this.colors().TEXT_MAIN)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.times, (time: string) => {
          Text(time).fontSize(13).flexShrink(0).borderRadius(18)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 }).margin({ right: 6, bottom: 6 })
            .fontColor(this.timeLabel() === time ? this.colors().ON_PRIMARY : this.colors().TEXT_SUB)
            .backgroundColor(this.timeLabel() === time ? this.colors().PRIMARY : this.colors().INPUT_BG)
            .onClick(() => {
              const next = Rules.normalizeSettings(this.settings);
              next.notifyHour = Number(time.slice(0, 2));
              next.notifyMinute = Number(time.slice(3));
              this.save(next);
            })
        }, (time: string): string => this.themeRev + '_' + (`${time}_${this.timeLabel() === time}`))
      }.width('100%')
      Text('提醒节点').fontSize(14).fontColor(this.colors().TEXT_MAIN)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.policies, (policy: ReminderNodePolicy) => {
          Text(this.labels[policy]).fontSize(13).flexShrink(0).borderRadius(18)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 }).margin({ right: 6, bottom: 6 })
            .fontColor(this.settings.nodePolicy === policy ? this.colors().ON_PRIMARY : this.colors().TEXT_SUB)
            .backgroundColor(this.settings.nodePolicy === policy ? this.colors().PRIMARY : this.colors().INPUT_BG)
            .onClick(() => {
              const next = Rules.normalizeSettings(this.settings);
              next.nodePolicy = policy;
              this.save(next);
            })
        }, (policy: ReminderNodePolicy): string => this.themeRev + '_' + (`${policy}_${this.settings.nodePolicy === policy}`))
      }.width('100%')
      Button('发送测试提醒（5 秒后）').height(36).fontSize(13).flexShrink(0)
        .backgroundColor(this.colors().GREEN_SOFT).fontColor(this.colors().GREEN)
        .onClick(() => { this.testReminder(); })
    }.width('100%').alignItems(HorizontalAlign.Start).transition(Motion.expandTransition())
  }

  @Builder
  Categories() {
    Row() {
      Text('各分类默认提前天数').layoutWeight(1).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN)
      Button('恢复默认').fontSize(12).height(32).flexShrink(0).fontColor(this.colors().TEXT_SUB)
        .backgroundColor(this.colors().INPUT_BG).onClick(() => {
          const next = Rules.normalizeSettings(this.settings);
          next.categoryDefaults = Rules.defaultSettings().categoryDefaults;
          for (const c of this.categories) next.categoryDefaults[c.name] = c.defaultRemindDays;
          this.save(next, false);
        })
    }.width('100%')
    Text('新建物品默认提前天数').fontSize(12).fontColor(this.colors().TEXT_AUX)
    Column({ space: 6 }) {
      ForEach(this.categories.map((c: CategoryEntity) => c.name), (cat: string) => {
        Row({ space: 8 }) {
          Text(cat).layoutWeight(1).fontSize(14).fontColor(this.colors().TEXT_MAIN)
          Button(this.settings.categoryDefaults[cat] + ' 天 ↻').fontSize(13).height(34).flexShrink(0)
            .fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
            .onClick(() => { this.cycle(cat); })
          Button('同步到已有物品').height(34).fontSize(12).flexShrink(0)
            .fontColor(this.colors().TEXT_SUB).backgroundColor(this.colors().PAGE_BG)
            .onClick(() => { this.applyCategory(cat); })
        }.width('100%')
      }, (cat: string): string => this.themeRev + '_' + (`${cat}_${this.settings.categoryDefaults[cat]}`))
    }.width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column().width('112%').height('112%').backgroundColor(this.colors().SCRIM)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => { this.onClose(); })
      Column({ space: 12 }) {
        Column().width(36).height(4).borderRadius(2).backgroundColor(this.colors().CARD_STROKE)
        Row() {
          Text('提醒设置').fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
          HelpEntry({ topicId: HelpTopicIds.HOME_EXPIRY, iconSize: 16, hitSize: 32 })
          Blank()
          Button('完成').height(34).fontSize(13).flexShrink(0).backgroundColor(this.colors().PRIMARY_SOFT)
            .fontColor(this.colors().PRIMARY_DEEP).onClick(() => { this.onClose(); })
        }.width('100%')
        if (this.notice) {
          Text(this.notice).fontSize(12).fontColor(this.colors().PRIMARY_DEEP).width('100%')
        }
        Scroll() {
          Column({ space: 10 }) {
            Row() {
              Text('系统到期通知').layoutWeight(1).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN)
              if (this.busy) {
                LoadingProgress().width(32).height(32).color(this.colors().PRIMARY).flexShrink(0)
              } else {
                ForEach([this.switchRevision], (revision: number) => {
                  Toggle({ type: ToggleType.Switch, isOn: this.agentSupported && this.settings.enabled })
                    .selectedColor(this.colors().GREEN).enabled(this.agentSupported).flexShrink(0)
                    .onChange((enabled: boolean) => {
                      if (this.agentSupported && enabled !== this.settings.enabled) {
                        const next = Rules.normalizeSettings(this.settings);
                        next.enabled = enabled;
                        this.save(next);
                      }
                    })
                }, (revision: number): string => this.themeRev + '_' + (`${revision}_${this.agentSupported}_${this.settings.enabled}`))
              }
            }.width('100%')
            Text(this.status).fontSize(12).lineHeight(18).fontColor(this.colors().TEXT_SUB).width('100%')
            if (this.agentSupported && this.settings.enabled) {
              this.NotificationOptions()
            }
            Divider().color(this.colors().CARD_STROKE).margin({ top: 4, bottom: 4 })
            this.Categories()
          }.width('100%').alignItems(HorizontalAlign.Start).enabled(!this.busy)
        }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
      }
      .width('100%').height('74%').constraintSize({ maxWidth: this.isWide ? 560 : 640, maxHeight: 680 })
      .padding({ left: 18, right: 18, top: 12, bottom: Math.max(18, this.safeBottomVp + 12) })
      .backgroundColor(this.colors().CARD_BG).borderRadius({ topLeft: 26, topRight: 26 })
      .margin({ bottom: this.isWide ? 24 : 0 }).onClick(() => {})
    }.width('100%').height('100%').zIndex(55).transition(Motion.dialogTransition())
  }
}
