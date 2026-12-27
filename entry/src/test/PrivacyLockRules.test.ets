import { describe, it, expect } from '@ohos/hypium';
import { isFlagLocked, isSpaceLocked, isBoxEffectivelyLocked, isItemEffectivelyLocked,
  shouldRelockOnForeground, maskLockedTitle } from '../main/ets/common/PrivacyLockRules';
import { lockColumns } from '../main/ets/common/RdbSchemaRules';
import { BackupManifest } from '../main/ets/common/Types';
import { buildV3Manifest, checkManifestText } from '../main/ets/services/BackupRules';

function archive(version: number): string {
  return '{"schemaVersion":' + version + ',"appVersion":"1.1.0","exportedAt":1700000000000,' +
    '"spaces":[{"id":"sp-1","name":"书房"}],"boxes":[{"id":"bx-1","spaceId":"sp-1","name":"抽屉"}],' +
    '"items":[{"id":"it-1","boxId":"bx-1","name":"笔"}],"stickerFiles":[]}';
}

export default function privacyLockRulesTest() {
  describe('privacyLockRulesTest', () => {
    it('flagAndMask', 0, () => {
      expect(isFlagLocked()).assertFalse();
      expect(isFlagLocked(0)).assertFalse();
      expect(isFlagLocked(2)).assertFalse();
      expect(isFlagLocked(1)).assertTrue();
      expect(maskLockedTitle(true, '笔')).assertEqual('🔒 私密内容');
      expect(maskLockedTitle(false, '笔')).assertEqual('笔');
    });
    it('inheritance', 0, () => {
      const data = checkManifestText(archive(1), Date.now()).manifest as BackupManifest;
      const s = data.spaces[0];
      const b = data.boxes[0];
      const item = data.items[0];
      expect(isItemEffectivelyLocked(item, [b], [s])).assertFalse();
      s.isLocked = 1;
      expect(isSpaceLocked(s)).assertTrue();
      expect(isBoxEffectivelyLocked(b, [s])).assertTrue();
      expect(isItemEffectivelyLocked(item, [b], [s])).assertTrue();
      s.isLocked = 0;
      b.isLocked = 1;
      expect(isItemEffectivelyLocked(item, [b], [s])).assertTrue();
      expect(isItemEffectivelyLocked(item, [], [s])).assertFalse();
    });
    it('foregroundGrace', 0, () => {
      expect(shouldRelockOnForeground(false, 0, 8000, 5000)).assertFalse();
      expect(shouldRelockOnForeground(true, 0, 1, 5000)).assertTrue();
      expect(shouldRelockOnForeground(true, 1000, 5999, 5000)).assertFalse();
      expect(shouldRelockOnForeground(true, 1000, 6000, 5000)).assertTrue();
      expect(shouldRelockOnForeground(true, 1000, 900, 5000)).assertTrue();
    });
    it('idempotentMigration', 0, () => {
      for (const table of ['spaces', 'boxes']) {
        expect(lockColumns(table, []).length).assertEqual(1);
        expect(lockColumns(table, ['is_locked']).length).assertEqual(0);
      }
      expect(lockColumns('items', []).length).assertEqual(0);
    });
    it('legacyDefaults', 0, () => {
      for (const version of [1, 2, 3]) {
        const result = checkManifestText(archive(version), Date.now());
        expect(result.ok).assertTrue();
        const copy = result.manifest as BackupManifest;
        expect(copy.spaces[0].isLocked).assertEqual(0);
        expect(copy.boxes[0].isLocked).assertEqual(0);
      }
    });
    it('v3RoundTrip', 0, () => {
      const data = checkManifestText(archive(1), Date.now()).manifest as BackupManifest;
      data.spaces[0].isLocked = 1;
      data.boxes[0].isLocked = 1;
      const exported = buildV3Manifest(data.spaces, data.boxes, data.items, data.categories ?? [], Date.now());
      const result = checkManifestText(JSON.stringify(exported), Date.now());
      expect(result.ok).assertTrue();
      const copy = result.manifest as BackupManifest;
      expect(copy.spaces[0].isLocked).assertEqual(1);
      expect(copy.boxes[0].isLocked).assertEqual(1);
    });
    it('invalidFlags', 0, () => {
      for (const value of ['-1', '2', '0.5', '"1"', 'null', 'true']) {
        for (const id of ['sp-1', 'bx-1']) {
          const text = archive(3).replace('"id":"' + id + '"', '"id":"' + id + '","isLocked":' + value);
          const result = checkManifestText(text, Date.now());
          expect(result.ok).assertFalse();
          expect(JSON.stringify(result.issues).includes('isLocked')).assertTrue();
        }
      }
    });
  });
}
