import { IntakeSession, SubjectRect, selectValidSubjectIndices, expandSubjectCropRect, MAX_MULTI_SUBJECTS } from '../common/BatchIntakeRules';
import { Context } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { common2D } from '@kit.ArkGraphics2D';
import { fileIo } from '@kit.CoreFileKit';
import { subjectSegmentation } from '@kit.CoreVisionKit';
import { IdUtil } from '../common/IdUtil';
import { PathConstants } from '../common/Constants';
import { StickerProcessResult } from '../common/Types';
import { defaultStickerStyle, encodeStickerStyle, normalizeStickerStyle, StickerStyleConfig } from '../common/StickerStyleRules';
import { hasJpegSignature, hasPngSignature } from './BackupRules';
import { StickerRenderer } from './StickerRenderer';

export interface MultiSubjectResult {
  items: StickerProcessResult[];
  message: string;
}

export class StickerPipelineService {
  private static readonly MAX_EDGE: number = 1024;
  private static readonly JPEG_LIMIT: number = 4 * 1024 * 1024;
  private static readonly STAGE: string = '/sticker_stage/';
  // CoreVision owns a shared engine. A cancelled sheet can still have a native call in flight.
  private static tail: Promise<void> = Promise.resolve();

  static processImageToStage(context: Context, uri: string, style: StickerStyleConfig = defaultStickerStyle(),
    session?: IntakeSession):
    Promise<StickerProcessResult> {
    const fresh = normalizeStickerStyle(style);
    fresh.cropRect = defaultStickerStyle().cropRect;
    return StickerPipelineService.enqueue(context, uri, fresh, true, false, session);
  }

  static renderFromSourceToStage(context: Context, path: string, style: StickerStyleConfig,
    legacy: boolean = false): Promise<StickerProcessResult> {
    const config = normalizeStickerStyle(style);
    if (legacy) config.cropRect = defaultStickerStyle().cropRect;
    return StickerPipelineService.enqueue(context, path, config, false, legacy);
  }

  private static enqueue(ctx: Context, uri: string, style: StickerStyleConfig, fresh: boolean,
    legacy: boolean, session?: IntakeSession): Promise<StickerProcessResult> {
    const task = StickerPipelineService.tail.then(() => StickerPipelineService.process(ctx, uri, style, fresh, legacy, session));
    StickerPipelineService.tail = task.then(() => {}, () => {});
    return task;
  }

  static createCameraTarget(context: Context): string {
    const root = context.cacheDir + StickerPipelineService.STAGE;
    StickerPipelineService.ensureDir(root.slice(0, -1));
    const path = root + IdUtil.uuid() + '.jpg';
    let file: fileIo.File | undefined;
    try {
      file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
      return path;
    } catch {
      StickerPipelineService.discardStagedFiles([path]);
      throw new Error('相机暂存文件创建失败');
    } finally {
      if (file) {
        try { fileIo.closeSync(file); } catch {}
      }
    }
  }

  static discardStagedFiles(paths: string[]): void {
    for (const path of paths) {
      if (!/\/sticker_stage\/[a-fA-F0-9-]+\.(jpg|png)$/.test(path)) continue;
      try {
        fileIo.unlinkSync(path);
      } catch {
        // The system may have evicted a cache file already.
      }
    }
  }

  private static ensureDir(path: string): void {
    try {
      if (!fileIo.accessSync(path)) fileIo.mkdirSync(path);
    } catch {
      throw new Error('无法创建贴纸目录');
    }
  }

  static plannedPath(ctx: Context, token: string, source: boolean): string {
    if (!/^[a-fA-F0-9-]+$/.test(token)) throw new Error('贴纸标识无效');
    const rel = source ? PathConstants.STICKER_SOURCE_DIR + '/src_' + token + '.jpg' :
      PathConstants.STICKER_DIR + '/item_' + token + '.png';
    StickerPipelineService.ensureDir(ctx.filesDir + '/' +
      (source ? PathConstants.STICKER_SOURCE_DIR : PathConstants.STICKER_DIR));
    let exists = false;
    try { exists = fileIo.accessSync(ctx.filesDir + '/' + rel); } catch {
      throw new Error('无法检查贴纸路径，请检查存储空间');
    }
    if (exists) throw new Error('贴纸文件已存在');
    return rel;
  }

