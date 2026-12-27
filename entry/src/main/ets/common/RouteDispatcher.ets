import { cleanKeyword } from './IntentRules';
import { Want } from '@kit.AbilityKit';
import { tag } from '@kit.ConnectivityKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppConstants, StorageKeys } from '../common/Constants';
import { RouteTarget, TagTargetType } from '../common/Types';

interface CardRoutePayload {
  quickAction?: string;
  searchKeyword?: string;
  autoListen?: boolean | string;
  targetTab?: number;
  boxId?: string;
  spaceId?: string;
}

export class RouteDispatcher {
  private static nonceCounter: number = 0;

  static urlForBox(boxId: string): string {
    return `${AppConstants.URI_PREFIX}${boxId}`;
  }

  static urlForSpace(spaceId: string): string {
    return `${AppConstants.SPACE_URI_PREFIX}${spaceId}`;
  }

  static urlForTarget(targetType: TagTargetType, targetId: string): string {
    if (targetType === TagTargetType.SPACE) {
      return RouteDispatcher.urlForSpace(targetId);
    }
    return RouteDispatcher.urlForBox(targetId);
  }

  private static extractQueryParam(uri: string, key: string): string {
    if (uri.length === 0) {
      return '';
    }
    if (uri.indexOf(`${AppConstants.SCHEME}://`) !== 0) {
      return '';
    }
    const marker: string = `${key}=`;
    const idx: number = uri.indexOf(marker);
    if (idx < 0) {
      return '';
    }
    let value: string = uri.substring(idx + marker.length);
    const amp: number = value.indexOf('&');
    if (amp >= 0) {
      value = value.substring(0, amp);
    }
    return value.trim();
  }

  static parseBoxIdFromUri(uri: string): string {
    return RouteDispatcher.extractQueryParam(uri, 'boxId');
  }

  static parseSpaceIdFromUri(uri: string): string {
    return RouteDispatcher.extractQueryParam(uri, 'spaceId');
  }

  static parseTargetFromUri(uri: string): RouteTarget {
    const boxId: string = RouteDispatcher.parseBoxIdFromUri(uri);
    if (boxId.length > 0) {
      const boxTarget: RouteTarget = {
        targetType: TagTargetType.BOX,
        boxId: boxId,
        spaceId: ''
      };
      return boxTarget;
    }
    const spaceId: string = RouteDispatcher.parseSpaceIdFromUri(uri);
    if (spaceId.length > 0) {
      const spaceTarget: RouteTarget = {
        targetType: TagTargetType.SPACE,
        boxId: '',
        spaceId: spaceId
      };
      return spaceTarget;
    }
    const emptyTarget: RouteTarget = {
      targetType: TagTargetType.BOX,
      boxId: '',
      spaceId: ''
    };
    return emptyTarget;
  }

  private static paramString(params: Record<string, Object>, key: string): string {
    const raw: Object | undefined = params[key];
    if (raw === undefined || raw === null) {
      return '';
    }
    return `${raw}`;
  }

  private static paramNumber(params: Record<string, Object>, key: string): number {
    const text: string = RouteDispatcher.paramString(params, key);
    if (text.length === 0) {
      return -1;
    }
    const value: number = Number.parseInt(text, 10);
    return Number.isNaN(value) ? -1 : value;
  }

  private static parseAutoListen(raw?: Object): boolean {
    if (raw === true || raw === 1) {
      return true;
    }
    if (typeof raw === 'string') {
      const normalized: string = raw.trim().toLowerCase();
      return normalized === 'true' || normalized === '1';
    }
    return false;
  }

