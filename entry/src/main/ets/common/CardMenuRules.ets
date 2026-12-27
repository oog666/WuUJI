import { FeatureGate, FeatureKeys } from './FeatureGate';
import { CardKinds, CardRect } from './Types';

/**
 * 二级卡片菜单的纯规则：菜单项定义、预览与菜单布局计算、适配屏幕边缘与上下空间。
 * 不依赖任何系统能力，便于本地单测覆盖。
 */

export class CardMenuActionIds {
  static readonly MORE: string = 'more';
  static readonly LESS: string = 'less';
  static readonly TAKE: string = 'take';
  static readonly LOAN: string = 'loan';
  static readonly RETURN: string = 'return';
  static readonly EDIT: string = 'edit';
  static readonly MOVE: string = 'move';
  static readonly SORT: string = 'sort';
  static readonly TOP: string = 'top';
  static readonly BOTTOM: string = 'bottom';
  static readonly TAGS: string = 'tags';
  static readonly INSPECT: string = 'inspect';
  static readonly DELETE: string = 'delete';
}

export interface CardMenuAction {
  id: string;
  label: string;
  icon: string;
  danger: boolean;
}

export interface CardMenuLayout {
  previewX: number;
  previewY: number;
  previewWidth: number;
  previewHeight: number;
  menuX: number;
  menuY: number;
  menuWidth: number;
  maxMenuHeight: number;
  placedBelow: boolean;
  /** normal / compact / minimal，用于自适应预览内容与菜单密度 */
  mode: string;
  previewPadding: number;
  menuItemHeight: number;
  previewImageSize: number;
  titleFontSize: number;
}

export class CardMenuLayoutModes {
  static readonly NORMAL: string = 'normal';
  static readonly COMPACT: string = 'compact';
  static readonly MINIMAL: string = 'minimal';
}

/** 预览层在浮起/回位动画起止帧相对目标布局的变换（缩放以预览中心为原点） */
export interface CardMenuRestTransform {
  offsetX: number;
  offsetY: number;
  scaleX: number;
  scaleY: number;
}

export class CardMenuRules {
  /** 收纳处卡片：编辑、排序、置顶/置底、查看详情、删除 */
  static spaceActions(): Array<CardMenuAction> {
    const list: Array<CardMenuAction> = [
      CardMenuRules.action(CardMenuActionIds.EDIT, '编辑收纳处', 'edit', false),
      CardMenuRules.action(CardMenuActionIds.SORT, '调整排序', 'sort', false),
      CardMenuRules.action(CardMenuActionIds.TOP, '置顶', 'top', false),
      CardMenuRules.action(CardMenuActionIds.BOTTOM, '置底', 'bottom', false),
      CardMenuRules.action(CardMenuActionIds.INSPECT, '查看详情', 'inspect', false),
      CardMenuRules.action(CardMenuActionIds.DELETE, '删除收纳处', 'delete', true)
    ];
    return list;
  }

  /** 收纳盒卡片：编辑、移动收纳盒、排序、置顶/置底、NFC 与贴纸、查看详情、删除 */
  static boxActions(): Array<CardMenuAction> {
    const list: Array<CardMenuAction> = [
      CardMenuRules.action(CardMenuActionIds.EDIT, '编辑收纳盒', 'edit', false),
      CardMenuRules.action(CardMenuActionIds.MOVE, '移动收纳盒', 'move', false),
      CardMenuRules.action(CardMenuActionIds.SORT, '调整排序', 'sort', false),
      CardMenuRules.action(CardMenuActionIds.TOP, '置顶', 'top', false),
      CardMenuRules.action(CardMenuActionIds.BOTTOM, '置底', 'bottom', false),
      CardMenuRules.action(CardMenuActionIds.TAGS, 'NFC 与贴纸', 'tags', false),
      CardMenuRules.action(CardMenuActionIds.INSPECT, '查看详情', 'inspect', false),
      CardMenuRules.action(CardMenuActionIds.DELETE, '删除收纳盒', 'delete', true)
    ];
    return list;
  }

