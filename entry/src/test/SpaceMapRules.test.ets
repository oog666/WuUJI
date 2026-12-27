import { describe, it, expect } from '@ohos/hypium';
import { StickerPoint } from '../main/ets/common/StickerStyleRules';
import { computeImageFitRect, mapNormalizedToScreen, screenToMapNormalized, hasValidPin,
  resolvePinOffsets, clampZoom, transformFit } from '../main/ets/common/SpaceMapRules';

export default function spaceMapRulesTest() {
  describe('SpaceMapRules', () => {
    it('letterboxAndEdges', 0, () => {
      const wide = computeImageFitRect(300, 300, 800, 400);
      const tall = computeImageFitRect(300, 300, 400, 800);
      expect(wide.y).assertEqual(75);
      expect(tall.x).assertEqual(75);
      expect(screenToMapNormalized(0, 75, wide).inside).assertTrue();
      expect(screenToMapNormalized(225, 300, tall).inside).assertTrue();
      expect(screenToMapNormalized(74, 100, tall).inside).assertFalse();
      expect(screenToMapNormalized(0, 74, wide).inside).assertFalse();
      expect(screenToMapNormalized(0, 0, computeImageFitRect(0, 0, 0, 0)).inside).assertFalse();
      const p = screenToMapNormalized(-1, 500, tall);
      expect(p.x).assertEqual(0);
      expect(p.y).assertEqual(1);
    });
    it('panAndZoomRoundTrip', 0, () => {
      const fit = transformFit(computeImageFitRect(400, 300, 800, 400), 2, 40, -20);
      const display = mapNormalizedToScreen(0.25, 0.75, fit);
      expect(display.x).assertEqual(40);
      expect(display.y).assertEqual(230);
      const pin = screenToMapNormalized(display.x, display.y, fit);
      expect(pin.inside).assertTrue();
      expect(pin.x).assertEqual(0.25);
      expect(pin.y).assertEqual(0.75);
    });
    it('pinsAndZoomLimits', 0, () => {
      expect(hasValidPin(0, 1) && hasValidPin(1, 0)).assertTrue();
      expect(hasValidPin(-1, -1) || hasValidPin(NaN, 0) || hasValidPin(0, 1.1) || hasValidPin()).assertFalse();
      expect(clampZoom(-5)).assertEqual(1);
      expect(clampZoom(NaN)).assertEqual(1);
      expect(clampZoom(2.25)).assertEqual(2.25);
      expect(clampZoom(9)).assertEqual(3);
    });
    it('displayOffsetsOnly', 0, () => {
      const pins: StickerPoint[] = [{ x: 50, y: 20 }, { x: 50, y: 20 }, { x: 52, y: 21 }, { x: 300, y: 400 }];
      const before = JSON.stringify(pins);
      const result = resolvePinOffsets(pins, 30);
      expect(JSON.stringify(pins)).assertEqual(before);
      expect(result[3].x).assertEqual(300);
      for (let i = 1; i < result.length; i++) {
        for (let j = 0; j < i; j++) {
          expect(Math.hypot(result[i].x - result[j].x, result[i].y - result[j].y) >= 30).assertTrue();
        }
      }
    });
  });
}