  static applyQuickAction(action?: Object, keyword?: Object, autoListen?: Object): boolean {
    if (action !== undefined && typeof action !== 'string') return false;
    const key: string = typeof action === 'string' ? action : (typeof keyword === 'string' ? 'search' : '');
    if (key !== 'search' && key !== 'scan' && key !== 'expiry' && key !== 'backup' && key !== 'voice') return false;
    if (key === 'voice') {
      const shouldListen: boolean = autoListen === undefined ? true : RouteDispatcher.parseAutoListen(autoListen);
      AppStorage.setOrCreate<boolean>(StorageKeys.VOICE_AUTO_LISTEN, shouldListen);
      RouteDispatcher.applyRoute('', 2, '', 'voice', '');
      return true;
    }
    AppStorage.setOrCreate<boolean>(StorageKeys.VOICE_AUTO_LISTEN, false);
    const tab = key === 'search' ? 2 : (key === 'expiry' ? 1 : (key === 'backup' ? 3 : 0));
    RouteDispatcher.applyRoute('', tab, '', key, key === 'search' ? cleanKeyword(keyword) : '');
    return true;
  }

  static applyRoute(boxId: string, tabIndex: number, spaceId: string = '',
    action: string = '', keyword: string = ''): void {
    AppStorage.setOrCreate<string>(StorageKeys.QUICK_ACTION, action);
    AppStorage.setOrCreate<string>(StorageKeys.SEARCH_KEYWORD, keyword);
    AppStorage.setOrCreate<string>(StorageKeys.PENDING_BOX_ID, boxId);
    AppStorage.setOrCreate<string>(StorageKeys.PENDING_SPACE_ID, spaceId);
    AppStorage.setOrCreate<number>(StorageKeys.PENDING_TAB, tabIndex);
    RouteDispatcher.nonceCounter++;
    AppStorage.setOrCreate<number>(StorageKeys.ROUTE_NONCE, RouteDispatcher.nonceCounter);
  }

  static expiryBoxFromWant(want: Want): string | null {
    const params = want.parameters;
    if (!params || RouteDispatcher.paramNumber(params, AppConstants.WANT_TARGET_TAB) !== 1 ||
      params['params'] !== undefined || params[AppConstants.WANT_SPACE_ID] !== undefined) {
      return null;
    }
    const uri = want.uri ?? '';
    const uriBox = RouteDispatcher.parseBoxIdFromUri(uri);
    if (uri.length > 0 && !uriBox) {
      return null;
    }
    // 空字符串表示只切换到临期页，非空时继续打开收纳盒。
    return uriBox || RouteDispatcher.paramString(params, AppConstants.WANT_BOX_ID);
  }

