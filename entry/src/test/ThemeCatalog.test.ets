import { describe, it, expect } from '@ohos/hypium';
import { AppColors } from '../main/ets/common/Constants';
import { FeatureGate, FeatureKeys } from '../main/ets/common/FeatureGate';
import { allThemes, normalizeColorMode, normalizeThemeId, resolveIsDark, getPalette,
  relativeLuminance, contrastRatio } from '../main/ets/common/ThemeCatalog';

export default function themeCatalogTest() {
  describe('ThemeCatalog', () => {
    it('defaultsAndSwitch', 0, () => {
      expect(AppColors.PAGE_BG).assertEqual('#FAF7F2');
      expect(AppColors.CARD_BG).assertEqual('#FFFFFF');
      expect(AppColors.CARD_STROKE).assertEqual('#ECE6DC');
      expect(AppColors.PRIMARY).assertEqual('#D97742');
      expect(AppColors.PRIMARY_DEEP).assertEqual('#BC6030');
      expect(AppColors.PRIMARY_SOFT).assertEqual('#FDEEE4');
      expect(AppColors.GREEN).assertEqual('#3F8E67');
      expect(AppColors.GREEN_SOFT).assertEqual('#E8F5EE');
      expect(AppColors.AMBER).assertEqual('#D98A1C');
      expect(AppColors.AMBER_SOFT).assertEqual('#FEF4E3');
      expect(AppColors.BRICK).assertEqual('#D64545');
      expect(AppColors.BRICK_SOFT).assertEqual('#FDECEC');
      expect(AppColors.TEXT_MAIN).assertEqual('#26211D');
      expect(AppColors.TEXT_SUB).assertEqual('#7A7067');
      expect(AppColors.TEXT_AUX).assertEqual('#A9A096');
      expect(AppColors.GRID_DOT).assertEqual('#E7DFD3');
      const initial = getPalette('warm_cream', false);
      AppColors.applyPalette(getPalette('matcha', true));
      const changed = AppColors.PRIMARY;
      AppColors.applyPalette(initial);
      expect(changed).assertEqual(getPalette('matcha', true).PRIMARY);
      expect(AppColors.PAGE_BG).assertEqual(initial.PAGE_BG);
      expect(AppColors.CARD_BG).assertEqual(initial.CARD_BG);
      expect(AppColors.CARD_STROKE).assertEqual(initial.CARD_STROKE);
      expect(AppColors.PRIMARY).assertEqual(initial.PRIMARY);
      expect(AppColors.PRIMARY_DEEP).assertEqual(initial.PRIMARY_DEEP);
      expect(AppColors.PRIMARY_SOFT).assertEqual(initial.PRIMARY_SOFT);
      expect(AppColors.GREEN).assertEqual(initial.GREEN);
      expect(AppColors.GREEN_SOFT).assertEqual(initial.GREEN_SOFT);
      expect(AppColors.AMBER).assertEqual(initial.AMBER);
      expect(AppColors.AMBER_SOFT).assertEqual(initial.AMBER_SOFT);
      expect(AppColors.BRICK).assertEqual(initial.BRICK);
      expect(AppColors.BRICK_SOFT).assertEqual(initial.BRICK_SOFT);
      expect(AppColors.TEXT_MAIN).assertEqual(initial.TEXT_MAIN);
      expect(AppColors.TEXT_SUB).assertEqual(initial.TEXT_SUB);
      expect(AppColors.TEXT_AUX).assertEqual(initial.TEXT_AUX);
      expect(AppColors.GRID_DOT).assertEqual(initial.GRID_DOT);
      expect(AppColors.INPUT_BG).assertEqual(initial.INPUT_BG);
      expect(AppColors.CHIP_BG).assertEqual(initial.CHIP_BG);
      expect(AppColors.SURFACE_SOFT).assertEqual(initial.SURFACE_SOFT);
      expect(AppColors.SURFACE_TRAY).assertEqual(initial.SURFACE_TRAY);
      expect(AppColors.SURFACE_ELEVATED).assertEqual(initial.SURFACE_ELEVATED);
      expect(AppColors.DIVIDER).assertEqual(initial.DIVIDER);
      expect(AppColors.NAME_TAPE_BG).assertEqual(initial.NAME_TAPE_BG);
      expect(AppColors.SCRIM).assertEqual(initial.SCRIM);
      expect(AppColors.SHADOW_COLOR).assertEqual(initial.SHADOW_COLOR);
      expect(AppColors.SHADOW_COLOR_SOFT).assertEqual(initial.SHADOW_COLOR_SOFT);
      expect(AppColors.ON_PRIMARY).assertEqual(initial.ON_PRIMARY);
      expect(AppColors.SUCCESS_BORDER).assertEqual(initial.SUCCESS_BORDER);
      expect(AppColors.STATUS_BAR_CONTENT).assertEqual(initial.STATUS_BAR_CONTENT);
      expect(AppColors.SCRIM_BASE).assertEqual(initial.SCRIM_BASE);
      expect(AppColors.SNACK_BG).assertEqual(initial.SNACK_BG);
      expect(AppColors.SNACK_TEXT).assertEqual(initial.SNACK_TEXT);
      expect(AppColors.SNACK_ACTION).assertEqual(initial.SNACK_ACTION);
      expect(AppColors.GLASS_BG).assertEqual(initial.GLASS_BG);
      expect(AppColors.PRIMARY_BORDER).assertEqual(initial.PRIMARY_BORDER);
      expect(AppColors.CLEAR).assertEqual(initial.CLEAR);
    });
    it('rules', 0, () => {
      expect(normalizeColorMode('bad')).assertEqual('system');
      expect(normalizeColorMode('light')).assertEqual('light');
      expect(normalizeThemeId('bad')).assertEqual('warm_cream');
      expect(resolveIsDark('dark', false)).assertTrue();
      expect(resolveIsDark('light', true)).assertFalse();
      expect(resolveIsDark('system', true)).assertTrue();
      expect(resolveIsDark('bad', false)).assertFalse();
      expect(FeatureGate.isEnabled(FeatureKeys.EXTRA_THEMES)).assertTrue();
      expect(FeatureGate.isEnabled(FeatureKeys.FULL_ICON_LIBRARY)).assertTrue();
      expect(FeatureGate.isEnabled(FeatureKeys.CUSTOM_CATEGORIES)).assertTrue();
      expect(FeatureGate.isEnabled(FeatureKeys.ITEM_TAGS)).assertTrue();
      expect(FeatureGate.isEnabled(FeatureKeys.STICKER_STUDIO)).assertTrue();
      expect(FeatureGate.isEnabled(FeatureKeys.ATTACHMENTS)).assertTrue();
      expect(FeatureGate.isEnabled(FeatureKeys.SPACE_MAP)).assertTrue();
    });
    it('surfaceAndSnackContrast', 0, () => {
      for (const dark of [false, true]) {
        const inputs = new Set<string>();
        for (const theme of allThemes()) {
          const p = getPalette(theme.id, dark);
          inputs.add(p.INPUT_BG);
          expect(contrastRatio(p.TEXT_SUB, p.CARD_BG) >= 4).assertTrue();
          expect(contrastRatio(p.SNACK_TEXT, p.SNACK_BG) >= 4.5).assertTrue();
          expect(contrastRatio(p.SNACK_ACTION, p.SNACK_BG) >= 4.5).assertTrue();
          expect(contrastRatio(p.SNACK_BG, p.CARD_BG) >= 3).assertTrue();
        }
        expect(inputs.size).assertEqual(5);
      }
    });
    it('palettes', 0, () => {
      expect(allThemes().length).assertEqual(5);
      for (const id of ['warm_cream', 'matcha', 'kraft', 'mist_blue', 'sakura']) {
        expect(normalizeThemeId(id)).assertEqual(id);
        const light = getPalette(id, false);
        const dark = getPalette(id, true);
        expect(relativeLuminance(dark.PAGE_BG) < relativeLuminance(light.PAGE_BG)).assertTrue();
        expect(relativeLuminance(dark.CARD_BG) < relativeLuminance(light.CARD_BG)).assertTrue();
        expect(relativeLuminance(dark.PAGE_BG) < 0.12 && relativeLuminance(dark.CARD_BG) < 0.12).assertTrue();
        for (const p of [light, dark]) {
          expect(contrastRatio(p.TEXT_MAIN, p.PAGE_BG) >= 4.5).assertTrue();
          expect(contrastRatio(p.TEXT_MAIN, p.CARD_BG) >= 4.5).assertTrue();
          expect(contrastRatio(p.ON_PRIMARY, p.PRIMARY) >= 3).assertTrue();
          const values: string[] = Object.values(p);
          for (const color of values) {
            expect(/^(#[a-fA-F0-9]{6}|rgba\(\d+,\d+,\d+,0(?:\.\d+)?\))$/.test(color)).assertTrue();
          }
        }
      }
    });
  });
}
