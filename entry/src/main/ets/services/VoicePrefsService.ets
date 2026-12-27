import { Context } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export interface VoicePrefs {
  autoListenFromShortcut: boolean;
}

const PREFS_NAME: string = 'spotbox_voice_prefs';
const KEY_AUTO_LISTEN: string = 'autoListenFromShortcut';

export class VoicePrefsService {
  static load(context: Context): VoicePrefs {
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREFS_NAME });
      return {
        autoListenFromShortcut: Boolean(store.getSync(KEY_AUTO_LISTEN, true))
      };
    } catch {
      return { autoListenFromShortcut: true };
    }
  }

  static async save(context: Context, prefs: VoicePrefs): Promise<boolean> {
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREFS_NAME });
      store.putSync(KEY_AUTO_LISTEN, prefs.autoListenFromShortcut);
      await store.flush();
      return true;
    } catch {
      return false;
    }
  }

  static async setAutoListenFromShortcut(context: Context, enabled: boolean): Promise<boolean> {
    return VoicePrefsService.save(context, {
      autoListenFromShortcut: enabled
    });
  }
}
