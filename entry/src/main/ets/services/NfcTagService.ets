import { vibrator } from '@kit.SensorServiceKit';
import { tag, nfcController } from '@kit.ConnectivityKit';
import { bundleManager } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { IdUtil } from '../common/IdUtil';
import { AppConstants } from '../common/Constants';
import { NfcWriteResult, TagTargetType } from '../common/Types';
import { RouteDispatcher } from '../common/RouteDispatcher';

export class NfcTagService {
  private static isReaderRegistered: boolean = false;
  private static activeTagHandler: ((info: tag.TagInfo) => void) | null = null;

  static buildElementName(): bundleManager.ElementName {
    const element: bundleManager.ElementName = {
      bundleName: AppConstants.BUNDLE_NAME,
      moduleName: 'entry',
      abilityName: AppConstants.ABILITY_NAME
    };
    return element;
  }

  static isSupported(): boolean {
    return canIUse('SystemCapability.Communication.NFC.Tag');
  }

  static isNfcOpen(): boolean {
    if (!NfcTagService.isSupported()) {
      return false;
    }
    try {
      return nfcController.isNfcOpen();
    } catch (err) {
      return false;
    }
  }

  static startReader(onTag: (info: tag.TagInfo) => void): void {
    if (!NfcTagService.isSupported()) {
      return;
    }
    if (NfcTagService.isReaderRegistered) {
      NfcTagService.activeTagHandler = onTag;
      return;
    }
    try {
      const element: bundleManager.ElementName = NfcTagService.buildElementName();
      const tech: Array<number> = [tag.NFC_A, tag.NFC_B, tag.NFC_F, tag.NFC_V];
      NfcTagService.activeTagHandler = onTag;
      tag.on('readerMode', element, tech, (err: BusinessError, info: tag.TagInfo) => {
        if (err !== undefined && err !== null && err.code !== 0) {
          return;
        }
        const handler: ((info: tag.TagInfo) => void) | null = NfcTagService.activeTagHandler;
        if (handler !== null) {
          handler(info);
        }
      });
      NfcTagService.isReaderRegistered = true;
    } catch (err) {
      NfcTagService.isReaderRegistered = false;
      NfcTagService.activeTagHandler = null;
    }
  }

  static stopReader(): void {
    if (!NfcTagService.isReaderRegistered) {
      NfcTagService.activeTagHandler = null;
      return;
    }
    try {
      const element: bundleManager.ElementName = NfcTagService.buildElementName();
      tag.off('readerMode', element);
    } catch (err) {
      // 防止 3100203 重复注销
    } finally {
      NfcTagService.isReaderRegistered = false;
      NfcTagService.activeTagHandler = null;
    }
  }

  static readerActive(): boolean {
    return NfcTagService.isReaderRegistered;
  }

  static tagUid(info: tag.TagInfo): string {
    if (canIUse('SystemCapability.Communication.NFC.Tag')) {
      return IdUtil.bytesToHex(info.uid);
    }
    return '';
  }

  static triggerWriteHaptic(success: boolean): void {
    try {
      vibrator.startVibration({ type: 'time', duration: success ? 25 : 60 },
        { usage: 'touch' }).catch(() => {});
    } catch {
      // 无振动器时保留页面反馈。
    }
  }

  static async writeTargetUri(tagInfo: tag.TagInfo, targetType: TagTargetType,
    targetId: string, lockReadOnly: boolean = false): Promise<NfcWriteResult> {
    const uri: string = RouteDispatcher.urlForTarget(targetType, targetId);
    let record: tag.NdefRecord | null = null;
    let message: tag.NdefMessage | null = null;
    try {
      record = tag.ndef.makeUriRecord(uri);
      message = tag.ndef.createNdefMessage([record]);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      const fail: NfcWriteResult = { success: false, uidHex: '', message: `构造标签数据失败：${error.message}` };
      return fail;
    }
    const tech: Array<number> = tagInfo.technology;
    const uidHex: string = NfcTagService.tagUid(tagInfo);
    if (tech.indexOf(tag.NDEF) >= 0) {
      return NfcTagService.writeNdef(tagInfo, message, uidHex, lockReadOnly);
    }
    if (tech.indexOf(tag.NDEF_FORMATABLE) >= 0) {
      return NfcTagService.formatNdef(tagInfo, message, uidHex, lockReadOnly);
    }
    const unsupported: NfcWriteResult = {
      success: false, uidHex: uidHex, message: '该标签不支持 NDEF，无法写入'
    };
    return unsupported;
  }

