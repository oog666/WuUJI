import { describe, it, expect } from '@ohos/hypium';
import { CollapseRules } from '../main/ets/common/CollapseRules';
import { DockAlignmentRules, CardMenuRules } from '../main/ets/common/CardMenuRules';
import { InteractionTimingRules } from '../main/ets/common/InteractionTimingRules';
import { CardKinds, CardRect } from '../main/ets/common/Types';

function localRect(track: CardRect, relX: number, relY: number, width: number, height: number): CardRect {
  return {
    x: track.x + relX,
    y: track.y + relY,
    width: width,
    height: height
  };
}

export default function stageThreeUiRulesTest() {
  describe('StageThreeUiRules', () => {
    it('collapseStateRoundTripsDeduplicatesAndTogglesById', 0, () => {
      const encoded: string = CollapseRules.encode(['sp-1', 'sp-2', 'sp-1', '', 'sp-3']);
      expect(encoded).assertEqual('["sp-1","sp-2","sp-3"]');
      const decoded: Array<string> = CollapseRules.decode(encoded);
      expect(decoded.join(',')).assertEqual('sp-1,sp-2,sp-3');
      // 损坏数据/非数组安全退化为空
      expect(CollapseRules.decode('').length).assertEqual(0);
      expect(CollapseRules.decode('not-json').length).assertEqual(0);
      expect(CollapseRules.decode('{"a":1}').length).assertEqual(0);
      expect(CollapseRules.decode('[1,2,null]').length).assertEqual(0);
      // 多次切换保持独立展开，不修改原数组
      const base: Array<string> = ['sp-1'];
      const opened: Array<string> = CollapseRules.toggle(base, 'sp-2');
      expect(base.join(',')).assertEqual('sp-1');
      expect(opened.join(',')).assertEqual('sp-1,sp-2');
      const openedBox: Array<string> = CollapseRules.toggle(['box-a'], 'box-b');
      expect(openedBox.join(',')).assertEqual('box-a,box-b');
      const closed: Array<string> = CollapseRules.toggle(opened, 'sp-1');
      expect(closed.join(',')).assertEqual('sp-2');
      // 连续快速展开/折叠最终状态与逐次结果一致
      let rapid: Array<string> = [];
      for (let i = 0; i < 6; i++) {
        rapid = CollapseRules.toggle(rapid, 'sp-x');
      }
      expect(rapid.length).assertEqual(0);
      const expandAgain: Array<string> = CollapseRules.expand(['sp-1'], 'sp-1');
      expect(expandAgain.join(',')).assertEqual('sp-1');
      const expandedNew: Array<string> = CollapseRules.expand(expandAgain, 'sp-9');
      expect(expandedNew.join(',')).assertEqual('sp-1,sp-9');
      expect(CollapseRules.isExpanded(expandedNew, 'sp-9')).assertTrue();
      expect(CollapseRules.isExpanded(expandedNew, 'missing')).assertFalse();
    });

    it('dockPillCentersAlignWithMeasuredButtonRectsInLocalCoordinates', 0, () => {
      // 模拟 360 宽窗口：Dock 轨道位于 y=700，宽 320，安全区导致整体偏移不影响局部坐标
      const track: CardRect = { x: 20, y: 700, width: 320, height: 66 };
      // 中央 NFC 槽：66 宽，左右窗格各 127；4 个按钮因容器间距实际宽度 58，位置非整数
      const centerSlot: CardRect = localRect(track, 127, 0, 66, 66);
      const buttons: Array<CardRect> = [
        localRect(track, 16, 4, 58, 58),
        localRect(track, 82, 4, 58, 58),
        localRect(track, 196, 4, 58, 58),
        localRect(track, 262, 4, 58, 58)
      ];
      const pillWidth: number = DockAlignmentRules.pillWidthForSlot(58, 1.18);
      const verticalCenters: Array<number> = [];
      const rightPaneX: number = centerSlot.x - track.x + centerSlot.width;
      for (let i = 0; i < buttons.length; i++) {
        const local: CardRect = {
          x: buttons[i].x - track.x,
          y: buttons[i].y - track.y,
          width: buttons[i].width,
          height: buttons[i].height
        };
        const buttonCenterX: number = DockAlignmentRules.centerX(local);
        const buttonCenterY: number = DockAlignmentRules.centerY(local);
        verticalCenters.push(buttonCenterY);
        // 核心关系：胶囊左坐标 = 按钮中心 X - 胶囊宽度 / 2
        const localLeft: number = DockAlignmentRules.localPillLeft(i, buttonCenterX, rightPaneX, pillWidth);
        const paneOrigin: number = DockAlignmentRules.paneOrigin(i, rightPaneX);
        const trackLeft: number = paneOrigin + localLeft;
        expect(DockAlignmentRules.horizontallyCentered(trackLeft, pillWidth, buttonCenterX)).assertTrue();
        // 胶囊上坐标 = 按钮中心高度 - 胶囊高度 / 2
        const pillTop: number = DockAlignmentRules.pillTop(buttonCenterY, 48);
        expect(Math.abs(pillTop + 24 - buttonCenterY) < 0.001).assertTrue();
        // 拉伸以中心为原点，中心不偏移
        const stretchedWidth: number = pillWidth * 1.18;
        const stretchedLeft: number = DockAlignmentRules.scaledCenterX(trackLeft, pillWidth) - stretchedWidth / 2;
        expect(DockAlignmentRules.horizontallyCentered(stretchedLeft, stretchedWidth, buttonCenterX)).assertTrue();
      }
      expect(DockAlignmentRules.uniformVerticalCenter(verticalCenters)).assertTrue();
      // 左窗格从轨道 0 开始，右窗格从 NFC 槽右边缘开始，左右对称
      expect(DockAlignmentRules.paneOrigin(0, rightPaneX)).assertEqual(0);
      expect(DockAlignmentRules.paneOrigin(1, rightPaneX)).assertEqual(0);
      expect(DockAlignmentRules.paneOrigin(2, rightPaneX)).assertEqual(rightPaneX);
      expect(DockAlignmentRules.paneOrigin(3, rightPaneX)).assertEqual(rightPaneX);
      expect(Math.abs(127 - (320 - rightPaneX)) < 0.001).assertTrue();
    });

    it('dockPillWidthIsUniformAndRecalculatedForResizedWindow', 0, () => {
      const narrowPill: number = DockAlignmentRules.pillWidthForSlot(58, 1.18);
      const widePill: number = DockAlignmentRules.pillWidthForSlot(118, 1.18);
      expect(narrowPill > 24).assertTrue();
      expect(widePill > narrowPill).assertTrue();
      // 同一组按钮测量宽度统一用于所有 Tab 的胶囊，视觉宽度一致
      const widths: Array<number> = [58, 58, 58, 58];
      let minWidth: number = widths[0];
      for (let i = 1; i < widths.length; i++) {
        if (widths[i] < minWidth) {
          minWidth = widths[i];
        }
      }
      expect(DockAlignmentRules.pillWidthForSlot(minWidth, 1.18)).assertEqual(narrowPill);
      // 小宽度安全处理
      expect(DockAlignmentRules.pillWidthForSlot(0, 1.18)).assertEqual(0);
      expect(DockAlignmentRules.pillWidthForSlot(20, 1.18)).assertEqual(16);
      // 窗口从 360 变为 720 后中心随之重算，而非沿用旧值
      const oldCenter: number = DockAlignmentRules.centerX(localRect({ x: 0, y: 0, width: 360, height: 66 }, 88, 4, 58, 58));
      const newCenter: number = DockAlignmentRules.centerX(localRect({ x: 0, y: 0, width: 720, height: 66 }, 178, 4, 118, 58));
      expect(Math.abs(newCenter - oldCenter) > 50).assertTrue();
    });

    it('nativeLongPressTimingMatchesDesignAndStagesOverlap', 0, () => {
      // 第六轮加强节奏：按压 100–130ms / 0.96–0.97 → 浮起 300–340ms（1.065 峰值 → 1.05）→ 模糊 280–320ms / 遮罩 260–300ms → 菜单延迟 60–80ms + 进入 240–280ms → 关闭 260–300ms
      expect(InteractionTimingRules.CARD_PRESS_MS).assertEqual(120);
      expect(InteractionTimingRules.CARD_PRESS_MS >= 100 && InteractionTimingRules.CARD_PRESS_MS <= 130).assertTrue();
      expect(InteractionTimingRules.CARD_PRESS_SCALE).assertEqual(0.965);
      expect(InteractionTimingRules.CARD_PRESS_SCALE >= 0.96 && InteractionTimingRules.CARD_PRESS_SCALE <= 0.97).assertTrue();
      expect(InteractionTimingRules.CARD_POP_MS).assertEqual(320);
      expect(InteractionTimingRules.CARD_POP_RISE_MS + InteractionTimingRules.CARD_POP_SETTLE_MS)
        .assertEqual(InteractionTimingRules.CARD_POP_MS);
      expect(InteractionTimingRules.CARD_POP_MS >= 300 && InteractionTimingRules.CARD_POP_MS <= 340).assertTrue();
      expect(InteractionTimingRules.CARD_POP_SCALE).assertEqual(1.05);
      expect(InteractionTimingRules.CARD_POP_PEAK_SCALE).assertEqual(1.065);
      expect(InteractionTimingRules.MENU_ENTER_MS).assertEqual(260);
      expect(InteractionTimingRules.MENU_ENTER_MS >= 240 && InteractionTimingRules.MENU_ENTER_MS <= 280).assertTrue();
      expect(InteractionTimingRules.MENU_START_DELAY_MS).assertEqual(70);
      expect(InteractionTimingRules.MENU_START_DELAY_MS >= 60 && InteractionTimingRules.MENU_START_DELAY_MS <= 80)
        .assertTrue();
      expect(InteractionTimingRules.MENU_BACKDROP_MS).assertEqual(300);
      expect(InteractionTimingRules.MENU_BACKDROP_MS >= 280 && InteractionTimingRules.MENU_BACKDROP_MS <= 320)
        .assertTrue();
      expect(InteractionTimingRules.MENU_SCRIM_MS).assertEqual(280);
      expect(InteractionTimingRules.MENU_SCRIM_MS >= 260 && InteractionTimingRules.MENU_SCRIM_MS <= 300).assertTrue();
      expect(InteractionTimingRules.MENU_EXIT_MS).assertEqual(280);
      expect(InteractionTimingRules.MENU_EXIT_MS >= 260 && InteractionTimingRules.MENU_EXIT_MS <= 300).assertTrue();
      expect(InteractionTimingRules.MENU_ENTER_OFFSET_Y).assertEqual(8);
      expect(InteractionTimingRules.MENU_ENTER_OFFSET_Y >= 6 && InteractionTimingRules.MENU_ENTER_OFFSET_Y <= 10)
        .assertTrue();
      // 菜单延迟 70ms 启动、持续 260ms，与卡片浮起 320ms / 模糊 300ms 重叠，整体 330ms 内完成且不逐项等待
      expect(InteractionTimingRules.menuEnterEndMs()).assertEqual(330);
      expect(InteractionTimingRules.menuEnterEndMs() <= InteractionTimingRules.CARD_POP_MS + 20).assertTrue();
      expect(InteractionTimingRules.overlapEnterTotalMs()).assertEqual(330);
      // 折叠动画仍位于 220–280ms 区间，默认 240ms
      expect(InteractionTimingRules.COLLAPSE_MS >= InteractionTimingRules.COLLAPSE_MIN_MS).assertTrue();
      expect(InteractionTimingRules.COLLAPSE_MS <= InteractionTimingRules.COLLAPSE_MAX_MS).assertTrue();
      expect(InteractionTimingRules.clampCollapseMs(100)).assertEqual(220);
      expect(InteractionTimingRules.clampCollapseMs(500)).assertEqual(280);
      expect(InteractionTimingRules.clampCollapseMs(Number.NaN)).assertEqual(240);
      // 折叠收纳盒卡片较矮时，长按预览仍保持可读高度；展开态沿用原卡片高度
      expect(CardMenuRules.previewHeightFor(CardKinds.BOX, 72)).assertEqual(148);
      expect(CardMenuRules.previewHeightFor(CardKinds.BOX, 180)).assertEqual(180);
      expect(CardMenuRules.previewHeightFor(CardKinds.SPACE, 72)).assertEqual(116);
    });
  });
}