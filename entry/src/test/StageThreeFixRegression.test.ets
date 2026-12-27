import { describe, it, expect } from '@ohos/hypium';
import { CollapseRules } from '../main/ets/common/CollapseRules';
import { CardRefreshRules } from '../main/ets/common/CardRefreshRules';
import {
  CardMenuLayout,
  CardMenuRestTransform,
  CardMenuRules,
  DockAlignmentRules
} from '../main/ets/common/CardMenuRules';
import { BoxSummary, CardKinds, CardRect, SpaceWithBoxes } from '../main/ets/common/Types';

function buildBox(id: string, name: string, sortOrder: number): BoxSummary {
  return {
    id: id,
    spaceId: 'space-1',
    spaceName: '卧室',
    name: name,
    codeLabel: `B${sortOrder}`,
    colorTag: '#D97742',
    locationNote: '衣柜上层',
    nfcUid: '',
    nfcBoundAt: 0,
    sortOrder: sortOrder,
    createdAt: 1,
    updatedAt: 2,
    itemCount: 3,
    alertCount: 1,
    previewStickers: ['s1.png', 's2.png']
  };
}

function buildSpace(boxes: Array<BoxSummary>): SpaceWithBoxes {
  return {
    id: 'space-1',
    name: '卧室',
    iconKey: 'house',
    accentColor: '#D97742',
    sortOrder: 0,
    nfcUid: '',
    nfcBoundAt: 0,
    createdAt: 1,
    updatedAt: 2,
    boxes: boxes,
    totalItems: 6
  };
}

function verifyTopStartDockAlignment(trackW: number, trackH: number): void {
  const track: CardRect = { x: 20, y: 700, width: trackW, height: trackH };
  const slotW: number = (trackW - 66) / 4;
  const rightPaneX: number = (trackW + 66) / 2;
  const buttons: Array<CardRect> = [
    { x: track.x + 8, y: track.y + 4, width: slotW - 18, height: 58 },
    { x: track.x + 8 + slotW, y: track.y + 4, width: slotW - 18, height: 58 },
    { x: track.x + rightPaneX + 8, y: track.y + 4, width: slotW - 18, height: 58 },
    { x: track.x + rightPaneX + 8 + slotW, y: track.y + 4, width: slotW - 18, height: 58 }
  ];
  const minW: number = Math.min(buttons[0].width, buttons[1].width, buttons[2].width, buttons[3].width);
  const pillW: number = DockAlignmentRules.pillWidthForSlot(minW, 1.18);
  const pillH: number = 48;
  const buttonCentersX: Array<number> = [];
  const buttonCentersY: Array<number> = [];
  const renderedCentersX: Array<number> = [];
  let renderedCenterY: number = 0;
  for (let i = 0; i < buttons.length; i++) {
    const local: CardRect = {
      x: buttons[i].x - track.x,
      y: buttons[i].y - track.y,
      width: buttons[i].width,
      height: buttons[i].height
    };
    const cx: number = DockAlignmentRules.centerX(local);
    const cy: number = DockAlignmentRules.centerY(local);
    buttonCentersX.push(cx);
    buttonCentersY.push(cy);
    const paneOriginX: number = DockAlignmentRules.paneOrigin(i, rightPaneX);
    const localLeft: number = DockAlignmentRules.localPillLeft(i, cx, rightPaneX, pillW);
    const pillCenterX: number = DockAlignmentRules.renderedCenterX(paneOriginX, localLeft, pillW);
    renderedCentersX.push(pillCenterX);
    const pillTop: number = DockAlignmentRules.pillTop(cy, pillH);
    renderedCenterY = DockAlignmentRules.renderedCenterY(pillTop, pillH);
    expect(DockAlignmentRules.withinAlignmentTolerance(cx, cy, pillCenterX, renderedCenterY, 1)).assertTrue();
  }
  expect(DockAlignmentRules.uniformVerticalCenter(buttonCentersY)).assertTrue();
  expect(DockAlignmentRules.maxHorizontalDeviation(buttonCentersX, renderedCentersX) <= 1).assertTrue();
  expect(DockAlignmentRules.maxVerticalDeviation(buttonCentersY[0], renderedCenterY) <= 1).assertTrue();
}

