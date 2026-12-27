import { describe, it, expect } from '@ohos/hypium';
import {
  CardMenuAction,
  CardMenuActionIds,
  CardMenuLayout,
  CardMenuRules,
  DockRules
} from '../main/ets/common/CardMenuRules';
import { CardKinds, CardRect } from '../main/ets/common/Types';

function findAction(actions: Array<CardMenuAction>, id: string): CardMenuAction | null {
  for (let i = 0; i < actions.length; i++) {
    if (actions[i].id === id) {
      return actions[i];
    }
  }
  return null;
}

export default function interactionRulesTest() {
  describe('InteractionRules', () => {
    it('dockStretchTiersAndCenterSlotRules', 0, () => {
      expect(DockRules.stretchForStep(0)).assertEqual(1.0);
      expect(DockRules.stretchForStep(1)).assertEqual(1.08);
      expect(DockRules.stretchForStep(-1)).assertEqual(1.08);
      expect(DockRules.stretchForStep(2)).assertEqual(1.14);
      expect(DockRules.stretchForStep(3)).assertEqual(1.18);
      expect(DockRules.stretchForStep(-5)).assertEqual(1.18);

      // 0/1 在 NFC 左侧，2/3 在右侧：同侧不穿越中央 NFC 槽，跨侧必须走窗格裁剪切换
      expect(DockRules.crossesCenterSlot(0, 1)).assertFalse();
      expect(DockRules.crossesCenterSlot(2, 3)).assertFalse();
      expect(DockRules.crossesCenterSlot(1, 2)).assertTrue();
      expect(DockRules.crossesCenterSlot(0, 3)).assertTrue();
      expect(DockRules.crossesCenterSlot(3, 0)).assertTrue();
      expect(DockRules.crossesCenterSlot(2, 1)).assertTrue();
      expect(DockRules.sameSide(0, 1)).assertTrue();
      expect(DockRules.sameSide(1, 2)).assertFalse();
    });

    it('cardMenuActionSetsPerKindAndDangerFlags', 0, () => {
      const space: Array<CardMenuAction> = CardMenuRules.spaceActions();
      const box: Array<CardMenuAction> = CardMenuRules.boxActions();
      const item: Array<CardMenuAction> = CardMenuRules.itemActions();
      expect(space.length).assertEqual(6);
      expect(box.length).assertEqual(8);
      expect(item.length).assertEqual(11);

      // 收纳处：无移动/标签管理；收纳盒支持移动与标签管理；物品支持移动但不含标签管理
      expect(findAction(space, CardMenuActionIds.MOVE) === null).assertTrue();
      expect(findAction(space, CardMenuActionIds.TAGS) === null).assertTrue();
      expect(findAction(box, CardMenuActionIds.MOVE) !== null).assertTrue();
      expect(findAction(box, CardMenuActionIds.TAGS) !== null).assertTrue();
      expect(findAction(item, CardMenuActionIds.MOVE) !== null).assertTrue();
      expect(findAction(item, CardMenuActionIds.TAGS) === null).assertTrue();

      // 每类最后一项均为删除且仅有删除标记为危险操作
      expect(space[space.length - 1].id).assertEqual(CardMenuActionIds.DELETE);
      expect(box[box.length - 1].id).assertEqual(CardMenuActionIds.DELETE);
      expect(item[item.length - 1].id).assertEqual(CardMenuActionIds.DELETE);
      for (let i = 0; i < box.length; i++) {
        const a: CardMenuAction = box[i];
        expect(a.danger).assertEqual(a.id === CardMenuActionIds.DELETE);
      }
      expect(CardMenuRules.actionsForKind(CardKinds.SPACE).length).assertEqual(6);
      expect(CardMenuRules.actionsForKind(CardKinds.BOX).length).assertEqual(8);
      expect(CardMenuRules.actionsForKind(CardKinds.ITEM).length).assertEqual(11);
      expect(CardMenuRules.isDangerousAction(CardKinds.ITEM, CardMenuActionIds.DELETE)).assertTrue();
      expect(CardMenuRules.isDangerousAction(CardKinds.ITEM, CardMenuActionIds.EDIT)).assertFalse();
      expect(CardMenuRules.isDangerousAction(CardKinds.BOX, 'invalid_action')).assertFalse();
    });

    it('menuHeightAndPreviewHeightRules', 0, () => {
      expect(CardMenuRules.estimateMenuHeight(7)).assertEqual(7 * 44 + 16);
      expect(CardMenuRules.estimateMenuHeight(0)).assertEqual(CardMenuRules.MENU_CHROME_HEIGHT);
      expect(CardMenuRules.previewHeightFor(CardKinds.SPACE, 260)).assertEqual(116);
      expect(CardMenuRules.previewHeightFor(CardKinds.BOX, 180)).assertEqual(180);
      expect(CardMenuRules.previewHeightFor(CardKinds.ITEM, 150)).assertEqual(150);
      expect(CardMenuRules.previewHeightFor(CardKinds.BOX, 0)).assertEqual(1);
    });

    it('layoutKeepsPreviewAndMenuInsideSafeScreenWithoutOverlap', 0, () => {
      const screenW: number = 390;
      const screenH: number = 844;
      const safeTop: number = 44;
      const safeBottom: number = 24;
      const rect: CardRect = { x: 20, y: 300, width: 170, height: 210 };
      const kinds: Array<string> = [CardKinds.SPACE, CardKinds.BOX, CardKinds.ITEM];
      const counts: Array<number> = [6, 8, 7];
      for (let k = 0; k < kinds.length; k++) {
        const layout: CardMenuLayout = CardMenuRules.computeLayout(
          kinds[k], rect, screenW, screenH, safeTop, safeBottom, CardMenuRules.MENU_DEFAULT_WIDTH, counts[k]);
        expect(layout.previewWidth).assertEqual(170);
        expect(layout.previewHeight).assertEqual(kinds[k] === CardKinds.SPACE ? 116 : 210);
        expect(layout.previewX >= 12).assertTrue();
        expect(layout.previewX + layout.previewWidth <= screenW - 12 + 0.001).assertTrue();
        expect(layout.previewY >= safeTop + 12).assertTrue();
        expect(layout.menuWidth >= 160 && layout.menuWidth <= 236).assertTrue();
        expect(layout.menuX >= 12).assertTrue();
        expect(layout.menuX + layout.menuWidth <= screenW - 12 + 0.001).assertTrue();
        expect(layout.menuY >= safeTop + 12 - 0.001).assertTrue();
        expect(layout.menuY + layout.maxMenuHeight <= screenH - safeBottom - 12 + 0.001).assertTrue();
        expect(layout.maxMenuHeight > 0).assertTrue();
        expect(layout.maxMenuHeight <= CardMenuRules.estimateMenuHeight(counts[k]) + 0.001).assertTrue();
        // 菜单与预览不重叠（中间保持 MENU_GAP 间距）
        if (layout.placedBelow) {
          expect(layout.menuY >= layout.previewY + layout.previewHeight + 10 - 0.001).assertTrue();
        } else {
          expect(layout.menuY + layout.maxMenuHeight <= layout.previewY - 10 + 0.001).assertTrue();
        }
      }
    });

    it('layoutAdaptsToCardNearBottomAndSmallScreens', 0, () => {
      const screenW: number = 390;
      const screenH: number = 844;
      const bottomRect: CardRect = { x: 12, y: 640, width: 170, height: 180 };
      const bottomLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, bottomRect, screenW, screenH, 44, 24, 236, 7);
      // 靠近底部时应尽量在上方放置菜单或让位，仍保持在安全区域内
      expect(bottomLayout.menuY >= 44 + 12 - 0.001).assertTrue();
      expect(bottomLayout.menuY + bottomLayout.maxMenuHeight <= screenH - 24 - 12 + 0.001).assertTrue();
      expect(bottomLayout.previewY >= 44 + 12 - 0.001).assertTrue();
      expect(bottomLayout.previewY + bottomLayout.previewHeight <= screenH - 24 - 12 + 0.001).assertTrue();

      // 窄屏 / 矮屏：菜单宽度收缩到安全宽度，高度不足时被截断为可滚动高度
      const smallRect: CardRect = { x: 30, y: 160, width: 260, height: 150 };
      const small: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, smallRect, 300, 480, 60, 20, 236, 8);
      expect(small.previewWidth).assertEqual(260);
      expect(small.menuWidth <= 300 - 24 + 0.001).assertTrue();
      expect(small.menuWidth >= 160).assertTrue();
      expect(small.menuY >= 60 + 12 - 0.001).assertTrue();
      expect(small.menuY + small.maxMenuHeight <= 480 - 20 - 12 + 0.001).assertTrue();
      expect(small.maxMenuHeight < CardMenuRules.estimateMenuHeight(8)).assertTrue();
      expect(small.maxMenuHeight >= 60 - 0.001).assertTrue();
    });
  });
}