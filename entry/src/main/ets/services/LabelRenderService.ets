import { Context } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { common2D, drawing } from '@kit.ArkGraphics2D';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { pdfService } from '@kit.PDFKit';
import { BusinessError, print } from '@kit.BasicServicesKit';
import { A4GridLayout, A4GridPresetId, A4_WIDTH_PT, A4_HEIGHT_PT, LabelRenderOptions, LabelColorMode,
  LabelTemplateId, circularSafeInsetRect, computeA4GridLayout, slicePageItems, getLabelSizeSpec,
  estimateTextUnits, truncateByUnits, normalizeLabelOptions } from '../common/LabelLayoutRules';
import { QrLabelService } from './QrLabelService';

export interface LabelTargetData {
  uri: string;
  badgeText: string;
  title: string;
  subtitle: string;
  accentHex: string;
  footerText: string;
  stickerPaths: Array<string>;
}

export interface CachedLabel {
  pixelMap: image.PixelMap;
  filePath: string;
  fileUri: string;
}

export interface A4SheetRenderResult {
  pagePaths: Array<string>;
  pageCount: number;
  layout: A4GridLayout;
}

export interface PrintOutcome {
  success: boolean;
  supported: boolean;
  cancelled: boolean;
  message: string;
}

export interface PdfExportOutcome extends PrintOutcome {
  filePath: string;
}

function rgb(r: number, g: number, b: number): common2D.Color {
  return { alpha: 255, red: r, green: g, blue: b };
}

const WHITE = rgb(255, 255, 255);
const BLACK = rgb(0, 0, 0);
const UTF8 = drawing.TextEncoding.TEXT_ENCODING_UTF8;

function rect(x: number, y: number, w: number, h: number): common2D.Rect {
  return { left: x, top: y, right: x + w, bottom: y + h };
}

function dashed(color: common2D.Color, width: number): drawing.Pen {
  const pen = new drawing.Pen();
  pen.setColor(color);
  pen.setStrokeWidth(width);
  pen.setPathEffect(drawing.PathEffect.createDashPathEffect([8, 6], 0));
  return pen;
}

function newMap(width: number, height: number): image.PixelMap {
  return image.createPixelMapSync({ size: { width: width, height: height },
    pixelFormat: image.PixelMapFormat.RGBA_8888, editable: true });
}

// 也将缩略图、抗锯齿边缘转为二值。透明的圆外区域保持透明。
function threshold(map: image.PixelMap, width: number, height: number): void {
  try {
    const buffer = new ArrayBuffer(width * height * 4);
    map.readPixelsToBufferSync(buffer);
    const bytes = new Uint8Array(buffer);
    for (let i = 0; i < bytes.length; i += 4) {
      if (bytes[i + 3] === 0) {
        continue;
      }
      const ink = bytes[i] * 299 + bytes[i + 1] * 587 + bytes[i + 2] * 114 < 150000 ? 0 : 255;
      bytes[i] = ink;
      bytes[i + 1] = ink;
      bytes[i + 2] = ink;
    }
    map.writeBufferToPixelsSync(buffer);
  } catch (err) {
    throw new Error('热敏图像转换失败：' + (err as BusinessError).message);
  }
}

class LabelPainter {
  canvas: drawing.Canvas;
  bw: boolean;
  ink: common2D.Color;
  paper: common2D.Color;

  constructor(map: image.PixelMap, mode: LabelColorMode) {
    this.canvas = new drawing.Canvas(map);
    this.bw = mode === 'thermal_bw';
    this.ink = this.bw ? BLACK : rgb(31, 27, 24);
    this.paper = this.bw ? WHITE : rgb(255, 253, 249);
  }

  fill(x: number, y: number, w: number, h: number, color: common2D.Color, radius: number = 0): void {
    const brush = new drawing.Brush();
    brush.setColor(color);
    brush.setAntiAlias(!this.bw);
    this.canvas.attachBrush(brush);
    this.canvas.drawRoundRect(new drawing.RoundRect(rect(x, y, w, h), radius, radius));
    this.canvas.detachBrush();
  }

  text(value: string, x: number, y: number, w: number, h: number, color: common2D.Color,
    bold: boolean = false): void {
    const clean = value.replace(/[\r\n\t]/g, ' ');
    if (w <= 0 || h <= 0 || clean.trim().length === 0) {
      return;
    }
    const font = new drawing.Font();
    font.enableEmbolden(bold);
    const available = w * 0.94;
    let size = h * 0.74;
    font.setSize(size);
    const measured = font.measureText(clean, UTF8);
    if (measured > available) {
      size *= Math.max(0.58, available / measured);
      font.setSize(size);
    }
    let line = clean;
    if (font.measureText(line, UTF8) > available) {
      let budget = Math.min(estimateTextUnits(clean), available / size);
      do {
        line = truncateByUnits(clean, budget);
        budget -= 0.55;
      } while (line.length > 0 && budget >= 0 && font.measureText(line, UTF8) > available);
    }
    if (line.length === 0) {
      return;
    }
    const brush = new drawing.Brush();
    brush.setColor(color);
    const blob = drawing.TextBlob.makeFromString(line, font, UTF8);
    this.canvas.attachBrush(brush);
    this.canvas.drawTextBlob(blob, x + (w - font.measureText(line, UTF8)) / 2, y + h / 2 + size * 0.34);
    this.canvas.detachBrush();
  }

