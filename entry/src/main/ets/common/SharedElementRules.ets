import { AppColors } from './Constants';
import { CardMenuLayoutModes, CardMenuRules } from './CardMenuRules';
import { CardKinds, CardRect, CardTriggerInfo, CardTriggerSources } from './Types';

/**
 * 第六轮共享元素阶段：
 * Idle → Pressing → Preparing → Lifting → Expanded → Closing → Idle。
 * Closing 期间允许重新进入 Preparing（预览已就绪后立即进入 Lifting），
 * Preparing 期间支持取消/超时恢复源卡片可见。
 */
export class SharedCardPhases {
  static readonly IDLE: string = 'idle';
  static readonly PRESSING: string = 'pressing';
  static readonly PREPARING: string = 'preparing';
  static readonly LIFTING: string = 'lifting';
  static readonly EXPANDED: string = 'expanded';
  static readonly CLOSING: string = 'closing';
}

/** 共享元素几何：所有坐标均为悬浮层/窗口同一 vp 坐标系 */
export interface SharedCardLayout {
  /** 悬浮卡片最终显示矩形（等比例缩放后，用于菜单布局与命中） */
  previewX: number;
  previewY: number;
  previewWidth: number;
  previewHeight: number;
  previewCenterX: number;
  previewCenterY: number;
  /** 自然尺寸容器（与源卡片同宽高）在最终中心处的左上角坐标 */
  nodeX: number;
  nodeY: number;
  sourceWidth: number;
  sourceHeight: number;
  /** 浮起稳定目标缩放：正常 1.05，空间不足时等比缩小 */
  targetScale: number;
  /** 弹起峰值缩放：正常 1.065，受可用空间与阴影安全边距限制 */
  peakScale: number;
  menuX: number;
  menuY: number;
  menuWidth: number;
  maxMenuHeight: number;
  placedBelow: boolean;
  mode: string;
  menuItemHeight: number;
}

/** 悬浮层相对自然尺寸容器的位姿（缩放原点为容器中心） */
export interface SharedElementTransform {
  offsetX: number;
  offsetY: number;
  scale: number;
}

export class SharedElementRules {
  // —— 按压 / 浮起 / 回弹（第六轮加强版）——
  /** 挤压比例 0.965（设计区间 0.96–0.97） */
  static readonly PRESS_SCALE: number = 0.965;
  /** 浮起稳定比例 1.05（设计区间 1.045–1.055） */
  static readonly LIFT_SCALE: number = 1.05;
  /** 弹起峰值 1.065（设计区间 1.06–1.07，空间不足时按边界收紧） */
  static readonly PEAK_SCALE: number = 1.065;
  static readonly CLOSE_SCALE: number = 1.0;
  static readonly MENU_INITIAL_SCALE: number = 0.97;
  static readonly MENU_ENTER_OFFSET_Y: number = 8;
  static readonly MENU_GAP: number = 10;

  // —— 阴影安全边距：预览阴影 radius=8、offsetY=4；菜单阴影 radius=16 ——
  static readonly PREVIEW_SHADOW_RADIUS: number = 8;
  static readonly PREVIEW_SHADOW_OFFSET_Y: number = 4;
  static readonly MENU_SHADOW_RADIUS: number = 16;
  /** 预览水平安全边距 = 阴影半径（8vp），保证放大后阴影不被屏幕截断 */
  static readonly PREVIEW_MARGIN_X: number = 8;
  /** 预览垂直安全边距 = 阴影半径 + 垂直偏移 + 2vp 缓冲 = 14vp */
  static readonly PREVIEW_MARGIN_Y: number = 14;
  /** 菜单安全边距 = 菜单阴影半径 + 2vp 缓冲 = 18vp */
  static readonly MENU_SCREEN_MARGIN: number = 18;

  // —— 时序（毫秒）——
  static readonly PRESS_MS: number = 120;
  static readonly LIFT_RISE_MS: number = 190;
  static readonly LIFT_SETTLE_MS: number = 130;
  /** 浮起总时长 = 上升 190 + 回落 130 = 320ms（300–340ms） */
  static readonly LIFT_MS: number = 320;
  /** 背景模糊层淡入：300ms（280–320ms） */
  static readonly BACKDROP_MS: number = 300;
  /** 背景遮罩层淡入：280ms（260–300ms） */
  static readonly SCRIM_MS: number = 280;
  static readonly MENU_ENTER_MS: number = 260;
  static readonly MENU_START_DELAY_MS: number = 70;
  static readonly CLOSE_MS: number = 280;
  static readonly RETARGET_MS: number = 220;

  // —— 背景层独立参数 ——
  /** 轻量暖色遮罩目标透明度：0.12–0.22，取 0.16，减少灰色感 */
  static readonly SCRIM_MAX_ALPHA: number = 0.16;
  static get SCRIM_COLOR(): string { return AppColors.SCRIM_BASE; }
  static readonly BACKDROP_MAX_ALPHA: number = 1.0;
  static readonly LOW_PERF_BACKDROP_ALPHA: number = 0.85;