  /** 物品贴纸卡片：编辑、移动物品、排序、置顶/置底、查看详情、删除 */
  static itemActions(active: boolean = false): Array<CardMenuAction> {
    const list: Array<CardMenuAction> = [
      CardMenuRules.action(CardMenuActionIds.EDIT, '编辑物品', 'edit', false),
      CardMenuRules.action(CardMenuActionIds.MOVE, '移动物品', 'move', false),
      CardMenuRules.action(CardMenuActionIds.SORT, '调整排序', 'sort', false),
      CardMenuRules.action(CardMenuActionIds.TOP, '置顶', 'top', false),
      CardMenuRules.action(CardMenuActionIds.BOTTOM, '置底', 'bottom', false),
      CardMenuRules.action(CardMenuActionIds.INSPECT, '查看详情', 'inspect', false),
      CardMenuRules.action(CardMenuActionIds.DELETE, '删除物品', 'delete', true)
    ];
    list.splice(1, 0, CardMenuRules.action(CardMenuActionIds.MORE, '数量 +1', 'top', false),
      CardMenuRules.action(CardMenuActionIds.LESS, '数量 -1', 'bottom', false));
    if (FeatureGate.isEnabled(FeatureKeys.LOAN_TRACKING)) {
      if (active) list.splice(3, 0, CardMenuRules.action(CardMenuActionIds.RETURN, '归还', 'move', false));
      else list.splice(3, 0, CardMenuRules.action(CardMenuActionIds.TAKE, '标记取出', 'move', false),
        CardMenuRules.action(CardMenuActionIds.LOAN, '标记借出', 'move', false));
    }
    return list;
  }

  static actionsForKind(kind: string, active: boolean = false): Array<CardMenuAction> {
    if (kind === CardKinds.SPACE) {
      return CardMenuRules.spaceActions();
    }
    if (kind === CardKinds.BOX) {
      return CardMenuRules.boxActions();
    }
    return CardMenuRules.itemActions(active);
  }

  static isDangerousAction(kind: string, actionId: string): boolean {
    const actions: Array<CardMenuAction> = CardMenuRules.actionsForKind(kind);
    for (let i = 0; i < actions.length; i++) {
      if (actions[i].id === actionId) {
        return actions[i].danger;
      }
    }
    return false;
  }

  private static action(id: string, label: string, icon: string, danger: boolean): CardMenuAction {
    const item: CardMenuAction = { id: id, label: label, icon: icon, danger: danger };
    return item;
  }

  /** 收纳处预览使用紧凑摘要卡片的高度（vp），其余卡片沿用原卡片测量高度 */
  static readonly COMPACT_SPACE_PREVIEW_HEIGHT: number = 116;
  static readonly COMPACT_BOX_PREVIEW_HEIGHT: number = 148;
  static readonly COMPACT_BOX_SOURCE_MAX_HEIGHT: number = 112;
  static readonly PREVIEW_SCALE_MIN: number = 0.2;
  static readonly PREVIEW_SCALE_MAX: number = 4.0;
  static readonly MENU_DEFAULT_WIDTH: number = 236;
  static readonly MENU_GAP: number = 10;
  static readonly MENU_MARGIN: number = 12;
  /** 阴影/缩放可视化安全内缩：水平总边距 20vp，垂直总边距 24vp（覆盖 18vp 阴影 + 6vp 偏移） */
  static readonly VISUAL_SHADOW_INSET_X: number = 8;
  static readonly VISUAL_SHADOW_INSET_Y: number = 12;
  static readonly SHADOW_EXTENT_X: number = 18;
  static readonly SHADOW_EXTENT_Y: number = 24;
  static readonly MENU_ITEM_HEIGHT: number = 44;
  static readonly MENU_CHROME_HEIGHT: number = 16;
  static readonly MENU_MIN_HEIGHT: number = 150;
  static readonly MINIMAL_PREVIEW_HEIGHT: number = 44;
  static readonly COMPACT_PREVIEW_CAP_HEIGHT: number = 132;
  static readonly TINY_WINDOW_MAX_W: number = 180;
  static readonly TINY_WINDOW_MAX_H: number = 260;
  static readonly COMPACT_WINDOW_MAX_W: number = 300;
  static readonly COMPACT_WINDOW_MAX_H: number = 420;

