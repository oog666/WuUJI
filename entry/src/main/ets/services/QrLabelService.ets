import { image } from '@kit.ImageKit';
import { drawing, common2D } from '@kit.ArkGraphics2D';
import { fileIo } from '@kit.CoreFileKit';
import { generateBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { Context } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  BoxEntity,
  RouteTarget,
  ScanBoxOutcome,
  ScanOutcomeStatus,
  SpaceEntity,
  TagTargetType
} from '../common/Types';
import { clampQrSize, clampQrMargin } from '../common/LabelLayoutRules';
import { RouteDispatcher } from '../common/RouteDispatcher';

export class QrLabelService {
  private static readonly LABEL_W: number = 720;
  private static readonly LABEL_H: number = 960;

  static async generateQrForUri(uri: string, sizePx: number = 480, monochrome: boolean = false,
    margin: number = 2): Promise<image.PixelMap | null> {
    try {
      const size = clampQrSize(sizePx);
      const options: generateBarcode.CreateOptions = {
        scanType: scanCore.ScanType.QR_CODE,
        width: size,
        height: size,
        margin: clampQrMargin(margin, monochrome),
        level: generateBarcode.ErrorCorrectionLevel.LEVEL_H,
        backgroundColor: 0xFFFFFF,
        pixelMapColor: monochrome ? 0x000000 : 0x1F1B18
      };
      const pixelMap: image.PixelMap = await generateBarcode.createBarcode(uri, options);
      return pixelMap;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error(`generateQrForUri failed: ${error.code} ${error.message}`);
      return null;
    }
  }

  static async generateQr(boxId: string): Promise<image.PixelMap | null> {
    return QrLabelService.generateQrForUri(RouteDispatcher.urlForBox(boxId));
  }

  static async composeLabel(box: BoxEntity, spaceName: string): Promise<image.PixelMap | null> {
    return QrLabelService.composeCard(
      RouteDispatcher.urlForBox(box.id),
      box.codeLabel,
      box.name,
      spaceName,
      box.colorTag,
      '物迹 扫码透视开箱'
    );
  }

  static async composeSpaceLabel(space: SpaceEntity, boxCount: number,
    itemCount: number): Promise<image.PixelMap | null> {
    return QrLabelService.composeCard(
      RouteDispatcher.urlForSpace(space.id),
      '收纳处',
      space.name,
      `${boxCount} 个收纳盒 · ${itemCount} 件物品`,
      space.accentColor,
      '物迹 扫码直达收纳处'
    );
  }

  private static async composeCard(uri: string, badgeText: string, title: string,
    subtitle: string, accentHex: string, footerText: string): Promise<image.PixelMap | null> {
    const qr: image.PixelMap | null = await QrLabelService.generateQrForUri(uri);
    if (qr === null) {
      return null;
    }
    const buffer: ArrayBuffer = new ArrayBuffer(QrLabelService.LABEL_W * QrLabelService.LABEL_H * 4);
    const option: image.InitializationOptions = {
      size: { width: QrLabelService.LABEL_W, height: QrLabelService.LABEL_H },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true
    };
    const label: image.PixelMap = image.createPixelMapSync(buffer, option);
    const canvas: drawing.Canvas = new drawing.Canvas(label);
    const sampling: drawing.SamplingOptions = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR);

    const bg: drawing.Brush = new drawing.Brush();
    bg.setAntiAlias(true);
    bg.setColor({ alpha: 255, red: 255, green: 253, blue: 249 });
    canvas.attachBrush(bg);
    const bgRR: drawing.RoundRect = new drawing.RoundRect(
      { left: 16, top: 16, right: QrLabelService.LABEL_W - 16, bottom: QrLabelService.LABEL_H - 16 }, 28, 28);
    canvas.drawRoundRect(bgRR);
    canvas.detachBrush();

    const rgb: number[] = QrLabelService.hexToRgb(accentHex);
    const bar: drawing.Brush = new drawing.Brush();
    bar.setAntiAlias(true);
    bar.setColor({ alpha: 255, red: rgb[0], green: rgb[1], blue: rgb[2] });
    canvas.attachBrush(bar);
    const barRR: drawing.RoundRect = new drawing.RoundRect(
      { left: 16, top: 16, right: QrLabelService.LABEL_W - 16, bottom: 44 }, 28, 28);
    canvas.drawRoundRect(barRR);
    canvas.detachBrush();

    const capsule: drawing.Brush = new drawing.Brush();
    capsule.setAntiAlias(true);
    capsule.setColor({ alpha: 255, red: rgb[0], green: rgb[1], blue: rgb[2] });
    canvas.attachBrush(capsule);
    const capsuleRR: drawing.RoundRect = new drawing.RoundRect(
      { left: 48, top: 76, right: 248, bottom: 140 }, 32, 32);
    canvas.drawRoundRect(capsuleRR);
    canvas.detachBrush();

    QrLabelService.drawText(canvas, badgeText, 76, 122, 36, 255, 255, 255);
    QrLabelService.drawText(canvas, title, 48, 210, 46, 38, 33, 29);
    QrLabelService.drawText(canvas, subtitle, 48, 262, 30, 122, 112, 103);

    const qrLeft: number = (QrLabelService.LABEL_W - 480) / 2;
    const qrTop: number = 306;
    const qrRect: common2D.Rect = { left: qrLeft, top: qrTop, right: qrLeft + 480, bottom: qrTop + 480 };
    canvas.drawImageRect(qr, qrRect, sampling);

    const line: drawing.Pen = new drawing.Pen();
    line.setAntiAlias(true);
    line.setColor({ alpha: 255, red: rgb[0], green: rgb[1], blue: rgb[2] });
    line.setStrokeWidth(4);
    canvas.attachPen(line);
    canvas.drawLine(120, 828, QrLabelService.LABEL_W - 120, 828);
    canvas.detachPen();

