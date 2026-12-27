import { BoxSummary, SpaceWithBoxes } from './Types';

/**
 * 首页折叠卡片稳定渲染 Key 纯规则：
 * - 外层收纳处 Key 必须覆盖所有可见子收纳盒字段及顺序，避免“盒数/物品总数不变但内容变化”时复用旧组件；
 * - 仍保留稳定 ID 前缀，仅受影响收纳处 Key 变化，其余未变化卡片继续复用；
 * - 内层收纳盒 Key 保持同样完整快照，配合外层 Key 仅重建真正变化的卡片。
 */
export class CardRefreshRules {
  static boxFingerprint(box: BoxSummary): string {
    return `${box.id}_${box.isLocked ?? 0}_${box.spaceId}_${box.spaceName}_${box.sortOrder}_${box.updatedAt}_${box.name}_` +
      `${box.iconKey ?? "box"}_${box.codeLabel}_${box.colorTag}_${box.locationNote}_${box.nfcBoundAt}_${box.itemCount}_` +
      `${box.alertCount}_${box.previewStickers.join('|')}`;
  }

  /** 收纳处摘要字段指纹（不含子收纳盒详情，子盒变化由 BoxCardModel 局部更新） */
  static spaceSummaryKey(space: SpaceWithBoxes): string {
    return `${space.id}_${space.isLocked ?? 0}_${space.sortOrder}_${space.updatedAt}_${space.name}_${space.iconKey}_${space.accentColor}_` +
      `${space.nfcBoundAt}_${space.boxes.length}_${space.totalItems}`;
  }

  static boxesOrderKey(boxes: Array<BoxSummary>): string {
    let result: string = '';
    for (let i = 0; i < boxes.length; i++) {
      result += `${i > 0 ? '|' : ''}${boxes[i].id}`;
    }
    return result;
  }

  static spaceChildFingerprint(space: SpaceWithBoxes): string {
    let result: string = '';
    for (let i = 0; i < space.boxes.length; i++) {
      result += `${i > 0 ? '||' : ''}${CardRefreshRules.boxFingerprint(space.boxes[i])}`;
    }
    return result;
  }

  static boxKey(box: BoxSummary, prefix: string = 'box'): string {
    return `${prefix}_${CardRefreshRules.boxFingerprint(box)}`;
  }

  static spaceKey(space: SpaceWithBoxes, focused: boolean): string {
    const children: string = CardRefreshRules.spaceChildFingerprint(space);
    return `${space.id}_${space.isLocked ?? 0}_${space.sortOrder}_${space.updatedAt}_${space.name}_${space.iconKey}_${space.accentColor}_` +
      `${space.nfcBoundAt}_${space.boxes.length}_${space.totalItems}_${focused ? 'f' : 'n'}__${children}`;
  }
}