  static fallbackLayout(): CardMenuLayout {
    const layout: CardMenuLayout = {
      previewX: 0,
      previewY: 0,
      previewWidth: 1,
      previewHeight: 1,
      menuX: 0,
      menuY: 0,
      menuWidth: CardMenuRules.MENU_DEFAULT_WIDTH,
      maxMenuHeight: 0,
      placedBelow: true,
      mode: CardMenuLayoutModes.NORMAL,
      previewPadding: 14,
      menuItemHeight: CardMenuRules.MENU_ITEM_HEIGHT,
      previewImageSize: 30,
      titleFontSize: 15
    };
    return layout;
  }

  /** 判断两次布局是否一致（用于窗口变化时避免无意义重排与动画） */
  static sameLayout(a: CardMenuLayout, b: CardMenuLayout): boolean {
    const eps: number = 0.01;
    return Math.abs(a.previewX - b.previewX) <= eps &&
      Math.abs(a.previewY - b.previewY) <= eps &&
      Math.abs(a.previewWidth - b.previewWidth) <= eps &&
      Math.abs(a.previewHeight - b.previewHeight) <= eps &&
      Math.abs(a.menuX - b.menuX) <= eps &&
      Math.abs(a.menuY - b.menuY) <= eps &&
      Math.abs(a.menuWidth - b.menuWidth) <= eps &&
      Math.abs(a.maxMenuHeight - b.maxMenuHeight) <= eps &&
      a.placedBelow === b.placedBelow &&
      a.mode === b.mode &&
      a.previewPadding === b.previewPadding &&
      a.menuItemHeight === b.menuItemHeight &&
      a.previewImageSize === b.previewImageSize &&
      a.titleFontSize === b.titleFontSize;
  }

  static layoutMode(screenW: number, screenH: number, safeTop: number, safeBottom: number): string {
    const insetX: number = CardMenuRules.MENU_MARGIN + CardMenuRules.VISUAL_SHADOW_INSET_X;
    const insetY: number = CardMenuRules.MENU_MARGIN + CardMenuRules.VISUAL_SHADOW_INSET_Y;
    const usableW: number = Math.max(0, Math.max(1, screenW) - insetX * 2);
    const usableH: number = Math.max(0,
      Math.max(1, screenH) - Math.max(0, safeTop) - Math.max(0, safeBottom) - insetY * 2);
    if (usableW < CardMenuRules.TINY_WINDOW_MAX_W || usableH < CardMenuRules.TINY_WINDOW_MAX_H) {
      return CardMenuLayoutModes.MINIMAL;
    }
    if (usableW < CardMenuRules.COMPACT_WINDOW_MAX_W || usableH < CardMenuRules.COMPACT_WINDOW_MAX_H) {
      return CardMenuLayoutModes.COMPACT;
    }
    return CardMenuLayoutModes.NORMAL;
  }

  static estimateMenuHeight(actionCount: number): number {
    return actionCount * CardMenuRules.MENU_ITEM_HEIGHT + CardMenuRules.MENU_CHROME_HEIGHT;
  }

  static previewHeightFor(kind: string, cardHeight: number): number {
    if (cardHeight <= 0) {
      return 1;
    }
    if (kind === CardKinds.SPACE) {
      return CardMenuRules.COMPACT_SPACE_PREVIEW_HEIGHT;
    }
    if (kind === CardKinds.BOX) {
      // 折叠态收纳盒卡片较矮：预览卡保持可读高度，避免预览内容挤压溢出
      return Math.max(CardMenuRules.COMPACT_BOX_PREVIEW_HEIGHT, cardHeight);
    }
    return Math.max(1, cardHeight);
  }

