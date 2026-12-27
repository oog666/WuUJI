import { FeatureGate, FeatureKeys } from '../common/FeatureGate';
import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { BoxSummary, ItemEntity, RouteParams } from '../common/Types';
import { encodeItemDrag } from '../common/WideLayoutRules';
import { SpotBoxRepository as Repo } from '../data/SpotBoxRepository';
import { isStickerRelPath } from '../services/BackupRules';

@Component
export struct WideBoxInspectorPanel {
  @StorageProp('themeRev') themeRev: number = 0;
  @StorageProp('safeTopVp') top: number = 0;
  @StorageProp('safeBottomVp') bottom: number = 0;
  @Prop @Watch('reload') box: BoxSummary | null = null;
  @Prop @Watch('reload') revision: number = 0;
  @Prop filesDir: string = '';
  @State items: ItemEntity[] = [];
  @State ready: boolean = false;
  @State note: string = '';
  private request: number = 0;
  onDetail: (box: BoxSummary) => void = () => {};
  onLabels: (box: BoxSummary) => void = () => {};
  onShare: (box: BoxSummary) => void = () => {};
  onDrag: (payload: string) => void = () => {};

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    this.reload();
  }

  aboutToDisappear(): void {
    this.request++;
    this.onDrag('');
  }

  private async reload(): Promise<void> {
    const seq = ++this.request;
    this.items = [];
    this.ready = false;
    this.note = '选择一个非私密收纳盒，即可在这里查看物品。';
    const box = this.box;
    const ctx = this.getUIContext().getHostContext();
    if (!ctx || !box || box.isLocked === 1) return;
    this.note = '正在读取收纳盒…';
    try {
      const current = await Repo.getBox(ctx, box.id);
      const parent = current ? await Repo.getSpace(ctx, current.spaceId) : null;
      if (seq !== this.request) return;
      if (!current || !parent || current.isLocked === 1 || parent.isLocked === 1) {
        this.note = '收纳盒已锁定或不可用';
        return;
      }
      const rows = await Repo.listItemsByBox(ctx, box.id);
      if (seq !== this.request) return;
      this.items = rows;
      this.ready = true;
    } catch {
      if (seq === this.request) this.note = '读取失败，请重新选择收纳盒';
    }
  }

  private async add(batch: boolean = false): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    const id = this.box?.id;
    if (!ctx || !id || !this.ready) return;
    try {
      const current = await Repo.getBox(ctx, id);
      const parent = current ? await Repo.getSpace(ctx, current.spaceId) : null;
      if (!current || !parent || current.isLocked === 1 || parent.isLocked === 1 || id !== this.box?.id) {
        this.reload();
        return;
      }
      const params: RouteParams = { boxId: id };
      await this.getUIContext().getRouter().pushUrl({ url: batch ? 'pages/BatchIntakePage' : 'pages/ItemEditPage', params: params });
    } catch {
      this.reload();
    }
  }

  @Builder
  private itemMovePreview() {
    Text('移动物品').fontSize(14).padding(12).borderRadius(14)
      .fontColor(this.colors().ON_PRIMARY).backgroundColor(this.colors().PRIMARY)
  }

  build() {
    Column({ space: 14 }) {
      Text('收纳盒速览').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_SUB)
      if (this.ready && this.box) {
        Row({ space: 8 }) {
          Text(this.box.codeLabel).fontSize(13).fontColor(this.colors().PRIMARY).maxLines(1).layoutWeight(1)
          Text(this.box.nfcBoundAt > 0 ? 'NFC 已绑定' : 'NFC 未绑定').fontSize(11).fontColor(this.colors().TEXT_SUB)
          Text('未锁定').fontSize(11).fontColor(this.colors().GREEN)
        }.width('100%')
        Text(this.box.name).fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN).maxLines(2)
        if (FeatureGate.isEnabled(FeatureKeys.BATCH_INTAKE)) {
          Button('批量入库').fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
            .onClick(() => { this.add(true); })
        }
        Text(this.box.locationNote || '未填写位置').fontSize(14).fontColor(this.colors().TEXT_SUB).maxLines(2)
        Row({ space: 8 }) {
          Button('+ 添加物品').layoutWeight(1).fontSize(14).fontColor(this.colors().ON_PRIMARY)
            .backgroundColor(this.colors().PRIMARY).onClick(() => this.add())
          Button('打开详情').layoutWeight(1).fontSize(14).fontColor(this.colors().PRIMARY)
            .backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => { if (this.box) this.onDetail(this.box); })
        }.width('100%')
        Row({ space: 8 }) {
          Button('分享').layoutWeight(1).fontSize(14).fontColor(this.colors().TEXT_MAIN)
            .backgroundColor(this.colors().CHIP_BG).onClick(() => { if (this.box) this.onShare(this.box); })
          Button('标签工坊').layoutWeight(1).fontSize(14).fontColor(this.colors().TEXT_MAIN)
            .backgroundColor(this.colors().CHIP_BG).onClick(() => { if (this.box) this.onLabels(this.box); })
        }.width('100%')
        if (!this.items.length) {
          Text('暂无物品')
            .fontSize(12).fontColor(this.colors().TEXT_SUB)
        }
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.items, (item: ItemEntity) => {
              Column({ space: 4 }) {
                if (isStickerRelPath(item.stickerPath)) {
                  Image('file://' + this.filesDir + '/' + item.stickerPath)
                    .width(54).height(54).objectFit(ImageFit.Contain).draggable(false)
                } else {
                  Text(item.name.slice(0, 1)).height(54).fontSize(24).fontColor(this.colors().PRIMARY)
                }
                Text(item.name + ' × ' + item.quantity).fontSize(13).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.colors().TEXT_MAIN)
              }.width('50%').padding(8).borderRadius(16).backgroundColor(this.colors().SURFACE_TRAY)
              .border({ width: 3, color: this.colors().CARD_BG }).draggable(true)
              .onDragStart((): DragItemInfo => {
                const raw = encodeItemDrag(item.id, item.boxId);
                this.onDrag(raw);
                return { extraInfo: raw, builder: () => { this.itemMovePreview(); } };
              })
              .onDragEnd(() => this.onDrag(''))
            }, (item: ItemEntity) => JSON.stringify([item.id, item.boxId, item.name, item.stickerPath]) +
              '_' + item.quantity + '_' + item.updatedAt + '_' + this.themeRev)
          }.width('100%')
        }.width('100%').layoutWeight(1).align(Alignment.Top)
      } else {
        Text(this.note).fontSize(15).fontColor(this.colors().TEXT_SUB).lineHeight(24)
      }
    }.width(300).height('100%').alignItems(HorizontalAlign.Start)
    .padding({ left: 18, right: 18, top: this.top + 22, bottom: this.bottom + 16 })
    .backgroundColor(this.colors().CARD_BG)
  }
}
