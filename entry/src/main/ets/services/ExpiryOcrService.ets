import { IntakeSession } from '../common/BatchIntakeRules';
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { textRecognition } from '@kit.CoreVisionKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { analyzePackage, PackageLine } from '../common/OcrV2Rules';
import { OcrExpiryResult } from '../common/Types';

export class ExpiryOcrService {
  private static tail: Promise<void> = Promise.resolve();

  static recognizeFromUri(uri: string, session?: IntakeSession): Promise<OcrExpiryResult> {
    const task = ExpiryOcrService.tail.then(() => ExpiryOcrService.read(uri, session));
    ExpiryOcrService.tail = task.then(() => {}, () => {});
    return task;
  }

  private static async read(uri: string, session?: IntakeSession): Promise<OcrExpiryResult> {
    if (session && !session.active()) return { rawText: '', timestamp: 0, message: '已取消' };
    if (uri.length === 0) {
      const empty: OcrExpiryResult = { rawText: '', timestamp: 0, message: '请先选择或拍摄包装图片' };
      return empty;
    }
    if (!canIUse('SystemCapability.AI.OCR.TextRecognition')) {
      const unsupported: OcrExpiryResult = {
        rawText: '', timestamp: 0, message: '当前设备不支持离线 OCR，请手动选择有效期'
      };
      return unsupported;
    }
    let file: fileIo.File | null = null;
    let source: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const info: image.ImageInfo = await source.getImageInfo();
      const maxEdge: number = Math.max(info.size.width, info.size.height);
      const scale: number = maxEdge > 1024 ? 1024 / maxEdge : 1;
      const options: image.DecodingOptions = {
        desiredSize: {
          width: Math.max(1, Math.round(info.size.width * scale)),
          height: Math.max(1, Math.round(info.size.height * scale))
        },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
        editable: false
      };
      pixelMap = await source.createPixelMap(options);
      session?.check();
      try {
        const inited: boolean = await textRecognition.init();
        if (!inited) {
          const fail: OcrExpiryResult = { rawText: '', timestamp: 0, message: 'OCR 引擎初始化失败，请手动选择有效期' };
          return fail;
        }
        session?.check();
        const vision: textRecognition.VisionInfo = { pixelMap: pixelMap };
        const config: textRecognition.TextRecognitionConfiguration = { isDirectionDetectionSupported: true };
        const result: textRecognition.TextRecognitionResult = await textRecognition.recognizeText(vision, config);
        const raw: string = result.value ?? '';
        const lines: PackageLine[] = [];
        for (const block of result.blocks) {
          for (const line of block.lines) {
            let left = Infinity;
            let right = 0;
            let top = Infinity;
            let bottom = 0;
            for (const point of line.cornerPoints) {
              left = Math.min(left, point.x);
              right = Math.max(right, point.x);
              top = Math.min(top, point.y);
              bottom = Math.max(bottom, point.y);
            }
            const height = Math.max(0, bottom - top);
            lines.push({ text: line.value, boxHeight: height, boxArea: height * Math.max(0, right - left) });
          }
        }
        return analyzePackage(raw || lines.map((l: PackageLine) => l.text).join('\n'), lines);
      } finally {
        try { await textRecognition.release(); } catch {}
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      const failed: OcrExpiryResult = {
        rawText: '', timestamp: 0, message: `识别失败：${error.message}`
      };
      return failed;
    } finally {
      if (pixelMap !== null) {
        try { await pixelMap.release(); } catch (_) {}
      }
      if (source !== null) {
        try { await source.release(); } catch (_) {}
      }
      if (file !== null) {
        try { fileIo.closeSync(file); } catch {}
      }
    }
  }
}