  // Copy first so a failed database write leaves the editable preview available for retry.
  static commitStagedMedia(context: Context, stagedPath: string, targetDir: string, prefix: string, ext: string,
    created: string[], token: string = IdUtil.uuid()): string {
    const png = targetDir === PathConstants.STICKER_DIR && prefix === 'item_' && ext === '.png';
    const jpg = targetDir === PathConstants.STICKER_SOURCE_DIR && prefix === 'src_' && ext === '.jpg';
    const root = context.cacheDir + StickerPipelineService.STAGE;
    if ((!png && !jpg) || !stagedPath.startsWith(root) || !stagedPath.endsWith(ext) ||
      !/^[a-fA-F0-9-]+\.(jpg|png)$/.test(stagedPath.substring(root.length))) throw new Error('暂存路径无效');
    const rel = StickerPipelineService.plannedPath(context, token, jpg);
    const full = context.filesDir + '/' + rel;

    try {
      if (!StickerPipelineService.validFile(stagedPath, jpg)) throw new Error('贴纸文件无效');
      created.push(rel);
      fileIo.copyFileSync(stagedPath, full);
      if (fileIo.statSync(stagedPath).size !== fileIo.statSync(full).size ||
        !StickerPipelineService.validFile(full, jpg)) throw new Error('贴纸复制不完整');
      return rel;
    } catch {
      throw new Error('无法保存贴纸，请检查剩余空间或重新选图');
    }
  }

  private static validFile(path: string, jpeg: boolean): boolean {
    let file: fileIo.File | undefined;
    try {
      const size = fileIo.statSync(path).size;
      if (size <= 8 || (jpeg && size > StickerPipelineService.JPEG_LIMIT)) return false;
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const buffer = new ArrayBuffer(8);
      if (fileIo.readSync(file.fd, buffer) !== 8) return false;
      const header = Array.from(new Uint8Array(buffer));
      return jpeg ? hasJpegSignature(header) : hasPngSignature(header);
    } catch {
      return false;
    } finally {
      if (file) {
        try { fileIo.closeSync(file); } catch {}
      }
    }
  }

  private static async pack(pixel: image.PixelMap, path: string, jpeg: boolean): Promise<void> {
    let packer: image.ImagePacker | undefined;
    try {
      packer = image.createImagePacker();
      const qualities: number[] = jpeg ? [85, 75, 65] : [100];
      for (const quality of qualities) {
        let file: fileIo.File | undefined;
        try {
          file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
          await packer.packToFile(pixel, file.fd, { format: jpeg ? 'image/jpeg' : 'image/png', quality: quality });
        } finally {
          if (file) fileIo.closeSync(file);
        }
        if (StickerPipelineService.validFile(path, jpeg)) return;
      }
      throw new Error('图片大小或格式不符合要求');
    } catch {
      throw new Error('图片编码失败，请尝试其他照片');
    } finally {
      if (packer) {
        try { await packer.release(); } catch {}
      }
    }
  }

