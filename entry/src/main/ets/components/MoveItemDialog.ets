import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { HelpTopicIds } from '../common/HelpCatalog';
import { Motion } from '../common/Motion';
import { BoxSummary, SpaceWithBoxes } from '../common/Types';
import { HelpEntry } from './HelpEntry';

/**
 * 移动物品：分级选择「收纳处 → 收纳盒」。
 * - 第一步选择目标收纳处（无收纳盒的收纳处不可进入）；
 * - 第二步选择目标收纳盒，当前所在收纳盒标记「当前所在」并禁用，可返回重选；
 * - 确认后由父页面调用事务型移动 API（保留 ID / 贴纸 / NFC 绑定 / 数量 / 备注等全部字段）。
 */
@Component
export struct MoveItemDialog {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop itemName: string = '';
  @Prop currentSpaceId: string = '';
  @Prop currentBoxId: string = '';
  @Prop @Watch('onSpacesChanged') spaces: Array<SpaceWithBoxes> = [];
  @Prop busy: boolean = false;
  @Prop errorText: string = '';
  onCancel: () => void = () => {};
  onConfirm: (targetBoxId: string) => void = () => {};
  @State step: number = 0;
  @State pickedSpaceId: string = '';
  @State pickedSpaceName: string = '';
  @State selectedBoxId: string = '';