  /** 折叠收纳盒（矮卡片）使用紧凑摘要预览，展开态使用完整预览 */
  static isCompactBoxSource(kind: string, cardHeight: number): boolean {
    return kind === CardKinds.BOX && cardHeight > 0 &&
      cardHeight <= CardMenuRules.COMPACT_BOX_SOURCE_MAX_HEIGHT;
  }

  /** 折叠来源优先紧凑摘要；小窗口预览被压到较小时也切到紧凑摘要，避免内容溢出 */
  static preferCompactBoxPreview(kind: string, cardHeight: number, previewWidth: number,
    previewHeight: number, mode: string = CardMenuLayoutModes.NORMAL): boolean {
    if (kind !== CardKinds.BOX) {
      return false;
    }
    return mode !== CardMenuLayoutModes.NORMAL || CardMenuRules.isCompactBoxSource(kind, cardHeight) ||
      previewWidth < 180 || previewHeight < CardMenuRules.COMPACT_BOX_PREVIEW_HEIGHT;
  }

  /**
   * 长按浮起/回位动画的统一几何：
   * 预览层放在 layout.previewX/Y，缩放原点固定为预览中心；
   * 起始时用原始矩形中心与预览中心之差计算 translate，并按宽高比例分别计算 scaleX/scaleY，
   * 使预览层在视觉上精确覆盖原始触发矩形（居中），关闭时还原同一几何。
   */
  static rectCenterX(rect: CardRect): number {
    return rect.x + rect.width / 2;
  }

  static rectCenterY(rect: CardRect): number {
    return rect.y + rect.height / 2;
  }

  static previewCenterX(layout: CardMenuLayout): number {
    return layout.previewX + layout.previewWidth / 2;
  }

  static previewCenterY(layout: CardMenuLayout): number {
    return layout.previewY + layout.previewHeight / 2;
  }

  static restTranslateX(rect: CardRect, layout: CardMenuLayout): number {
    return CardMenuRules.rectCenterX(rect) - CardMenuRules.previewCenterX(layout);
  }

  static restTranslateY(rect: CardRect, layout: CardMenuLayout): number {
    return CardMenuRules.rectCenterY(rect) - CardMenuRules.previewCenterY(layout);
  }

  static restScaleX(rect: CardRect, layout: CardMenuLayout): number {
    if (layout.previewWidth <= 0 || rect.width <= 0) {
      return 1;
    }
    return CardMenuRules.clamp(rect.width / layout.previewWidth,
      CardMenuRules.PREVIEW_SCALE_MIN, CardMenuRules.PREVIEW_SCALE_MAX);
  }

  static restScaleY(rect: CardRect, layout: CardMenuLayout): number {
    if (layout.previewHeight <= 0 || rect.height <= 0) {
      return 1;
    }
    return CardMenuRules.clamp(rect.height / layout.previewHeight,
      CardMenuRules.PREVIEW_SCALE_MIN, CardMenuRules.PREVIEW_SCALE_MAX);
  }

  static previewTransform(rect: CardRect, layout: CardMenuLayout): CardMenuRestTransform {
    const result: CardMenuRestTransform = {
      offsetX: CardMenuRules.restTranslateX(rect, layout),
      offsetY: CardMenuRules.restTranslateY(rect, layout),
      scaleX: CardMenuRules.restScaleX(rect, layout),
      scaleY: CardMenuRules.restScaleY(rect, layout)
    };
    return result;
  }

