import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { HelpTopicIds } from '../common/HelpCatalog';
import { Motion } from '../common/Motion';
import { SpaceWithBoxes } from '../common/Types';
import { HelpEntry } from './HelpEntry';

/**
 * 移动收纳盒：选择一个目标收纳处。
 * 当前所属收纳处标记「当前」并禁用；确认后由父页面调用事务型移动 API（保留 ID / 贴纸 / NFC）。
 */
@Component
export struct MoveBoxDialog {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop boxName: string = '';
  @Prop currentSpaceId: string = '';
  @Prop @Watch('onSpacesChanged') spaces: Array<SpaceWithBoxes> = [];
  @Prop busy: boolean = false;
  @Prop errorText: string = '';
  onCancel: () => void = () => {};
  onConfirm: (targetSpaceId: string) => void = () => {};
  @State selectedId: string = '';

  private isSelectable(spaceId: string): boolean {
    if (spaceId.length === 0 || spaceId === this.currentSpaceId) {
      return false;
    }
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].id === spaceId) {
        return true;
      }
    }
    return false;
  }

  /** 目标收纳处列表刷新（如目标已被删除）后清理失效的选中项，避免确认按钮指向不存在的目标 */
  private onSpacesChanged(): void {
    if (this.selectedId.length > 0 && !this.isSelectable(this.selectedId)) {
      this.selectedId = '';
    }
  }

  private hasSelectable(): boolean {
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].id !== this.currentSpaceId) {
        return true;
      }
    }
    return false;
  }

  private selectedSpaceName(): string {
    for (let i = 0; i < this.spaces.length; i++) {
      if (this.spaces[i].id === this.selectedId) {
        return this.spaces[i].name;
      }
    }
    return '';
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
          Text('移动收纳盒')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
          HelpEntry({ topicId: HelpTopicIds.MOVE_TARGET, iconSize: 16, hitSize: 30 })
        }
        .alignItems(VerticalAlign.Center)
        Text(`「${this.boxName}」`)
          .fontSize(12.5)
          .fontColor(this.colors().TEXT_SUB)
          .margin({ top: 6 })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)

        if (this.spaces.length === 0) {
          Text('暂无可选收纳处')
            .fontSize(13)
            .fontColor(this.colors().TEXT_AUX)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 28, bottom: 28 })
        } else {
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
                    Text(`${space.boxes.length} 盒 · ${space.totalItems} 件`)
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
                  } else if (this.selectedId === space.id) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(18)
                      .fontColor([this.colors().PRIMARY])
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: 54 })
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .borderRadius(14)
                .backgroundColor(this.selectedId === space.id && space.id !== this.currentSpaceId
                  ? this.colors().PRIMARY_SOFT : this.colors().SURFACE_SOFT)
                .border({
                  width: 1,
                  color: this.selectedId === space.id && space.id !== this.currentSpaceId
                    ? this.colors().PRIMARY : this.colors().SURFACE_TRAY
                })
                .opacity(space.id === this.currentSpaceId ? 0.5 : 1)
                .onClick(() => {
                  if (this.busy || space.id === this.currentSpaceId) {
                    return;
                  }
                  this.selectedId = space.id;
                })
              }, (space: SpaceWithBoxes): string => this.themeRev + '_' + (`${space.id}_${this.selectedId === space.id ? 's' : 'n'}`))
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 300 })
          .margin({ top: 14 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }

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
          Button(this.busy ? '移动中…' : (this.selectedId.length > 0 ? `移至「${this.selectedSpaceName()}」` : '移动到此'))
            .layoutWeight(1)
            .height(46)
            .backgroundColor(this.selectedId.length > 0 && !this.busy ? this.colors().PRIMARY : this.colors().CARD_STROKE)
            .fontColor(this.colors().ON_PRIMARY)
            .borderRadius(14)
            .enabled(!this.busy && this.selectedId.length > 0)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              if (!this.busy && this.selectedId.length > 0) {
                this.onConfirm(this.selectedId);
              }
            })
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