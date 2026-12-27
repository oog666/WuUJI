import { describe, it, expect } from '@ohos/hypium';
import { categoryName, validDays, isBuiltin, normalizeTags, encodeTagsJson, decodeTagsJson } from '../main/ets/common/CategoryTagRules';
import { IconCatalog } from '../main/ets/common/IconCatalog';
import { mediaColumns, seedCategories } from '../main/ets/common/RdbSchemaRules';
import { ExpiryReminderRules as Rules } from '../main/ets/services/ExpiryReminderRules';

export default function categoryTagTest() {
  describe('CategoryTagRules', () => {
    it('categoryBoundaries', 0, () => {
      expect(categoryName(' 文具 ')).assertEqual('文具');
      expect(categoryName(' '.repeat(4))).assertEqual('');
      expect(categoryName('字'.repeat(33))).assertEqual('');
      expect(isBuiltin('食品') && !isBuiltin('文具')).assertTrue();
      expect(validDays(1) && validDays(365) && !validDays(0) && !validDays(366) && !validDays(2.5)).assertTrue();
    });
    it('tagLimitsAndRecovery', 0, () => {
      expect(encodeTagsJson([' #AB  Cd ', 'ab cd', '##通勤', '', 'x'.repeat(21)])).assertEqual('["ab cd","通勤"]');
      expect(normalizeTags(['1','2','3','4','5','6','7','8','9','10','11']).length).assertEqual(10);
      expect(decodeTagsJson('{bad').length).assertEqual(0);
      expect(decodeTagsJson('{}').length).assertEqual(0);
      expect(decodeTagsJson(encodeTagsJson([' #A ']))[0]).assertEqual('a');
    });
    it('categoryReminderPrecedence', 0, () => {
      const prefs = Rules.defaultSettings();
      expect(Rules.defaultRemindDaysForCategory(prefs, '文具', 12)).assertEqual(12);
      expect(Rules.defaultRemindDaysForCategory(prefs, '文具')).assertEqual(30);
      prefs.categoryDefaults['文具'] = 16;
      expect(Rules.defaultRemindDaysForCategory(Rules.normalizeSettings(prefs), '文具', 12)).assertEqual(16);
      expect(Rules.normalizeSettings(prefs, ['文具']).categoryDefaults['文具']).assertEqual(16);
    });
    it('knownCategoriesWithoutOverrides', 0, () => {
      const raw = Rules.defaultSettings();
      raw.categoryDefaults = { '文具': 18 };
      const defaults: Record<string, number> = { '文具': 11, '乐器': 22, '食品': 4 };
      const names = ['文具', '乐器', '食品', '药品', '宠物', '__proto__'];
      const days = Rules.normalizeSettings(raw, names, defaults).categoryDefaults;
      expect(days['文具']).assertEqual(18);
      expect(days['乐器']).assertEqual(22);
      expect(days['食品']).assertEqual(4);
      expect(days['药品']).assertEqual(60);
      expect(days['宠物']).assertEqual(30);
      expect(Object.keys(days).length).assertEqual(5);
      expect(Rules.normalizeSettings(null, names, defaults).categoryDefaults['乐器']).assertEqual(22);
      expect(Rules.normalizeSettings(raw, names).categoryDefaults['乐器']).assertEqual(30);
    });
    it('migrationIdempotence', 0, () => {
      expect(mediaColumns('spaces', ['sort_order']).length).assertEqual(1);
      expect(mediaColumns('boxes', ['icon_key']).length).assertEqual(2);
      expect(mediaColumns('items', []).length).assertEqual(4);
      for (const t of ['spaces', 'boxes', 'items']) {
        const existing = mediaColumns(t, []).map((def: string) => def.split(' ')[0]);
        expect(mediaColumns(t, existing).length).assertEqual(0);
      }
      expect(seedCategories().length).assertEqual(6);
      expect(seedCategories()[0].defaultRemindDays).assertEqual(60);
      expect(seedCategories()[4].defaultRemindDays).assertEqual(7);
    });
    it('iconChoices', 0, () => {
      expect(new Set<string>(IconCatalog.spaces).size).assertEqual(20);
      expect(new Set<string>(IconCatalog.boxes).size).assertEqual(19);
      expect(new Set<string>(IconCatalog.colors).size).assertEqual(12);
      for (const color of IconCatalog.colors) expect(/^#[a-fA-F0-9]{6}$/.test(color)).assertTrue();
    });
  });
}
