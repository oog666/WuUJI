import { Context } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';

export class OnboardingPrefsService {
  private static readonly STORE_NAME: string = 'spotbox_prefs';
  private static readonly KEY_COMPLETED: string = 'onboarding_completed_v1';

  static isCompleted(context: Context): boolean {
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, {
        name: OnboardingPrefsService.STORE_NAME
      });
      const val: preferences.ValueType = store.getSync(OnboardingPrefsService.KEY_COMPLETED, false);
      return val === true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error(`OnboardingPrefsService.isCompleted failed: ${error.code} ${error.message}`);
      return false;
    }
  }

  static markCompleted(context: Context): void {
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, {
        name: OnboardingPrefsService.STORE_NAME
      });
      store.putSync(OnboardingPrefsService.KEY_COMPLETED, true);
      store.flush().catch((err: BusinessError) => {
        console.error(`OnboardingPrefsService.flush failed: ${err.code} ${err.message}`);
      });
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error(`OnboardingPrefsService.markCompleted failed: ${error.code} ${error.message}`);
    }
  }
}