    QrLabelService.drawText(canvas, footerText, 168, 878, 30, 122, 112, 103);

    await qr.release();
    return label;
  }

  private static drawText(canvas: drawing.Canvas, text: string, x: number, y: number, size: number,
    red: number, green: number, blue: number): void {
    try {
      const font: drawing.Font = new drawing.Font();
      font.setSize(size);
      const blob: drawing.TextBlob = drawing.TextBlob.makeFromString(text, font, drawing.TextEncoding.TEXT_ENCODING_UTF8);
      const brush: drawing.Brush = new drawing.Brush();
      brush.setAntiAlias(true);
      brush.setColor({ alpha: 255, red: red, green: green, blue: blue });
      canvas.attachBrush(brush);
      canvas.drawTextBlob(blob, x, y);
      canvas.detachBrush();
    } catch (err) {
      // 字体渲染受限时跳过，界面文字由 ArkUI 组件承担
    }
  }

  static hexToRgb(hex: string): Array<number> {
    if (hex.length < 7) {
      const fallback: Array<number> = [217, 119, 66];
      return fallback;
    }
    const r: number = Number.parseInt(hex.substring(1, 3), 16);
    const g: number = Number.parseInt(hex.substring(3, 5), 16);
    const b: number = Number.parseInt(hex.substring(5, 7), 16);
    const out: Array<number> = [
      Number.isNaN(r) ? 217 : r,
      Number.isNaN(g) ? 119 : g,
      Number.isNaN(b) ? 66 : b
    ];
    return out;
  }

  static cleanupTempFiles(cacheDir: string, prefixes: Array<string>): void {
    try {
      for (const name of fileIo.listFileSync(cacheDir)) {
        if (prefixes.some((prefix: string): boolean => prefix.length > 0 && name.startsWith(prefix) &&
          (name.endsWith('.png') || name.endsWith('.pdf')))) {
          try {
            fileIo.unlinkSync(cacheDir + '/' + name);
          } catch {
            // 缓存可能已被系统清除。
          }
        }
      }
    } catch {
      // 清理失败不影响本次写入。
    }
  }

  static async saveLabelToCache(context: Context, pixelMap: image.PixelMap): Promise<string> {
    QrLabelService.cleanupTempFiles(context.cacheDir, ['label_preview_']);
    const path: string = `${context.cacheDir}/label_preview_${Date.now()}.png`;
    await QrLabelService.writePng(path, pixelMap);
    return `file://${path}`;
  }

  static async writePng(path: string, pixelMap: image.PixelMap): Promise<void> {
    try {
      let file: fileIo.File | null = null;
      try {
        file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        const packer: image.ImagePacker = image.createImagePacker();
        try {
          const opts: image.PackingOption = { format: 'image/png', quality: 100 };
          await packer.packToFile(pixelMap, file.fd, opts);
        } finally {
          await packer.release();
        }
      } finally {
        if (file !== null) {
          fileIo.closeSync(file);
        }
      }
    } catch (err) {
      throw new Error('PNG 写入失败：' + (err as BusinessError).message);
    }
  }

  // 两种写入方式均由 SaveButton 临时授权后调用。
  static async createAlbumPng(context: Context): Promise<string> {
    try {
      const helper = photoAccessHelper.getPhotoAccessHelper(context);
      return await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'png');
    } catch (err) {
      throw new Error('无法创建相册图片：' + (err as BusinessError).message);
    }
  }

  static async saveToAlbum(context: Context, pixelMap: image.PixelMap): Promise<string> {
    try {
      const uri = await QrLabelService.createAlbumPng(context);
      const file: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_WRITE);
      try {
        const packer: image.ImagePacker = image.createImagePacker();
        try {
          const opts: image.PackingOption = { format: 'image/png', quality: 100 };
          await packer.packToFile(pixelMap, file.fd, opts);
        } finally {
          await packer.release();
        }
      } finally {
        fileIo.closeSync(file);
      }
      return uri;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      return `ERR:${error.message}`;
    }
  }

  static async scanBoxId(context: Context): Promise<ScanBoxOutcome> {
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      const unsupported: ScanBoxOutcome = {
        status: ScanOutcomeStatus.UNAVAILABLE,
        targetType: TagTargetType.BOX,
        boxId: '',
        spaceId: '',
        message: '当前设备不支持扫码'
      };
      return unsupported;
    }
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(context, options);
      const parsed: RouteTarget = RouteDispatcher.parseTargetFromUri(result.originalValue);
      if (parsed.boxId.length > 0 || parsed.spaceId.length > 0) {
        const success: ScanBoxOutcome = {
          status: ScanOutcomeStatus.SUCCESS,
          targetType: parsed.targetType,
          boxId: parsed.boxId,
          spaceId: parsed.spaceId,
          message: ''
        };
        return success;
      }
      const invalid: ScanBoxOutcome = {
        status: ScanOutcomeStatus.INVALID_CODE,
        targetType: TagTargetType.BOX,
        boxId: '',
        spaceId: '',
        message: '未识别到物迹收纳标签二维码'
      };
      return invalid;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code === 1000500002) {
        const cancelled: ScanBoxOutcome = {
          status: ScanOutcomeStatus.CANCELLED,
          targetType: TagTargetType.BOX,
          boxId: '',
          spaceId: '',
          message: ''
        };
        return cancelled;
      }
      const unavailable: ScanBoxOutcome = {
        status: ScanOutcomeStatus.UNAVAILABLE,
        targetType: TagTargetType.BOX,
        boxId: '',
        spaceId: '',
        message: error.message
      };
      return unavailable;
    }
  }
}
