import { describe, it, expect } from '@ohos/hypium';
import { A4_GRID_PRESETS, LABEL_SIZE_SPECS, LABEL_TEMPLATES, defaultLabelOptions, normalizeLabelOptions,
  computeA4GridLayout, slicePageItems, circularSafeInsetRect, estimateTextUnits, truncateByUnits, CutLine,
  LabelSizeSpec, clampQrSize, clampQrMargin } from '../main/ets/common/LabelLayoutRules';

export default function labelLayoutRulesTest() {
  describe('LabelLayoutRules', () => {
    it('clampQrSizeBounds', 0, () => {
      expect(clampQrSize(128)).assertEqual(200);
      expect(clampQrSize(200)).assertEqual(200);
      expect(clampQrSize(240.5)).assertEqual(241);
      expect(clampQrSize(4096)).assertEqual(4096);
      expect(clampQrSize(5000)).assertEqual(4096);
      expect(clampQrSize(Number.NaN)).assertEqual(480);
      expect(clampQrSize(Number.POSITIVE_INFINITY)).assertEqual(480);
    });
    it('clampQrMarginBounds', 0, () => {
      expect(clampQrMargin(0, false)).assertEqual(1);
      expect(clampQrMargin(2, true)).assertEqual(3);
      expect(clampQrMargin(4.5, true)).assertEqual(5);
      expect(clampQrMargin(10, false)).assertEqual(10);
      expect(clampQrMargin(11, true)).assertEqual(10);
      expect(clampQrMargin(Number.NaN, false)).assertEqual(2);
      expect(clampQrMargin(Number.NEGATIVE_INFINITY, true)).assertEqual(3);
    });
    it('catalogAndDefaults', 0, () => {
      expect(LABEL_SIZE_SPECS.map((s: LabelSizeSpec): string => s.widthPx + 'x' + s.heightPx).join(','))
        .assertEqual('720x960,480x360,600x360,480x720,360x360');
      expect(LABEL_TEMPLATES.length).assertEqual(4);
      expect(defaultLabelOptions().colorMode).assertEqual('color');
      expect(normalizeLabelOptions({ sizeId: 'invalid', templateId: 'bad' }).templateId).assertEqual('classic');
      expect(normalizeLabelOptions({ sizeId: 'thermal_round_30' }).colorMode).assertEqual('thermal_bw');
    });
    it('boundsAndCutEdges', 0, () => {
      for (const p of A4_GRID_PRESETS) {
        const n = p.cols * p.rows;
        const g = computeA4GridLayout(p.id, n + 1);
        expect(g.pageCount).assertEqual(2);
        expect(computeA4GridLayout(p, -1).pageCount).assertEqual(0);
        expect(computeA4GridLayout(p, 0).pageCount).assertEqual(0);
        expect(g.cells.length).assertEqual(n);
        expect(g.cutLines.length).assertEqual(2 * (p.cols + p.rows));
        for (let i = 0; i < n; i++) {
          const a = g.cells[i];
          expect(a.x >= g.marginX && a.y >= g.marginY && a.x + a.width <= g.pageWidth - g.marginX &&
            a.y + a.height <= g.pageHeight - g.marginY).assertTrue();
          for (let j = 0; j < i; j++) {
            const b = g.cells[j];
            expect(b.x + b.width <= a.x || b.y + b.height <= a.y).assertTrue();
          }
          for (const x of [a.x, a.x + a.width]) {
            expect(g.cutLines.some((l: CutLine): boolean => l.x1 === x && l.x2 === x &&
              l.y1 <= a.y && l.y2 >= a.y + a.height)).assertTrue();
          }
          for (const y of [a.y, a.y + a.height]) {
            expect(g.cutLines.some((l: CutLine): boolean => l.y1 === y && l.y2 === y &&
              l.x1 <= a.x && l.x2 >= a.x + a.width)).assertTrue();
          }
        }
      }
    });
    it('paginationAndText', 0, () => {
      expect(slicePageItems([1, 2, 3], 2, 1).join(',')).assertEqual('3');
      expect(slicePageItems([1], 1, -1).length).assertEqual(0);
      expect(estimateTextUnits('A箱😀')).assertEqual(2.55);
      expect(truncateByUnits('AB箱箱', 2.1)).assertEqual('AB…');
      expect(truncateByUnits('AB', 1.1)).assertEqual('AB');
      const r = circularSafeInsetRect(360);
      expect(r.width * Math.SQRT2 <= 360 && r.x * 2 + r.width === 360 && r.x === r.y).assertTrue();
    });
  });
}
