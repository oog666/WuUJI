import { drawing, common2D } from '@kit.ArkGraphics2D';
import { image } from '@kit.ImageKit';
import { StickerStyleConfig, StickerCropRect, computeRotatedSafeScale, fitRect,
  tornPolygonPoints, stampNotchPoints } from '../common/StickerStyleRules';

function ink(hex: string, alpha: number = 255): common2D.Color {
  return { alpha: alpha, red: parseInt(hex.slice(1, 3), 16),
    green: parseInt(hex.slice(3, 5), 16), blue: parseInt(hex.slice(5), 16) };
}

function rect(b: StickerCropRect, dx: number = 0, dy: number = 0): common2D.Rect {
  return { left: b.x + dx, top: b.y + dy, right: b.x + dx + b.w, bottom: b.y + dy + b.h };
}

// All coordinates and paper pigments belong to the exported artwork, independent of the UI theme.
export class StickerRenderer {
  private canvas: drawing.Canvas;
  private sampling = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR);
  private style: StickerStyleConfig;

  constructor(output: image.PixelMap, style: StickerStyleConfig) {
    this.canvas = new drawing.Canvas(output);
    this.style = style;
  }

  draw(photo: image.PixelMap, src: common2D.Rect, transparent: boolean): void {
    const c = this.canvas;
    const s = this.style;
    const scale = computeRotatedSafeScale(s.angleDeg);
    c.save();
    try {
      c.translate(256, 256);
      c.rotate(s.angleDeg, 0, 0);
      c.scale(scale, scale);
      c.translate(-256, -256);
      const outline = s.templateId === 'classic_white' || s.templateId === 'cream_outline';
      if (outline && transparent) {
        this.outline(photo, src);
      } else {
        this.paper(photo, src, outline);
      }
    } finally {
      c.restore();
    }
  }

  private brush(color: common2D.Color, blur: number = 0): drawing.Brush {
    const brush = new drawing.Brush();
    brush.setAntiAlias(true);
    brush.setColor(color);
    if (blur > 0) brush.setMaskFilter(drawing.MaskFilter.createBlurMaskFilter(drawing.BlurType.NORMAL, blur));
    return brush;
  }

  private outline(photo: image.PixelMap, src: common2D.Rect): void {
    const c = this.canvas;
    const s = this.style;
    const b = fitRect(422, 422, src.right - src.left, src.bottom - src.top);
    b.x += 45;
    b.y += 45;
    const shadowColor = ink(s.templateId === 'cream_outline' ? '#83502E' : '#382D26', 86);
    const shadow = this.brush(shadowColor, 10);
    shadow.setColorFilter(drawing.ColorFilter.createBlendModeColorFilter(shadowColor, drawing.BlendMode.SRC_IN));
    c.attachBrush(shadow);
    c.drawImageRectWithSrc(photo, src, rect(b, 2, s.borderWidth + 6), this.sampling);
    c.detachBrush();
    const color = ink(s.borderColor);
    const edge = this.brush(color);
    edge.setColorFilter(drawing.ColorFilter.createBlendModeColorFilter(color, drawing.BlendMode.SRC_IN));
    c.attachBrush(edge);
    for (let radius = s.borderWidth; radius > 0; radius -= 5) {
      const count = Math.max(10, Math.ceil(radius * 1.8));
      for (let i = 0; i < count; i++) {
        const a = i * 2 * Math.PI / count;
        c.drawImageRectWithSrc(photo, src, rect(b, radius * Math.cos(a), radius * Math.sin(a)), this.sampling);
      }
    }
    c.detachBrush();
    c.drawImageRectWithSrc(photo, src, rect(b), this.sampling);
  }

  private paper(photo: image.PixelMap, src: common2D.Rect, outline: boolean): void {
    const c = this.canvas;
    const s = this.style;
    const id = s.templateId;
    const pad = s.borderWidth + (outline ? 0 : (id === 'dashed_cut' ? 17 : 12));
    const foot = id === 'polaroid' ? 60 : 0;
    const b: StickerCropRect = { x: 44, y: 44, w: 424, h: 424 };
    const target = fitRect(b.w - pad * 2, b.h - pad * 2 - foot, src.right - src.left, src.bottom - src.top);
    target.x += b.x + pad;
    target.y += b.y + pad;
    if (outline) {
      b.x = target.x - pad;
      b.y = target.y - pad;
      b.w = target.w + pad * 2;
      b.h = target.h + pad * 2;
    }
    const path = new drawing.Path();
    if (id === 'kraft_torn') {
      const points = tornPolygonPoints(b, s.seed);
      path.moveTo(points[0].x, points[0].y);
      for (let i = 1; i < points.length; i++) path.lineTo(points[i].x, points[i].y);
      path.close();
    } else {
      const radius = outline || id === 'washi_tape' ? 24 : 5;
      path.addRoundRect(new drawing.RoundRect(rect(b), radius, radius));
    }
    if (id === 'stamp') {
      const holes = new drawing.Path();
      for (const p of stampNotchPoints(b)) holes.addCircle(p.x, p.y, 6);
      c.clipPath(holes, drawing.ClipOp.DIFFERENCE, true);
    }
    c.save();
    c.translate(2, 7);
    c.attachBrush(this.brush(ink('#5D3B25', 76), 8));
    c.drawPath(path);
    c.detachBrush();
    c.restore();
    c.attachBrush(this.brush(ink(s.borderColor)));
    c.drawPath(path);
    c.detachBrush();
    if (id === 'kraft_torn') {
      c.save();
      c.clipPath(path, drawing.ClipOp.INTERSECT, true);
      this.fibres(b);
      c.restore();
    }
    if (id === 'dashed_cut') {
      const pen = new drawing.Pen();
      pen.setAntiAlias(true);
      pen.setColor(ink('#825A43', 210));
      pen.setStrokeWidth(2.5);
      pen.setPathEffect(drawing.PathEffect.createDashPathEffect([10, 7], 0));
      c.attachPen(pen);
      c.drawRoundRect(new drawing.RoundRect({ left: 53, top: 53, right: 459, bottom: 459 }, 10, 10));
      c.detachPen();
    }
    c.save();
    const r = outline ? Math.max(3, 24 - pad) : 5;
    c.clipRoundRect(new drawing.RoundRect(rect(target), r, r), drawing.ClipOp.INTERSECT, true);
    c.drawImageRectWithSrc(photo, src, rect(target), this.sampling);
    c.restore();
    if (id === 'polaroid' || id === 'washi_tape') this.tape(id === 'polaroid');
  }

  private fibres(b: StickerCropRect): void {
    const c = this.canvas;
    let state = this.style.seed;
    const pen = new drawing.Pen();
    pen.setStrokeWidth(1);
    pen.setColor(ink('#714117', 50));
    c.attachPen(pen);
    for (let i = 0; i < 780; i++) {
      state = state * 48271 % 2147483647;
      const x = b.x + 6 + state % 407;
      state = state * 48271 % 2147483647;
      const y = b.y + 6 + state % 410;
      c.drawLine(x, y, x + 2 + state % 4, y + state % 3 - 1);
    }
    c.detachPen();
  }

  private tape(bottom: boolean): void {
    const c = this.canvas;
    c.save();
    c.translate(256, bottom ? 432 : 49);
    c.rotate(bottom ? 3 : -7, 0, 0);
    c.attachBrush(this.brush(ink(bottom ? '#ED9753' : '#D3AC78', 174)));
    c.drawRect({ left: -92, top: -18, right: 92, bottom: 18 });
    c.detachBrush();
    c.attachBrush(this.brush(ink('#FFF7DD', 154)));
    for (let x = -80; x <= 80; x += 20) c.drawCircle(x, 0, 3);
    c.detachBrush();
    c.restore();
  }
}