  static async dispatchFromWant(want: Want): Promise<void> {
    if (want === undefined || want === null) {
      return;
    }
    const expiryBox = RouteDispatcher.expiryBoxFromWant(want);
    if (expiryBox !== null) {
      RouteDispatcher.applyRoute(expiryBox, 1, '');
      return;
    }
    const uri: string = want.uri !== undefined ? want.uri : '';
    const uriTarget: RouteTarget = RouteDispatcher.parseTargetFromUri(uri);
    if (uriTarget.boxId.length > 0) {
      RouteDispatcher.applyRoute(uriTarget.boxId, 0, '');
      return;
    }
    if (uriTarget.spaceId.length > 0) {
      RouteDispatcher.applyRoute('', 0, uriTarget.spaceId);
      return;
    }

    const params: Record<string, Object> | undefined = want.parameters;
    if (params !== undefined) {
      const rawCardParams = params['params'];
      if (rawCardParams && (typeof rawCardParams === 'object' || typeof rawCardParams === 'string')) {
        try {
          const payload = (typeof rawCardParams === 'string' ? JSON.parse(rawCardParams) : rawCardParams) as CardRoutePayload;
          if (RouteDispatcher.applyQuickAction(payload.quickAction, payload.searchKeyword, payload.autoListen)) return;
          const cardBoxId: string = payload.boxId !== undefined ? payload.boxId : '';
          const cardSpaceId: string = payload.spaceId !== undefined ? payload.spaceId : '';
          const cardTab: number = payload.targetTab !== undefined ? payload.targetTab : -1;
          if (cardBoxId.length > 0) {
            RouteDispatcher.applyRoute(cardBoxId, cardTab >= 0 ? cardTab : 0, '');
            return;
          }
          if (cardSpaceId.length > 0) {
            RouteDispatcher.applyRoute('', 0, cardSpaceId);
            return;
          }
          if (cardTab >= 0) {
            RouteDispatcher.applyRoute('', cardTab, '');
            return;
          }
        } catch (e) {
          // 非 FormKit JSON 字符串，回退到顶层参数解析
        }
      }
      if (want.action !== AppConstants.ACTION_TAG_FOUND &&
        RouteDispatcher.applyQuickAction(params['quickAction'], params['searchKeyword'], params['autoListen'])) return;
      const boxParam: string = RouteDispatcher.paramString(params, AppConstants.WANT_BOX_ID);
      const spaceParam: string = RouteDispatcher.paramString(params, AppConstants.WANT_SPACE_ID);
      const tabParam: number = RouteDispatcher.paramNumber(params, AppConstants.WANT_TARGET_TAB);
      if (boxParam.length > 0) {
        RouteDispatcher.applyRoute(boxParam, tabParam >= 0 ? tabParam : 0, '');
        return;
      }
      if (spaceParam.length > 0) {
        RouteDispatcher.applyRoute('', 0, spaceParam);
        return;
      }
      if (tabParam >= 0) {
        RouteDispatcher.applyRoute('', tabParam, '');
        return;
      }
    }

    if (want.action === AppConstants.ACTION_TAG_FOUND) {
      const target: RouteTarget = await RouteDispatcher.readTargetFromNfcWant(want);
      if (target.boxId.length > 0) {
        RouteDispatcher.applyRoute(target.boxId, 0, '');
      } else if (target.spaceId.length > 0) {
        RouteDispatcher.applyRoute('', 0, target.spaceId);
      }
    }
  }

  static async readTargetFromNfcWant(want: Want): Promise<RouteTarget> {
    const emptyTarget: RouteTarget = {
      targetType: TagTargetType.BOX,
      boxId: '',
      spaceId: ''
    };
    try {
      const tagInfo: tag.TagInfo = tag.getTagInfo(want);
      const ndef: tag.NdefTag = tag.getNdef(tagInfo);
      let message: tag.NdefMessage | null = null;
      try {
        message = ndef.getNdefMessage();
      } catch (inner) {
        message = null;
      }
      if (message === null || message.getNdefRecords().length === 0) {
        ndef.connect();
        try {
          message = await ndef.readNdef();
        } finally {
          if (ndef.isConnected()) {
            ndef.resetConnection();
          }
        }
      }
      if (message === null) {
        return emptyTarget;
      }
      const records: Array<tag.NdefRecord> = message.getNdefRecords();
      for (let i = 0; i < records.length; i++) {
        const record: tag.NdefRecord = records[i];
        if (record.tnf === tag.TnfType.TNF_WELL_KNOWN && record.rtdType.length > 0 && record.rtdType[0] === 0x55) {
          const payload: Array<number> = record.payload;
          if (payload.length < 1) {
            continue;
          }
          const prefix: string = RouteDispatcher.uriPrefix(payload[0]);
          const body: Uint8Array = new Uint8Array(payload.slice(1));
          const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
          const uriText: string = prefix + decoder.decodeToString(body);
          const parsed: RouteTarget = RouteDispatcher.parseTargetFromUri(uriText);
          if (parsed.boxId.length > 0 || parsed.spaceId.length > 0) {
            return parsed;
          }
        }
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error(`RouteDispatcher NFC parse failed: ${error.code} ${error.message}`);
    }
    return emptyTarget;
  }

  private static uriPrefix(code: number): string {
    switch (code) {
      case 0x00:
        return '';
      case 0x01:
        return 'http://www.';
      case 0x02:
        return 'https://www.';
      case 0x03:
        return 'http://';
      case 0x04:
        return 'https://';
      default:
        return '';
    }
  }
}
