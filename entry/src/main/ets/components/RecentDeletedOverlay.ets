import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { DeleteKinds, DeletedRecordEntity } from '../common/Types';
import { DateUtil } from '../common/DateUtil';
import { deleteKindLabel } from '../services/DeletionRules';
import { HelpEntry } from './HelpEntry';
import { HelpTopicIds } from '../common/HelpCatalog';

/**
 * 「最近删除」列表弹层：展示删除对象名称、类型、删除时间、包含物品数量，并提供恢复与永久删除入口。
 * 永久删除的二次确认由宿主页面统一弹出（便于统一处理 Esc / 返回键取消与忙碌状态）。
 */
@Component
export struct RecentDeletedOverlay {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop records: Array<DeletedRecordEntity> = [];
  @Prop busyId: string = '';
  @Prop safeTopVp: number = 0;
  @Prop safeBottomVp: number = 0;
  onClose: () => void = () => {};
  onRestore: (recordId: string) => void = () => {};
  onAskPermanentDelete: (recordId: string) => void = () => {};

  private typeLabel(record: DeletedRecordEntity): string {
    return deleteKindLabel(record.deleteType);
  }

  private badgeColor(record: DeletedRecordEntity): string {
    if (record.deleteType === DeleteKinds.SPACE) {
      return this.colors().PRIMARY;
    }
    if (record.deleteType === DeleteKinds.BOX) {
      return this.colors().AMBER;
    }
    return this.colors().GREEN;
  }

  private badgeBg(record: DeletedRecordEntity): string {
    if (record.deleteType === DeleteKinds.SPACE) {
      return this.colors().PRIMARY_SOFT;
    }
    if (record.deleteType === DeleteKinds.BOX) {
      return this.colors().AMBER_SOFT;
    }
    return this.colors().GREEN_SOFT;
  }

  private summaryText(record: DeletedRecordEntity): string {
    if (record.deleteType === DeleteKinds.SPACE) {
      return `${record.boxCount} 盒 · ${record.itemCount} 种 · ${record.quantityTotal} 件`;
    }
    if (record.deleteType === DeleteKinds.BOX) {
      return `${record.itemCount} 种 · ${record.quantityTotal} 件`;
    }
    return `${record.quantityTotal} 件`;
  }

  private recordKey(record: DeletedRecordEntity): string {
    return `${record.id}_${record.deletedAt}_${record.targetId}_${this.busyId === record.id ? 'b' : 'n'}`;
  }

  build() {
    Stack() {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      Column()
        // 略大于屏幕，避免整框缩放/上移转场时在边缘露出缝隙
        .width('112%')
        .height('112%')
        .backgroundColor(this.colors().SCRIM)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          if (this.busyId.length === 0) {
            this.onClose();
          }
        })

      Column({ space: 12 }) {
        Row() {
          Row({ space: 2 }) {
            Text('最近删除')
              .fontSize(19)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors().TEXT_MAIN)
            HelpEntry({ topicId: HelpTopicIds.RECENT_DELETED, iconSize: 17, hitSize: 34 })
          }
          .alignItems(VerticalAlign.Center)
          .layoutWeight(1)

          Text('关闭')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_SUB)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(999)
            .backgroundColor(this.colors().INPUT_BG)
            .clickEffect(Motion.pressEffect())
            .onClick(() => {
              if (this.busyId.length === 0) {
                this.onClose();
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        if (this.records.length === 0) {
          Column() {
            Text('暂无最近删除')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_SUB)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll() {
            Column({ space: 12 }) {
              ForEach(this.records, (record: DeletedRecordEntity) => {
                Column({ space: 10 }) {
                  Row({ space: 8 }) {
                    Text(this.typeLabel(record))
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.badgeColor(record))
                      .backgroundColor(this.badgeBg(record))
                      .borderRadius(999)
                      .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                    Text(record.targetName)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors().TEXT_MAIN)
                      .layoutWeight(1)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(`删除于 ${DateUtil.formatDateTime(record.deletedAt)}`)
                    .fontSize(12)
                    .fontColor(this.colors().TEXT_SUB)
                    .alignSelf(ItemAlign.Start)
                  Text(this.summaryText(record))
                    .fontSize(12)
                    .fontColor(this.colors().TEXT_SUB)
                    .alignSelf(ItemAlign.Start)

                  Row({ space: 10 }) {
                    Text('恢复')
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .textAlign(TextAlign.Center)
                      .backgroundColor(this.busyId.length === 0 || this.busyId === record.id
                        ? this.colors().PRIMARY : this.colors().CARD_STROKE)
                      .fontColor(this.busyId.length === 0 || this.busyId === record.id ? this.colors().ON_PRIMARY : this.colors().TEXT_AUX)
                      .borderRadius(12)
                      .opacity(this.busyId.length > 0 && this.busyId !== record.id ? 0.55 : 1)
                      .hoverEffect(HoverEffect.Highlight)
                      .clickEffect(Motion.pressEffect())
                      .onClick(() => {
                        if (this.busyId.length === 0) {
                          this.onRestore(record.id);
                        }
                      })
                    Text(this.busyId === record.id ? '处理中…' : '永久删除')
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .textAlign(TextAlign.Center)
                      .backgroundColor(this.colors().BRICK_SOFT)
                      .fontColor(this.colors().BRICK)
                      .borderRadius(12)
                      .opacity(this.busyId.length > 0 && this.busyId !== record.id ? 0.5 : 1)
                      .hoverEffect(HoverEffect.Highlight)
                      .clickEffect(Motion.pressEffect())
                      .onClick(() => {
                        if (this.busyId.length === 0) {
                          this.onAskPermanentDelete(record.id);
                        }
                      })
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(14)
                .borderRadius(16)
                .backgroundColor(this.colors().SURFACE_SOFT)
                .border({ width: 1, color: this.colors().CARD_STROKE })
                .alignItems(HorizontalAlign.Start)
                // 恢复/永久删除后记录平滑淡出，其余记录在宿主 animateTo 中平滑补位
                .transition(Motion.listItemTransition())
              }, (record: DeletedRecordEntity): string => this.themeRev + '_' + (this.recordKey(record)))
            }
            .width('100%')
          }
          .width('100%')
          .layoutWeight(1)
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
        }
      }
      .width('92%')
      .height('80%')
      .constraintSize({ maxWidth: 620 })
      .padding({
        left: 18,
        right: 18,
        top: 18,
        bottom: 18
      })
      .borderRadius(24)
      .backgroundColor(this.colors().CARD_BG)
      .shadow({ radius: 24, color: this.colors().SHADOW_COLOR, offsetY: 8 })
      .margin({ top: Math.min(this.safeTopVp, 20) })
    }
    .width('100%')
    .height('100%')
    .transition(Motion.panelTransition())
  }
}