import { describe, it, expect } from '@ohos/hypium';
import { CollapseRules } from '../main/ets/common/CollapseRules';
import {
  CardMenuLayout,
  CardMenuLayoutModes,
  CardMenuRules
} from '../main/ets/common/CardMenuRules';
import { CardRefreshRules } from '../main/ets/common/CardRefreshRules';
import { BoxCardModel, SpaceCardModel } from '../main/ets/common/HomeCardModels';
import { BoxSummary, CardKinds, CardRect, SpaceWithBoxes } from '../main/ets/common/Types';

function buildBox(id: string, spaceId: string, spaceName: string, name: string, sortOrder: number,
  alertCount: number = 0, itemCount: number = 2, stickers: Array<string> = []): BoxSummary {
  return {
    id: id,
    spaceId: spaceId,
    name: name,
    codeLabel: id.toUpperCase(),
    colorTag: '#B08968',
    locationNote: '上层左侧',
    nfcUid: '',
    nfcBoundAt: 0,
    sortOrder: sortOrder,
    createdAt: 1,
    updatedAt: 2,
    spaceName: spaceName,
    itemCount: itemCount,
    alertCount: alertCount,
    previewStickers: stickers
  };
}

function buildSpace(id: string, name: string, boxes: Array<BoxSummary>, totalItems: number): SpaceWithBoxes {
  return {
    id: id,
    name: name,
    iconKey: 'house',
    accentColor: '#B08968',
    sortOrder: 1,
    nfcUid: '',
    nfcBoundAt: 0,
    createdAt: 1,
    updatedAt: 2,
    boxes: boxes,
    totalItems: totalItems
  };
}

function expectInsideShadowSafeArea(layout: CardMenuLayout, screenW: number, screenH: number,
  safeTop: number, safeBottom: number): void {
  const insetX: number = CardMenuRules.MENU_MARGIN + CardMenuRules.VISUAL_SHADOW_INSET_X;
  const insetY: number = CardMenuRules.MENU_MARGIN + CardMenuRules.VISUAL_SHADOW_INSET_Y;
  expect(layout.previewX >= insetX - 0.001).assertTrue();
  expect(layout.previewX + layout.previewWidth <= screenW - insetX + 0.001).assertTrue();
  expect(layout.previewY >= safeTop + insetY - 0.001).assertTrue();
  expect(layout.previewY + layout.previewHeight <= screenH - safeBottom - insetY + 0.001).assertTrue();
  expect(layout.menuX >= insetX - 0.001).assertTrue();
  expect(layout.menuX + layout.menuWidth <= screenW - insetX + 0.001).assertTrue();
  expect(layout.menuY >= safeTop + insetY - 0.001).assertTrue();
  expect(layout.menuY + layout.maxMenuHeight <= screenH - safeBottom - insetY + 0.001).assertTrue();
  if (layout.placedBelow) {
    expect(layout.menuY >= layout.previewY + layout.previewHeight + CardMenuRules.MENU_GAP - 0.001).assertTrue();
  } else {
    expect(layout.menuY + layout.maxMenuHeight <= layout.previewY - CardMenuRules.MENU_GAP + 0.001).assertTrue();
  }
}