  static async writeBoxUri(tagInfo: tag.TagInfo, boxId: string, lockReadOnly: boolean = false): Promise<NfcWriteResult> {
    return NfcTagService.writeTargetUri(tagInfo, TagTargetType.BOX, boxId, lockReadOnly);
  }

  static async writeSpaceUri(tagInfo: tag.TagInfo, spaceId: string, lockReadOnly: boolean = false): Promise<NfcWriteResult> {
    return NfcTagService.writeTargetUri(tagInfo, TagTargetType.SPACE, spaceId, lockReadOnly);
  }

  private static async writeNdef(tagInfo: tag.TagInfo, message: tag.NdefMessage,
    uidHex: string, lockReadOnly: boolean): Promise<NfcWriteResult> {
    let ndef: tag.NdefTag | null = null;
    try {
      ndef = tag.getNdef(tagInfo);
      ndef.connect();
      if (!ndef.isNdefWritable()) {
        const readonly: NfcWriteResult = { success: false, uidHex: uidHex, message: '标签为只读，无法写入' };
        return readonly;
      }
      await ndef.writeNdef(message);
      const ok: NfcWriteResult = { success: true, uidHex: uidHex, message: '写入成功，一碰即达已开启' };
      if (lockReadOnly) {
        ok.locked = false;
        try {
          ok.lockMessage = '写入成功，贴纸不支持永久只读';
          if (canIUse('SystemCapability.Communication.NFC.Tag')) {
            if (ndef.canSetReadOnly()) {
              await ndef.setReadOnly();
              ok.locked = true;
              ok.lockMessage = '已设为永久只读';
            }
          }
        } catch {
          ok.lockMessage = '写入成功，未能确认只读锁定，请检查贴纸';
        }
      }
      return ok;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      const fail: NfcWriteResult = { success: false, uidHex: uidHex, message: `写入失败：${error.message}` };
      return fail;
    } finally {
      if (ndef !== null) {
        try {
          if (ndef.isConnected()) {
            ndef.resetConnection();
          }
        } catch (e) {
          // 忽略断开异常
        }
      }
    }
  }

  private static async formatNdef(tagInfo: tag.TagInfo, message: tag.NdefMessage,
    uidHex: string, lockReadOnly: boolean): Promise<NfcWriteResult> {
    let fmt: tag.NdefFormatableTag | null = null;
    try {
      fmt = tag.getNdefFormatable(tagInfo);
      fmt.connect();
      if (lockReadOnly) {
        if (canIUse('SystemCapability.Communication.NFC.Tag')) {
          await fmt.formatReadOnly(message);
          return { success: true, uidHex: uidHex, message: '写入成功', locked: true,
            lockMessage: '已格式化写入并永久锁定' };
        }
        return { success: false, uidHex: uidHex, message: '设备不支持只读格式化' };
      }
      await fmt.format(message);
      const ok: NfcWriteResult = { success: true, uidHex: uidHex, message: '标签已格式化并写入成功' };
      return ok;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      const fail: NfcWriteResult = { success: false, uidHex: uidHex, message: `格式化写入失败：${error.message}` };
      return fail;
    } finally {
      if (fmt !== null) {
        try {
          if (fmt.isConnected()) {
            fmt.resetConnection();
          }
        } catch (e) {
          // 忽略断开异常
        }
      }
    }
  }
}
