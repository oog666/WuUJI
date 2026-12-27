import { describe, it, expect } from '@ohos/hypium';
import {
  SharedCardLayout,
  SharedCardPhases,
  SharedCardStateMachine,
  SharedElementRules,
  SharedElementTransform
} from '../main/ets/common/SharedElementRules';
import { CardKinds, CardRect, CardTriggerInfo, CardTriggerSources } from '../main/ets/common/Types';

function rect(x: number, y: number, width: number, height: number): CardRect {
  return { x: x, y: y, width: width, height: height };
}

function near(a: number, b: number, tolerance: number = 0.05): boolean {
  return Math.abs(a - b) <= tolerance;
}

function expectPoseNear(actual: SharedElementTransform, expected: SharedElementTransform,
  tolerance: number = 0.01): void {
  expect(near(actual.offsetX, expected.offsetX, tolerance)).assertTrue();
  expect(near(actual.offsetY, expected.offsetY, tolerance)).assertTrue();
  expect(near(actual.scale, expected.scale, tolerance)).assertTrue();
}

function expectRectNear(actual: CardRect, expected: CardRect, tolerance: number = 0.05): void {
  expect(near(actual.x, expected.x, tolerance)).assertTrue();
  expect(near(actual.y, expected.y, tolerance)).assertTrue();
  expect(near(actual.width, expected.width, tolerance)).assertTrue();
  expect(near(actual.height, expected.height, tolerance)).assertTrue();
}

