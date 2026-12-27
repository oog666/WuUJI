import { Context } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { AttachmentService } from './AttachmentService';

export class SpaceMapService {
  static async replace(ctx: Context, spaceId: string, cameraMode: boolean, active: () => boolean): Promise<void> {
    const images = await AttachmentService.pick(ctx, cameraMode, 0, true);
    const stage = images[0]?.stagedPath;
    if (!stage) return;
    try {
      if (!active()) return;
      const rel = AttachmentService.commitJpeg(ctx, stage, true);
      await SpaceMapService.change(ctx, spaceId, rel);
    } finally {
      AttachmentService.discardStagedFiles([stage]);
    }
  }

  static async clear(ctx: Context, spaceId: string): Promise<void> {
    await SpaceMapService.change(ctx, spaceId, '');
  }

  private static async change(ctx: Context, spaceId: string, path: string): Promise<void> {
    let old = '';
    try {
      old = await SpotBoxRepository.updateSpaceMapImage(ctx, spaceId, path);
    } catch {
      if (path) {
        try { fileIo.unlinkSync(ctx.filesDir + '/' + path); } catch {}
      }
      throw new Error('地图保存失败，原图未更换');
    }
    DataChangeSignal.markSpaceSaved();
    if (old && old !== path) {
      try { await SpotBoxRepository.releaseStickerIfUnreferenced(ctx, old); } catch {
        console.warn('旧地图清理暂未完成');
      }
    }
  }
}