  private async sticker(context: Context, path: string, x: number, y: number, side: number): Promise<void> {
    this.fill(x, y, side, side, this.ink, 5);
    this.fill(x + 2, y + 2, side - 4, side - 4, this.paper, 4);
    if (!path || path.startsWith('/') || path.includes('..')) {
      return;
    }
    try {
      const file = fileIo.openSync(context.filesDir + '/' + path, fileIo.OpenMode.READ_ONLY);
      try {
        const source = image.createImageSource(file.fd);
        try {
          const thumb = await source.createPixelMap({ desiredSize: { width: 256, height: 256 },
            desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
          try {
            this.canvas.drawImageRect(thumb, rect(x + 3, y + 3, side - 6, side - 6),
              new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR));
          } finally {
            await thumb.release();
          }
        } finally {
          await source.release();
        }
      } finally {
        fileIo.closeSync(file);
      }
    } catch {
      // 保留占位框，单张损坏不影响其他贴纸。
    }
  }

  async card(context: Context, target: LabelTargetData, template: LabelTemplateId,
    width: number, height: number, circle: boolean): Promise<void> {
    const med = template === 'medkit_cross';
    const big = template === 'big_code';
    const grid = template === 'visual_grid4';
    const colors = QrLabelService.hexToRgb(target.accentHex);
    const accent = this.bw ? BLACK : (med ? rgb(214, 69, 69) : rgb(colors[0], colors[1], colors[2]));
    const safe = circularSafeInsetRect(width);
    if (circle) {
      const path = new drawing.Path();
      path.addCircle(width / 2, height / 2, width / 2);
      this.canvas.clipPath(path);
    }
    this.fill(0, 0, width, height, this.paper);
    if (circle) {
      this.canvas.attachPen(dashed(accent, 3));
      this.canvas.drawCircle(width / 2, height / 2, width / 2 - 7);
      this.canvas.detachPen();
    }
    const x = circle ? safe.x : width * 0.045;
    const y = circle ? safe.y : height * 0.055;
    const w = width - 2 * x;
    const h = height - 2 * y;
    const wide = width > height;
    const tx = x;
    const tw = wide ? w * 0.48 : w;
    const th = wide ? h * 0.83 : h * (big ? 0.49 : 0.30);
    if (!circle || med) {
      const bar = circle ? 8 : height * 0.025;
      const top = circle ? y - 19 : 0;
      this.fill(0, top, width, bar, accent);
      if (med && this.bw) {
        this.fill(0, top + bar + 2, width, 2, BLACK);
      }
    }
    if (big) {
      this.text(target.badgeText, tx, y, tw, th * 0.72, accent, true);
      this.text(target.title, tx, y + th * 0.72, tw, th * 0.28, this.ink, true);
    } else {
      const badgeH = th * 0.34;
      const badgeW = tw * 0.72;
      if (med) {
        const cross = Math.min(tw * 0.19, badgeH);
        const left = tx + tw * 0.11 - cross / 2;
        const top = y + (badgeH - cross) / 2;
        this.fill(left + cross / 3, top, cross / 3, cross, accent);
        this.fill(left, top + cross / 3, cross, cross / 3, accent);
      }
      const bx = tx + tw * (med ? 0.25 : 0.14);
      this.fill(bx, y, badgeW, badgeH, accent, badgeH / 2);
      const light = !med && !this.bw && colors[0] * 3 + colors[1] * 6 + colors[2] > 1600;
      this.text(target.badgeText, bx + badgeW * 0.07, y, badgeW * 0.86, badgeH, light ? BLACK : WHITE, true);
      this.text(target.title, tx, y + th * 0.37, tw, th * 0.36, this.ink, true);
      this.text(target.subtitle, tx, y + th * 0.74, tw, th * 0.26, this.ink);
    }
    const footerH = big ? 0 : h * (wide ? 0.13 : 0.08);
    if (!big) {
      this.text(target.footerText, tx, y + h - footerH, tw, footerH, this.ink);
    }
    const regionX = wide ? x + w * 0.50 : x;
    const regionY = wide ? y : y + th;
    const regionW = wide ? w * 0.50 : w;
    const regionH = wide ? h : h - th - footerH;
    const side = Math.floor(Math.min(regionW * (grid && !wide ? 0.53 : 1),
      regionH * (grid && wide ? 0.55 : 1)) * (big ? 0.88 : 0.98));
    const qx = Math.round(regionX + (grid && !wide ? 0 : (regionW - side) / 2));
    const qy = Math.round(regionY + (grid && wide ? 0 : (regionH - side) / 2));
    const qr = await QrLabelService.generateQrForUri(target.uri, Math.max(240, side), this.bw);
    if (!qr) {
      throw new Error('二维码生成失败');
    }
    try {
      this.canvas.drawImageRect(qr, rect(qx, qy, side, side),
        new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_NEAREST));
    } finally {
      await qr.release();
    }
    if (grid) {
      const tile = Math.floor(Math.min(regionW * (wide ? 0.48 : 0.21), regionH * (wide ? 0.20 : 0.47)));
      const gx = wide ? regionX + regionW / 2 - tile - 2 : regionX + regionW - tile * 2 - 4;
      const gy = wide ? regionY + regionH - tile * 2 - 4 : regionY + regionH / 2 - tile - 2;
      for (let i = 0; i < 4; i++) {
        await this.sticker(context, target.stickerPaths[i] ?? '', gx + (i % 2) * (tile + 4),
          gy + Math.floor(i / 2) * (tile + 4), tile);
      }
    }
  }
}