  /**
   * 计算预览卡片与菜单的最终位置（适配横屏、分屏、折叠屏、小窗口与屏幕四边）：
   * 1. 以实际窗口尺寸与系统安全区计算可用区域，不再强制最小宽高导致小窗口溢出；
   * 2. 预览卡片先靠近原位；若可用高度不足以同时容纳最小菜单，则等比缩小预览为菜单让位；
   * 3. 优先选择能完整放下菜单的一侧；两侧都不足时选择剩余空间更大的一侧，并最小幅度平移预览；
   * 4. 菜单最大高度严格受实际可用高度约束，超出时由菜单内部滚动；菜单与预览保持固定间距且不重叠。
   * 所有坐标均为 vp，屏幕尺寸与卡片矩形使用同一坐标系。
   */
  static computeLayout(kind: string, rect: CardRect, screenW: number, screenH: number,
    safeTop: number, safeBottom: number, menuWidthRequest: number, actionCount: number): CardMenuLayout {
    const margin: number = CardMenuRules.MENU_MARGIN;
    const gap: number = CardMenuRules.MENU_GAP;
    const insetX: number = margin + CardMenuRules.VISUAL_SHADOW_INSET_X;
    const insetY: number = margin + CardMenuRules.VISUAL_SHADOW_INSET_Y;
    const mode: string = CardMenuRules.layoutMode(screenW, screenH, safeTop, safeBottom);
    const maxScreenW: number = Math.max(1, screenW);
    const maxScreenH: number = Math.max(1, screenH);
    const safeTopVp: number = Math.max(0, safeTop);
    const safeBottomVp: number = Math.max(0, safeBottom);
    const minY: number = safeTopVp + insetY;
    const maxBottom: number = Math.max(minY, maxScreenH - safeBottomVp - insetY);
    const usableH: number = Math.max(0, maxBottom - minY);
    const usableW: number = Math.max(1, maxScreenW - insetX * 2);

    const menuItemHeight: number = mode === CardMenuLayoutModes.MINIMAL ? 36 :
      (mode === CardMenuLayoutModes.COMPACT ? 40 : CardMenuRules.MENU_ITEM_HEIGHT);
    const previewPadding: number = mode === CardMenuLayoutModes.MINIMAL ? 8 :
      (mode === CardMenuLayoutModes.COMPACT ? 10 : 14);
    const previewImageSize: number = mode === CardMenuLayoutModes.MINIMAL ? 18 :
      (mode === CardMenuLayoutModes.COMPACT ? 24 : 30);
    const titleFontSize: number = mode === CardMenuLayoutModes.MINIMAL ? 11 :
      (mode === CardMenuLayoutModes.COMPACT ? 13 : 15);

    const requestedWidth: number = menuWidthRequest > 0 ? menuWidthRequest : CardMenuRules.MENU_DEFAULT_WIDTH;
    const menuWidth: number = Math.min(Math.max(1, requestedWidth), usableW);

    const basePreviewWidth: number = Math.max(1, Math.min(Math.max(1, rect.width), usableW));
    let rawHeight: number = Math.max(1, CardMenuRules.previewHeightFor(kind, rect.height));
    if (mode === CardMenuLayoutModes.MINIMAL) {
      // 极小窗口：预览简化为单行摘要条，把可用高度优先让给操作菜单
      rawHeight = Math.min(rawHeight, CardMenuRules.MINIMAL_PREVIEW_HEIGHT);
    } else if (mode === CardMenuLayoutModes.COMPACT && kind === CardKinds.ITEM) {
      rawHeight = Math.min(rawHeight, CardMenuRules.COMPACT_PREVIEW_CAP_HEIGHT);
    }
    const menuFullHeight: number = actionCount * menuItemHeight + CardMenuRules.MENU_CHROME_HEIGHT;

    // 为菜单预留合理最小高度；当窗口过矮时等比缩小悬浮卡片给菜单留出空间
    const reserveCap: number = mode === CardMenuLayoutModes.MINIMAL ? menuFullHeight :
      CardMenuRules.MENU_MIN_HEIGHT;
    const reserveMin: number = mode === CardMenuLayoutModes.MINIMAL ? 72 : 60;
    const reserveShare: number = mode === CardMenuLayoutModes.MINIMAL ? 0.7 : 0.45;
    const menuReserve: number = Math.min(menuFullHeight,
      Math.min(reserveCap, Math.max(reserveMin, usableH * reserveShare)));
    let previewHeight: number = Math.min(rawHeight, Math.max(1, usableH));
    if (usableH > gap + 1 && previewHeight + gap + menuReserve > usableH) {
      const minPreviewCap: number = mode === CardMenuLayoutModes.MINIMAL ? 32 : 60;
      const minPreview: number = Math.max(1, Math.min(minPreviewCap, usableH * 0.25));
      previewHeight = Math.max(minPreview, usableH - gap - menuReserve);
      previewHeight = Math.min(previewHeight, usableH - gap);
    }
    previewHeight = Math.max(1, Math.min(previewHeight, rawHeight, Math.max(1, usableH)));
    const shrinkFactor: number = previewHeight / rawHeight;
    const previewWidth: number = Math.max(1,
      Math.min(usableW, basePreviewWidth * Math.min(1, shrinkFactor)));
    const previewX: number = CardMenuRules.clamp(
      rect.x + (rect.width - previewWidth) / 2, insetX,
      Math.max(insetX, maxScreenW - insetX - previewWidth));

    const basePreviewY: number = CardMenuRules.clamp(rect.y, minY, Math.max(minY, maxBottom - previewHeight));
    const baseBelow: number = CardMenuRules.spaceBelow(basePreviewY, previewHeight, gap, maxBottom);
    const baseAbove: number = CardMenuRules.spaceAbove(basePreviewY, gap, minY);
    // 物理上限：无论预览怎么移动，一侧最多只能获得这么多菜单空间
    const targetMenuHeight: number = Math.min(menuFullHeight, Math.max(0, usableH - previewHeight - gap));

    let placedBelow: boolean = false;
    if (baseBelow >= menuFullHeight && baseAbove < menuFullHeight) {
      placedBelow = true;
    } else if (baseAbove >= menuFullHeight && baseBelow < menuFullHeight) {
      placedBelow = false;
    } else {
      placedBelow = baseBelow >= baseAbove;
    }

    // 只在选定侧空间不足时做最小幅度让位：把预览向反方向平移到刚好容纳目标菜单高度
    let previewY: number = basePreviewY;
    const maxPreviewY: number = Math.max(minY, maxBottom - previewHeight);
    if (placedBelow) {
      if (baseBelow < targetMenuHeight) {
        const deficit: number = targetMenuHeight - baseBelow;
        previewY = CardMenuRules.clamp(basePreviewY - deficit, minY, maxPreviewY);
      }
    } else {
      if (baseAbove < targetMenuHeight) {
        const deficit: number = targetMenuHeight - baseAbove;
        previewY = CardMenuRules.clamp(basePreviewY + deficit, minY, maxPreviewY);
      }
    }

    let belowSpace: number = CardMenuRules.spaceBelow(previewY, previewHeight, gap, maxBottom);
    let aboveSpace: number = CardMenuRules.spaceAbove(previewY, gap, minY);
    // 边界取整导致选定侧仍略差时，回退到实际空间更大的一侧；两侧都无空间则保留原方向并滚动
    if (placedBelow && belowSpace < aboveSpace && aboveSpace > 0) {
      placedBelow = false;
    } else if (!placedBelow && aboveSpace < belowSpace && belowSpace > 0) {
      placedBelow = true;
    }
    belowSpace = CardMenuRules.spaceBelow(previewY, previewHeight, gap, maxBottom);
    aboveSpace = CardMenuRules.spaceAbove(previewY, gap, minY);
    const available: number = Math.max(0, placedBelow ? belowSpace : aboveSpace);
    // 严格使用实际可用高度，超出时由菜单内部滚动
    const maxMenuHeight: number = Math.max(0, Math.min(menuFullHeight, available));
    const menuX: number = CardMenuRules.clamp(
      previewX + (previewWidth - menuWidth) / 2, insetX,
      Math.max(insetX, maxScreenW - insetX - menuWidth));
    let menuY: number = placedBelow
      ? previewY + previewHeight + gap
      : previewY - gap - maxMenuHeight;
    menuY = CardMenuRules.clamp(menuY, minY, Math.max(minY, maxBottom - maxMenuHeight));

    const layout: CardMenuLayout = {
      previewX: previewX,
      previewY: previewY,
      previewWidth: previewWidth,
      previewHeight: previewHeight,
      menuX: menuX,
      menuY: menuY,
      menuWidth: menuWidth,
      maxMenuHeight: maxMenuHeight,
      placedBelow: placedBelow,
      mode: mode,
      previewPadding: previewPadding,
      menuItemHeight: menuItemHeight,
      previewImageSize: previewImageSize,
      titleFontSize: titleFontSize
    };
    return layout;
  }

