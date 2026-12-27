import { Context } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { IdUtil } from '../common/IdUtil';
import { AttachmentMeta } from '../common/Types';
import { MAX_ATTACHMENT_BYTES, remainingAttachmentQuota } from '../common/AttachmentRules';
import { hasJpegSignature } from './BackupRules';

export interface AttachmentDraft extends AttachmentMeta {
  stagedPath?: string;
}

export class AttachmentService {
  private static stagePath(ctx: Context, map: boolean): string {
    const dir = ctx.cacheDir + (map ? '/map_stage' : '/attachment_stage');
    AttachmentService.ensure(dir);
    return dir + '/' + IdUtil.uuid() + '.jpg';
  }

  private static ensure(dir: string): void {
    try {
      if (!fileIo.accessSync(dir)) fileIo.mkdirSync(dir);
    } catch {
      throw new Error('无法创建图片目录');
    }
  }

  static discardStagedFiles(paths: string[]): void {
    for (const p of paths) {
      if (!/\/(attachment_stage|map_stage)\/[0-9a-fA-F-]+\.jpg$/.test(p)) continue;
      try { fileIo.unlinkSync(p); } catch {}
    }
  }

  static async pick(ctx: Context, cameraMode: boolean, count: number, map: boolean = false): Promise<AttachmentDraft[]> {
    const quota = map ? 1 : remainingAttachmentQuota(count);
    if (!quota) return [];
    const drafts: AttachmentDraft[] = [];
    let capture = '';
    try {
      let uris: string[] = [];
      if (cameraMode) {
        capture = AttachmentService.stagePath(ctx, map);
        let placeholder: fileIo.File | undefined;
        try {
          placeholder = fileIo.openSync(capture, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
        } finally {
          if (placeholder) fileIo.closeSync(placeholder);
        }
        const profile: cameraPicker.PickerProfile = { cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK,
          saveUri: fileUri.getUriFromPath(capture) };
        const shot = await cameraPicker.pick(ctx, [cameraPicker.PickerMediaType.PHOTO], profile);
        if (shot.resultUri) uris.push(shot.resultUri);
      } else {
        const picker = new photoAccessHelper.PhotoViewPicker();
        const options: photoAccessHelper.PhotoSelectOptions = {
          MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: quota
        };
        uris = (await picker.select(options)).photoUris ?? [];
      }
      for (const uri of uris.slice(0, quota)) drafts.push(await AttachmentService.stage(ctx, uri, map));
      return drafts;
    } catch {
      AttachmentService.discardStagedFiles(drafts.map((a: AttachmentDraft) => a.stagedPath ?? ''));
      throw new Error('图片未添加，请重新拍照或选图');
    } finally {
      AttachmentService.discardStagedFiles([capture]);
    }
  }

  private static checkedSize(path: string): number {
    let file: fileIo.File | undefined;
    try {
      const size = fileIo.statSync(path).size;
      if (size <= 8 || size > MAX_ATTACHMENT_BYTES) return 0;
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const bytes = new ArrayBuffer(3);
      if (fileIo.readSync(file.fd, bytes) !== 3) return 0;
      return hasJpegSignature(Array.from(new Uint8Array(bytes))) ? size : 0;
    } catch {
      return 0;
    } finally {
      if (file) {
        try { fileIo.closeSync(file); } catch {}
      }
    }
  }

  private static async stage(ctx: Context, uri: string, map: boolean): Promise<AttachmentDraft> {
    const path = AttachmentService.stagePath(ctx, map);
    const edge = map ? 1920 : 1600;
    const qualities: number[] = map ? [85, 75, 65] : [82, 72, 62];
    let file: fileIo.File | undefined;
    let source: image.ImageSource | undefined;
    let pixel: image.PixelMap | undefined;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const size = (await source.getImageInfo()).size;
      if (size.width <= 0 || size.height <= 0) throw new Error('图片尺寸无效');
      const k = Math.min(1, edge / Math.max(size.width, size.height));
      pixel = await source.createPixelMap({ desiredSize: {
        width: Math.max(1, Math.round(size.width * k)), height: Math.max(1, Math.round(size.height * k)) },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
      const decoded = (await pixel.getImageInfo()).size;
      if (Math.max(decoded.width, decoded.height) > edge) throw new Error('图片过大');
      for (const quality of qualities) {
        let output: fileIo.File | undefined;
        let packer: image.ImagePacker | undefined;
        try {
          output = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
          packer = image.createImagePacker();
          await packer.packToFile(pixel, output.fd, { format: 'image/jpeg', quality: quality });
        } finally {
          if (packer) {
            try { await packer.release(); } catch {}
          }
          if (output) fileIo.closeSync(output);
        }
        const bytes = AttachmentService.checkedSize(path);
        if (bytes) {
          return { id: IdUtil.uuid(), kind: 'original', path: '', stagedPath: path, caption: '',
            createdAt: Date.now(), width: decoded.width, height: decoded.height, sizeBytes: bytes };
        }
      }
      throw new Error('图片超过 4 MB');
    } catch {
      AttachmentService.discardStagedFiles([path]);
      throw new Error('图片压缩失败');
    } finally {
      if (pixel) {
        try { await pixel.release(); } catch {}
      }
      if (source) {
        try { await source.release(); } catch {}
      }
      if (file) {
        try { fileIo.closeSync(file); } catch {}
      }
    }
  }

  static commitStagedAttachment(context: Context, stagedPath: string): string {
    return AttachmentService.commitJpeg(context, stagedPath, false);
  }

  static commitJpeg(context: Context, stagedPath: string, map: boolean): string {
    const root = context.cacheDir + (map ? '/map_stage/' : '/attachment_stage/');
    const dir = map ? 'maps' : 'attachments';
    if (!stagedPath.startsWith(root) || !/^[a-fA-F0-9-]+\.jpg$/.test(stagedPath.slice(root.length))) {
      throw new Error('暂存路径无效');
    }
    AttachmentService.ensure(context.filesDir + '/' + dir);
    const rel = dir + (map ? '/map_' : '/att_') + IdUtil.uuid() + '.jpg';
    const path = context.filesDir + '/' + rel;
    let copying = false;
    try {
      const bytes = AttachmentService.checkedSize(stagedPath);
      if (!bytes || fileIo.accessSync(path)) throw new Error('图片暂存无效');
      copying = true;
      fileIo.copyFileSync(stagedPath, path);
      if (AttachmentService.checkedSize(path) !== bytes) throw new Error('复制不完整');
      return rel;
    } catch {
      if (copying) {
        try { fileIo.unlinkSync(path); } catch {}
      }
      throw new Error('图片保存失败，请检查剩余空间');
    }
  }
}
