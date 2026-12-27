import { WidgetBindingSheet } from './WidgetBindingSheet';
import { PrivacySwitch } from './PrivacySwitch';
import { FrameCallback } from '@kit.ArkUI';
import { ThemePalette } from '../common/ThemeCatalog';
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { allThemes, ColorModePref, getPalette, ThemeId, ThemeMeta } from '../common/ThemeCatalog';
import { ThemePrefsService } from '../services/ThemePrefsService';

export function modeName(mode: ColorModePref): string {
  return mode === 'system' ? '跟随系统' : (mode === 'light' ? '浅色' : '深色');
}

class SystemModeRefresh extends FrameCallback {
  private ctx: common.UIAbilityContext;

  constructor(ctx: common.UIAbilityContext) {
    super();
    this.ctx = ctx;
  }

  onFrame(frameTimeInNano: number): void {
    if (AppStorage.get<string>('colorModePref') === 'system') {
      ThemePrefsService.applyRuntimeState('system', AppStorage.get<ThemeId>('themeId') ?? 'warm_cream',
        this.ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    }
  }
}

@Component
export struct AppearanceSettingsSheet {
  @Link binding: boolean;
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @StorageProp('themeId') themeId: ThemeId = 'warm_cream';
  @StorageProp('colorModePref') mode: ColorModePref = 'system';
  @StorageProp('isDark') dark: boolean = false;
  @StorageProp('safeBottomVp') bottom: number = 0;
  private modes: ColorModePref[] = ['system', 'light', 'dark'];
  onClose: () => void = () => {};

  private async select(mode: ColorModePref, id: ThemeId): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const releaseOverride = mode === 'system' && this.mode !== mode;
    this.getUIContext().animateTo(Motion.navColorAnimation(), () => {
      ThemePrefsService.applyRuntimeState(mode, id, ThemePrefsService.systemDark, ctx.getApplicationContext());
    });
    // A forced mode may have hidden system changes. Re-read after releasing the override.
    if (releaseOverride) {
      this.getUIContext().postFrameCallback(new SystemModeRefresh(ctx));
    }
    if (!await ThemePrefsService.save(ctx, mode, id)) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '外观已切换，偏好保存失败' });
      } catch {
        console.warn('Unable to display theme save warning');
      }
    }
  }

  private setBinding(visible: boolean): void {
    this.getUIContext().animateTo(Motion.sheetAnimation(visible), () => {
      this.binding = visible;
    });
  }

  @Builder
  AppearancePanel() {
    Column({ space: 14 }) {
      Row() {
        Text('外观与主题').fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
        Blank()
        Button('关闭').fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().CHIP_BG)
          .clickEffect(Motion.pressEffect())
          .onClick(() => this.onClose())
      }.width('100%')
      Row() {
        ForEach(this.modes, (mode: ColorModePref) => {
          Button(modeName(mode)).layoutWeight(1).height(36).fontSize(14)
            .backgroundColor(this.mode === mode ? this.colors().PRIMARY : Color.Transparent)
            .fontColor(this.mode === mode ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
            .clickEffect(Motion.pressEffect())
            .onClick(() => { this.select(mode, this.themeId); })
        }, (mode: ColorModePref): string => this.themeRev + '_' + (mode + this.mode))
      }.width('100%').padding(4).borderRadius(24).backgroundColor(this.colors().SURFACE_TRAY)
      Scroll() {
        Column({ space: 10 }) {
          PrivacySwitch({ app: true })
          Button('桌面卡片 · 绑定收纳盒  ›').fontColor(this.colors().TEXT_MAIN).width('100%')
            .backgroundColor(this.colors().CHIP_BG).clickEffect(Motion.pressEffect())
            .onClick(() => this.setBinding(true))
          ForEach(allThemes(), (meta: ThemeMeta) => {
            Row({ space: 12 }) {
              Column({ space: 4 }) {
                Row().width(50).height(5).borderRadius(3).backgroundColor(getPalette(meta.id, this.dark).PRIMARY)
                Column({ space: 3 }) {
                  ForEach([0, 1], (line: number) => {
                    Row({ space: 6 }) {
                      ForEach([0, 1, 2, 3, 4], (dot: number) => {
                        Row().width(3).height(3).borderRadius(2).backgroundColor(getPalette(meta.id, this.dark).GRID_DOT)
                      }, (dot: number): string => this.themeRev + '_' + (meta.id + line + dot + this.dark))
                    }
                  }, (line: number): string => this.themeRev + '_' + (meta.id + line + this.dark))
                }.padding(6).borderRadius(5).backgroundColor(getPalette(meta.id, this.dark).CARD_BG)
              }.padding(9).borderRadius(10).backgroundColor(getPalette(meta.id, this.dark).PAGE_BG)
              Column({ space: 4 }) {
                Text(meta.name).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN)
                Text(meta.description).fontSize(12).fontColor(this.colors().TEXT_SUB)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (meta.id === this.themeId) {
                Text('✓').fontSize(21).fontColor(this.colors().PRIMARY_DEEP)
              }
            }.width('100%').padding(10).borderRadius(14).backgroundColor(this.colors().CARD_BG)
            .border({ width: meta.id === this.themeId ? 2 : 1,
              color: meta.id === this.themeId ? this.colors().PRIMARY : this.colors().CARD_STROKE })
            .clickEffect(Motion.pressEffect())
            .onClick(() => { this.select(this.mode, meta.id); })
          }, (meta: ThemeMeta): string => this.themeRev + '_' + (meta.id + this.themeId + this.dark))
        }.width('100%')
      }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
    }.width('100%').height('88%').constraintSize({ maxWidth: 520, maxHeight: 590 })
    .padding({ top: 18, left: 18, right: 18, bottom: this.bottom + 16 })
    .borderRadius({ topLeft: 24, topRight: 24 }).backgroundColor(this.colors().PAGE_BG)
    .transition(Motion.sheetTransition(false))
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column().width('100%').height('100%').backgroundColor(this.colors().SCRIM)
        .onClick(() => { if (this.binding) this.setBinding(false); else this.onClose(); })
        .transition(Motion.reduced() ? TransitionEffect.IDENTITY : TransitionEffect.OPACITY)
      if (this.binding) {
        WidgetBindingSheet({ onClose: () => this.setBinding(false) })
      } else {
        this.AppearancePanel()
      }
    }.width('100%').height('100%').zIndex(56).transition(TransitionEffect.IDENTITY)
  }
}
