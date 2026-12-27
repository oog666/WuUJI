import { describe, it, expect } from '@ohos/hypium';
import { STICKER_TEMPLATES, STICKER_COLORS, StickerTemplate, defaultStickerStyle, normalizeStickerStyle,
  encodeStickerStyle, decodeStickerStyle, normalizeCropRect, tornPolygonPoints, stampNotchPoints,
  computeRotatedSafeScale, fitRect, toSource, toDisplay, StickerCropRect } from '../main/ets/common/StickerStyleRules';

export default function stickerStyleRulesTest() {
  describe('StickerStyleRules', () => {
    it('templates', 0, () => {
      const ids = STICKER_TEMPLATES.map((t: StickerTemplate) => t.id);
      expect(new Set<string>(ids).size).assertEqual(7);
      expect(ids.join(',')).assertEqual('classic_white,cream_outline,stamp,kraft_torn,dashed_cut,polaroid,washi_tape');
      for (const color of STICKER_COLORS) expect(/^#[0-9A-F]{6}$/.test(color)).assertTrue();
    });
    it('defaultsAndInvalidJson', 0, () => {
      const style = defaultStickerStyle();
      expect(style.templateId).assertEqual('classic_white');
      expect(style.angleDeg).assertEqual(0);
      expect(style.borderWidth).assertEqual(12);
      expect(style.borderColor).assertEqual('#FFFFFF');
      expect(style.cropRect.w + style.cropRect.h).assertEqual(2);
      for (const json of ['', '{', 'null', '{}', '[]', '{"templateId":"bad","borderColor":"#abc"}']) {
        expect(encodeStickerStyle(decodeStickerStyle(json))).assertEqual(JSON.stringify(style));
      }
    });
    it('roundTrip', 0, () => {
      const style = defaultStickerStyle();
      style.seed = 987;
      style.cropRect = { x: 0.1, y: 0.2, w: 0.6, h: 0.4 };
      style.angleDeg = -9;
      for (const template of STICKER_TEMPLATES) {
        style.templateId = template.id;
        style.borderColor = template.color;
        expect(JSON.stringify(decodeStickerStyle(encodeStickerStyle(style)))).assertEqual(JSON.stringify(style));
      }
    });
    it('clampsAndColor', 0, () => {
      const s = defaultStickerStyle();
      s.borderWidth = 29;
      s.angleDeg = -40;
      s.borderColor = '#abcdef';
      s.seed = -1;
      const a = normalizeStickerStyle(s);
      expect(a.borderWidth).assertEqual(24);
      expect(a.angleDeg).assertEqual(-12);
      expect(a.seed).assertEqual(1);
      expect(a.borderColor).assertEqual('#ABCDEF');
      s.borderWidth = -1;
      s.angleDeg = 13;
      s.borderColor = '#00BB00FF';
      expect(normalizeStickerStyle(s).borderWidth).assertEqual(0);
      expect(normalizeStickerStyle(s).angleDeg).assertEqual(12);
      expect(normalizeStickerStyle(s).borderColor).assertEqual('#FFFFFF');
      s.borderWidth = 10.7;
      expect(normalizeStickerStyle(s).borderWidth).assertEqual(11);
    });
    it('cropLimits', 0, () => {
      const b = normalizeCropRect({ x: 1.2, y: -4, w: -1, h: 4 });
      expect(b.x).assertEqual(0.8);
      expect(b.y).assertEqual(0);
      expect(b.w).assertEqual(0.2);
      expect(b.h).assertEqual(1);
      const c = normalizeCropRect({ x: 0.8, y: 0.95, w: 0.66, h: 0 });
      expect(c.x + c.w <= 1 && c.y + c.h <= 1 && c.h >= 0.2).assertTrue();
    });
    it('paperGeometry', 0, () => {
      const b: StickerCropRect = { x: 11, y: 22, w: 120, h: 80 };
      const first = JSON.stringify(tornPolygonPoints(b, 42, 4));
      expect(first).assertEqual(JSON.stringify(tornPolygonPoints(b, 42, 4)));
      expect(first !== JSON.stringify(tornPolygonPoints(b, 43, 4))).assertTrue();
      const points = stampNotchPoints(b, 20);
      expect(points.length).assertEqual(20);
      for (const p of points) {
        expect(p.x >= 11 && p.x <= 131 && p.y >= 22 && p.y <= 102).assertTrue();
        expect(p.x === 11 || p.x === 131 || p.y === 22 || p.y === 102).assertTrue();
      }
    });
    it('safeRotation', 0, () => {
      expect(computeRotatedSafeScale(0)).assertEqual(1);
      for (let a = 1; a <= 12; a++) {
        const s = computeRotatedSafeScale(a);
        expect(s).assertEqual(computeRotatedSafeScale(-a));
        const r = a * Math.PI / 180;
        expect(s > 0 && s < 1 && s * (Math.cos(r) + Math.sin(r)) <= 1.000001).assertTrue();
      }
    });
    it('letterboxMapping', 0, () => {
      const wide = fitRect(300, 300, 800, 400);
      expect(wide.y).assertEqual(75);
      const tall = fitRect(300, 300, 400, 800);
      expect(tall.x).assertEqual(75);
      for (const fit of [wide, tall]) {
        const p = toSource(toDisplay({ x: 0.25, y: 0.75 }, fit), fit);
        expect(p.x).assertEqual(0.25);
        expect(p.y).assertEqual(0.75);
        expect(toSource({ x: -50, y: 500 }, fit).y).assertEqual(1);
      }
    });
  });
}