export default function stageFourInteractionRegressionTest() {
  describe('StageFourInteractionRegression', () => {
    it('layoutModesAdaptToNarrowAndTinyWindowsWithShadowSafeInsets', 0, () => {
      expect(CardMenuRules.layoutMode(390, 844, 44, 24)).assertEqual(CardMenuLayoutModes.NORMAL);
      expect(CardMenuRules.layoutMode(300, 480, 60, 20)).assertEqual(CardMenuLayoutModes.COMPACT);
      expect(CardMenuRules.layoutMode(200, 180, 20, 10)).assertEqual(CardMenuLayoutModes.MINIMAL);
      // 阴影/缩放安全边距足以容纳 18vp 阴影 + 6vp 垂直偏移，且菜单阴影不超过安全边距
      expect(CardMenuRules.SHADOW_EXTENT_X).assertEqual(18);
      expect(CardMenuRules.SHADOW_EXTENT_Y).assertEqual(24);
      expect(CardMenuRules.MENU_MARGIN + CardMenuRules.VISUAL_SHADOW_INSET_X >=
        CardMenuRules.SHADOW_EXTENT_X).assertTrue();
      expect(CardMenuRules.MENU_MARGIN + CardMenuRules.VISUAL_SHADOW_INSET_Y >=
        CardMenuRules.SHADOW_EXTENT_Y).assertTrue();
      expect(CardMenuRules.MENU_MARGIN + CardMenuRules.VISUAL_SHADOW_INSET_X > 0).assertTrue();

      // 极小窗口：切到 minimal 单行摘要，预览/菜单均缩进阴影安全边距且不重叠、菜单可滚动可达
      const tinyRect: CardRect = { x: 8, y: 44, width: 120, height: 120 };
      const tiny: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, tinyRect, 200, 180, 20, 10, CardMenuRules.MENU_DEFAULT_WIDTH, 8);
      expect(tiny.mode).assertEqual(CardMenuLayoutModes.MINIMAL);
      expect(tiny.previewHeight <= CardMenuRules.MINIMAL_PREVIEW_HEIGHT).assertTrue();
      expect(tiny.previewHeight > 0).assertTrue();
      expect(tiny.previewWidth > 0).assertTrue();
      expect(tiny.menuWidth <= 200 - 40 + 0.001).assertTrue();
      expect(tiny.menuItemHeight).assertEqual(36);
      expect(tiny.previewPadding).assertEqual(8);
      expect(tiny.previewImageSize).assertEqual(18);
      expect(tiny.titleFontSize).assertEqual(11);
      expect(tiny.maxMenuHeight > 0).assertTrue();
      expect(tiny.maxMenuHeight < 8 * tiny.menuItemHeight + CardMenuRules.MENU_CHROME_HEIGHT).assertTrue();
      expectInsideShadowSafeArea(tiny, 200, 180, 20, 10);

      // 普通手机窗口保持完整模式与 44vp 菜单项高度
      const normalRect: CardRect = { x: 20, y: 280, width: 170, height: 180 };
      const normal: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.BOX, normalRect, 390, 844, 44, 24, CardMenuRules.MENU_DEFAULT_WIDTH, 8);
      expect(normal.mode).assertEqual(CardMenuLayoutModes.NORMAL);
      expect(normal.menuItemHeight).assertEqual(44);
      expect(normal.titleFontSize).assertEqual(15);
      expect(normal.previewPadding).assertEqual(14);
      expectInsideShadowSafeArea(normal, 390, 844, 44, 24);
    });

    it('compactLayoutCapsTallItemPreviewAndReusesSameGeometry', 0, () => {
      const rect: CardRect = { x: 10, y: 120, width: 200, height: 220 };
      const layout: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, rect, 280, 400, 20, 10, CardMenuRules.MENU_DEFAULT_WIDTH, 7);
      expect(layout.mode).assertEqual(CardMenuLayoutModes.COMPACT);
      expect(layout.previewHeight <= CardMenuRules.COMPACT_PREVIEW_CAP_HEIGHT + 0.001).assertTrue();
      expect(layout.previewHeight > 0).assertTrue();
      expect(layout.previewWidth > 0).assertTrue();
      expect(layout.menuItemHeight).assertEqual(40);
      expect(layout.titleFontSize).assertEqual(13);
      expect(layout.maxMenuHeight > 0).assertTrue();
      expectInsideShadowSafeArea(layout, 280, 400, 20, 10);

      // 紧凑/极小窗口内收纳盒始终使用紧凑摘要预览，并跳过不必要的高度计算
      expect(CardMenuRules.preferCompactBoxPreview(CardKinds.BOX, 72, 300, 148,
        CardMenuLayoutModes.NORMAL)).assertTrue();
      expect(CardMenuRules.preferCompactBoxPreview(CardKinds.BOX, 180, 300, 180,
        CardMenuLayoutModes.NORMAL)).assertFalse();
      expect(CardMenuRules.preferCompactBoxPreview(CardKinds.BOX, 180, 300, 180,
        CardMenuLayoutModes.COMPACT)).assertTrue();
      expect(CardMenuRules.preferCompactBoxPreview(CardKinds.SPACE, 72, 300, 148,
        CardMenuLayoutModes.COMPACT)).assertFalse();

      // 同一输入布局稳定相等，窗口变化/模式变化时能被识别并触发重排
      const same: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, rect, 280, 400, 20, 10, CardMenuRules.MENU_DEFAULT_WIDTH, 7);
      expect(CardMenuRules.sameLayout(layout, same)).assertTrue();
      const resized: CardMenuLayout = CardMenuRules.computeLayout(
        CardKinds.ITEM, { x: 10, y: 120, width: 240, height: 220 }, 360, 400, 20, 10,
        CardMenuRules.MENU_DEFAULT_WIDTH, 7);
      expect(CardMenuRules.sameLayout(layout, resized)).assertFalse();
      const fallback: CardMenuLayout = CardMenuRules.fallbackLayout();
      expect(fallback.maxMenuHeight).assertEqual(0);
      expect(CardMenuRules.sameLayout(layout, fallback)).assertFalse();
    });

    it('responsiveCardModelsUpdateLocallyAndPreserveExpandedStateAndOrder', 0, () => {
      const boxA: BoxSummary = buildBox('box-a', 'sp-1', '卧室', '收纳盒 A', 1, 0, 2);
      const boxB: BoxSummary = buildBox('box-b', 'sp-1', '卧室', '收纳盒 B', 2, 1, 3);
      const space: SpaceWithBoxes = buildSpace('sp-1', '卧室', [boxA, boxB], 5);
      const model: SpaceCardModel = new SpaceCardModel(space, true, ['box-b']);
      expect(model.expanded).assertTrue();
      expect(model.boxCount).assertEqual(2);
      expect(model.totalItems).assertEqual(5);
      expect(model.alertCount).assertEqual(1);
      const modelA: BoxCardModel = model.boxes[0];
      const modelB: BoxCardModel = model.boxes[1];
      expect(modelA.id).assertEqual('box-a');
      expect(modelB.id).assertEqual('box-b');
      expect(modelA.expanded).assertFalse();
      expect(modelB.expanded).assertTrue();

      // 盒数/物品总数不变，仅盒 A 改名与贴纸变化：复用同一 BoxCardModel，仅盒 A 内容更新
      const boxA2: BoxSummary = buildBox('box-a', 'sp-1', '卧室', '收纳盒 A 改名', 1, 0, 2, ['a.png']);
      const space2: SpaceWithBoxes = buildSpace('sp-1', '卧室', [boxA2, boxB], 5);
      model.sync(space2, true, ['box-b']);
      expect(model.boxes[0] === modelA).assertTrue();
      expect(model.boxes[1] === modelB).assertTrue();
      expect(modelA.box.name).assertEqual('收纳盒 A 改名');
      expect(modelA.box.previewStickers.length).assertEqual(1);
      expect(modelB.box === boxB).assertTrue();
      expect(modelB.expanded).assertTrue();
      expect(modelA.expanded).assertFalse();

      // 盒 B 临期数变化：更新 B 模型并同步父摘要 alertCount；连续快速展开可同时保留多个展开项
      const boxB2: BoxSummary = buildBox('box-b', 'sp-1', '卧室', '收纳盒 B', 2, 4, 3);
      const space3: SpaceWithBoxes = buildSpace('sp-1', '卧室', [boxA2, boxB2], 5);
      model.sync(space3, true, ['box-b', 'box-a']);
      expect(model.alertCount).assertEqual(4);
      expect(modelB.box.alertCount).assertEqual(4);
      expect(modelA.expanded).assertTrue();
      expect(modelB.expanded).assertTrue();
      expect(model.boxes[0] === modelA).assertTrue();

      // 排序变化：ForEach 数据数组重排但复用既有模型对象，不销毁重建
      const space4: SpaceWithBoxes = buildSpace('sp-1', '卧室', [boxB2, boxA2], 5);
      model.sync(space4, true, ['box-b', 'box-a']);
      expect(model.boxes.length).assertEqual(2);
      expect(model.boxes[0] === modelB).assertTrue();
      expect(model.boxes[1] === modelA).assertTrue();
      expect(modelA.expanded).assertTrue();
      expect(modelB.expanded).assertTrue();

      // 收纳处改名：同一组子盒对象继续复用，摘要更新
      const space5: SpaceWithBoxes = buildSpace('sp-1', '主卧', [boxB2, boxA2], 5);
      model.sync(space5, true, ['box-b', 'box-a']);
      expect(model.space.name).assertEqual('主卧');
      expect(model.boxes[0] === modelB).assertTrue();
      expect(model.boxes[1] === modelA).assertTrue();
    });

    it('refreshRulesDetectChildChangesWithSameBoxCountAndTotalItems', 0, () => {
      const boxA: BoxSummary = buildBox('box-a', 'sp-1', '卧室', '收纳盒 A', 1, 0, 2);
      const boxB: BoxSummary = buildBox('box-b', 'sp-1', '卧室', '收纳盒 B', 2, 1, 3);
      const base: SpaceWithBoxes = buildSpace('sp-1', '卧室', [boxA, boxB], 5);
      const baseKey: string = CardRefreshRules.spaceKey(base, false);
      const baseSummary: string = CardRefreshRules.spaceSummaryKey(base);

      // 数量与物品总数不变，仅名称/贴纸变化：外层 full key 必须变化，摘要 key 保持不变（由子模型局部刷新）
      const renamed: BoxSummary = buildBox('box-a', 'sp-1', '卧室', '收纳盒 A2', 1, 0, 2, ['x.png']);
      const renamedSpace: SpaceWithBoxes = buildSpace('sp-1', '卧室', [renamed, boxB], 5);
      expect(CardRefreshRules.spaceKey(renamedSpace, false) === baseKey).assertFalse();
      expect(CardRefreshRules.spaceSummaryKey(renamedSpace) === baseSummary).assertTrue();
      expect(CardRefreshRules.boxFingerprint(renamed) === CardRefreshRules.boxFingerprint(boxA)).assertFalse();

      // 排序交换：子顺序 key 变化
      const reordered: SpaceWithBoxes = buildSpace('sp-1', '卧室', [boxB, boxA], 5);
      expect(CardRefreshRules.boxesOrderKey(reordered.boxes) ===
        CardRefreshRules.boxesOrderKey(base.boxes)).assertFalse();
      expect(CardRefreshRules.spaceKey(reordered, false) === baseKey).assertFalse();

      // 收纳盒移动跨收纳处（spaceId/spaceName 变化）：指纹必须变化
      const moved: BoxSummary = buildBox('box-a', 'sp-2', '书房', '收纳盒 A', 1, 0, 2);
      expect(CardRefreshRules.boxFingerprint(moved) === CardRefreshRules.boxFingerprint(boxA)).assertFalse();
    });

    it('startupSnapshotGuardKeepsExpandedIdsUntilValidSnapshotAndRetryBackoffIsBounded', 0, () => {
      const saved: Array<string> = ['sp-1', 'box-1'];
      // 启动快照未成功提交（homeSnapshotLoaded=false）时，不得用空列表清理偏好
      const beforeLoad: Array<string> = CollapseRules.pruneWhenSnapshotLoaded(saved, [], false);
      expect(beforeLoad.join(',')).assertEqual('sp-1,box-1');
      // 有效快照提交后，清理已不存在的展开 ID，兼容删除/备份恢复
      const afterLoad: Array<string> = CollapseRules.pruneWhenSnapshotLoaded(saved, ['sp-1', 'box-2'], true);
      expect(afterLoad.join(',')).assertEqual('sp-1');
      expect(CollapseRules.pruneWhenSnapshotLoaded(saved, [], true).length).assertEqual(0);
      // 归一化去重与顺序保持
      expect(CollapseRules.pruneWhenSnapshotLoaded(['sp-1', 'sp-2', 'sp-1', ''], ['sp-2', 'sp-1'], true).join(','))
        .assertEqual('sp-1,sp-2');

      // flush 失败重试退避：600ms 起指数增长、有上限且非法输入安全回退
      expect(CollapseRules.PERSIST_DEBOUNCE_MS >= 300 && CollapseRules.PERSIST_DEBOUNCE_MS <= 500).assertTrue();
      expect(CollapseRules.persistRetryDelayMs(1)).assertEqual(600);
      expect(CollapseRules.persistRetryDelayMs(2)).assertEqual(1200);
      expect(CollapseRules.persistRetryDelayMs(3)).assertEqual(2400);
      expect(CollapseRules.persistRetryDelayMs(4)).assertEqual(4800);
      expect(CollapseRules.persistRetryDelayMs(99) <= 5000).assertTrue();
      expect(CollapseRules.persistRetryDelayMs(99) >= 600).assertTrue();
      expect(CollapseRules.persistRetryDelayMs(Number.NaN)).assertEqual(600);
      expect(CollapseRules.persistRetryDelayMs(Number.POSITIVE_INFINITY)).assertEqual(600);
    });
  });
}