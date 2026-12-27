import { common, ConfigurationConstant, Context } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { AppColors } from '../common/Constants';
import { ColorModePref, ThemeId, normalizeColorMode, normalizeThemeId, getPalette, resolveIsDark } from '../common/ThemeCatalog';

export interface ThemePrefs {
  colorMode: ColorModePref;
  themeId: ThemeId;
}

export class ThemePrefsService {
  private static updater?: () => void;
  static systemDark: boolean = false;

  static setSystemBarUpdater(fn?: () => void): void {
    ThemePrefsService.updater = fn;
  }

  static load(context: Context): ThemePrefs {
    try {
      const store = preferences.getPreferencesSync(context, { name: 'spotbox_theme_prefs' });
      return {
        colorMode: normalizeColorMode(String(store.getSync('colorMode', 'system'))),
        themeId: normalizeThemeId(String(store.getSync('themeId', 'warm_cream')))
      };
    } catch {
      return { colorMode: 'system', themeId: 'warm_cream' };
    }
  }

  static async save(context: Context, colorMode: ColorModePref, themeId: ThemeId): Promise<boolean> {
    try {
      const store = preferences.getPreferencesSync(context, { name: 'spotbox_theme_prefs' });
      store.putSync('colorMode', colorMode);
      store.putSync('themeId', themeId);
      await store.flush();
      return true;
    } catch {
      return false;
    }
  }

  static applyRuntimeState(colorMode: ColorModePref, themeId: ThemeId, systemIsDark: boolean,
    appContext?: common.ApplicationContext): void {
    ThemePrefsService.systemDark = systemIsDark;
    const dark = resolveIsDark(colorMode, systemIsDark);
    const modeChanged = AppStorage.get<string>('colorModePref') !== colorMode;
    if (!modeChanged && AppStorage.get<string>('themeId') === themeId && AppStorage.get<boolean>('isDark') === dark) {
      return;
    }
    AppColors.applyPalette(getPalette(themeId, dark));
    AppStorage.setOrCreate('themeId', themeId);
    AppStorage.setOrCreate('colorModePref', colorMode);
    AppStorage.setOrCreate('isDark', dark);
    AppStorage.setOrCreate('statusBarContentColor', AppColors.STATUS_BAR_CONTENT);
    AppStorage.setOrCreate('themeRev', (AppStorage.get<number>('themeRev') ?? 0) + 1);
    if (modeChanged && appContext) {
      try {
        appContext.setColorMode(colorMode === 'system' ? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET :
          (dark ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT));
      } catch {
        console.warn('Unable to update application color mode');
      }
    }
    ThemePrefsService.updater?.();
  }
}