  /** 收纳处 / 收纳盒列表刷新（如目标被删除）后回退失效步骤与选中项 */
  private onSpacesChanged(): void {
    if (this.step === 0) {
      return;
    }
    let spaceFound: boolean = false;
    let spaceName: string = '';
    let hasBoxes: boolean = false;
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].id === this.pickedSpaceId) {
        spaceFound = true;
        spaceName = this.spaces[i].name;
        hasBoxes = this.spaces[i].boxes.length > 0;
        break;
      }
    }
    if (!spaceFound || !hasBoxes) {
      this.step = 0;
      this.pickedSpaceId = '';
      this.pickedSpaceName = '';
      this.selectedBoxId = '';
      return;
    }
    this.pickedSpaceName = spaceName;
    if (this.selectedBoxId.length > 0) {
      const boxes: Array<BoxSummary> = this.boxesOfPicked();
      let boxValid: boolean = false;
      for (let i = 0; i < boxes.length; i++) {
        if (boxes[i].id === this.selectedBoxId && boxes[i].id !== this.currentBoxId) {
          boxValid = true;
          break;
        }
      }
      if (!boxValid) {
        this.selectedBoxId = '';
      }
    }
  }

  private boxesOfPicked(): Array<BoxSummary> {
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].id === this.pickedSpaceId) {
        return this.spaces[i].boxes;
      }
    }
    return [];
  }

  private pickedHasOtherBox(): boolean {
    const boxes: Array<BoxSummary> = this.boxesOfPicked();
    for (let i = 0; i < boxes.length; i++) {
      if (boxes[i].id !== this.currentBoxId) {
        return true;
      }
    }
    return false;
  }

  private selectedBoxName(): string {
    const boxes: Array<BoxSummary> = this.boxesOfPicked();
    for (let i = 0; i < boxes.length; i++) {
      if (boxes[i].id === this.selectedBoxId) {
        return boxes[i].name;
      }
    }
    return '';
  }

  private pickSpace(space: SpaceWithBoxes): void {
    if (this.busy || space.boxes.length === 0) {
      return;
    }
    this.pickedSpaceId = space.id;
    this.pickedSpaceName = space.name;
    this.selectedBoxId = '';
    this.step = 1;
  }

  private backToSpaces(): void {
    if (this.busy) {
      return;
    }
    this.step = 0;
    this.selectedBoxId = '';
  }

  @Builder
  SpaceStep() {
    Scroll() {
      Column({ space: 8 }) {
        ForEach(this.spaces, (space: SpaceWithBoxes) => {
          Row({ space: 10 }) {
            Column()
              .width(10)
              .height(10)
              .borderRadius(5)
              .backgroundColor(space.accentColor)
            Column({ space: 2 }) {
              Text(space.name)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_MAIN)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(space.boxes.length > 0
                ? `${space.boxes.length} 盒 · ${space.totalItems} 件`
                : '暂无收纳盒')
                .fontSize(11)
                .fontColor(this.colors().TEXT_AUX)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (space.id === this.currentSpaceId) {
              Text('当前')
                .fontSize(11)
                .fontColor(this.colors().TEXT_AUX)
                .backgroundColor(this.colors().SURFACE_TRAY)
                .borderRadius(999)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            }
            if (space.boxes.length > 0) {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(15)
                .fontColor([this.colors().TEXT_AUX])
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 54 })
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .borderRadius(14)
          .backgroundColor(this.colors().SURFACE_SOFT)
          .border({ width: 1, color: this.colors().SURFACE_TRAY })
          .opacity(space.boxes.length === 0 ? 0.45 : 1)
          .onClick(() => {
            this.pickSpace(space);
          })
        }, (space: SpaceWithBoxes): string => this.themeRev + '_' + (`${space.id}_${space.boxes.length}`))
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ maxHeight: 300 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  BoxStep() {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.chevron_left'))
        .fontSize(16)
        .fontColor([this.colors().PRIMARY])
      Text(this.pickedSpaceName)
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().PRIMARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .height(36)
    .margin({ top: 10 })
    .onClick(() => {
      this.backToSpaces();
    })

    if (!this.pickedHasOtherBox()) {
      Text('暂无其他可选收纳盒')
        .fontSize(12.5)
        .fontColor(this.colors().TEXT_AUX)
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 24, bottom: 24 })
    } else {
      Scroll() {
        Column({ space: 8 }) {
          ForEach(this.boxesOfPicked(), (box: BoxSummary) => {
            Row({ space: 10 }) {
              Text(box.codeLabel)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(box.colorTag)
                .backgroundColor(this.colors().CHIP_BG)
                .borderRadius(7)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              Column({ space: 2 }) {
                Text(box.name)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_MAIN)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(box.locationNote.length > 0 ? box.locationNote : `${box.itemCount} 件`)
                  .fontSize(11)
                  .fontColor(this.colors().TEXT_AUX)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (box.id === this.currentBoxId) {
                Text('当前所在')
                  .fontSize(11)
                  .fontColor(this.colors().TEXT_AUX)
                  .backgroundColor(this.colors().SURFACE_TRAY)
                  .borderRadius(999)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              } else if (this.selectedBoxId === box.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(18)
                  .fontColor([this.colors().PRIMARY])
              }
            }
            .width('100%')
            .constraintSize({ minHeight: 54 })
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(14)
            .backgroundColor(this.selectedBoxId === box.id && box.id !== this.currentBoxId
              ? this.colors().PRIMARY_SOFT : this.colors().SURFACE_SOFT)
            .border({
              width: 1,
              color: this.selectedBoxId === box.id && box.id !== this.currentBoxId
                ? this.colors().PRIMARY : this.colors().SURFACE_TRAY
            })
            .opacity(box.id === this.currentBoxId ? 0.5 : 1)
            .onClick(() => {
              if (this.busy || box.id === this.currentBoxId) {
                return;
              }
              this.selectedBoxId = box.id;
            })
          }, (box: BoxSummary): string => this.themeRev + '_' + (`${box.id}_${this.selectedBoxId === box.id ? 's' : 'n'}`))
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 264 })
      .margin({ top: 4 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  build() {
    Stack() {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column()
        .width('112%')
        .height('112%')
        .backgroundColor(this.colors().SCRIM)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          if (!this.busy) {
            this.onCancel();
          }
        })

      Column() {
        Row({ space: 4 }) {
          Text('移动物品')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
          if (this.step === 0) {
            HelpEntry({ topicId: HelpTopicIds.MOVE_TARGET, iconSize: 16, hitSize: 30 })
          }
        }
        .alignItems(VerticalAlign.Center)
        Text(this.step === 0
          ? `「${this.itemName}」· 选择收纳处`
          : `「${this.itemName}」· 选择收纳盒`)
          .fontSize(12.5)
          .fontColor(this.colors().TEXT_SUB)
          .margin({ top: 6 })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)

        Column() {
          if (this.step === 0) {
            this.SpaceStep()
          } else {
            this.BoxStep()
          }
        }
        .width('100%')
        .margin({ top: 14 })

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(12)
            .fontColor(this.colors().BRICK)
            .width('100%')
            .margin({ top: 10 })
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        Row({ space: 12 }) {
          if (this.step === 0) {
            Button('取消')
              .layoutWeight(1)
              .height(46)
              .backgroundColor(this.colors().INPUT_BG)
              .fontColor(this.colors().TEXT_SUB)
              .borderRadius(14)
              .enabled(!this.busy)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                if (!this.busy) {
                  this.onCancel();
                }
              })
          } else {
            Button('上一步')
              .layoutWeight(1)
              .height(46)
              .backgroundColor(this.colors().INPUT_BG)
              .fontColor(this.colors().TEXT_SUB)
              .borderRadius(14)
              .enabled(!this.busy)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.backToSpaces();
              })
          }
          if (this.step === 0) {
            Button('请选择收纳处')
              .layoutWeight(1)
              .height(46)
              .backgroundColor(this.colors().CARD_STROKE)
              .fontColor(this.colors().ON_PRIMARY)
              .borderRadius(14)
              .enabled(false)
              .onClick(() => {
              })
          } else {
            Button(this.busy ? '移动中…' : (this.selectedBoxId.length > 0 ? `移至「${this.selectedBoxName()}」` : '移动到此'))
              .layoutWeight(1)
              .height(46)
              .backgroundColor(this.selectedBoxId.length > 0 && !this.busy ? this.colors().PRIMARY : this.colors().CARD_STROKE)
              .fontColor(this.colors().ON_PRIMARY)
              .borderRadius(14)
              .enabled(!this.busy && this.selectedBoxId.length > 0)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                if (!this.busy && this.selectedBoxId.length > 0) {
                  this.onConfirm(this.selectedBoxId);
                }
              })
          }
        }
        .width('100%')
        .margin({ top: 20 })
      }
      .width('86%')
      .constraintSize({ maxWidth: 420 })
      .padding(22)
      .borderRadius(24)
      .backgroundColor(this.colors().CARD_BG)
      .shadow({ radius: 24, color: this.colors().SHADOW_COLOR, offsetY: 8 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .transition(Motion.dialogTransition())
  }
}