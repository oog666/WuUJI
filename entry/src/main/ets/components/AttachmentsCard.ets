import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { AttachmentChoice, ATTACHMENT_KINDS, MAX_ATTACHMENTS_PER_ITEM, MAX_ATTACHMENT_CAPTION } from '../common/AttachmentRules';
import { AttachmentDraft, AttachmentService } from '../services/AttachmentService';
import { clampZoom } from '../common/SpaceMapRules';

@Component
export struct AttachmentsCard {
  @StorageProp('themeRev') themeRev: number = 0;
  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }
  @Link drafts: AttachmentDraft[];
  @Prop filesDir: string = '';
  @State selected: number = 0;
  onAdd: (camera: boolean) => void = () => {};
  onPreview: (uri: string) => void = () => {};
  onSticker: (path: string) => void = () => {};

  private path(a: AttachmentDraft): string {
    return a.stagedPath || this.filesDir + '/' + a.path;
  }

  private label(a: AttachmentDraft): string {
    return ATTACHMENT_KINDS.find((choice: AttachmentChoice) => choice.kind === a.kind)?.label ?? '其他';
  }

  private edit(choice?: AttachmentChoice, caption?: string): void {
    const a = this.drafts[this.selected];
    if (!a) return;
    const next = this.drafts.slice();
    next[this.selected] = { id: a.id, path: a.path, stagedPath: a.stagedPath, kind: choice?.kind ?? a.kind,
      caption: caption ?? a.caption, createdAt: a.createdAt, width: a.width, height: a.height, sizeBytes: a.sizeBytes };
    this.drafts = next;
  }

  private remove(): void {
    const i = this.selected;
    const next = this.drafts.slice();
    const removed = next.splice(i, 1)[0];
    this.selected = Math.max(0, i - 1);
    this.drafts = next;
    AttachmentService.discardStagedFiles([removed.stagedPath ?? '']);
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('原图与凭证').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors().TEXT_MAIN)
        Blank()
        Text(this.drafts.length + ' / ' + MAX_ATTACHMENTS_PER_ITEM).fontSize(13).fontColor(this.colors().TEXT_SUB)
      }.width('100%')
      if (this.drafts.length > 0 && this.drafts[this.selected]) {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.drafts, (a: AttachmentDraft, i: number) => {
              Stack({ alignContent: Alignment.BottomStart }) {
                Image('file://' + this.path(a)).width(88).height(88).objectFit(ImageFit.Cover)
                Text(this.label(a)).fontColor(this.colors().SNACK_TEXT).backgroundColor(this.colors().SNACK_BG)
                  .fontSize(11).padding(5).borderRadius(6).margin(6)
              }.width(92).height(92).borderRadius(12).clip(true)
              .border({ width: i === this.selected ? 3 : 1,
                color: i === this.selected ? this.colors().PRIMARY : this.colors().CARD_STROKE })
              .onClick(() => {
                if (this.selected === i) {
                  this.onPreview('file://' + this.path(a));
                } else {
                  this.selected = i;
                }
              })
            }, (a: AttachmentDraft, i: number): string =>
              a.id + this.path(a) + a.kind + '_' + i + '_' + this.selected + '_' + this.themeRev)
          }
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(ATTACHMENT_KINDS, (choice: AttachmentChoice) => {
            Text(choice.label).fontSize(12).padding({ left: 9, right: 9, top: 7, bottom: 7 })
              .margin({ right: 5, bottom: 4 }).borderRadius(16)
              .fontColor(this.drafts[this.selected].kind === choice.kind ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
              .backgroundColor(this.drafts[this.selected].kind === choice.kind ? this.colors().PRIMARY : this.colors().CHIP_BG)
              .onClick(() => this.edit(choice))
          }, (choice: AttachmentChoice): string =>
            choice.kind + this.drafts[this.selected].kind + this.selected + '_' + this.themeRev)
        }
        TextInput({ text: this.drafts[this.selected].caption, placeholder: '第 ' + (this.selected + 1) + ' 张备注（选填）' })
          .fontColor(this.colors().TEXT_MAIN).placeholderColor(this.colors().TEXT_AUX).caretColor(this.colors().PRIMARY)
          .backgroundColor(this.colors().INPUT_BG).maxLength(MAX_ATTACHMENT_CAPTION).borderRadius(12)
          .onChange((value: string) => this.edit(undefined, value))
        Row({ space: 8 }) {
          Button('预览').fontSize(13).backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
            .onClick(() => this.onPreview('file://' + this.path(this.drafts[this.selected])))
          Button('设为贴纸来源').fontSize(13).backgroundColor(this.colors().PRIMARY_SOFT).fontColor(this.colors().PRIMARY_DEEP)
            .onClick(() => this.onSticker(this.path(this.drafts[this.selected])))
          Blank()
          Button('删除').fontSize(13).backgroundColor(this.colors().BRICK_SOFT).fontColor(this.colors().BRICK)
            .onClick(() => this.remove())
        }.width('100%')
      } else {
        Text('暂无附件').fontSize(13).fontColor(this.colors().TEXT_SUB)
      }
      Row({ space: 8 }) {
        Button('拍照').layoutWeight(1).fontSize(14).backgroundColor(this.colors().CHIP_BG)
          .fontColor(this.colors().TEXT_MAIN).onClick(() => this.onAdd(true))
        Button('相册添加（' + this.drafts.length + '/4）').layoutWeight(1.6).fontSize(14)
          .backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY).onClick(() => this.onAdd(false))
      }.width('100%').enabled(this.drafts.length < MAX_ATTACHMENTS_PER_ITEM)
    }.width('100%').padding(16).borderRadius(18).margin({ top: 14 }).backgroundColor(this.colors().CARD_BG)
    .border({ width: 1, color: this.colors().CARD_STROKE })
  }
}