  private static spaceBelow(previewY: number, previewHeight: number, gap: number,
    maxBottom: number): number {
    return Math.max(0, maxBottom - (previewY + previewHeight + gap));
  }

  private static spaceAbove(previewY: number, gap: number, minY: number): number {
    return Math.max(0, previewY - gap - minY);
  }

  static clamp(value: number, min: number, max: number): number {
    if (max < min) {
      return min;
    }
    if (value < min) {
      return min;
    }
    if (value > max) {
      return max;
    }
    return value;
  }
}

/**
 * 底部 Dock 指示器规则：相邻切换轻微拉伸 1.08，跨多个 Tab 拉伸 1.12～1.18；
 * 指示器从一侧跨越中央 NFC 区域到另一侧时，由裁剪窗格保证不进入 NFC 区域。
 */
export class DockRules {
  static readonly STRETCH_ADJACENT: number = 1.08;
  static readonly STRETCH_TWO: number = 1.14;
  static readonly STRETCH_FAR: number = 1.18;

  static stretchForStep(distance: number): number {
    const steps: number = Math.abs(Math.round(distance));
    if (steps <= 0) {
      return 1.0;
    }
    if (steps === 1) {
      return DockRules.STRETCH_ADJACENT;
    }
    if (steps === 2) {
      return DockRules.STRETCH_TWO;
    }
    return DockRules.STRETCH_FAR;
  }

