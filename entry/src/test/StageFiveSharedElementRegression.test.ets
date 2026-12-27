import { describe, it, expect } from '@ohos/hypium';
import {
  SharedCardLayout,
  SharedCardPhases,
  SharedCardStateMachine,
  SharedElementRules,
  SharedElementTransform
} from '../main/ets/common/SharedElementRules';
import { CardKinds, CardRect } from '../main/ets/common/Types';

function rect(x: number, y: number, width: number, height: number): CardRect {
  return { x: x, y: y, width: width, height: height };
}

function aspect(rectValue: CardRect): number {
  return rectValue.width / rectValue.height;
}

function expectRectNear(actual: CardRect, expected: CardRect, tolerance: number = 0.05): void {
  expect(Math.abs(actual.x - expected.x) <= tolerance).assertTrue();
  expect(Math.abs(actual.y - expected.y) <= tolerance).assertTrue();
  expect(Math.abs(actual.width - expected.width) <= tolerance).assertTrue();
  expect(Math.abs(actual.height - expected.height) <= tolerance).assertTrue();
}

export default function stageFiveSharedElementRegressionTest() {
  describe('StageFiveSharedElementRegression', () => {
    it('sharedLayoutPreservesAspectRatioAndPressToLiftGeometryOnPhone', 0, () => {
      const source: CardRect = rect(18, 120, 354, 72);
      const layout: SharedCardLayout = SharedElementRules.computeLayout(
        source, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      // 标准手机宽度下保持第六轮 1.05 浮起比例，且宽高同比例缩放而非拉伸
      expect(Math.abs(layout.targetScale - SharedElementRules.LIFT_SCALE) <= 0.0001).assertTrue();
      expect(layout.targetScale >= 1.045 && layout.targetScale <= 1.055).assertTrue();
      expect(Math.abs(layout.previewWidth / layout.previewHeight - aspect(source)) <= 0.001).assertTrue();
      expect(Math.abs(layout.previewWidth - source.width * layout.targetScale) <= 0.01).assertTrue();
      expect(Math.abs(layout.previewHeight - source.height * layout.targetScale) <= 0.01).assertTrue();
      expect(SharedElementRules.previewInsideViewport(layout, 390, 844, 24, 20)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(layout, 390, 844, 24, 20)).assertTrue();

      // 起点：自然尺寸容器中心重合，平移回源卡片中心，显示矩形等于挤压 0.965 后的源卡片
      const start: SharedElementTransform = SharedElementRules.startTransform(
        source, layout, SharedElementRules.PRESS_SCALE);
      expect(Math.abs(layout.previewCenterX + start.offsetX -
        SharedElementRules.rectCenterX(source)) <= 0.001).assertTrue();
      expect(Math.abs(layout.previewCenterY + start.offsetY -
        SharedElementRules.rectCenterY(source)) <= 0.001).assertTrue();
      expect(Math.abs(start.scale - SharedElementRules.PRESS_SCALE) <= 0.0001).assertTrue();
      const displayedStart: CardRect = SharedElementRules.startDisplayRect(source, start.scale);
      expectRectNear(displayedStart, rect(18 + 354 * 0.0175, 120 + 72 * 0.0175,
        354 * 0.965, 72 * 0.965));

      // 终点：平移归零，统一缩放至 targetScale
      const target: SharedElementTransform = SharedElementRules.targetTransform(layout);
      expect(Math.abs(target.offsetX) <= 0.0001).assertTrue();
      expect(Math.abs(target.offsetY) <= 0.0001).assertTrue();
      expect(Math.abs(target.scale - layout.targetScale) <= 0.0001).assertTrue();
    });

    it('sharedLayoutShrinksUniformlyForMenuInLandscapeAndTinyWindow', 0, () => {
      const tallBox: CardRect = rect(170, 8, 300, 420);
      const landscape: SharedCardLayout = SharedElementRules.computeLayout(
        tallBox, 640, 360, 0, 0, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(landscape.targetScale < SharedElementRules.LIFT_SCALE).assertTrue();
      expect(landscape.targetScale > 0.1).assertTrue();
      expect(Math.abs(landscape.previewWidth / landscape.previewHeight - aspect(tallBox)) <= 0.001).assertTrue();
      expect(SharedElementRules.previewInsideViewport(landscape, 640, 360, 0, 0)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(landscape, 640, 360, 0, 0)).assertTrue();
      expect(landscape.maxMenuHeight > 0).assertTrue();

      const tinyCard: CardRect = rect(48, 52, 104, 64);
      const tiny: SharedCardLayout = SharedElementRules.computeLayout(
        tinyCard, 200, 180, 0, 0, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(Math.abs(tiny.previewWidth / tiny.previewHeight - aspect(tinyCard)) <= 0.001).assertTrue();
      expect(SharedElementRules.previewInsideViewport(tiny, 200, 180, 0, 0)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(tiny, 200, 180, 0, 0)).assertTrue();
      expect(tiny.menuWidth <= 180).assertTrue();
      expect(tiny.maxMenuHeight > 0).assertTrue();
    });

    it('closeTransformReturnsToLatestSourceRectAndScaleOne', 0, () => {
      const source: CardRect = rect(18, 120, 354, 72);
      const layout: SharedCardLayout = SharedElementRules.computeLayout(
        source, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);

      // 仅滚动位移：回位缩放必须回到 1.0，中心精确回到最新源矩形
      const moved: CardRect = rect(18, 260, 354, 72);
      const closeMoved: SharedElementTransform = SharedElementRules.closeTransform(layout, moved);
      expect(Math.abs(closeMoved.scale - 1.0) <= 0.0001).assertTrue();
      expect(Math.abs(layout.previewCenterX + closeMoved.offsetX -
        SharedElementRules.rectCenterX(moved)) <= 0.001).assertTrue();
      expect(Math.abs(layout.previewCenterY + closeMoved.offsetY -
        SharedElementRules.rectCenterY(moved)) <= 0.001).assertTrue();
      expectRectNear(SharedElementRules.closeDisplayRect(layout, moved), moved);

      // 横屏尺寸变化：基础视觉尺寸按最新源矩形等比缩放，不拉伸
      const resized: CardRect = rect(40, 150, 318.6, 64.8);
      const closeResized: SharedElementTransform = SharedElementRules.closeTransform(layout, resized);
      expect(Math.abs(closeResized.scale - 0.9) <= 0.001).assertTrue();
      const closed: CardRect = SharedElementRules.closeDisplayRect(layout, resized);
      expectRectNear(closed, resized);
    });

    it('menuPlacementStaysAccessibleNearTopAndBottomEdges', 0, () => {
      const topCard: CardRect = rect(18, 36, 354, 72);
      const topLayout: SharedCardLayout = SharedElementRules.computeLayout(
        topCard, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(topLayout.placedBelow).assertTrue();
      expect(SharedElementRules.menuInsideViewport(topLayout, 390, 844, 24, 20)).assertTrue();

      const bottomCard: CardRect = rect(18, 728, 354, 72);
      const bottomLayout: SharedCardLayout = SharedElementRules.computeLayout(
        bottomCard, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(bottomLayout.placedBelow).assertFalse();
      expect(SharedElementRules.menuInsideViewport(bottomLayout, 390, 844, 24, 20)).assertTrue();
      expect(SharedElementRules.previewInsideViewport(bottomLayout, 390, 844, 24, 20)).assertTrue();

      const gapBelow: number = topLayout.menuY - (topLayout.previewY + topLayout.previewHeight);
      const gapAbove: number = bottomLayout.previewY - (bottomLayout.menuY + bottomLayout.maxMenuHeight);
      expect(Math.abs(gapBelow - SharedElementRules.MENU_GAP) <= 0.01).assertTrue();
      expect(Math.abs(gapAbove - SharedElementRules.MENU_GAP) <= 0.01).assertTrue();
    });

    it('stateMachineEnforcesPhasesTokensAndSingleClose', 0, () => {
      const machine: SharedCardStateMachine = new SharedCardStateMachine();
      expect(machine.phase === SharedCardPhases.IDLE).assertTrue();
      expect(machine.press()).assertTrue();
      expect(machine.phase === SharedCardPhases.PRESSING).assertTrue();
      expect(machine.press()).assertFalse();
      const pressToken: number = machine.token;
      // 第六轮：Pressing → Preparing（等待悬浮首帧/图片）→ markReady 后进入 Lifting
      const prepToken: number = machine.prepare();
      expect(prepToken > pressToken).assertTrue();
      expect(machine.phase === SharedCardPhases.PREPARING).assertTrue();
      expect(machine.isActive(pressToken)).assertFalse();
      expect(machine.markReady(pressToken)).assertEqual(-1);
      const liftToken: number = machine.markReady(prepToken);
      expect(liftToken > prepToken).assertTrue();
      expect(machine.phase === SharedCardPhases.LIFTING).assertTrue();
      expect(machine.isActive(pressToken)).assertFalse();
      expect(machine.expand(prepToken)).assertFalse();
      expect(machine.expand(liftToken)).assertTrue();
      expect(machine.phase === SharedCardPhases.EXPANDED).assertTrue();

      const closeToken: number = machine.close();
      expect(closeToken > 0).assertTrue();
      expect(machine.phase === SharedCardPhases.CLOSING).assertTrue();
      // 连续点击空白区域只执行一次关闭
      expect(machine.close()).assertEqual(-1);

      // 关闭中再次打开：先回到 Preparing，预览已就绪时 markReady 接续 Lifting，旧关闭回调失效
      const reopenPrepToken: number = machine.reopen();
      expect(reopenPrepToken > closeToken).assertTrue();
      expect(machine.phase === SharedCardPhases.PREPARING).assertTrue();
      expect(machine.isActive(closeToken)).assertFalse();
      expect(machine.finishClose(closeToken)).assertFalse();
      const reopenToken: number = machine.markReady(reopenPrepToken);
      expect(machine.phase === SharedCardPhases.LIFTING).assertTrue();
      expect(machine.expand(reopenToken)).assertTrue();

      const finalClose: number = machine.close();
      expect(machine.finishClose(reopenToken)).assertFalse();
      expect(machine.finishClose(finalClose)).assertTrue();
      expect(machine.phase === SharedCardPhases.IDLE).assertTrue();
      expect(machine.finishClose(finalClose)).assertFalse();
      expect(machine.reopen()).assertEqual(-1);
    });

    it('viewportRetargetRebuildsLayoutWhenSourceMovesOrRotates', 0, () => {
      const portraitSource: CardRect = rect(18, 140, 354, 72);
      const portrait: SharedCardLayout = SharedElementRules.computeLayout(
        portraitSource, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);

      // 旋转为横屏后原卡片宽度变化：需要重新计算自然尺寸与目标中心
      const landscapeSource: CardRect = rect(40, 96, 520, 72);
      const landscape: SharedCardLayout = SharedElementRules.computeLayout(
        landscapeSource, 844, 390, 0, 16, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(SharedElementRules.sameLayout(portrait, landscape)).assertFalse();
      expect(Math.abs(landscape.sourceWidth - 520) <= 0.001).assertTrue();
      expect(Math.abs(landscape.previewWidth / landscape.previewHeight - aspect(landscapeSource)) <= 0.001).assertTrue();
      expect(SharedElementRules.previewInsideViewport(landscape, 844, 390, 0, 16)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(landscape, 844, 390, 0, 16)).assertTrue();
      expect(Math.abs(landscape.nodeX + landscape.sourceWidth / 2 - landscape.previewCenterX) <= 0.001).assertTrue();

      // 同一矩形重复计算布局必须完全一致，避免窗口事件导致无意义重排
      const repeated: SharedCardLayout = SharedElementRules.computeLayout(
        landscapeSource, 844, 390, 0, 16, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(SharedElementRules.sameLayout(landscape, repeated)).assertTrue();

      // Lifting 期间重定向：令牌递增使旧浮起/菜单延迟回调失效
      const machine: SharedCardStateMachine = new SharedCardStateMachine();
      machine.press();
      const prepReady: number = machine.prepare();
      expect(prepReady > 0).assertTrue();
      const firstToken: number = machine.markReady(prepReady);
      expect(machine.phase === SharedCardPhases.LIFTING).assertTrue();
      const retargetToken: number = machine.retargetLifting();
      expect(retargetToken > firstToken).assertTrue();
      expect(machine.phase === SharedCardPhases.LIFTING).assertTrue();
      expect(machine.isActive(firstToken)).assertFalse();
      expect(machine.expand(firstToken)).assertFalse();
      expect(machine.expand(retargetToken)).assertTrue();
    });

    it('sharedElementParametersAndCardRadiiMatchVisualSpec', 0, () => {
      expect(SharedElementRules.PRESS_SCALE >= 0.96 && SharedElementRules.PRESS_SCALE <= 0.97).assertTrue();
      expect(SharedElementRules.LIFT_SCALE >= 1.045 && SharedElementRules.LIFT_SCALE <= 1.055).assertTrue();
      expect(SharedElementRules.PEAK_SCALE >= 1.06 && SharedElementRules.PEAK_SCALE <= 1.07).assertTrue();
      expect(SharedElementRules.MENU_INITIAL_SCALE >= 0.96 && SharedElementRules.MENU_INITIAL_SCALE <= 0.98).assertTrue();
      expect(SharedElementRules.MENU_ENTER_OFFSET_Y >= 6 && SharedElementRules.MENU_ENTER_OFFSET_Y <= 10).assertTrue();
      expect(SharedElementRules.PRESS_MS >= 100 && SharedElementRules.PRESS_MS <= 130).assertTrue();
      expect(SharedElementRules.LIFT_MS >= 300 && SharedElementRules.LIFT_MS <= 340).assertTrue();
      expect(SharedElementRules.BACKDROP_MS >= 280 && SharedElementRules.BACKDROP_MS <= 320).assertTrue();
      expect(SharedElementRules.SCRIM_MS >= 260 && SharedElementRules.SCRIM_MS <= 300).assertTrue();
      expect(SharedElementRules.MENU_ENTER_MS >= 240 && SharedElementRules.MENU_ENTER_MS <= 280).assertTrue();
      expect(SharedElementRules.MENU_START_DELAY_MS >= 60 && SharedElementRules.MENU_START_DELAY_MS <= 80).assertTrue();
      expect(SharedElementRules.CLOSE_MS >= 260 && SharedElementRules.CLOSE_MS <= 300).assertTrue();
      expect(SharedElementRules.MENU_GAP >= 8 && SharedElementRules.MENU_GAP <= 12).assertTrue();
      expect(SharedElementRules.radiusForKind(CardKinds.SPACE)).assertEqual(18);
      expect(SharedElementRules.radiusForKind(CardKinds.BOX)).assertEqual(16);
      expect(SharedElementRules.radiusForKind(CardKinds.ITEM)).assertEqual(20);
    });
  });
}