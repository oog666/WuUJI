import { CardRefreshRules } from './CardRefreshRules';
import { BoxSummary, SpaceWithBoxes } from './Types';

/**
 * 首页折叠卡片的响应式视图模型：
 * - SpaceCardModel / BoxCardModel 为 @Observed 对象，页面按稳定 ID 复用；
 * - 单个收纳盒内容变化时仅更新对应 BoxCardModel.box，通过 @ObjectLink 局部刷新子卡片，
 *   不销毁收纳处组件子树，保留展开状态、滚动位置与已加载贴纸图片；
 * - 顺序变化时仅重排数组，ForEach 以 box.id 为 Key 移动既有子组件而不是销毁重建。
 */
@Observed
export class BoxCardModel {
  id: string;
  box: BoxSummary;
  masked: boolean = false;
  expanded: boolean = false;
  private fingerprint: string = '';

  constructor(box: BoxSummary) {
    this.id = box.id;
    this.box = box;
    this.fingerprint = CardRefreshRules.boxFingerprint(box);
  }

  update(box: BoxSummary, expanded: boolean): void {
    const nextFingerprint: string = CardRefreshRules.boxFingerprint(box);
    if (nextFingerprint !== this.fingerprint) {
      this.box = box;
      this.fingerprint = nextFingerprint;
    }
    if (this.expanded !== expanded) {
      this.expanded = expanded;
    }
  }
}

@Observed
export class SpaceCardModel {
  id: string;
  space: SpaceWithBoxes;
  boxes: Array<BoxCardModel> = [];
  masked: boolean = false;
  expanded: boolean = false;
  /** 摘要统计（@Observed 顶层字段）：子盒内容变化时父摘要也能局部刷新 */
  boxCount: number = 0;
  totalItems: number = 0;
  alertCount: number = 0;
  get iconKey(): string {
    return this.space.iconKey;
  }

  private summaryFingerprint: string = '';
  private boxesOrder: string = '';

  constructor(space: SpaceWithBoxes, expanded: boolean, expandedBoxIds: Array<string>) {
    this.id = space.id;
    this.space = space;
    this.expanded = expanded;
    this.sync(space, expanded, expandedBoxIds);
  }

  sync(space: SpaceWithBoxes, expanded: boolean, expandedBoxIds: Array<string>): void {
    const nextSummary: string = CardRefreshRules.spaceSummaryKey(space);
    if (nextSummary !== this.summaryFingerprint) {
      this.space = space;
      this.summaryFingerprint = nextSummary;
    }
    if (this.expanded !== expanded) {
      this.expanded = expanded;
    }

    const existing: Map<string, BoxCardModel> = new Map<string, BoxCardModel>();
    for (let i = 0; i < this.boxes.length; i++) {
      existing.set(this.boxes[i].id, this.boxes[i]);
    }
    const nextBoxes: Array<BoxCardModel> = [];
    for (let i = 0; i < space.boxes.length; i++) {
      const box: BoxSummary = space.boxes[i];
      const old: BoxCardModel | undefined = existing.get(box.id);
      let model: BoxCardModel;
      if (old !== undefined) {
        model = old;
        model.update(box, expandedBoxIds.indexOf(box.id) >= 0);
      } else {
        model = new BoxCardModel(box);
        model.update(box, expandedBoxIds.indexOf(box.id) >= 0);
      }
      nextBoxes.push(model);
    }
    const nextOrder: string = CardRefreshRules.boxesOrderKey(space.boxes);
    let orderChanged: boolean = nextOrder !== this.boxesOrder || nextBoxes.length !== this.boxes.length;
    if (!orderChanged) {
      // 同一顺序下若模型对象被替换（极端删除恢复同 ID）也要更新数组
      for (let i = 0; i < nextBoxes.length; i++) {
        if (nextBoxes[i] !== this.boxes[i]) {
          orderChanged = true;
          break;
        }
      }
    }
    if (orderChanged) {
      this.boxes = nextBoxes;
      this.boxesOrder = nextOrder;
    }
    // 即使收纳盒顺序不变，也更新父摘要统计，保证子盒临期/数量变化实时反映
    let alerts: number = 0;
    for (let i = 0; i < space.boxes.length; i++) {
      alerts += space.boxes[i].alertCount;
    }
    if (this.boxCount !== space.boxes.length) {
      this.boxCount = space.boxes.length;
    }
    if (this.totalItems !== space.totalItems) {
      this.totalItems = space.totalItems;
    }
    if (this.alertCount !== alerts) {
      this.alertCount = alerts;
    }
  }
}