  /** 悬浮视觉准备确认的超时上限：超时后安全取消并恢复源卡片可见 */
  static readonly PREVIEW_READY_TIMEOUT_MS: number = 260;
  /** 首帧布局确认兜底帧（16ms） */
  static readonly PREVIEW_LAYOUT_FRAME_MS: number = 16;

  static readonly SCALE_MIN: number = 0.2;
  static readonly SCALE_MAX: number = 4.0;

  /** 折叠/展开/物品三类卡片保持各自真实圆角，不用统一预览圆角覆盖原卡特征 */
  static radiusForKind(kind: string): number {
    if (kind === CardKinds.SPACE) {
      return 18;
    }
    if (kind === CardKinds.BOX) {
      return 16;
    }
    if (kind === CardKinds.ITEM) {
      return 20;
    }
    return 18;
  }

  static fallbackLayout(): SharedCardLayout {
    const previewX: number = 0;
    const previewY: number = 0;
    const previewWidth: number = 1;
    const previewHeight: number = 1;
    const layout: SharedCardLayout = {
      previewX: previewX,
      previewY: previewY,
      previewWidth: previewWidth,
      previewHeight: previewHeight,
      previewCenterX: 0.5,
      previewCenterY: 0.5,
      nodeX: 0,
      nodeY: 0,
      sourceWidth: 1,
      sourceHeight: 1,
      targetScale: SharedElementRules.LIFT_SCALE,
      peakScale: SharedElementRules.PEAK_SCALE,
      menuX: 0,
      menuY: 0,
      menuWidth: CardMenuRules.MENU_DEFAULT_WIDTH,
      maxMenuHeight: 0,
      placedBelow: true,
      mode: CardMenuLayoutModes.NORMAL,
      menuItemHeight: CardMenuRules.MENU_ITEM_HEIGHT
    };
    return layout;
  }

  static rectCenterX(rect: CardRect): number {
    return rect.x + rect.width / 2;
  }

  static rectCenterY(rect: CardRect): number {
    return rect.y + rect.height / 2;
  }

  static uniformScale(baseWidth: number, baseHeight: number, targetWidth: number, targetHeight: number): number {
    if (baseWidth <= 0 || baseHeight <= 0 || targetWidth <= 0 || targetHeight <= 0) {
      return 1;
    }
    const scale: number = Math.min(targetWidth / baseWidth, targetHeight / baseHeight);
    return CardMenuRules.clamp(scale, SharedElementRules.SCALE_MIN, SharedElementRules.SCALE_MAX);
  }

  /** 布局矩形按中心等比缩放后的实际视觉矩形 */
  static visualRectFromLayout(layoutRect: CardRect, scale: number): CardRect {
    const safeScale: number = Number.isFinite(scale) && scale > 0 ? scale : 1.0;
    const width: number = layoutRect.width * safeScale;
    const height: number = layoutRect.height * safeScale;
    return {
      x: SharedElementRules.rectCenterX(layoutRect) - width / 2,
      y: SharedElementRules.rectCenterY(layoutRect) - height / 2,
      width: width,
      height: height
    };
  }

  /**
   * 触发缩放：
   * - 触摸长按：沿用卡片当前真实按压缩放（0.965，减弱动效为 1.0）；
   * - 鼠标右键 / 键盘 / 其他：从正常显示比例 1.0 开始，不从预设按压比例跳变。
   */
  static triggerScaleForSource(source: string, suppliedScale: number,
    fallbackPressScale: number = SharedElementRules.PRESS_SCALE): number {
    if (source === CardTriggerSources.TOUCH_LONG_PRESS) {
      if (Number.isFinite(suppliedScale) && suppliedScale > 0) {
        return CardMenuRules.clamp(suppliedScale, 0.8, 1.0);
      }
      return CardMenuRules.clamp(fallbackPressScale, 0.8, 1.0);
    }
    return 1.0;
  }

  static buildTriggerInfo(source: string, layoutRect: CardRect, suppliedScale: number): CardTriggerInfo {
    const scale: number = SharedElementRules.triggerScaleForSource(source, suppliedScale);
    return {
      source: source,
      layoutRect: layoutRect,
      visualRect: SharedElementRules.visualRectFromLayout(layoutRect, scale),
      scale: scale
    };
  }

  /** 预览中需要等待首帧的贴纸图片数量：物品贴纸卡 1 张；展开收纳盒为贴纸预览数量；其余 0 */
  static previewImageCount(kind: string, hasImage: boolean, expanded: boolean, stickerCount: number): number {
    if (kind === CardKinds.ITEM) {
      return hasImage ? 1 : 0;
    }
    if (kind === CardKinds.BOX && expanded) {
      return Math.max(0, Math.round(stickerCount));
    }
    return 0;
  }