  /** 手机 Dock 内 4 个 Tab 的顺序：0/1 在 NFC 左侧，2/3 在 NFC 右侧 */
  static crossesCenterSlot(fromIndex: number, toIndex: number): boolean {
    const leftCount: number = 2;
    const fromLeft: boolean = fromIndex < leftCount;
    const toLeft: boolean = toIndex < leftCount;
    return fromLeft !== toLeft && Math.abs(fromIndex - toIndex) >= 1;
  }

  static sameSide(fromIndex: number, toIndex: number): boolean {
    return !DockRules.crossesCenterSlot(fromIndex, toIndex);
  }
}

/**
 * Dock 胶囊对齐纯规则：
 * 所有坐标统一使用 Dock 轨道容器局部坐标系（vp），基于按钮实际测量矩形计算中心。
 * 胶囊左坐标 = 按钮中心 X - 胶囊宽度 / 2；胶囊上坐标 = 按钮中心 Y - 胶囊高度 / 2。
 */
export class DockAlignmentRules {
  static centerX(rect: CardRect): number {
    return rect.x + rect.width / 2;
  }

  static centerY(rect: CardRect): number {
    return rect.y + rect.height / 2;
  }

  static pillLeft(centerX: number, pillWidth: number): number {
    return centerX - pillWidth / 2;
  }

  static pillTop(centerY: number, pillHeight: number): number {
    return centerY - pillHeight / 2;
  }