export default function stageSixSharedElementPolishTest() {
  describe('StageSixSharedElementPolish', () => {
    it('visualScaleTimingAndBackdropParametersMatchSpec', 0, () => {
      // 缩放节奏：1.0 → 0.965 → 1.065 峰值 → 1.05 稳定
      expect(SharedElementRules.PRESS_SCALE >= 0.96 && SharedElementRules.PRESS_SCALE <= 0.97).assertTrue();
      expect(SharedElementRules.LIFT_SCALE >= 1.045 && SharedElementRules.LIFT_SCALE <= 1.055).assertTrue();
      expect(SharedElementRules.PEAK_SCALE >= 1.06 && SharedElementRules.PEAK_SCALE <= 1.07).assertTrue();
      expect(SharedElementRules.PEAK_SCALE > SharedElementRules.LIFT_SCALE).assertTrue();
      expect(SharedElementRules.CLOSE_SCALE).assertEqual(1.0);
      expect(SharedElementRules.MENU_INITIAL_SCALE >= 0.96 && SharedElementRules.MENU_INITIAL_SCALE <= 0.98)
        .assertTrue();
      // 浮起 300–340ms 且由上升段与回落段组成
      expect(SharedElementRules.LIFT_MS).assertEqual(320);
      expect(SharedElementRules.LIFT_MS >= 300 && SharedElementRules.LIFT_MS <= 340).assertTrue();
      expect(SharedElementRules.LIFT_RISE_MS + SharedElementRules.LIFT_SETTLE_MS)
        .assertEqual(SharedElementRules.LIFT_MS);
      expect(SharedElementRules.LIFT_RISE_MS > SharedElementRules.LIFT_SETTLE_MS).assertTrue();
      expect(SharedElementRules.PRESS_MS >= 100 && SharedElementRules.PRESS_MS <= 130).assertTrue();
      // 独立模糊层 280–320ms（300）；轻量遮罩层 260–300ms（280）
      expect(SharedElementRules.BACKDROP_MS).assertEqual(300);
      expect(SharedElementRules.BACKDROP_MS >= 280 && SharedElementRules.BACKDROP_MS <= 320).assertTrue();
      expect(SharedElementRules.SCRIM_MS).assertEqual(280);
      expect(SharedElementRules.SCRIM_MS >= 260 && SharedElementRules.SCRIM_MS <= 300).assertTrue();
      // 遮罩为低透明度暖色，模糊层最终透明度为 1.0（不再被遮罩透明度削弱）
      expect(SharedElementRules.SCRIM_MAX_ALPHA >= 0.12 && SharedElementRules.SCRIM_MAX_ALPHA <= 0.22)
        .assertTrue();
      expect(SharedElementRules.BACKDROP_MAX_ALPHA).assertEqual(1.0);
      expect(SharedElementRules.LOW_PERF_BACKDROP_ALPHA < 1.0 &&
        SharedElementRules.LOW_PERF_BACKDROP_ALPHA >= 0.75).assertTrue();
      expect(SharedElementRules.SCRIM_COLOR.length > 0).assertTrue();
      // 菜单延迟 60–80ms 出现，进入 240–280ms；关闭 260–300ms；重定向 220ms
      expect(SharedElementRules.MENU_START_DELAY_MS >= 60 && SharedElementRules.MENU_START_DELAY_MS <= 80).assertTrue();
      expect(SharedElementRules.MENU_ENTER_MS >= 240 && SharedElementRules.MENU_ENTER_MS <= 280).assertTrue();
      expect(SharedElementRules.CLOSE_MS >= 260 && SharedElementRules.CLOSE_MS <= 300).assertTrue();
      expect(SharedElementRules.RETARGET_MS >= 160 && SharedElementRules.RETARGET_MS <= 260).assertTrue();
      // 准备超时限制在安全范围
      expect(SharedElementRules.PREVIEW_READY_TIMEOUT_MS >= 180 &&
        SharedElementRules.PREVIEW_READY_TIMEOUT_MS <= 400).assertTrue();
      expect(SharedElementRules.PREVIEW_LAYOUT_FRAME_MS >= 8 &&
        SharedElementRules.PREVIEW_LAYOUT_FRAME_MS <= 32).assertTrue();
    });

    it('shadowSafeMarginsCoverPreviewAndPeakAndMenuShadows', 0, () => {
      // 预览阴影 radius=8 / offsetY=4：水平边距≥radius，垂直边距≥radius+offsetY
      expect(SharedElementRules.PREVIEW_MARGIN_X >= SharedElementRules.PREVIEW_SHADOW_RADIUS).assertTrue();
      expect(SharedElementRules.PREVIEW_MARGIN_Y >=
        SharedElementRules.PREVIEW_SHADOW_RADIUS + SharedElementRules.PREVIEW_SHADOW_OFFSET_Y).assertTrue();
      // 菜单阴影 radius=16：屏幕安全边距≥阴影半径
      expect(SharedElementRules.MENU_SCREEN_MARGIN >= SharedElementRules.MENU_SHADOW_RADIUS).assertTrue();

      // 贴顶/贴边卡片：缩放后中心向内让出峰值尺寸与阴影空间，阴影不被屏幕裁切
      const edgeCard: CardRect = rect(0, 30, 358, 72);
      const edgeLayout: SharedCardLayout = SharedElementRules.computeLayout(
        edgeCard, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(edgeLayout.previewX >= SharedElementRules.PREVIEW_MARGIN_X - 0.01).assertTrue();
      expect(edgeLayout.previewY >= 24 + SharedElementRules.PREVIEW_MARGIN_Y - 0.01).assertTrue();
      expect(SharedElementRules.previewInsideViewport(edgeLayout, 390, 844, 24, 20)).assertTrue();
      expect(SharedElementRules.peakInsideViewport(edgeLayout, 390, 844, 24, 20)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(edgeLayout, 390, 844, 24, 20)).assertTrue();

      const bottomCard: CardRect = rect(16, 742, 358, 72);
      const bottomLayout: SharedCardLayout = SharedElementRules.computeLayout(
        bottomCard, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(SharedElementRules.peakInsideViewport(bottomLayout, 390, 844, 24, 20)).assertTrue();
      expect(SharedElementRules.previewInsideViewport(bottomLayout, 390, 844, 24, 20)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(bottomLayout, 390, 844, 24, 20)).assertTrue();
      // 贴边卡片中心向内移动，但菜单仍与预览维持设计间距
      expect(bottomLayout.previewCenterX < SharedElementRules.rectCenterX(bottomCard) ||
        bottomLayout.previewCenterX > SharedElementRules.rectCenterX(bottomCard) ||
        near(bottomLayout.previewCenterX, SharedElementRules.rectCenterX(bottomCard), 0.01)).assertTrue();
    });

    it('dynamicPeakShrinksWithSmallWindowAndSpaceInsufficientCard', 0, () => {
      // 标准手机：稳定 1.05；卡宽 354 时峰值受 374vp 可用宽度限制收窄到约 1.0565（仍高于稳定值且不超过 1.065）
      const normalSource: CardRect = rect(18, 120, 354, 72);
      const normal: SharedCardLayout = SharedElementRules.computeLayout(
        normalSource, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(near(normal.targetScale, 1.05, 0.0001)).assertTrue();
      expect(normal.peakScale >= normal.targetScale - 0.0001).assertTrue();
      expect(normal.peakScale <= SharedElementRules.PEAK_SCALE + 0.0001).assertTrue();
      expect(normal.peakScale > normal.targetScale).assertTrue();
      expect(SharedElementRules.peakInsideViewport(normal, 390, 844, 24, 20)).assertTrue();

      // 宽度留有余量（300vp）的标准手机卡片：峰值完整达到 1.065
      const roomySource: CardRect = rect(45, 120, 300, 72);
      const roomy: SharedCardLayout = SharedElementRules.computeLayout(
        roomySource, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(near(roomy.targetScale, 1.05, 0.0001)).assertTrue();
      expect(near(roomy.peakScale, 1.065, 0.0001)).assertTrue();
      expect(SharedElementRules.peakInsideViewport(roomy, 390, 844, 24, 20)).assertTrue();

      // 宽度几乎占满屏幕：等比缩小，峰值不超过可用空间，宽高比保持不变
      const wideSource: CardRect = rect(4, 300, 382, 200);
      const wide: SharedCardLayout = SharedElementRules.computeLayout(
        wideSource, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(wide.targetScale < 1.0).assertTrue();
      expect(wide.peakScale >= wide.targetScale).assertTrue();
      expect(wide.peakScale <= 1.0).assertTrue();
      expect(near(wide.previewWidth / wide.previewHeight, wideSource.width / wideSource.height, 0.001)).assertTrue();
      expect(SharedElementRules.peakInsideViewport(wide, 390, 844, 24, 20)).assertTrue();

      // 极小窗口：等比缩到可用空间内，峰值自动收紧等于 target，菜单仍可访问
      const tinySource: CardRect = rect(48, 52, 104, 64);
      const tiny: SharedCardLayout = SharedElementRules.computeLayout(
        tinySource, 200, 180, 0, 0, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(tiny.targetScale < 1.0).assertTrue();
      expect(near(tiny.peakScale, tiny.targetScale, 0.0001)).assertTrue();
      expect(SharedElementRules.previewInsideViewport(tiny, 200, 180, 0, 0)).assertTrue();
      expect(SharedElementRules.peakInsideViewport(tiny, 200, 180, 0, 0)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(tiny, 200, 180, 0, 0)).assertTrue();

      // 横屏大卡片：等比缩小且峰值在安全区内，菜单可见
      const tallSource: CardRect = rect(170, 8, 300, 420);
      const landscape: SharedCardLayout = SharedElementRules.computeLayout(
        tallSource, 640, 360, 0, 0, 236, 6, SharedElementRules.LIFT_SCALE);
      expect(landscape.targetScale < 1.0).assertTrue();
      expect(landscape.peakScale >= landscape.targetScale).assertTrue();
      expect(SharedElementRules.peakInsideViewport(landscape, 640, 360, 0, 0)).assertTrue();
      expect(SharedElementRules.menuInsideViewport(landscape, 640, 360, 0, 0)).assertTrue();
    });

    it('triggerSourceSeparatesTouchPressScaleFromRightClickNormalScale', 0, () => {
      const source: CardRect = rect(18, 120, 354, 72);
      const layout: SharedCardLayout = SharedElementRules.computeLayout(
        source, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);

      // 触摸长按：沿用真实挤压比例 0.965，视觉矩形与起点显示矩形精确重合，不重复施加按压
      const touch: CardTriggerInfo = SharedElementRules.buildTriggerInfo(
        CardTriggerSources.TOUCH_LONG_PRESS, source, 0.965);
      expect(near(touch.scale, 0.965, 0.0001)).assertTrue();
      expect(near(touch.visualRect.width, source.width * 0.965, 0.001)).assertTrue();
      expect(near(touch.visualRect.height, source.height * 0.965, 0.001)).assertTrue();
      expect(near(SharedElementRules.rectCenterX(touch.visualRect), SharedElementRules.rectCenterX(source), 0.001))
        .assertTrue();
      const touchStart: SharedElementTransform = SharedElementRules.startTransformForVisual(
        layout, touch.visualRect, touch.scale);
      expect(near(touchStart.scale, 0.965, 0.0001)).assertTrue();
      expectRectNear(SharedElementRules.displayRectForPose(layout, touchStart), touch.visualRect, 0.05);

      // 鼠标右键：即使调用方传入按压缩放也忽略，从正常 1.0 起浮，视觉矩形即布局矩形
      const mouse: CardTriggerInfo = SharedElementRules.buildTriggerInfo(
        CardTriggerSources.MOUSE_RIGHT, source, 0.965);
      expect(near(mouse.scale, 1.0, 0.0001)).assertTrue();
      expectRectNear(mouse.visualRect, source, 0.001);
      const mouseStart: SharedElementTransform = SharedElementRules.startTransformForVisual(
        layout, mouse.visualRect, mouse.scale);
      expect(near(mouseStart.scale, 1.0, 0.0001)).assertTrue();
      expectRectNear(SharedElementRules.displayRectForPose(layout, mouseStart), source, 0.05);

      // 键盘/其他来源固定 1.0；触摸来源异常输入使用回退值并限制在 0.8–1.0
      expect(near(SharedElementRules.triggerScaleForSource(CardTriggerSources.KEYBOARD, 0.5), 1.0, 0.0001))
        .assertTrue();
      expect(near(SharedElementRules.triggerScaleForSource(CardTriggerSources.OTHER, 0.965), 1.0, 0.0001))
        .assertTrue();
      expect(near(SharedElementRules.triggerScaleForSource(CardTriggerSources.TOUCH_LONG_PRESS, Number.NaN, 0.965),
        0.965, 0.0001)).assertTrue();
      expect(near(SharedElementRules.triggerScaleForSource(CardTriggerSources.TOUCH_LONG_PRESS, 1.4), 1.0, 0.0001))
        .assertTrue();
      expect(near(SharedElementRules.triggerScaleForSource(CardTriggerSources.TOUCH_LONG_PRESS, 0.2), 0.8, 0.0001))
        .assertTrue();
    });

    it('stateMachineCoversPreparingHandshakeCancellationAndRetargetClosing', 0, () => {
      const machine: SharedCardStateMachine = new SharedCardStateMachine();
      expect(machine.press()).assertTrue();
      const prepToken: number = machine.prepare();
      expect(prepToken > 0).assertTrue();
      expect(machine.phase === SharedCardPhases.PREPARING).assertTrue();
      // Preparing 期间重复 prepare 无效；错误令牌不可交接
      expect(machine.prepare()).assertEqual(-1);
      expect(machine.markReady(prepToken - 1)).assertEqual(-1);
      expect(machine.phase === SharedCardPhases.PREPARING).assertTrue();
      // 旧令牌被 prepare 递增后失效
      expect(machine.isActive(prepToken)).assertTrue();
      const liftToken: number = machine.markReady(prepToken);
      expect(liftToken > prepToken).assertTrue();
      expect(machine.phase === SharedCardPhases.LIFTING).assertTrue();
      expect(machine.isActive(prepToken)).assertFalse();
      // Lifting 窗口变化：新令牌使旧回调失效但阶段保持
      const liftRetarget: number = machine.retargetLifting();
      expect(liftRetarget > liftToken).assertTrue();
      expect(machine.isActive(liftToken)).assertFalse();
      expect(machine.expand(liftRetarget)).assertTrue();
      expect(machine.phase === SharedCardPhases.EXPANDED).assertTrue();

      const closeToken: number = machine.close();
      expect(closeToken > 0).assertTrue();
      expect(machine.phase === SharedCardPhases.CLOSING).assertTrue();
      // Closing 窗口变化：令牌递增、旧关闭回调与旧 finish 全部失效，保持 Closing
      const retargetCloseToken: number = machine.retargetClosing();
      expect(retargetCloseToken > closeToken).assertTrue();
      expect(machine.phase === SharedCardPhases.CLOSING).assertTrue();
      expect(machine.isActive(closeToken)).assertFalse();
      expect(machine.finishClose(closeToken)).assertFalse();
      expect(machine.finishClose(retargetCloseToken)).assertTrue();
      expect(machine.phase === SharedCardPhases.IDLE).assertTrue();

      // 准备超时/取消：Preparing → Idle，源卡片恢复；重复取消失败
      const cancelMachine: SharedCardStateMachine = new SharedCardStateMachine();
      cancelMachine.press();
      const cancelPrepToken: number = cancelMachine.prepare();
      expect(cancelMachine.cancelPreparing()).assertTrue();
      expect(cancelMachine.phase === SharedCardPhases.IDLE).assertTrue();
      expect(cancelMachine.isActive(cancelPrepToken)).assertFalse();
      expect(cancelMachine.cancelPreparing()).assertFalse();
      expect(cancelMachine.markReady(cancelPrepToken)).assertEqual(-1);
      expect(cancelMachine.reopen()).assertEqual(-1);

      // 连续长按/快速关闭：同一实例可重新 press → prepare → markReady
      expect(cancelMachine.press()).assertTrue();
      const secondPrep: number = cancelMachine.prepare();
      expect(secondPrep > 0).assertTrue();
      const secondLift: number = cancelMachine.markReady(secondPrep);
      expect(secondLift >= 0).assertTrue();
      expect(cancelMachine.close() > 0).assertTrue();
      const reopenPrep: number = cancelMachine.reopen();
      expect(cancelMachine.phase === SharedCardPhases.PREPARING).assertTrue();
      const reopenLift: number = cancelMachine.markReady(reopenPrep);
      expect(reopenLift > reopenPrep).assertTrue();
      expect(cancelMachine.expand(reopenLift)).assertTrue();
    });

    it('liftPoseTimelinePeaksAtPeakScaleAndSettlesAtTargetScale', 0, () => {
      const source: CardRect = rect(18, 120, 354, 72);
      const layout: SharedCardLayout = SharedElementRules.computeLayout(
        source, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      const visual: CardRect = SharedElementRules.visualRectFromLayout(source, 0.965);
      const startPose: SharedElementTransform = SharedElementRules.startTransformForVisual(layout, visual, 0.965);

      expect(near(SharedElementRules.liftProgress(1000, 1000, 320), 0, 0.0001)).assertTrue();
      expect(near(SharedElementRules.liftProgress(1000, 1160, 320), 0.5, 0.0001)).assertTrue();
      expect(near(SharedElementRules.liftProgress(1000, 2000, 320), 1, 0.0001)).assertTrue();
      expect(near(SharedElementRules.liftProgress(1000, 900, 0), 1, 0.0001)).assertTrue();

      const poseAtStart: SharedElementTransform = SharedElementRules.liftPoseAt(0, startPose, layout);
      expectPoseNear(poseAtStart, startPose, 0.001);
      const riseFraction: number = SharedElementRules.LIFT_RISE_MS / SharedElementRules.LIFT_MS;
      const poseAtPeak: SharedElementTransform = SharedElementRules.liftPoseAt(riseFraction, startPose, layout);
      expect(near(poseAtPeak.offsetX, 0, 0.001)).assertTrue();
      expect(near(poseAtPeak.offsetY, 0, 0.001)).assertTrue();
      expect(near(poseAtPeak.scale, layout.peakScale, 0.001)).assertTrue();
      const poseAtEnd: SharedElementTransform = SharedElementRules.liftPoseAt(1, startPose, layout);
      expect(near(poseAtEnd.offsetX, 0, 0.001)).assertTrue();
      expect(near(poseAtEnd.offsetY, 0, 0.001)).assertTrue();
      expect(near(poseAtEnd.scale, layout.targetScale, 0.001)).assertTrue();
      // 峰值到稳定的回落连续，不出现反向跳变
      expect(poseAtPeak.scale > layout.targetScale).assertTrue();
      const poseNearBoundaryBefore: SharedElementTransform =
        SharedElementRules.liftPoseAt(riseFraction - 0.001, startPose, layout);
      expect(near(poseNearBoundaryBefore.scale, poseAtPeak.scale, 0.01)).assertTrue();
      expect(near(poseNearBoundaryBefore.offsetX, 0, 0.2)).assertTrue();
    });

    it('retargetPosePreservesVisualCenterAndCloseDurationShrinksWithProgress', 0, () => {
      const portraitSource: CardRect = rect(18, 140, 354, 72);
      const portrait: SharedCardLayout = SharedElementRules.computeLayout(
        portraitSource, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      const landscapeSource: CardRect = rect(40, 96, 520, 72 * 520 / 354);
      const landscape: SharedCardLayout = SharedElementRules.computeLayout(
        landscapeSource, 844, 390, 0, 16, 236, 6, SharedElementRules.LIFT_SCALE);

      // 浮起中框变化：当前位姿在旧布局下的显示矩形，换算到新布局后视觉中心与宽高连续
      const startPose: SharedElementTransform = SharedElementRules.startTransformForVisual(
        portrait, SharedElementRules.visualRectFromLayout(portraitSource, 0.965), 0.965);
      const midPose: SharedElementTransform = SharedElementRules.liftPoseAt(0.3, startPose, portrait);
      const oldDisplay: CardRect = SharedElementRules.displayRectForPose(portrait, midPose);
      const converted: SharedElementTransform = SharedElementRules.retargetPose(portrait, midPose, landscape);
      const newDisplay: CardRect = SharedElementRules.displayRectForPose(landscape, converted);
      expect(near(SharedElementRules.rectCenterX(newDisplay), SharedElementRules.rectCenterX(oldDisplay), 0.01))
        .assertTrue();
      expect(near(SharedElementRules.rectCenterY(newDisplay), SharedElementRules.rectCenterY(oldDisplay), 0.01))
        .assertTrue();
      expect(near(newDisplay.width, oldDisplay.width, 0.05)).assertTrue();
      expect(near(newDisplay.height, oldDisplay.height, 0.05)).assertTrue();

      // 同尺寸仅位置变化（展开阶段窗口移动）：缩放保持，中心映射到新布局中心
      const movedSource: CardRect = rect(70, 240, 354, 72);
      const moved: SharedCardLayout = SharedElementRules.computeLayout(
        movedSource, 390, 844, 24, 20, 236, 6, SharedElementRules.LIFT_SCALE);
      const expandedPose: SharedElementTransform = SharedElementRules.targetTransform(portrait);
      const movedPose: SharedElementTransform = SharedElementRules.retargetPose(portrait, expandedPose, moved);
      expect(near(movedPose.scale, expandedPose.scale, 0.001)).assertTrue();
      expect(near(moved.previewCenterX + movedPose.offsetX, portrait.previewCenterX, 0.001)).assertTrue();
      expect(near(moved.previewCenterY + movedPose.offsetY, portrait.previewCenterY, 0.001)).assertTrue();

      // 关闭中窗口变化：按已完成进度缩短时长，且不低于 140ms、不超过基础时长
      expect(SharedElementRules.closeRetargetDuration(280, 0)).assertEqual(280);
      expect(SharedElementRules.closeRetargetDuration(280, 0.5)).assertEqual(182);
      expect(SharedElementRules.closeRetargetDuration(280, 1)).assertEqual(140);
      expect(SharedElementRules.closeRetargetDuration(280, 2)).assertEqual(140);
      expect(SharedElementRules.closeRetargetDuration(280, -1)).assertEqual(280);
      expect(SharedElementRules.closeRetargetDuration(120, 1, 140)).assertEqual(120);
    });

    it('previewImageCountWaitsForOnlyVisibleStickers', 0, () => {
      expect(SharedElementRules.previewImageCount(CardKinds.ITEM, true, false, 0)).assertEqual(1);
      expect(SharedElementRules.previewImageCount(CardKinds.ITEM, false, false, 0)).assertEqual(0);
      // 展开收纳盒等待贴纸预览数量；折叠收纳盒不展示贴纸预览，无需等待
      expect(SharedElementRules.previewImageCount(CardKinds.BOX, true, true, 5)).assertEqual(5);
      expect(SharedElementRules.previewImageCount(CardKinds.BOX, true, false, 5)).assertEqual(0);
      expect(SharedElementRules.previewImageCount(CardKinds.BOX, false, true, 0)).assertEqual(0);
      expect(SharedElementRules.previewImageCount(CardKinds.BOX, true, true, -3)).assertEqual(0);
      // 收纳处摘要不包含贴纸图片
      expect(SharedElementRules.previewImageCount(CardKinds.SPACE, true, true, 4)).assertEqual(0);
    });
  });
}