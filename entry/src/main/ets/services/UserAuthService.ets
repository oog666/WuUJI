import { userAuth } from '@kit.UserAuthenticationKit';
import { Context } from '@kit.AbilityKit';

export class UserAuthService {
  static availableTypes(): userAuth.UserAuthType[] {
    const types = [userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.FACE, userAuth.UserAuthType.PIN];
    return types.filter((type: userAuth.UserAuthType): boolean => {
      try {
        userAuth.getAvailableStatus(type, userAuth.AuthTrustLevel.ATL2);
        return true;
      } catch {
        return false;
      }
    });
  }

  static authenticate(reason: string, uiContext?: Context): Promise<boolean> {
    return new Promise<boolean>((resolve) => {
      let instance: userAuth.UserAuthInstance | undefined = undefined;
      const finish = (success: boolean): void => {
        try {
          instance?.off('result');
        } catch {
          console.warn('认证监听已失效');
        }
        instance = undefined;
        resolve(success);
      };
      try {
        const types = UserAuthService.availableTypes();
        if (!types.length) {
          finish(false);
          return;
        }
        const widget: userAuth.WidgetParam = { title: reason };
        if (uiContext) widget.uiContext = uiContext;
        instance = userAuth.getUserAuthInstance({
          challenge: new Uint8Array(16), authType: types, authTrustLevel: userAuth.AuthTrustLevel.ATL2
        }, widget);
        instance.on('result', {
          onResult: (result: userAuth.UserAuthResult): void => {
            finish(result.result === userAuth.UserAuthResultCode.SUCCESS);
          }
        });
        instance.start();
      } catch {
        finish(false);
      }
    });
  }
}
