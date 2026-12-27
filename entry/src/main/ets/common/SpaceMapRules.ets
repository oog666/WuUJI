import { StickerCropRect, StickerPoint, fitRect, toDisplay, toSource } from './StickerStyleRules';

export interface MapHit extends StickerPoint {
  inside: boolean;
}

export function hasValidPin(x?: number, y?: number): boolean {
  return x !== undefined && y !== undefined && Number.isFinite(x) && Number.isFinite(y) &&
    x >= 0 && x <= 1 && y >= 0 && y <= 1;
}

export function clampZoom(z: number): number {
  return Number.isFinite(z) ? Math.max(1, Math.min(3, z)) : 1;
}

export function computeImageFitRect(boxW: number, boxH: number, imgW: number, imgH: number): StickerCropRect {
  if (![boxW, boxH, imgW, imgH].every((v: number) => Number.isFinite(v) && v > 0)) {
    return { x: 0, y: 0, w: 0, h: 0 };
  }
  return fitRect(boxW, boxH, imgW, imgH);
}

export function transformFit(fit: StickerCropRect, zoom: number, dx: number, dy: number): StickerCropRect {
  const z = clampZoom(zoom);
  return { x: fit.x + fit.w * (1 - z) / 2 + dx, y: fit.y + fit.h * (1 - z) / 2 + dy,
    w: fit.w * z, h: fit.h * z };
}

export function screenToMapNormalized(px: number, py: number, fit: StickerCropRect): MapHit {
  const p = toSource({ x: px, y: py }, fit);
  return { x: p.x, y: p.y, inside: fit.w > 0 && fit.h > 0 && px >= fit.x && px <= fit.x + fit.w &&
    py >= fit.y && py <= fit.y + fit.h };
}

export function mapNormalizedToScreen(nx: number, ny: number, fit: StickerCropRect): StickerPoint {
  return toDisplay({ x: nx, y: ny }, fit);
}

// Screen-space positions only. Stored coordinates never inherit these displacements.
export function resolvePinOffsets(pins: StickerPoint[], minDistancePx: number): StickerPoint[] {
  const result: StickerPoint[] = [];
  const d = Math.max(0, minDistancePx);
  for (const pin of pins) {
    let x = pin.x;
    let y = pin.y;
    for (let n = 1; n <= result.length * 12; n++) {
      if (!result.some((p: StickerPoint) => Math.hypot(p.x - x, p.y - y) < d)) break;
      const radius = Math.ceil(n / 6) * (d + 1);
      const angle = (n - 1) * Math.PI / 3;
      x = pin.x + radius * Math.cos(angle);
      y = pin.y + radius * Math.sin(angle);
    }
    result.push({ x: x, y: y });
  }
  return result;
}
