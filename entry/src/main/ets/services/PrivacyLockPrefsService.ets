import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { shouldRelockOnForeground } from '../common/PrivacyLockRules';
import { UserAuthService } from './UserAuthService';

export class PrivacyLockPrefsService {
  private static sessionUnlockedIds: Set<string> = new Set<string>();
  private static backgroundedAt: number = 0;
  private static generation: number = 0;
  private static inBackground: boolean = false;

  static initialize(ctx: Context): void {
    PrivacyLockPrefsService.clearSessionUnlocks();
    PrivacyLockPrefsService.backgroundedAt = 0;
    AppStorage.setOrCreate('privateRoute', false);
    let enabled = false;
    try {
      enabled = preferences.getPreferencesSync(ctx, { name: 'privacy_lock' }).getSync('appLockEnabled', false) === true;
    } catch {
      console.error('读取私密锁偏好失败');
    }
    AppStorage.setOrCreate('appLockEnabled', enabled);
    AppStorage.setOrCreate('privacyCovered', enabled);
  }

  static async save(ctx: Context, enabled: boolean): Promise<boolean> {
    try {
      const store = preferences.getPreferencesSync(ctx, { name: 'privacy_lock' });
      store.putSync('appLockEnabled', enabled);
      await store.flush();
      AppStorage.setOrCreate('appLockEnabled', enabled);
      return true;
    } catch {
      return false;
    }
  }

  static clearSessionUnlocks(): void {
    PrivacyLockPrefsService.sessionUnlockedIds.clear();
    PrivacyLockPrefsService.generation++;
  }

  static background(): void {
    if (AppStorage.get<boolean>('privateRoute')) {
      AppStorage.setOrCreate('privacyCovered', true);
    }
    PrivacyLockPrefsService.inBackground = true;
    PrivacyLockPrefsService.backgroundedAt = Date.now();
    PrivacyLockPrefsService.clearSessionUnlocks();
  }

  static isBackground(): boolean {
    return PrivacyLockPrefsService.inBackground;
  }

  static foreground(): void {
    PrivacyLockPrefsService.inBackground = false;
    if (shouldRelockOnForeground(AppStorage.get<boolean>('appLockEnabled') ?? false,
      PrivacyLockPrefsService.backgroundedAt, Date.now(), 5000)) {
      AppStorage.setOrCreate('privacyCovered', true);
    }
  }

  static forget(key: string): void {
    PrivacyLockPrefsService.sessionUnlockedIds.delete(key);
  }

  static unlocked(key: string): boolean {
    return PrivacyLockPrefsService.sessionUnlockedIds.has(key);
  }

  static async verify(ctx: Context | undefined, reason: string, keys: string[] = []): Promise<boolean> {
    const stamp = PrivacyLockPrefsService.generation;
    if (PrivacyLockPrefsService.inBackground || !await UserAuthService.authenticate(reason, ctx) ||
      stamp !== PrivacyLockPrefsService.generation) return false;
    for (const key of keys) PrivacyLockPrefsService.sessionUnlockedIds.add(key);
    return true;
  }
}
