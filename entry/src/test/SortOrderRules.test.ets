import { describe, it, expect } from '@ohos/hypium';
import { SortOrderRules } from '../main/ets/common/SortOrderRules';

export default function sortOrderRulesTest() {
  describe('SortOrderRules', () => {
    it('moveTopAndBottomPreserveRelativeOrder', 0, () => {
      const ids: Array<string> = ['a', 'b', 'c', 'd'];
      expect(SortOrderRules.moveTop(ids, 'c').join(',')).assertEqual('c,a,b,d');
      expect(SortOrderRules.moveBottom(ids, 'b').join(',')).assertEqual('a,c,d,b');
      // 已在边界时结果稳定，原数组不被修改
      expect(SortOrderRules.moveTop(ids, 'a').join(',')).assertEqual('a,b,c,d');
      expect(SortOrderRules.moveBottom(ids, 'd').join(',')).assertEqual('a,b,c,d');
      expect(ids.join(',')).assertEqual('a,b,c,d');
      // 未知 id 返回等长副本
      expect(SortOrderRules.moveTop(ids, 'missing').join(',')).assertEqual('a,b,c,d');
    });

    it('moveStepClampsAtBoundariesAndUnknownIsNoop', 0, () => {
      const ids: Array<string> = ['a', 'b', 'c'];
      expect(SortOrderRules.moveStep(ids, 'b', -1).join(',')).assertEqual('b,a,c');
      expect(SortOrderRules.moveStep(ids, 'b', 1).join(',')).assertEqual('a,c,b');
      expect(SortOrderRules.moveStep(ids, 'a', -1).join(',')).assertEqual('a,b,c');
      expect(SortOrderRules.moveStep(ids, 'c', 1).join(',')).assertEqual('a,b,c');
      expect(SortOrderRules.moveStep(ids, 'x', 1).join(',')).assertEqual('a,b,c');
    });

    it('reorderAndMoveToClampIndices', 0, () => {
      const ids: Array<string> = ['a', 'b', 'c', 'd'];
      expect(SortOrderRules.moveTo(ids, 'b', 99).join(',')).assertEqual('a,c,d,b');
      expect(SortOrderRules.moveTo(ids, 'c', -5).join(',')).assertEqual('c,a,b,d');
      expect(SortOrderRules.reorder(ids, 0, 2).join(',')).assertEqual('b,c,a,d');
      expect(SortOrderRules.reorder(ids, 3, 1).join(',')).assertEqual('a,d,b,c');
      expect(SortOrderRules.reorder(ids, 99, 1).join(',')).assertEqual('a,b,c,d');
      expect(SortOrderRules.moveTo(ids, 'a', 0).join(',')).assertEqual('a,b,c,d');
    });

    it('computeDragTargetIndexUsesDraggedCenterSlot', 0, () => {
      // stride = 86，从第 1 项开始拖动
      expect(SortOrderRules.computeDragTargetIndex(1, 0, 86, 5)).assertEqual(1);
      // 向上越过半格 → 目标 0
      expect(SortOrderRules.computeDragTargetIndex(1, -45, 86, 5)).assertEqual(0);
      // 向下移动约一格 → 目标 2
      expect(SortOrderRules.computeDragTargetIndex(1, 86, 86, 5)).assertEqual(2);
      // 超出列表末尾与顶部时夹紧
      expect(SortOrderRules.computeDragTargetIndex(0, -999, 86, 5)).assertEqual(0);
      expect(SortOrderRules.computeDragTargetIndex(4, 999, 86, 5)).assertEqual(4);
      expect(SortOrderRules.computeDragTargetIndex(0, 0, 0, 5)).assertEqual(0);
      expect(SortOrderRules.computeDragTargetIndex(0, 0, 86, 0)).assertEqual(0);
    });

    it('rowShiftYMakesRoomForDraggedRow', 0, () => {
      const stride: number = 86;
      // 向下拖：from 1 → hover 3，2、3 项上移一格；拖拽项自身与范围外不动
      expect(SortOrderRules.rowShiftY(1, 1, 3, stride)).assertEqual(0);
      expect(SortOrderRules.rowShiftY(2, 1, 3, stride)).assertEqual(-stride);
      expect(SortOrderRules.rowShiftY(3, 1, 3, stride)).assertEqual(-stride);
      expect(SortOrderRules.rowShiftY(0, 1, 3, stride)).assertEqual(0);
      expect(SortOrderRules.rowShiftY(4, 1, 3, stride)).assertEqual(0);
      // 向上拖：from 3 → hover 1，1、2 项下移一格
      expect(SortOrderRules.rowShiftY(1, 3, 1, stride)).assertEqual(stride);
      expect(SortOrderRules.rowShiftY(2, 3, 1, stride)).assertEqual(stride);
      expect(SortOrderRules.rowShiftY(0, 3, 1, stride)).assertEqual(0);
      expect(SortOrderRules.rowShiftY(3, 3, 1, stride)).assertEqual(0);
      // 未移动时全部为 0
      expect(SortOrderRules.rowShiftY(2, 2, 2, stride)).assertEqual(0);
    });

    it('isCompleteOrderRejectsMissingDuplicateExtra', 0, () => {
      const active: Array<string> = ['a', 'b', 'c'];
      expect(SortOrderRules.isCompleteOrder(active, ['c', 'a', 'b'])).assertTrue();
      expect(SortOrderRules.isCompleteOrder(active, ['a', 'c'])).assertFalse();
      expect(SortOrderRules.isCompleteOrder(active, ['a', 'a', 'c'])).assertFalse();
      expect(SortOrderRules.isCompleteOrder(active, ['a', 'b', 'c', 'd'])).assertFalse();
      expect(SortOrderRules.isCompleteOrder(active, ['a', 'b', 'x'])).assertFalse();
      expect(SortOrderRules.isCompleteOrder([], [])).assertTrue();
    });

    it('clampIndexAndStrideHelpers', 0, () => {
      expect(SortOrderRules.clampIndex(-1, 3)).assertEqual(0);
      expect(SortOrderRules.clampIndex(2, 3)).assertEqual(2);
      expect(SortOrderRules.clampIndex(5, 3)).assertEqual(3);
      expect(SortOrderRules.clampIndex(5, -1)).assertEqual(0);
      expect(SortOrderRules.isUsableStride(86)).assertTrue();
      expect(SortOrderRules.isUsableStride(0)).assertFalse();
      expect(SortOrderRules.isUsableStride(-1)).assertFalse();
      expect(SortOrderRules.isUsableStride(Number.NaN)).assertFalse();
    });
  });
}