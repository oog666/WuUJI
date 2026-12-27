import { describe, it, expect } from '@ohos/hypium';
import { HoldingHandCode, resolveHoldingHandSide } from '../main/ets/common/HoldingHandRules';

export default function holdingHandRulesTest() {
  describe('HoldingHandRules', () => {
    it('defaultsLeftAndSwitchesToRightOnRightHandHeld', 0, () => {
      expect(resolveHoldingHandSide(HoldingHandCode.NOT_HELD, 'left')).assertEqual('left');
      expect(resolveHoldingHandSide(HoldingHandCode.LEFT_HAND_HELD, 'right')).assertEqual('left');
      expect(resolveHoldingHandSide(HoldingHandCode.RIGHT_HAND_HELD, 'left')).assertEqual('right');
      expect(resolveHoldingHandSide(HoldingHandCode.RIGHT_HAND_HELD, 'right')).assertEqual('right');
      expect(resolveHoldingHandSide(HoldingHandCode.NOT_HELD, 'right')).assertEqual('left');
    });

    it('preservesCurrentSideOnBothHandsOrUnknown', 0, () => {
      expect(resolveHoldingHandSide(HoldingHandCode.BOTH_HANDS_HELD, 'left')).assertEqual('left');
      expect(resolveHoldingHandSide(HoldingHandCode.BOTH_HANDS_HELD, 'right')).assertEqual('right');
      expect(resolveHoldingHandSide(HoldingHandCode.UNKNOWN_STATUS, 'left')).assertEqual('left');
      expect(resolveHoldingHandSide(HoldingHandCode.UNKNOWN_STATUS, 'right')).assertEqual('right');
    });
  });
}