  /** 基于实际测得的按钮宽度推导统一胶囊视觉宽度，并为最大拉伸与阴影预留空间 */
  static pillWidthForSlot(slotWidth: number, maxStretch: number): number {
    if (!Number.isFinite(slotWidth) || slotWidth <= 0) {
      return 0;
    }
    if (slotWidth <= 24) {
      return Math.max(16, slotWidth - 4);
    }
    const stretch: number = maxStretch > 1 ? maxStretch : 1;
    const shadowPad: number = 14;
    return Math.max(24, (slotWidth - shadowPad) / stretch);
  }

  /** 裁剪窗格局部原点：左窗格从 0 开始，右窗格从中央 NFC 槽右边缘开始 */
  static paneOrigin(index: number, rightPaneX: number): number {
    return index <= 1 ? 0 : rightPaneX;
  }

  /** 将按钮中心换算为所在窗格内的胶囊局部左坐标 */
  static localPillLeft(index: number, trackCenterX: number, rightPaneX: number, pillWidth: number): number {
    return DockAlignmentRules.pillLeft(trackCenterX - DockAlignmentRules.paneOrigin(index, rightPaneX), pillWidth);
  }

  /** 缩放以中心为原点时，胶囊水平中心在拉伸前后保持不变 */
  static scaledCenterX(pillLeft: number, pillWidth: number): number {
    return pillLeft + pillWidth / 2;
  }

  static horizontallyCentered(pillLeft: number, pillWidth: number, buttonCenterX: number,
    tolerance: number = 0.001): boolean {
    return Math.abs(DockAlignmentRules.scaledCenterX(pillLeft, pillWidth) - buttonCenterX) <= tolerance;
  }

  static uniformVerticalCenter(buttonCentersY: Array<number>): boolean {
    for (let i = 1; i < buttonCentersY.length; i++) {
      if (Math.abs(buttonCentersY[i] - buttonCentersY[0]) > 0.5) {
        return false;
      }
    }
    return buttonCentersY.length > 0;
  }

  static average(values: Array<number>): number {
    if (values.length === 0) {
      return 0;
    }
    let sum: number = 0;
    for (let i = 0; i < values.length; i++) {
      sum += values[i];
    }
    return sum / values.length;
  }

  /**
   * 胶囊容器统一使用 Alignment.TopStart 后，实际渲染中心 = 窗格原点 + 局部左坐标 + 宽/2，
   * 且以中心为原点缩放（scaleX）不会改变中心；垂直同理 = 上坐标 + 高/2。
   */
  static renderedCenterX(paneOriginX: number, localLeft: number, pillWidth: number): number {
    return paneOriginX + localLeft + pillWidth / 2;
  }

  static renderedCenterY(pillTop: number, pillHeight: number): number {
    return pillTop + pillHeight / 2;
  }

  /** 实际渲染中心与按钮中心的最大水平/垂直偏差（vp） */
  static maxHorizontalDeviation(buttonCentersX: Array<number>, pillCentersX: Array<number>): number {
    const count: number = Math.min(buttonCentersX.length, pillCentersX.length);
    let maxDiff: number = 0;
    for (let i = 0; i < count; i++) {
      const diff: number = Math.abs(buttonCentersX[i] - pillCentersX[i]);
      if (diff > maxDiff) {
        maxDiff = diff;
      }
    }
    return maxDiff;
  }

  static maxVerticalDeviation(buttonCenterY: number, pillCenterY: number): number {
    return Math.abs(buttonCenterY - pillCenterY);
  }

  static withinAlignmentTolerance(buttonCenterX: number, buttonCenterY: number,
    pillCenterX: number, pillCenterY: number, tolerance: number = 1): boolean {
    const limit: number = tolerance > 0 ? tolerance : 1;
    return Math.abs(buttonCenterX - pillCenterX) <= limit &&
      Math.abs(buttonCenterY - pillCenterY) <= limit;
  }
}