@Component
export struct AttachmentPreview {
  @StorageProp('themeRev') themeRev: number = 0;
  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }
  @StorageProp('safeBottomVp') bottom: number = 0;
  @StorageProp('safeTopVp') top: number = 0;
  @Prop uri: string = '';
  @State zoom: number = 1;
  @State dx: number = 0;
  @State dy: number = 0;
  private startZoom: number = 1;
  private startX: number = 0;
  private startY: number = 0;
  private w: number = 0;
  private h: number = 0;
  onClose: () => void = () => {};

  private move(x: number, y: number): void {
    const mx = this.w * (this.zoom - 1) / 2;
    const my = this.h * (this.zoom - 1) / 2;
    this.dx = Math.max(-mx, Math.min(mx, x));
    this.dy = Math.max(-my, Math.min(my, y));
  }

  private scaleTo(z: number): void {
    this.zoom = clampZoom(z);
    this.move(this.dx, this.dy);
  }

  build() {
    Column() {
      Row() {
        Text('附件预览').fontColor(this.colors().TEXT_MAIN).fontSize(18)
        Blank()
        Button('关闭').fontColor(this.colors().TEXT_MAIN).backgroundColor(this.colors().CHIP_BG).onClick(() => this.onClose())
      }.width('100%').padding(14)
      Stack() {
        Image(this.uri).objectFit(ImageFit.Contain).width('100%').height('100%')
          .scale({ x: this.zoom, y: this.zoom }).translate({ x: this.dx, y: this.dy })
      }.width('100%').layoutWeight(1).clip(true)
      .onAreaChange((_old: Area, area: Area) => { this.w = Number(area.width); this.h = Number(area.height); })
      .gesture(GestureGroup(GestureMode.Parallel,
        PinchGesture().onActionStart(() => { this.startZoom = this.zoom; })
          .onActionUpdate((e: GestureEvent) => this.scaleTo(this.startZoom * e.scale)),
        PanGesture().onActionStart(() => { this.startX = this.dx; this.startY = this.dy; })
          .onActionUpdate((e: GestureEvent) => this.move(this.startX + e.offsetX, this.startY + e.offsetY))
      ))
      Row({ space: 18 }) {
        Button('−').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => this.scaleTo(this.zoom - 0.5))
        Button(Math.round(this.zoom * 100) + '%').backgroundColor(this.colors().PRIMARY_SOFT)
          .fontColor(this.colors().PRIMARY_DEEP).onClick(() => this.scaleTo(1))
        Button('＋').backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
          .onClick(() => this.scaleTo(this.zoom + 0.5))
      }.padding(14)
    }.width('100%').height('100%').padding({ top: this.top, bottom: this.bottom })
    .backgroundColor(this.colors().PAGE_BG).zIndex(70)
  }
}
