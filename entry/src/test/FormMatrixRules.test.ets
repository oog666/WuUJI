import { describe, it, expect } from '@ohos/hypium';
import { BoxEntity } from '../main/ets/common/Types';
import { dimensionFromFormParam, normalizeFormName, buildBoxPeekState, quickToolActions } from '../main/ets/common/FormMatrixRules';
import { formBindingColumns } from '../main/ets/common/RdbSchemaRules';

function sampleBox(): BoxEntity {
  return { id: 'b', name: '药箱', spaceId: 's', codeLabel: 'A', colorTag: '', locationNote: '',
    nfcUid: '', nfcBoundAt: 0, sortOrder: 0, createdAt: 0, updatedAt: 0 };
}

export default function formMatrixRulesTest() {
  describe('FormMatrixRules', () => {
    it('dimensions', 0, () => {
      expect(dimensionFromFormParam(1)).assertEqual('1*2');
      expect(dimensionFromFormParam(2)).assertEqual('2*2');
      expect(dimensionFromFormParam(3)).assertEqual('2*4');
      expect(dimensionFromFormParam(4)).assertEqual('4*4');
      expect(dimensionFromFormParam('4')).assertEqual('4*4');
      expect(dimensionFromFormParam('3x')).assertEqual('2*2');
      expect(dimensionFromFormParam()).assertEqual('2*2');
    });
    it('names', 0, () => {
      expect(normalizeFormName('box_peek_widget')).assertEqual('box_peek_widget');
      expect(normalizeFormName('quick_tools_widget')).assertEqual('quick_tools_widget');
      expect(normalizeFormName('invalid')).assertEqual('expiry_guard_widget');
      expect(normalizeFormName()).assertEqual('expiry_guard_widget');
    });
    it('lockedPeek', 0, () => {
      const b = sampleBox();
      const masked = buildBoxPeekState(b, true, ['secret']);
      expect(masked.isLocked).assertTrue();
      expect(masked.boxName).assertEqual('私密收纳盒已锁定');
      expect(masked.boxId).assertEqual('');
      expect(masked.stickers.length).assertEqual(0);
      b.isLocked = 1;
      expect(buildBoxPeekState(b, false).isLocked).assertTrue();
    });
    it('deletedPeek', 0, () => {
      const empty = buildBoxPeekState(null, false, ['stale']);
      expect(empty.boxId).assertEqual('');
      expect(empty.isLocked).assertFalse();
      expect(empty.stickers.length).assertEqual(0);
    });
    it('peekLimit', 0, () => {
      const peek = buildBoxPeekState(sampleBox(), false, ['a', 'b', 'c', 'd', 'e']);
      expect(peek.stickers.join('')).assertEqual('abcd');
      expect(peek.boxName).assertEqual('药箱');
    });
    it('tools', 0, () => {
      expect(quickToolActions('1*2').join(',')).assertEqual('voice,scan');
      expect(quickToolActions('2*2').join(',')).assertEqual('voice,search,scan,expiry');
    });
    it('bindingMigration', 0, () => {
      expect(formBindingColumns([]).length).assertEqual(3);
      expect(formBindingColumns(['form_name']).length).assertEqual(2);
      expect(formBindingColumns(['form_name', 'target_box_id', 'target_space_id']).length).assertEqual(0);
    });
  });
}
