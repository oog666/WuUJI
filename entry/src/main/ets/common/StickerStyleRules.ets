export type StickerTemplateId = 'classic_white' | 'cream_outline' | 'stamp' | 'kraft_torn' |
  'dashed_cut' | 'polaroid' | 'washi_tape';

export interface StickerTemplate {
  id: StickerTemplateId;
  label: string;
  color: string;
}

export const STICKER_TEMPLATES: StickerTemplate[] = [
  { id: 'classic_white', label: '经典白边', color: '#FFFFFF' },
  { id: 'cream_outline', label: '奶油暖边', color: '#FAF3E6' },
  { id: 'stamp', label: '邮票锯齿边', color: '#EAF2F7' },
  { id: 'kraft_torn', label: '牛皮纸撕边', color: '#D6B282' },
  { id: 'dashed_cut', label: '虚线剪贴', color: '#FAF3E6' },
  { id: 'polaroid', label: '拍立得相纸', color: '#FFFFFF' },
  { id: 'washi_tape', label: '和纸胶带', color: '#E0EBD3' }
];

export const STICKER_COLORS: string[] = ['#FFFFFF', '#FAF3E6', '#D6B282', '#E0EBD3', '#EAF2F7',
  '#F7D4DE', '#E99C6F', '#BBAFA4'];

export interface StickerPoint {
  x: number;
  y: number;
}

export interface StickerCropRect extends StickerPoint {
  w: number;
  h: number;
}

export interface StickerStyleConfig {
  templateId: StickerTemplateId;
  borderWidth: number;
  borderColor: string;
  angleDeg: number;
  cropRect: StickerCropRect;
  seed: number;
}

export function defaultStickerStyle(): StickerStyleConfig {
  return { templateId: 'classic_white', borderWidth: 12, borderColor: STICKER_COLORS[0], angleDeg: 0,
    cropRect: { x: 0, y: 0, w: 1, h: 1 }, seed: 1 };
}

function clamp(n: number, min: number, max: number, fallback: number): number {
  return Number.isFinite(n) ? Math.max(min, Math.min(max, n)) : fallback;
}

export function normalizeCropRect(rect?: StickerCropRect): StickerCropRect {
  const w = clamp(rect?.w ?? 1, 0.2, 1, 1);
  const h = clamp(rect?.h ?? 1, 0.2, 1, 1);
  return { x: clamp(rect?.x ?? 0, 0, 1 - w, 0), y: clamp(rect?.y ?? 0, 0, 1 - h, 0), w: w, h: h };
}

export function normalizeStickerStyle(raw?: StickerStyleConfig | null): StickerStyleConfig {
  if (!raw) return defaultStickerStyle();
  const template = STICKER_TEMPLATES.find((t: StickerTemplate) => t.id === raw.templateId) ?? STICKER_TEMPLATES[0];
  return {
    templateId: template.id, borderWidth: Math.round(clamp(raw.borderWidth, 0, 24, 12)),
    borderColor: typeof raw.borderColor === 'string' && /^#[a-fA-F0-9]{6}$/.test(raw.borderColor) ?
      raw.borderColor.toUpperCase() : template.color,
    angleDeg: clamp(raw.angleDeg, -12, 12, 0), cropRect: normalizeCropRect(raw.cropRect),
    seed: Math.floor(clamp(raw.seed, 1, 2147483646, 1))
  };
}

export function encodeStickerStyle(style: StickerStyleConfig): string {
  return JSON.stringify(normalizeStickerStyle(style));
}

export function decodeStickerStyle(json: string = ''): StickerStyleConfig {
  try {
    return normalizeStickerStyle(JSON.parse(json) as StickerStyleConfig);
  } catch {
    return defaultStickerStyle();
  }
}

export function fitRect(width: number, height: number, imageWidth: number, imageHeight: number): StickerCropRect {
  const scale = Math.min(width / Math.max(1, imageWidth), height / Math.max(1, imageHeight));
  const w = imageWidth * scale;
  const h = imageHeight * scale;
  return { x: (width - w) / 2, y: (height - h) / 2, w: w, h: h };
}

export function toDisplay(point: StickerPoint, fit: StickerCropRect): StickerPoint {
  return { x: fit.x + point.x * fit.w, y: fit.y + point.y * fit.h };
}

export function toSource(point: StickerPoint, fit: StickerCropRect): StickerPoint {
  return { x: clamp((point.x - fit.x) / fit.w, 0, 1, 0), y: clamp((point.y - fit.y) / fit.h, 0, 1, 0) };
}

export function computeRotatedSafeScale(angleDeg: number): number {
  const r = clamp(angleDeg, -12, 12, 0) * Math.PI / 180;
  return 1 / (Math.abs(Math.cos(r)) + Math.abs(Math.sin(r)));
}

// Walk clockwise. Stamp centres sit halfway between corners, torn edges retain all four corners.
function perimeter(b: StickerCropRect, step: number, seed: number, jitter: number, stamp: boolean): StickerPoint[] {
  const points: StickerPoint[] = [];
  let state = Math.floor(clamp(seed, 1, 2147483646, 1));
  for (let side = 0; side < 4; side++) {
    const length = side % 2 === 0 ? b.w : b.h;
    const count = Math.max(1, Math.min(512, Math.round(length / Math.max(1, step))));
    for (let i = 0; i < count; i++) {
      state = state * 48271 % 2147483647;
      const offset = (i + (stamp ? 0.5 : 0)) * length / count;
      const noise = i === 0 ? 0 : (state / 2147483647 * 2 - 1) * jitter;
      if (side === 0) points.push({ x: b.x + offset, y: b.y + noise });
      if (side === 1) points.push({ x: b.x + b.w - noise, y: b.y + offset });
      if (side === 2) points.push({ x: b.x + b.w - offset, y: b.y + b.h - noise });
      if (side === 3) points.push({ x: b.x + noise, y: b.y + b.h - offset });
    }
  }
  return points;
}

export function tornPolygonPoints(bounds: StickerCropRect, seed: number, jitter: number = 5): StickerPoint[] {
  return perimeter(bounds, 7, seed, jitter, false);
}

export function stampNotchPoints(bounds: StickerCropRect, spacing: number = 22): StickerPoint[] {
  return perimeter(bounds, spacing, 1, 0, true);
}