  private static async process(context: Context, uri: string, style: StickerStyleConfig,
    fresh: boolean, legacy: boolean, session?: IntakeSession): Promise<StickerProcessResult> {
    session?.check();
    const root = context.cacheDir + StickerPipelineService.STAGE;
    const png = root + IdUtil.uuid() + '.png';
    const jpeg = fresh ? root + IdUtil.uuid() + '.jpg' : '';
    let file: fileIo.File | undefined;
    let source: image.ImageSource | undefined;
    let pixel: image.PixelMap | undefined;
    let output: image.PixelMap | undefined;
    let complete = false;
    try {
      StickerPipelineService.ensureDir(root.slice(0, -1));
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const size = (await source.getImageInfo()).size;
      if (size.width <= 0 || size.height <= 0) throw new Error('图片尺寸无效');
      const scale = Math.min(1, StickerPipelineService.MAX_EDGE / Math.max(size.width, size.height));
      pixel = await source.createPixelMap({
        desiredSize: { width: Math.max(1, Math.round(size.width * scale)), height: Math.max(1, Math.round(size.height * scale)) },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888, editable: true
      });
      const decoded = (await pixel.getImageInfo()).size;
      if (Math.max(decoded.width, decoded.height) > StickerPipelineService.MAX_EDGE) throw new Error('底图尺寸过大');
      if (fresh) await StickerPipelineService.pack(pixel, jpeg, true);
      const crop = style.cropRect;
      const x = Math.min(decoded.width - 1, Math.floor(decoded.width * crop.x));
      const y = Math.min(decoded.height - 1, Math.floor(decoded.height * crop.y));
      const w = Math.max(1, Math.min(decoded.width - x, Math.round(decoded.width * crop.w)));
      const h = Math.max(1, Math.min(decoded.height - y, Math.round(decoded.height * crop.h)));
      if (w !== decoded.width || h !== decoded.height) {
        await pixel.crop({ x: x, y: y, size: { width: w, height: h } });
      }
      output = image.createPixelMapSync(new ArrayBuffer(512 * 512 * 4), {
        size: { width: 512, height: 512 }, pixelFormat: image.PixelMapFormat.RGBA_8888, editable: true
      });
      const renderer = new StickerRenderer(output, style);
      session?.check();
      const segmented = !legacy && await StickerPipelineService.segment(pixel, renderer);
      session?.check();
      if (!segmented && fresh && style.templateId === 'classic_white') {
        style.templateId = 'polaroid';
      }
      if (!segmented) renderer.draw(pixel, { left: 0, top: 0, right: w, bottom: h }, legacy);
      await StickerPipelineService.pack(output, png, false);
      const result: StickerProcessResult = {
        stickerRelPath: '', stagedStickerPath: png, stagedSourcePath: jpeg, styleJson: encodeStickerStyle(style),
        usedSegmentation: segmented, isFallback: !segmented,
        message: segmented ? '已完成主体抠图' : (legacy ? '已套用贴纸效果' : '未提取到主体，已使用照片制作贴纸')
      };
      complete = true;
      return result;
    } catch (err) {
      throw new Error(err instanceof Error ? err.message : '贴纸生成失败，请重新选择照片');
    } finally {
      if (!complete) StickerPipelineService.discardStagedFiles([png, jpeg]);
      if (output) {
        try { await output.release(); } catch {}
      }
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

  static segmentMultipleToStage(ctx: Context, uri: string, style: StickerStyleConfig,
    maxCount: number = MAX_MULTI_SUBJECTS, session?: IntakeSession): Promise<MultiSubjectResult> {
    const task = StickerPipelineService.tail.then(() =>
      StickerPipelineService.multi(ctx, uri, normalizeStickerStyle(style), Math.min(MAX_MULTI_SUBJECTS, maxCount), session));
    StickerPipelineService.tail = task.then(() => {}, () => {});
    return task;
  }

  private static async multi(ctx: Context, uri: string, style: StickerStyleConfig,
    maxCount: number, session?: IntakeSession): Promise<MultiSubjectResult> {
    if (session && !session.active()) return { items: [], message: '已取消' };
    if (maxCount < 2) return { items: [], message: '请至少留出两个入库名额' };
    if (!canIUse('SystemCapability.AI.Vision.SubjectSegmentation')) {
      return { items: [], message: '设备不支持多主体分割，请逐张拍摄' };
    }
    const root = ctx.cacheDir + StickerPipelineService.STAGE;
    const paths: string[] = [];
    const items: StickerProcessResult[] = [];
    let file: fileIo.File | undefined;
    let source: image.ImageSource | undefined;
    let pixel: image.PixelMap | undefined;
    let result: subjectSegmentation.SegmentationResult | undefined;
    let initAttempted = false;
    try {
      StickerPipelineService.ensureDir(root.slice(0, -1));
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const size = (await source.getImageInfo()).size;
      const scale = Math.min(1, 1024 / Math.max(size.width, size.height));
      const options: image.DecodingOptions = {
        desiredSize: { width: Math.max(1, Math.round(size.width * scale)), height: Math.max(1, Math.round(size.height * scale)) },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888, editable: true
      };
      pixel = await source.createPixelMap(options);
      const wh = (await pixel.getImageInfo()).size;
      if (Math.max(wh.width, wh.height) > StickerPipelineService.MAX_EDGE) throw new Error('底图尺寸过大');
      session?.check();
      initAttempted = true;
      if (!await subjectSegmentation.init()) return { items: [], message: '无法启动分割引擎，请逐张拍摄' };
      session?.check();
      result = await subjectSegmentation.doSegmentation({ pixelMap: pixel },
        { maxCount: maxCount, enableSubjectDetails: true, enableSubjectForegroundImage: true });
      const details = result.subjectDetails ?? [];
      const rects: SubjectRect[] = [];
      for (const part of details) {
        const r = part.subjectRectangle;
        rects.push({ left: r.left, top: r.top, width: r.width, height: r.height });
      }
      const indices = selectValidSubjectIndices(rects, wh.width, wh.height, maxCount);
      if (indices.length < 2) return { items: [], message: '未找到多个清晰主体，请分开摆放或逐张拍摄' };
      for (const index of indices) {
        session?.check();
        const r = rects[index];
        const crop = expandSubjectCropRect(r, wh.width, wh.height, 0.12);
        const png = root + IdUtil.uuid() + '.png';
        const jpg = root + IdUtil.uuid() + '.jpg';
        paths.push(png, jpg);
        let base: image.PixelMap | undefined;
        let output: image.PixelMap | undefined;
        try {
          base = await source.createPixelMap(options);
          await base.crop({ x: crop.left, y: crop.top, size: { width: crop.width, height: crop.height } });
          await StickerPipelineService.pack(base, jpg, true);
          session?.check();
          const fg = details[index].foregroundImage;
          const dim = (await fg.getImageInfo()).size;
          const whole = dim.width === wh.width && dim.height === wh.height;
          output = image.createPixelMapSync(new ArrayBuffer(512 * 512 * 4), {
            size: { width: 512, height: 512 }, pixelFormat: image.PixelMapFormat.RGBA_8888, editable: true
          });
          const renderer = new StickerRenderer(output, style);
          renderer.draw(fg, { left: whole ? Math.max(0, r.left) : 0, top: whole ? Math.max(0, r.top) : 0,
            right: whole ? Math.min(dim.width, r.left + r.width) : dim.width,
            bottom: whole ? Math.min(dim.height, r.top + r.height) : dim.height }, true);
          await StickerPipelineService.pack(output, png, false);
          items.push({ stickerRelPath: '', stagedStickerPath: png, stagedSourcePath: jpg,
            styleJson: encodeStickerStyle(style), usedSegmentation: true, isFallback: false, message: '已提取主体' });
        } finally {
          if (base) { try { await base.release(); } catch {} }
          if (output) { try { await output.release(); } catch {} }
        }
      }
      session?.check();
      return { items: items, message: '请选择要加入的物品' };
    } catch {
      StickerPipelineService.discardStagedFiles(paths);
      return { items: [], message: '多主体分割失败，请检查设备能力、存储空间或改用单拍' };
    } finally {
      if (initAttempted) await StickerPipelineService.releaseSubjects(result, pixel);
      if (pixel) { try { await pixel.release(); } catch {} }
      if (source) { try { await source.release(); } catch {} }
      if (file) { try { fileIo.closeSync(file); } catch {} }
    }
  }

  private static async segment(pixel: image.PixelMap, renderer: StickerRenderer): Promise<boolean> {
    if (!canIUse('SystemCapability.AI.Vision.SubjectSegmentation')) return false;
    let result: subjectSegmentation.SegmentationResult | undefined;
    let drawingStarted = false;
    try {
      if (!await subjectSegmentation.init()) return false;
      result = await subjectSegmentation.doSegmentation({ pixelMap: pixel },
        { maxCount: 1, enableSubjectDetails: true, enableSubjectForegroundImage: true });
      const subject = result.subjectDetails?.[0] ?? result.fullSubject;
      const fg = subject.foregroundImage;
      const size = (await fg.getImageInfo()).size;
      const bounds = subject.subjectRectangle;
      if (bounds.width <= 4 || bounds.height <= 4) return false;
      const src: common2D.Rect = { left: 0, top: 0, right: size.width, bottom: size.height };
      if (size.width >= bounds.left + bounds.width && size.height >= bounds.top + bounds.height) {
        src.left = Math.max(0, bounds.left);
        src.top = Math.max(0, bounds.top);
        src.right = bounds.left + bounds.width;
        src.bottom = bounds.top + bounds.height;
      }
      drawingStarted = true;
      renderer.draw(fg, src, true);
      return true;
    } catch {
      if (drawingStarted) throw new Error('贴纸绘制失败');
      return false;
    } finally {
      await StickerPipelineService.releaseSubjects(result, pixel);
    }
  }

  private static async releaseSubjects(result: subjectSegmentation.SegmentationResult | undefined,
    pixel: image.PixelMap | undefined): Promise<void> {
    const maps = new Set<image.PixelMap>();
    if (result) {
      if (result.fullSubject?.foregroundImage) maps.add(result.fullSubject.foregroundImage);
      for (const detail of result.subjectDetails ?? []) {
        if (detail.foregroundImage) maps.add(detail.foregroundImage);
      }
    }
    for (const map of maps) {
      if (map !== pixel) {
        try { await map.release(); } catch {}
      }
    }
    try { await subjectSegmentation.release(); } catch {}
  }
}
