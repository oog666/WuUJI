import { common, Context } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { harmonyShare, systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { fileUri } from '@kit.CoreFileKit';
import { buildShareSummary } from '../common/ShareSummaryRules';
import { OperationGate } from '../data/OperationGate';
import { SpotBoxRepository as Repo } from '../data/SpotBoxRepository';
import { ArchiveBackupService as Backup } from './ArchiveBackupService';
import { PrivacyLockPrefsService as Privacy } from './PrivacyLockPrefsService';

export class KnockShareService {
  private listener?: (target: harmonyShare.SharableTarget) => void;
  private generation: number = 0;
  private busy: boolean = false;

  private active(stamp: number): boolean {
    return this.generation === stamp && !Privacy.isBackground() && !AppStorage.get<boolean>('privacyCovered');
  }

  stop(): void {
    this.generation++;
    const callback = this.listener;
    this.listener = undefined;
    if (!callback) return;
    try {
      if (canIUse('SystemCapability.Collaboration.HarmonyShare')) harmonyShare.off('knockShare', callback);
    } catch {
      console.warn('碰一碰监听注销失败');
    }
  }

  // null 仅代表备份页；空字符串绝不能解释为整机归档。
  listen(ui: UIContext, boxId: string | null): void {
    this.stop();
    const stamp = this.generation;
    try {
      if (!this.active(stamp) || boxId === '' || !canIUse('SystemCapability.Collaboration.HarmonyShare')) return;
      this.listener = (target: harmonyShare.SharableTarget): void => {
        this.send(ui, boxId, stamp, target);
      };
      harmonyShare.on('knockShare', this.listener);
    } catch {
      this.stop();
    }
  }

  manual(ui: UIContext, boxId: string | null): Promise<void> {
    return this.send(ui, boxId, this.generation);
  }

  private async refuse(ui: UIContext, message: string, target?: harmonyShare.SharableTarget): Promise<void> {
    try {
      if (target) await target.clarifyNonShare({ message: message });
      else ui.getPromptAction().showToast({ message: message });
    } catch {
      if (target) {
        try {
          await target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR);
        } catch {
          console.warn('碰一碰请求已失效');
        }
      }
    }
  }

  private async summary(ctx: Context, id: string): Promise<string> {
    return OperationGate.runMutation(async (): Promise<string> => {
      const box = await Repo.getBox(ctx, id);
      if (!box || box.isLocked === 1) return '';
      const space = await Repo.getSpace(ctx, box.spaceId);
      if (!space || space.isLocked === 1) return '';
      return buildShareSummary(box, space, await Repo.listItemsByBox(ctx, id));
    });
  }

  private async send(ui: UIContext, id: string | null, stamp: number,
    target?: harmonyShare.SharableTarget): Promise<void> {
    if (this.busy || !this.active(stamp)) {
      await this.refuse(ui, '当前页面暂不可分享', target);
      return;
    }
    this.busy = true;
    try {
      const ctx = ui.getHostContext() as common.UIAbilityContext;
      if (!ctx || (!target && !canIUse('SystemCapability.Collaboration.SystemShare'))) {
        await this.refuse(ui, '此设备暂不支持系统分享', target);
        return;
      }
      let record: systemShare.SharedRecord;
      if (id !== null) {
        const text = await this.summary(ctx, id);
        if (!text) {
          await this.refuse(ui, '收纳盒已锁定或不存在，不能分享清单', target);
          return;
        }
        record = { utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT, content: text, title: '收纳盒清单' };
      } else {
        let verified = false;
        const path = await Backup.buildArchiveForShare(ctx, async (): Promise<boolean> => {
          if (target || !this.active(stamp)) return false;
          verified = await Privacy.verify(ctx, '分享完整备份（含私密内容）');
          return verified && this.active(stamp);
        });
        if (!path || (!verified && await Backup.requiresShareAuth(ctx))) {
          await this.refuse(ui, target ? '请点击「分享 .sboxzip」验证身份后分享' : '未通过身份验证，未分享备份', target);
          return;
        }
        record = { utd: uniformTypeDescriptor.UniformDataType.ZIP_ARCHIVE,
          uri: fileUri.getUriFromPath(path), title: '收纳完整备份' };
      }
      if (!this.active(stamp)) {
        await this.refuse(ui, '页面已切换，已取消分享', target);
        return;
      }
      const data = new systemShare.SharedData(record);
      if (target) await target.share(data);
      else await new systemShare.ShareController(data).show(ctx, {});
    } catch {
      await this.refuse(ui, target ? '碰一碰不可用，请尝试手动分享' : '未能分享，请检查设备支持或稍后重试', target);
    } finally {
      this.busy = false;
    }
  }
}