  /**
   * 计算悬浮卡与菜单的共享元素布局：
   * - 卡片宽高始终使用同一 targetScale 等比放大，峰值 peakScale 也受同一等比上限约束；
   * - 阴影安全边距与峰值尺寸共同参与中心定位，贴边卡片会向内平移让出阴影空间；
   * - 窗格过矮时为菜单预留空间并等比缩小卡片，菜单超出时内部滚动。
   */
  static computeLayout(rect: CardRect, screenW: number, screenH: number, safeTop: number,
    safeBottom: number, menuWidthRequest: number, actionCount: number,
    preferredScale: number = SharedElementRules.LIFT_SCALE): SharedCardLayout {
    const maxScreenW: number = Math.max(1, Number.isFinite(screenW) ? screenW : 360);
    const maxScreenH: number = Math.max(1, Number.isFinite(screenH) ? screenH : 760);
    const safeTopVp: number = Math.max(0, Number.isFinite(safeTop) ? safeTop : 0);
    const safeBottomVp: number = Math.max(0, Number.isFinite(safeBottom) ? safeBottom : 0);
    const previewMarginX: number = SharedElementRules.PREVIEW_MARGIN_X;
    const previewMarginY: number = SharedElementRules.PREVIEW_MARGIN_Y;
    const minX: number = Math.min(previewMarginX, maxScreenW / 2);
    const maxRight: number = Math.max(minX, maxScreenW - minX);
    const usableW: number = Math.max(1, maxRight - minX);
    const minY: number = Math.min(safeTopVp + previewMarginY, maxScreenH / 2);
    const maxBottom: number = Math.max(minY, maxScreenH - safeBottomVp - previewMarginY);
    const usableH: number = Math.max(1, maxBottom - minY);
    const gap: number = SharedElementRules.MENU_GAP;
    const mode: string = CardMenuRules.layoutMode(maxScreenW, maxScreenH, safeTopVp, safeBottomVp);
    const menuItemHeight: number = mode === CardMenuLayoutModes.MINIMAL ? 36 :
      (mode === CardMenuLayoutModes.COMPACT ? 40 : CardMenuRules.MENU_ITEM_HEIGHT);
    const actionTotal: number = Math.max(1, Math.round(actionCount));
    const fullMenuHeight: number = actionTotal * menuItemHeight + CardMenuRules.MENU_CHROME_HEIGHT;
    const requestedWidth: number = menuWidthRequest > 0 ? menuWidthRequest : CardMenuRules.MENU_DEFAULT_WIDTH;
    const menuEdge: number = Math.max(SharedElementRules.MENU_SCREEN_MARGIN, SharedElementRules.MENU_SHADOW_RADIUS);
    const menuMinX: number = Math.min(menuEdge, maxScreenW / 2);
    const menuMaxRight: number = Math.max(menuMinX, maxScreenW - menuEdge);
    const menuMinY: number = Math.min(safeTopVp + menuEdge, maxScreenH / 2);
    const menuMaxBottom: number = Math.max(menuMinY, maxScreenH - safeBottomVp - menuEdge);
    const menuSpanWidth: number = Math.max(1, menuMaxRight - menuMinX);
    const menuUsableH: number = Math.max(1, menuMaxBottom - menuMinY);
    const menuWidth: number = Math.max(1, Math.min(requestedWidth, menuSpanWidth));
    const sourceWidth: number = Math.max(1, Number.isFinite(rect.width) ? rect.width : 1);
    const sourceHeight: number = Math.max(1, Number.isFinite(rect.height) ? rect.height : 1);
    const preferred: number = Number.isFinite(preferredScale) ?
      CardMenuRules.clamp(preferredScale, 1.0, 1.08) : SharedElementRules.LIFT_SCALE;

    // 为菜单预留空间：极小窗口优先把高度让给菜单；正常窗口保留最小菜单高度
    const reserveCap: number = mode === CardMenuLayoutModes.MINIMAL ? fullMenuHeight : CardMenuRules.MENU_MIN_HEIGHT;
    const reserveMin: number = mode === CardMenuLayoutModes.MINIMAL ? 72 : 60;
    const reserveShare: number = mode === CardMenuLayoutModes.MINIMAL ? 0.7 : 0.45;
    const menuReserve: number = Math.min(fullMenuHeight,
      Math.min(reserveCap, Math.max(reserveMin, usableH * reserveShare)));
    const maxPreviewHeight: number = usableH > gap + 1 ?
      Math.max(1, Math.min(usableH, usableH - gap - menuReserve)) : Math.max(1, usableH);

    const maxScaleW: number = usableW / sourceWidth;
    const maxScaleH: number = maxPreviewHeight / sourceHeight;
    const maxAllowedScale: number = Math.max(0.01, Math.min(maxScaleW, maxScaleH));
    const targetScale: number = Math.max(0.01, Math.min(preferred, maxAllowedScale));
    // 峰值按同一等比比例抬升，并纳入可用空间边界；小窗口/大卡片时自动收紧不超过可用空间
    const peakCandidate: number = targetScale >= 1.0 ?
      targetScale * (SharedElementRules.PEAK_SCALE / SharedElementRules.LIFT_SCALE) : targetScale;
    const peakScale: number = Math.max(targetScale, Math.min(peakCandidate, maxAllowedScale));
    const previewWidth: number = Math.max(1, sourceWidth * targetScale);
    const previewHeight: number = Math.max(1, sourceHeight * targetScale);
    const peakWidth: number = Math.max(previewWidth, sourceWidth * peakScale);
    const peakHeight: number = Math.max(previewHeight, sourceHeight * peakScale);
    const extraHalfW: number = Math.max(0, (peakWidth - previewWidth) / 2);
    const extraHalfH: number = Math.max(0, (peakHeight - previewHeight) / 2);

    // 第一阶段：以原卡中心为目标；边界同时计入峰值尺寸与阴影安全边距
    const desiredCenterX: number = SharedElementRules.rectCenterX(rect);
    const desiredCenterY: number = SharedElementRules.rectCenterY(rect);
    const minCenterX: number = minX + extraHalfW + previewWidth / 2;
    const maxCenterX: number = maxRight - extraHalfW - previewWidth / 2;
    const centerX: number = minCenterX <= maxCenterX ?
      CardMenuRules.clamp(desiredCenterX, minCenterX, maxCenterX) : (minX + maxRight) / 2;
    const minCenterY: number = minY + extraHalfH + previewHeight / 2;
    const maxCenterY: number = maxBottom - extraHalfH - previewHeight / 2;
    const centerY: number = minCenterY <= maxCenterY ?
      CardMenuRules.clamp(desiredCenterY, minCenterY, maxCenterY) : (minY + maxBottom) / 2;
    const baseX: number = centerX - previewWidth / 2;
    const baseY: number = centerY - previewHeight / 2;

    // 菜单空间使用菜单自己的安全区计算，保证菜单始终与预览保持 MENU_GAP 且不被菜单阴影裁切
    const baseBelow: number = SharedElementRules.spaceBelow(baseY, previewHeight, gap, menuMaxBottom);
    const baseAbove: number = SharedElementRules.spaceAbove(baseY, gap, menuMinY);
    let placedBelow: boolean = false;
    if (baseBelow >= fullMenuHeight && baseAbove < fullMenuHeight) {
      placedBelow = true;
    } else if (baseAbove >= fullMenuHeight && baseBelow < fullMenuHeight) {
      placedBelow = false;
    } else {
      placedBelow = baseBelow >= baseAbove;
    }

    const maxPreviewYWithPeak: number = Math.max(minY, maxBottom - previewHeight - extraHalfH);
    const minPreviewYWithPeak: number = Math.min(maxPreviewYWithPeak, minY + extraHalfH);
    const targetMenuHeight: number = Math.min(fullMenuHeight, Math.max(0, menuUsableH - previewHeight - gap));
    let previewY: number = baseY;
    if (placedBelow) {
      if (baseBelow < targetMenuHeight) {
        previewY = CardMenuRules.clamp(baseY - (targetMenuHeight - baseBelow),
          minPreviewYWithPeak, maxPreviewYWithPeak);
      }
    } else {
      if (baseAbove < targetMenuHeight) {
        previewY = CardMenuRules.clamp(baseY + (targetMenuHeight - baseAbove),
          minPreviewYWithPeak, maxPreviewYWithPeak);
      }
    }

    let belowSpace: number = SharedElementRules.spaceBelow(previewY, previewHeight, gap, menuMaxBottom);
    let aboveSpace: number = SharedElementRules.spaceAbove(previewY, gap, menuMinY);
    if (placedBelow && belowSpace < aboveSpace && aboveSpace > 0) {
      placedBelow = false;
    } else if (!placedBelow && aboveSpace < belowSpace && belowSpace > 0) {
      placedBelow = true;
    }
    belowSpace = SharedElementRules.spaceBelow(previewY, previewHeight, gap, menuMaxBottom);
    aboveSpace = SharedElementRules.spaceAbove(previewY, gap, menuMinY);
    const available: number = Math.max(0, placedBelow ? belowSpace : aboveSpace);
    const maxMenuHeight: number = Math.max(0, Math.min(fullMenuHeight, available));

    const menuX: number = CardMenuRules.clamp(
      baseX + (previewWidth - menuWidth) / 2, menuMinX,
      Math.max(menuMinX, menuMaxRight - menuWidth));
    let menuY: number = placedBelow ? previewY + previewHeight + gap : previewY - gap - maxMenuHeight;
    menuY = CardMenuRules.clamp(menuY, menuMinY, Math.max(menuMinY, menuMaxBottom - maxMenuHeight));

    const previewCenterX: number = baseX + previewWidth / 2;
    const previewCenterY: number = previewY + previewHeight / 2;
    const layout: SharedCardLayout = {
      previewX: baseX,
      previewY: previewY,
      previewWidth: previewWidth,
      previewHeight: previewHeight,
      previewCenterX: previewCenterX,
      previewCenterY: previewCenterY,
      nodeX: previewCenterX - sourceWidth / 2,
      nodeY: previewCenterY - sourceHeight / 2,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      targetScale: targetScale,
      peakScale: peakScale,
      menuX: menuX,
      menuY: menuY,
      menuWidth: menuWidth,
      maxMenuHeight: maxMenuHeight,
      placedBelow: placedBelow,
      mode: mode,
      menuItemHeight: menuItemHeight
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

  /** 浮起起点：自然尺寸容器中心与预览中心重合，平移回原卡片中心，缩放沿用当前按压缩放 */
  static startTransform(sourceRect: CardRect, layout: SharedCardLayout,
    pressScale: number = SharedElementRules.PRESS_SCALE): SharedElementTransform {
    const scale: number = CardMenuRules.clamp(pressScale, 0.8, 1.05);
    const transform: SharedElementTransform = {
      offsetX: SharedElementRules.rectCenterX(sourceRect) - layout.previewCenterX,
      offsetY: SharedElementRules.rectCenterY(sourceRect) - layout.previewCenterY,
      scale: scale
    };
    return transform;
  }

  /**
   * 按实际触发视觉矩形起浮：
   * - 位移使用 visualRect 中心（右键 1.0 与触摸 0.965 各自准确对齐原卡实际显示位置）；
   * - 容器仍为布局自然尺寸，缩放直接使用触发瞬间的真实比例，不再重复施加按压缩放。
   */
  static startTransformForVisual(layout: SharedCardLayout, visualRect: CardRect,
    triggerScale: number): SharedElementTransform {
    const scale: number = CardMenuRules.clamp(Number.isFinite(triggerScale) ? triggerScale : 1.0, 0.8, 1.05);
    const transform: SharedElementTransform = {
      offsetX: SharedElementRules.rectCenterX(visualRect) - layout.previewCenterX,
      offsetY: SharedElementRules.rectCenterY(visualRect) - layout.previewCenterY,
      scale: scale
    };
    return transform;
  }

  /** 浮起稳定终点：平移归零，缩放使用布局给出的等比 targetScale（1.05） */
  static targetTransform(layout: SharedCardLayout): SharedElementTransform {
    const transform: SharedElementTransform = {
      offsetX: 0,
      offsetY: 0,
      scale: layout.targetScale
    };
    return transform;
  }

  /** 弹起峰值位姿：平移归零，缩放为 peakScale（1.065 或按空间收紧后的峰值） */
  static peakTransform(layout: SharedCardLayout): SharedElementTransform {
    const transform: SharedElementTransform = {
      offsetX: 0,
      offsetY: 0,
      scale: layout.peakScale
    };
    return transform;
  }

  /**
   * 回位终点：以当前悬浮节点中心为基准，回到最新测量的原卡片矩形；
   * 使用统一等比缩放，避免宽高独立缩放造成文字/贴纸拉伸。
   */
  static closeTransform(layout: SharedCardLayout, latestSourceRect: CardRect): SharedElementTransform {
    const scale: number = SharedElementRules.uniformScale(
      layout.sourceWidth, layout.sourceHeight, latestSourceRect.width, latestSourceRect.height);
    const transform: SharedElementTransform = {
      offsetX: SharedElementRules.rectCenterX(latestSourceRect) - layout.previewCenterX,
      offsetY: SharedElementRules.rectCenterY(latestSourceRect) - layout.previewCenterY,
      scale: scale
    };
    return transform;
  }

  /** 起点实际显示矩形（用于验证与按压中的原卡片重合） */
  static startDisplayRect(sourceRect: CardRect, pressScale: number = SharedElementRules.PRESS_SCALE): CardRect {
    const width: number = sourceRect.width * pressScale;
    const height: number = sourceRect.height * pressScale;
    return {
      x: SharedElementRules.rectCenterX(sourceRect) - width / 2,
      y: SharedElementRules.rectCenterY(sourceRect) - height / 2,
      width: width,
      height: height
    };
  }

  /** 任意位姿下的实际显示矩形 */
  static displayRectForPose(layout: SharedCardLayout, pose: SharedElementTransform): CardRect {
    const width: number = layout.sourceWidth * pose.scale;
    const height: number = layout.sourceHeight * pose.scale;
    const centerX: number = layout.previewCenterX + pose.offsetX;
    const centerY: number = layout.previewCenterY + pose.offsetY;
    return {
      x: centerX - width / 2,
      y: centerY - height / 2,
      width: width,
      height: height
    };
  }

  /** 峰值时实际显示矩形（用于阴影/边界校验） */
  static peakDisplayRect(layout: SharedCardLayout): CardRect {
    return {
      x: layout.previewCenterX - layout.sourceWidth * layout.peakScale / 2,
      y: layout.previewCenterY - layout.sourceHeight * layout.peakScale / 2,
      width: layout.sourceWidth * layout.peakScale,
      height: layout.sourceHeight * layout.peakScale
    };
  }

  /** 关闭终点实际显示矩形（用于验证与最新源卡片矩形重合） */
  static closeDisplayRect(layout: SharedCardLayout, latestSourceRect: CardRect): CardRect {
    const transform: SharedElementTransform = SharedElementRules.closeTransform(layout, latestSourceRect);
    return SharedElementRules.displayRectForPose(layout, transform);
  }

  /** 浮起时间线进度：0..1（按毫秒线性推进；位姿缓动在 liftPoseAt 中完成） */
  static liftProgress(startMs: number, nowMs: number, durationMs: number): number {
    if (!Number.isFinite(durationMs) || durationMs <= 0) {
      return 1;
    }
    const raw: number = (nowMs - startMs) / durationMs;
    return CardMenuRules.clamp(Number.isFinite(raw) ? raw : 0, 0, 1);
  }

  /**
   * 两段式浮起位姿：0..riseFraction 快速抬升到 peakScale 并位移归零；
   * 之后低回弹回落到稳定 targetScale。用于窗口变化时估算当前显示位置。
   */
  static liftPoseAt(progress: number, startPose: SharedElementTransform,
    layout: SharedCardLayout): SharedElementTransform {
    const p: number = CardMenuRules.clamp(progress, 0, 1);
    const riseFraction: number = SharedElementRules.LIFT_RISE_MS / SharedElementRules.LIFT_MS;
    if (p <= riseFraction) {
      const t: number = riseFraction > 0 ? p / riseFraction : 1;
      const inv: number = 1 - t;
      const eased: number = 1 - inv * inv * inv;
      return {
        offsetX: startPose.offsetX * (1 - eased),
        offsetY: startPose.offsetY * (1 - eased),
        scale: startPose.scale + (layout.peakScale - startPose.scale) * eased
      };
    }
    const settleFraction: number = 1 - riseFraction;
    const t: number = settleFraction > 0 ? (p - riseFraction) / settleFraction : 1;
    const eased: number = t * t * (3 - 2 * t);
    return {
      offsetX: 0,
      offsetY: 0,
      scale: layout.peakScale + (layout.targetScale - layout.peakScale) * eased
    };
  }

  /** 两个位姿之间的线性插值（用于关闭/重定向时间线估算） */
  static lerpTransform(from: SharedElementTransform, to: SharedElementTransform,
    progress: number): SharedElementTransform {
    const p: number = CardMenuRules.clamp(Number.isFinite(progress) ? progress : 0, 0, 1);
    return {
      offsetX: from.offsetX + (to.offsetX - from.offsetX) * p,
      offsetY: from.offsetY + (to.offsetY - from.offsetY) * p,
      scale: from.scale + (to.scale - from.scale) * p
    };
  }

  /**
   * 窗口变化时把旧布局下的当前位姿换算到新布局坐标系：
   * - 保持当前视觉中心不跳动；
   * - 以宽度比例（宽度不变时用高度比例）换算统一缩放，避免容器自然尺寸变化造成视觉突变；
   * - 之后由调用方从该位姿平滑过渡到新布局目标。
   */
  static retargetPose(oldLayout: SharedCardLayout, currentPose: SharedElementTransform,
    nextLayout: SharedCardLayout): SharedElementTransform {
    const visualCenterX: number = oldLayout.previewCenterX + currentPose.offsetX;
    const visualCenterY: number = oldLayout.previewCenterY + currentPose.offsetY;
    let ratio: number = 1;
    if (oldLayout.sourceWidth > 0 && nextLayout.sourceWidth > 0 &&
      Math.abs(oldLayout.sourceWidth - nextLayout.sourceWidth) > 0.01) {
      ratio = oldLayout.sourceWidth / nextLayout.sourceWidth;
    } else if (oldLayout.sourceHeight > 0 && nextLayout.sourceHeight > 0) {
      ratio = oldLayout.sourceHeight / nextLayout.sourceHeight;
    }
    const nextScale: number = CardMenuRules.clamp(currentPose.scale * ratio,
      SharedElementRules.SCALE_MIN, SharedElementRules.SCALE_MAX);
    return {
      offsetX: visualCenterX - nextLayout.previewCenterX,
      offsetY: visualCenterY - nextLayout.previewCenterY,
      scale: nextScale
    };
  }

  /** 关闭过程中窗口变化后的回位时长：根据已完成进度缩短，且不低于 140ms，保证到达新目标 */
  static closeRetargetDuration(baseMs: number, elapsedProgress: number, minMs: number = 140): number {
    const safeBase: number = Math.max(0, Number.isFinite(baseMs) ? baseMs : 0);
    const p: number = CardMenuRules.clamp(Number.isFinite(elapsedProgress) ? elapsedProgress : 0, 0, 1);
    const scaled: number = Math.round(safeBase * (1 - 0.7 * p));
    const floorMs: number = Math.min(safeBase, Math.max(0, minMs));
    return Math.max(floorMs, Math.min(safeBase, scaled));
  }

  static sameLayout(a: SharedCardLayout, b: SharedCardLayout): boolean {
    const eps: number = 0.01;
    return Math.abs(a.previewX - b.previewX) <= eps &&
      Math.abs(a.previewY - b.previewY) <= eps &&
      Math.abs(a.previewWidth - b.previewWidth) <= eps &&
      Math.abs(a.previewHeight - b.previewHeight) <= eps &&
      Math.abs(a.previewCenterX - b.previewCenterX) <= eps &&
      Math.abs(a.previewCenterY - b.previewCenterY) <= eps &&
      Math.abs(a.nodeX - b.nodeX) <= eps &&
      Math.abs(a.nodeY - b.nodeY) <= eps &&
      Math.abs(a.sourceWidth - b.sourceWidth) <= eps &&
      Math.abs(a.sourceHeight - b.sourceHeight) <= eps &&
      Math.abs(a.targetScale - b.targetScale) <= eps &&
      Math.abs(a.peakScale - b.peakScale) <= eps &&
      Math.abs(a.menuX - b.menuX) <= eps &&
      Math.abs(a.menuY - b.menuY) <= eps &&
      Math.abs(a.menuWidth - b.menuWidth) <= eps &&
      Math.abs(a.maxMenuHeight - b.maxMenuHeight) <= eps &&
      a.placedBelow === b.placedBelow &&
      a.mode === b.mode &&
      a.menuItemHeight === b.menuItemHeight;
  }

  private static rectInsideSafeArea(rect: CardRect, screenW: number, screenH: number,
    safeTop: number, safeBottom: number, tolerance: number): boolean {
    const minX: number = Math.min(SharedElementRules.PREVIEW_MARGIN_X, screenW / 2);
    const minY: number = Math.min(safeTop + SharedElementRules.PREVIEW_MARGIN_Y, screenH / 2);
    const maxRight: number = Math.max(minX, screenW - minX);
    const maxBottom: number = Math.max(minY, screenH - safeBottom - SharedElementRules.PREVIEW_MARGIN_Y);
    return rect.x >= minX - tolerance && rect.y >= minY - tolerance &&
      rect.x + rect.width <= maxRight + tolerance &&
      rect.y + rect.height <= maxBottom + tolerance;
  }

  /** 悬浮卡最终显示矩形是否位于窗口/安全区允许范围内 */
  static previewInsideViewport(layout: SharedCardLayout, screenW: number, screenH: number,
    safeTop: number, safeBottom: number, tolerance: number = 0.5): boolean {
    const rect: CardRect = {
      x: layout.previewX,
      y: layout.previewY,
      width: layout.previewWidth,
      height: layout.previewHeight
    };
    return SharedElementRules.rectInsideSafeArea(rect, screenW, screenH, safeTop, safeBottom, tolerance);
  }

  /** 回弹峰值矩形是否仍在阴影安全边距内 */
  static peakInsideViewport(layout: SharedCardLayout, screenW: number, screenH: number,
    safeTop: number, safeBottom: number, tolerance: number = 0.75): boolean {
    return SharedElementRules.rectInsideSafeArea(
      SharedElementRules.peakDisplayRect(layout), screenW, screenH, safeTop, safeBottom, tolerance);
  }

  /** 菜单矩形是否位于窗口安全范围内且与悬浮卡保持设计间距 */
  static menuInsideViewport(layout: SharedCardLayout, screenW: number, screenH: number,
    safeTop: number, safeBottom: number, tolerance: number = 0.5): boolean {
    if (layout.maxMenuHeight <= 0) {
      return true;
    }
    const edge: number = Math.max(SharedElementRules.MENU_SCREEN_MARGIN, SharedElementRules.MENU_SHADOW_RADIUS);
    const minX: number = Math.min(edge, screenW / 2);
    const minY: number = Math.min(safeTop + edge, screenH / 2);
    const maxRight: number = Math.max(minX, screenW - edge);
    const maxBottom: number = Math.max(minY, screenH - safeBottom - edge);
    if (layout.menuX < minX - tolerance || layout.menuX + layout.menuWidth > maxRight + tolerance ||
      layout.menuY < minY - tolerance || layout.menuY + layout.maxMenuHeight > maxBottom + tolerance) {
      return false;
    }
    const gap: number = SharedElementRules.MENU_GAP;
    const actualGap: number = layout.placedBelow ?
      layout.menuY - (layout.previewY + layout.previewHeight) :
      layout.previewY - (layout.menuY + layout.maxMenuHeight);
    return actualGap >= gap - tolerance && actualGap <= gap + 1.5;
  }
}

/**
 * 共享元素长按动画状态机：
 * - Idle → Pressing → Preparing → Lifting → Expanded → Closing → Idle；
 * - Prepare 阶段等待悬浮首帧/图片就绪，成功后 markReady() 进入 Lifting；
 * - 准备超时/失败可 cancelPreparing() 回到 Idle，恢复源卡片可见；
 * - 单调递增 token 标记当前有效动画，过期回调通过 isActive(token) 直接忽略；
 * - Closing 期间支持 reopen() 回到 Preparing 后立即 markReady() 接续 Lifting。
 */
export class SharedCardStateMachine {
  phase: string = SharedCardPhases.IDLE;
  token: number = 0;

  reset(): number {
    this.phase = SharedCardPhases.IDLE;
    this.token++;
    return this.token;
  }

  press(): boolean {
    if (this.phase !== SharedCardPhases.IDLE && this.phase !== SharedCardPhases.CLOSING) {
      return false;
    }
    this.phase = SharedCardPhases.PRESSING;
    this.token++;
    return true;
  }

  /** Pressing → Preparing：开始渲染悬浮副本并等待首帧/图片准备 */
  prepare(): number {
    if (this.phase !== SharedCardPhases.PRESSING) {
      return -1;
    }
    this.phase = SharedCardPhases.PREPARING;
    this.token++;
    return this.token;
  }

  /** Preparing → Lifting：只有当前准备令牌有效才允许视觉交接并开始浮起 */
  markReady(token: number): number {
    if (this.phase !== SharedCardPhases.PREPARING || !this.isActive(token)) {
      return -1;
    }
    this.phase = SharedCardPhases.LIFTING;
    this.token++;
    return this.token;
  }

  /** Preparing → Idle：准备超时/取消，清理中间状态并恢复源卡片可见 */
  cancelPreparing(): boolean {
    if (this.phase !== SharedCardPhases.PREPARING) {
      return false;
    }
    this.phase = SharedCardPhases.IDLE;
    this.token++;
    return true;
  }

  /** 兼容直接从 Pressing 进入 Lifting（内部经过 Preparing 状态） */
  lift(): number {
    if (this.phase !== SharedCardPhases.PRESSING) {
      return -1;
    }
    this.phase = SharedCardPhases.PREPARING;
    this.token++;
    this.phase = SharedCardPhases.LIFTING;
    this.token++;
    return this.token;
  }

  /** Lifting → Expanded；仅接受当前令牌，防止旧动画回调提前切换 */
  expand(token: number): boolean {
    if (this.phase !== SharedCardPhases.LIFTING || !this.isActive(token)) {
      return false;
    }
    this.phase = SharedCardPhases.EXPANDED;
    return true;
  }

  /** 任一活动阶段 → Closing；重复关闭返回 -1，保证单次退出 */
  close(): number {
    if (this.phase === SharedCardPhases.CLOSING || this.phase === SharedCardPhases.IDLE) {
      return -1;
    }
    this.phase = SharedCardPhases.CLOSING;
    this.token++;
    return this.token;
  }

  /** Closing → Preparing：从当前视觉状态重新打开；预览已就绪时调用方随后 markReady() */
  reopen(): number {
    if (this.phase !== SharedCardPhases.CLOSING) {
      return -1;
    }
    this.phase = SharedCardPhases.PREPARING;
    this.token++;
    return this.token;
  }

  /** Lifting 期间窗口尺寸变化：目标重算但保持 Lifting，返回新令牌使旧浮起回调失效 */
  retargetLifting(): number {
    if (this.phase !== SharedCardPhases.LIFTING) {
      return -1;
    }
    this.token++;
    return this.token;
  }

  /** Closing 期间窗口尺寸变化：重新计算回位目标与时长，旧关闭回调失效 */
  retargetClosing(): number {
    if (this.phase !== SharedCardPhases.CLOSING) {
      return -1;
    }
    this.token++;
    return this.token;
  }

  /** Closing → Idle；仅当前关闭令牌可完成退出并触发父页面回调 */
  finishClose(token: number): boolean {
    if (this.phase !== SharedCardPhases.CLOSING || !this.isActive(token)) {
      return false;
    }
    this.phase = SharedCardPhases.IDLE;
    this.token++;
    return true;
  }

  isActive(token: number): boolean {
    return token === this.token;
  }
}