async function copyToUri(path: string, uri: string): Promise<void> {
  try {
    const src = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    try {
      const dest = fileIo.openSync(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      try {
        const buffer = new ArrayBuffer(128 * 1024);
        let count = await fileIo.read(src.fd, buffer);
        while (count > 0) {
          let offset = 0;
          while (offset < count) {
            const chunk = offset === 0 ? buffer : buffer.slice(offset, count);
            const written = await fileIo.write(dest.fd, chunk, { length: count - offset });
            if (written <= 0) {
              throw new Error('文件写入失败');
            }
            offset += written;
          }
          count = await fileIo.read(src.fd, buffer);
        }
      } finally {
        fileIo.closeSync(dest);
      }
    } finally {
      fileIo.closeSync(src);
    }
  } catch (err) {
    throw new Error('文件复制失败：' + (err as BusinessError).message);
  }
}

function pdfResult(path: string, message: string, supported: boolean = true,
  cancelled: boolean = false): PdfExportOutcome {
  return { success: path.length > 0, supported: supported, cancelled: cancelled, filePath: path, message: message };
}

export class LabelRenderService {
  static cleanupTempFiles(cacheDir: string, prefixes: Array<string>): void {
    QrLabelService.cleanupTempFiles(cacheDir, prefixes);
  }

  // 成功时所有权移交调用方。失败时本方法释放未交付的位图。
  private static async makeCard(context: Context, target: LabelTargetData, template: LabelTemplateId,
    mode: LabelColorMode, width: number, height: number, circle: boolean): Promise<image.PixelMap> {
    const map = newMap(width, height);
    let ready = false;
    try {
      const painter = new LabelPainter(map, mode);
      await painter.card(context, target, template, width, height, circle);
      if (mode === 'thermal_bw') {
        threshold(map, width, height);
      }
      ready = true;
      return map;
    } finally {
      if (!ready) {
        await map.release();
      }
    }
  }

  static async renderLabel(context: Context, target: LabelTargetData,
    options: LabelRenderOptions): Promise<image.PixelMap | null> {
    try {
      const opts = normalizeLabelOptions(options);
      const spec = getLabelSizeSpec(opts.sizeId);
      return await LabelRenderService.makeCard(context, target, opts.templateId, opts.colorMode,
        spec.widthPx, spec.heightPx, spec.isCircular);
    } catch {
      return null;
    }
  }

  static async renderLabelToCache(context: Context, target: LabelTargetData,
    options: LabelRenderOptions): Promise<CachedLabel | null> {
    const map = await LabelRenderService.renderLabel(context, target, options);
    if (!map) {
      return null;
    }
    let ready = false;
    try {
      const uri = await QrLabelService.saveLabelToCache(context, map);
      const result: CachedLabel = { pixelMap: map, filePath: uri.substring('file://'.length), fileUri: uri };
      ready = true;
      return result;
    } catch {
      return null;
    } finally {
      if (!ready) {
        await map.release();
      }
    }
  }

  static async renderA4Sheets(context: Context, targets: Array<LabelTargetData>, preset: A4GridPresetId,
    templateId: LabelTemplateId, colorMode: LabelColorMode): Promise<A4SheetRenderResult> {
    const layout = computeA4GridLayout(preset, targets.length);
    const paths: Array<string> = [];
    LabelRenderService.cleanupTempFiles(context.cacheDir, ['a4_sheet_']);
    const base = context.cacheDir + '/a4_sheet_' + Date.now() + '_';
    for (let page = 0; page < layout.pageCount; page++) {
      const items = slicePageItems(targets, layout.perPage, page);
      const sheet = newMap(layout.pageWidth, layout.pageHeight);
      try {
        const painter = new LabelPainter(sheet, colorMode);
        painter.fill(0, 0, layout.pageWidth, layout.pageHeight, WHITE);
        for (let i = 0; i < items.length; i++) {
          const cell = layout.cells[i];
          const card = await LabelRenderService.makeCard(context, items[i], templateId, colorMode,
            cell.width, cell.height, false);
          try {
            painter.canvas.drawImage(card, cell.x, cell.y);
          } finally {
            await card.release();
          }
        }
        painter.canvas.attachPen(dashed(painter.bw ? BLACK : rgb(176, 166, 158), 2));
        for (const line of layout.cutLines) {
          painter.canvas.drawLine(line.x1, line.y1, line.x2, line.y2);
        }
        painter.canvas.detachPen();
        painter.text(`A4   ·   ${preset}   ·   ${page + 1} / ${layout.pageCount}`,
          0, layout.pageHeight - 58, layout.pageWidth, 36, painter.ink);
        const path = base + page + '.png';
        await QrLabelService.writePng(path, sheet);
        paths.push(path);
      } finally {
        await sheet.release();
      }
    }
    return { pagePaths: paths, pageCount: paths.length, layout: layout };
  }

  static isPdfSupported(): boolean {
    return canIUse('SystemCapability.OfficeService.PDFService.Core');
  }

  static async buildPdfFromPageImages(context: Context, pagePngPaths: Array<string>): Promise<PdfExportOutcome> {
    if (!LabelRenderService.isPdfSupported()) {
      return pdfResult('', '当前设备不支持 PDF 服务，请使用 PNG 导出', false);
    }
    if (pagePngPaths.length === 0) {
      return pdfResult('', '没有可导出的拼版');
    }
    try {
      LabelRenderService.cleanupTempFiles(context.cacheDir, ['a4_export_']);
      const path = context.cacheDir + '/a4_export_' + Date.now() + '.pdf';
      const doc = new pdfService.PdfDocument();
      try {
        if (!doc.createDocument(A4_WIDTH_PT, A4_HEIGHT_PT)) {
          return pdfResult('', '无法创建 PDF');
        }
        for (let i = 0; i < pagePngPaths.length; i++) {
          const page = i === 0 ? doc.getPage(0) : doc.insertBlankPage(i, A4_WIDTH_PT, A4_HEIGHT_PT);
          try {
            page.addImageObject(pagePngPaths[i], 0, 0, A4_WIDTH_PT, A4_HEIGHT_PT);
          } finally {
            page.release();
          }
        }
        return doc.saveDocument(path) ? pdfResult(path, 'PDF 已生成') : pdfResult('', 'PDF 保存失败');
      } finally {
        doc.releaseDocument();
      }
    } catch {
      return pdfResult('', 'PDF 生成失败，请检查拼版文件及可用空间');
    }
  }

  static async exportPdfWithPicker(context: Context, pdfPath: string, suggestedName: string): Promise<PdfExportOutcome> {
    try {
      const dialog = new picker.DocumentViewPicker(context);
      const uris = await dialog.save({ newFileNames: [suggestedName] });
      if (!uris.length) {
        return pdfResult('', '已取消导出', true, true);
      }
      await copyToUri(pdfPath, uris[0]);
      return pdfResult(uris[0], 'PDF 已导出');
    } catch {
      return pdfResult('', 'PDF 导出失败，请检查保存位置');
    }
  }

  static async saveFileToAlbum(context: Context, imageFilePath: string): Promise<string> {
    try {
      const uri = await QrLabelService.createAlbumPng(context);
      await copyToUri(imageFilePath, uri);
      return uri;
    } catch (err) {
      return 'ERR:' + (err as BusinessError).message;
    }
  }

  static isPrintSupported(): boolean {
    return canIUse('SystemCapability.Print.PrintFramework');
  }

  static async printFiles(context: Context, filePaths: Array<string>): Promise<PrintOutcome> {
    if (!LabelRenderService.isPrintSupported()) {
      return { success: false, supported: false, cancelled: false, message: '当前设备不支持系统打印，请导出文件' };
    }
    if (!filePaths.length) {
      return { success: false, supported: true, cancelled: false, message: '没有可打印的文件' };
    }
    try {
      const uris = filePaths.map((path: string): string => fileUri.getUriFromPath(path));
      await print.print(uris, context);
      return { success: true, supported: true, cancelled: false, message: '已调起系统打印' };
    } catch (err) {
      const code = (err as BusinessError).code;
      return { success: false, supported: true, cancelled: false,
        message: code === 201 ? '没有打印权限，请导出文件' : '系统打印服务不可用，请检查打印机或导出文件' };
    }
  }
}
