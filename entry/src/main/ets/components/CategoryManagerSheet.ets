import { common } from '@kit.AbilityKit';
import { CategoryEntity } from '../common/Types';
import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { IconCatalog } from '../common/IconCatalog';
import { IdUtil } from '../common/IdUtil';
import { Motion } from '../common/Motion';
import { TagCount, categoryName, validDays } from '../common/CategoryTagRules';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { SpotBoxRepository as Repo } from '../data/SpotBoxRepository';
import { ReminderPrefsService as Prefs } from '../services/ReminderPrefsService';
import { IconPicker } from './IconPicker';

@Component
export struct CategoryManagerSheet {
  @StorageProp('themeRev') themeRev: number = 0;
  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }
  @StorageProp('safeBottomVp') bottom: number = 0;
  @State categories: CategoryEntity[] = [];
  @State tags: TagCount[] = [];
  @State builtin: boolean = false;
  @State editing: string = '';
  @State name: string = '';
  @State days: string = '30';
  @State color: string = IconCatalog.colors[0];
  @State icon: string = 'box';
  @State removing: string = '';
  @State target: string = '其他';
  @State error: string = '';
  @State busy: boolean = false;
  onClose: (keyword: string) => void = () => {};

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  aboutToAppear(): void {
    this.refresh();
  }

  private async refresh(): Promise<void> {
    try {
      this.categories = await Repo.listCategories(this.context());
      this.tags = await Repo.listAllTags(this.context());
    } catch {
      this.error = '分类读取失败，请重新打开';
    }
  }

  private edit(c?: CategoryEntity): void {
    this.builtin = c?.isBuiltin === 1;
    this.editing = c?.id ?? 'new';
    this.name = c?.name ?? '';
    this.days = String(c?.defaultRemindDays ?? 30);
    this.color = c?.color ?? IconCatalog.colors[0];
    this.icon = c?.iconKey ?? 'box';
    this.error = '';
  }

  private async commit(): Promise<void> {
    if (this.busy) return;
    const ctx = this.context();
    const name = categoryName(this.name);
    const days = Number(this.days);
    const deleting = this.removing.length > 0;
    const old = this.categories.find((c: CategoryEntity) => c.id === (deleting ? this.removing : this.editing));
    if (!deleting && (!name || !validDays(days) ||
      this.categories.some((c: CategoryEntity) => c.name === name && c.id !== this.editing))) {
      this.error = '请填写 1–32 字的不重复名称，提醒天数为 1–365';
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      const settings = Prefs.loadSettings(ctx);
      const now = Date.now();
      const draft: CategoryEntity = { id: old?.id ?? IdUtil.uuid(), name: name, color: this.color,
        iconKey: this.icon, defaultRemindDays: days, isBuiltin: old?.isBuiltin ?? 0,
        sortOrder: old?.sortOrder ?? this.categories.length, createdAt: old?.createdAt ?? now, updatedAt: now };
      const next: Record<string, number> = {};
      for (const key of Object.keys(settings.categoryDefaults)) {
        if (key !== old?.name) next[key] = settings.categoryDefaults[key];
      }
      if (deleting) {
        await Repo.deleteCategory(ctx, this.removing, this.target);
      } else if (old) {
        const names = await Repo.updateCategory(ctx, draft);
        next[names[1]] = old.defaultRemindDays === days ? (settings.categoryDefaults[names[0]] ?? days) : days;
      } else {
        await Repo.createCategory(ctx, draft);
        next[name] = days;
      }
      settings.categoryDefaults = next;
      DataChangeSignal.markReminderDaysChanged();
      this.editing = '';
      this.removing = '';
      if (!await Prefs.saveSettings(ctx, settings)) this.error = '分类已保存，提醒偏好同步失败';
      await this.refresh();
    } catch {
      this.error = '保存失败，请检查分类名或迁移目标';
    } finally {
      this.busy = false;
    }
  }

  @Builder
  Editor() {
    Column({ space: 12 }) {
      TextInput({ text: this.name, placeholder: '分类名称' }).maxLength(32).enabled(!this.builtin)
        .fontColor(this.colors().TEXT_MAIN).placeholderColor(this.colors().TEXT_AUX)
            .caretColor(this.colors().PRIMARY).backgroundColor(this.colors().INPUT_BG).onChange((s: string) => { this.name = s; })
      Row() {
        Text('默认提前天数').fontColor(this.colors().TEXT_MAIN).layoutWeight(1)
        TextInput({ text: this.days, placeholder: '1–365' }).type(InputType.Number).width(110).maxLength(3)
          .fontColor(this.colors().TEXT_MAIN).placeholderColor(this.colors().TEXT_AUX)
            .caretColor(this.colors().PRIMARY).backgroundColor(this.colors().INPUT_BG).onChange((s: string) => { this.days = s; })
      }
      IconPicker({ icon: $icon, color: $color })
      Row({ space: 12 }) {
        Button('取消').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => { this.editing = ''; this.error = ''; })
        Button('保存').backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
          .onClick(() => { this.commit(); })
      }
    }.width('100%')
  }

  @Builder
  Migration() {
    Column({ space: 14 }) {
      Text('删除分类前，将关联物品迁移到').fontColor(this.colors().TEXT_MAIN)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.categories, (c: CategoryEntity) => {
          if (c.id !== this.removing) {
            Button(c.name).margin(4).fontColor(this.target === c.name ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
              .backgroundColor(this.target === c.name ? this.colors().PRIMARY : this.colors().CHIP_BG)
              .onClick(() => { this.target = c.name; })
          }
        }, (c: CategoryEntity): string => c.id + c.name + this.target + this.removing + this.themeRev)
      }
      Row({ space: 12 }) {
        Button('取消').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => { this.removing = ''; this.error = ''; })
        Button('迁移并删除').backgroundColor(this.colors().BRICK_SOFT).fontColor(this.colors().BRICK)
          .onClick(() => { this.commit(); })
      }
    }.padding(14).borderRadius(16).backgroundColor(this.colors().CARD_BG)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor(this.colors().SCRIM)
        .onClick(() => { if (!this.busy) this.onClose(''); })
      Column({ space: 14 }) {
        Row() {
          Text('分类与标签').fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
          Blank()
          Button('关闭').fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().CHIP_BG)
            .onClick(() => this.onClose(''))
        }.width('100%')
        if (this.error) {
          Text(this.error).fontColor(this.colors().BRICK)
        }
        Scroll() {
          Column({ space: 10 }) {
            if (this.removing) {
              this.Migration()
            } else if (this.editing) {
              this.Editor()
            } else {
              Button('＋ 新增分类').width('100%').backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
                .onClick(() => { this.edit(); })
              ForEach(this.categories, (c: CategoryEntity) => {
                Row({ space: 8 }) {
                  SymbolGlyph(IconCatalog.symbol(c.iconKey)).fontSize(22).fontColor([c.color])
                  Column({ space: 4 }) {
                    Text(c.name).fontColor(this.colors().TEXT_MAIN)
                    Text('提前 ' + c.defaultRemindDays + ' 天').fontSize(12).fontColor(this.colors().TEXT_SUB)
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Button('编辑').fontSize(13).fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
                    .onClick(() => this.edit(c))
                  if (!c.isBuiltin) {
                    Button('删除').fontSize(13).fontColor(this.colors().BRICK).backgroundColor(this.colors().BRICK_SOFT)
                      .onClick(() => {
                        this.target = this.categories.find((v: CategoryEntity) => v.id === 'builtin_5')?.name ?? '其他';
                        this.removing = c.id;
                      })
                  }
                }.width('100%').padding(12).borderRadius(14).backgroundColor(this.colors().CARD_BG)
              }, (c: CategoryEntity): string => JSON.stringify(c) + this.themeRev)
              Text(this.tags.length ? '已用标签' : '暂无标签')
                .fontColor(this.colors().TEXT_SUB).margin({ top: 10 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.tags, (t: TagCount) => {
                  Button('#' + t.tag + ' · ' + t.count).fontSize(13).margin(4)
                    .backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
                    .onClick(() => this.onClose('#' + t.tag))
                }, (t: TagCount): string => JSON.stringify(t) + this.themeRev)
              }
            }
          }.width('100%')
        }.layoutWeight(1)
      }.width('100%').height('85%').constraintSize({ maxWidth: 540 })
      .padding({ top: 18, left: 16, right: 16, bottom: this.bottom + 16 })
      .borderRadius({ topLeft: 24, topRight: 24 }).backgroundColor(this.colors().PAGE_BG)
      .enabled(!this.busy).transition(Motion.sheetTransition(false))
    }.width('100%').height('100%').zIndex(56)
  }
}