export default function stageThreeFixRegressionTest() {
  describe('StageThreeFixRegression', () => {
    it('dockTopStartRenderingAlignsPillCentersWithinOneVp', 0, () => {
      // 360 宽手机、400 宽窄窗口与 720 宽横屏/宽屏：TopStart 定位后胶囊中心均与按钮中心重合
      verifyTopStartDockAlignment(320, 66);
      verifyTopStartDockAlignment(380, 66);
      verifyTopStartDockAlignment(680, 66);
      // 回归：若仍用 Alignment.Start 垂直居中再加 pillTop 位移，垂直偏移约 9vp，必须判定为不通过
      const buttonCenterY: number = 33;
      const doubleOffsetCenterY: number = buttonCenterY + 9;
      expect(DockAlignmentRules.withinAlignmentTolerance(0, buttonCenterY, 0, doubleOffsetCenterY, 1)).assertFalse();
      expect(DockAlignmentRules.withinAlignmentTolerance(0, buttonCenterY, 0.4, buttonCenterY + 0.4, 1)).assertTrue();
    });

    it('collapsePruneHandlesDeletedRestoredIdsAndDebounceWindow', 0, () => {
      expect(CollapseRules.PERSIST_DEBOUNCE_MS >= 300 && CollapseRules.PERSIST_DEBOUNCE_MS <= 500).assertTrue();
      // 删除后清理不存在的 ID，保留仍存在的展开状态并去重
      const pruned: Array<string> = CollapseRules.prune(['s1', 'deleted', 'b2', 's1', ''], ['s1', 's2', 'b2']);
      expect(pruned.join(',')).assertEqual('s1,b2');
      // 备份恢复后全部 ID 都失效时清理为空
      expect(CollapseRules.prune(['old-space', 'old-box'], ['new-space']).length).assertEqual(0);
      // 数据为空时清理为空，不保留长期无效展开 ID
      expect(CollapseRules.prune(['old-space', 'old-box'], []).length).assertEqual(0);
      // 比较顺序变化视为发生变化，防止仅写部分状态时漏判
      expect(CollapseRules.sameIds(['s1', 's2'], ['s1', 's2'])).assertTrue();
      expect(CollapseRules.sameIds(['s1', 's2'], ['s2', 's1'])).assertFalse();
      expect(CollapseRules.sameIds(['s1'], ['s1', 's2'])).assertFalse();
    });

    it('spaceRenderKeyUpdatesWhenChildBoxesChangeWithSameCountsAndTotals', 0, () => {
      const first: BoxSummary = buildBox('box-1', '常用药', 0);
      const second: BoxSummary = buildBox('box-2', '备用零件', 1);
      const baseSpace: SpaceWithBoxes = buildSpace([first, second]);
      const baseKey: string = CardRefreshRules.spaceKey(baseSpace, false);
      // 无变化时 Key 稳定，未受影响收纳处不会重建
      expect(CardRefreshRules.spaceKey(buildSpace([buildBox('box-1', '常用药', 0), buildBox('box-2', '备用零件', 1)]), false))
        .assertEqual(baseKey);
      // 盒数量与物品总数不变，只改名称
      const renamed: BoxSummary = buildBox('box-1', '感冒药', 0);
      expect(CardRefreshRules.spaceKey(buildSpace([renamed, second]), false) === baseKey).assertFalse();
      // 同级排序变化
      const reordered: SpaceWithBoxes = buildSpace([second, first]);
      expect(CardRefreshRules.spaceKey(reordered, false) === baseKey).assertFalse();
      // 贴纸替换 / 临期状态变化
      const stickerChanged: BoxSummary = buildBox('box-1', '常用药', 0);
      stickerChanged.previewStickers = ['s9.png'];
      expect(CardRefreshRules.spaceKey(buildSpace([stickerChanged, second]), false) === baseKey).assertFalse();
      const alertChanged: BoxSummary = buildBox('box-1', '常用药', 0);
      alertChanged.alertCount = 0;
      expect(CardRefreshRules.spaceKey(buildSpace([alertChanged, second]), false) === baseKey).assertFalse();
      // 获得焦点时仍通过 Key 更新高亮状态
      expect(CardRefreshRules.spaceKey(baseSpace, true) === baseKey).assertFalse();
    });

    it('cardMenuCenterGeometryMatchesFoldedAndExpandedTriggerRects', 0, () => {
      // 折叠收纳盒：原摘要高 72，预览高 148，起始必须按中心对齐并分别按宽高比例缩放
      const foldedRect: CardRect = { x: 30, y: 300, width: 300, height: 72 };
      const layout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, foldedRect, 360, 760, 20, 20, CardMenuRules.MENU_DEFAULT_WIDTH, 8
      );
      const rest: CardMenuRestTransform = CardMenuRules.previewTransform(foldedRect, layout);
      const targetCenterX: number = CardMenuRules.previewCenterX(layout);
      const targetCenterY: number = CardMenuRules.previewCenterY(layout);
      expect(Math.abs(targetCenterX + rest.offsetX - CardMenuRules.rectCenterX(foldedRect)) < 0.001).assertTrue();
      expect(Math.abs(targetCenterY + rest.offsetY - CardMenuRules.rectCenterY(foldedRect)) < 0.001).assertTrue();
      expect(Math.abs(rest.scaleX * layout.previewWidth - foldedRect.width) < 0.001).assertTrue();
      expect(Math.abs(rest.scaleY * layout.previewHeight - foldedRect.height) < 0.001).assertTrue();
      expect(CardMenuRules.isCompactBoxSource(CardKinds.BOX, foldedRect.height)).assertTrue();
      expect(CardMenuRules.preferCompactBoxPreview(CardKinds.BOX, foldedRect.height,
        layout.previewWidth, layout.previewHeight)).assertTrue();
      // 关闭后重新计算同一几何，保持对称，不产生位置跳动
      const closeRest: CardMenuRestTransform = CardMenuRules.previewTransform(foldedRect, layout);
      expect(closeRest.offsetY).assertEqual(rest.offsetY);
      expect(closeRest.scaleY).assertEqual(rest.scaleY);

      // 展开收纳盒：实际触发区域高度 180 使用完整预览，不误用紧凑摘要
      const expandedRect: CardRect = { x: 30, y: 260, width: 300, height: 180 };
      const expandedLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, expandedRect, 360, 760, 20, 20, CardMenuRules.MENU_DEFAULT_WIDTH, 8
      );
      expect(CardMenuRules.isCompactBoxSource(CardKinds.BOX, expandedRect.height)).assertFalse();
      expect(CardMenuRules.preferCompactBoxPreview(CardKinds.BOX, expandedRect.height,
        expandedLayout.previewWidth, expandedLayout.previewHeight)).assertFalse();
      const expandedRest: CardMenuRestTransform = CardMenuRules.previewTransform(expandedRect, expandedLayout);
      expect(Math.abs(CardMenuRules.previewCenterY(expandedLayout) + expandedRest.offsetY -
        CardMenuRules.rectCenterY(expandedRect)) < 0.001).assertTrue();

      // 收纳处摘要触发（高约 52）预览高 116：中心对齐且宽高比例缩放
      const spaceRect: CardRect = { x: 18, y: 420, width: 324, height: 52 };
      const spaceLayout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.SPACE, spaceRect, 360, 760, 20, 20, CardMenuRules.MENU_DEFAULT_WIDTH, 6
      );
      const spaceRest: CardMenuRestTransform = CardMenuRules.previewTransform(spaceRect, spaceLayout);
      expect(Math.abs(spaceRest.scaleY * spaceLayout.previewHeight - spaceRect.height) < 0.001).assertTrue();
      expect(Math.abs(CardMenuRules.previewCenterX(spaceLayout) + spaceRest.offsetX -
        CardMenuRules.rectCenterX(spaceRect)) < 0.001).assertTrue();
    });

    it('smallWindowLayoutKeepsPreviewInsideScreenAndUsesCompactBoxPreview', 0, () => {
      const rect: CardRect = { x: 16, y: 140, width: 220, height: 72 };
      const screenW: number = 240;
      const screenH: number = 360;
      const safeTop: number = 12;
      const safeBottom: number = 12;
      const layout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, rect, screenW, screenH, safeTop, safeBottom, CardMenuRules.MENU_DEFAULT_WIDTH, 8
      );
      expect(layout.previewX >= CardMenuRules.MENU_MARGIN - 0.001).assertTrue();
      expect(layout.previewX + layout.previewWidth <= screenW - CardMenuRules.MENU_MARGIN + 0.001).assertTrue();
      expect(layout.previewY >= safeTop + CardMenuRules.MENU_MARGIN - 0.001).assertTrue();
      expect(layout.previewY + layout.previewHeight <= screenH - safeBottom - CardMenuRules.MENU_MARGIN + 0.001).assertTrue();
      expect(layout.menuY >= safeTop + CardMenuRules.MENU_MARGIN - 0.001).assertTrue();
      expect(layout.menuY + layout.maxMenuHeight <= screenH - safeBottom - CardMenuRules.MENU_MARGIN + 0.001).assertTrue();
      expect(CardMenuRules.preferCompactBoxPreview(CardKinds.BOX, rect.height,
        layout.previewWidth, layout.previewHeight)).assertTrue();
      // 真正按宽高比例缩放，不因窄窗口产生横向裁剪
      const rest: CardMenuRestTransform = CardMenuRules.previewTransform(rect, layout);
      expect(Math.abs(rest.scaleX * layout.previewWidth - rect.width) < 0.001).assertTrue();
      expect(Math.abs(rest.scaleY * layout.previewHeight - rect.height) < 0.001).assertTrue();
    });
  });
}