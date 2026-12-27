import { WidgetAlertRow } from '../../common/Types';
import { AppConstants } from '../../common/Constants';

interface CardRouterParams {
  targetTab: number;
  boxId?: string;
}

interface CardAction {
  action: string;
  bundleName: string;
  abilityName: string;
  params: CardRouterParams;
}

const widgetStorage: LocalStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct ExpiryWidgetCard {
  @LocalStorageProp('expiredCount') expiredCount: number = 0;
  @LocalStorageProp('soonCount') soonCount: number = 0;
  @LocalStorageProp('totalTracked') totalTracked: number = 0;
  @LocalStorageProp('updatedLabel') updatedLabel: string = '暂无数据';
  @LocalStorageProp('alerts') alerts: Array<WidgetAlertRow> = [];
  @LocalStorageProp('formDimension') formDimension: string = '2*2';

  private firstBoxId(): string {
    if (this.formDimension !== '4*4' && this.alerts.length > 0) {
      return this.alerts[0].boxId;
    }
    return '';
  }

  private onCardTap(): void {
    const params: CardRouterParams = { targetTab: 1, boxId: this.firstBoxId() };
    const act: CardAction = {
      action: 'router',
      bundleName: AppConstants.BUNDLE_NAME,
      abilityName: AppConstants.ABILITY_NAME,
      params: params
    };
    postCardAction(this, act);
  }

  @Builder
  AlertLine(row: WidgetAlertRow) {
    Row({ space: 4 }) {
      Column()
        .width(7)
        .height(7)
        .borderRadius(3.5)
        .backgroundColor(row.isExpired ? $r('app.color.widget_brick') : $r('app.color.widget_amber'))
        .flexShrink(0)
      Text(row.name)
        .fontSize(12)
        .fontColor($r('app.color.widget_text_main'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(row.daysText)
        .fontSize(10.5)
        .fontColor(row.isExpired ? $r('app.color.widget_brick') : $r('app.color.widget_amber'))
        .maxLines(1)
        .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: 22 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  CompactView() {
    Column() {
      Row() {
        Text('临期提醒')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_text_main'))
          .layoutWeight(1)
        Text(this.updatedLabel)
          .fontSize(10)
          .fontColor($r('app.color.widget_text_aux'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(0)
      }
      .width('100%')

      Row({ space: 8 }) {
        Column() {
          Text(`${this.expiredCount}`)
            .fontSize(30)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.widget_brick'))
          Text('已过期')
            .fontSize(11)
            .fontColor($r('app.color.widget_text_sub'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .padding({ top: 10, bottom: 10 })
        .borderRadius(14)
        .backgroundColor($r('app.color.widget_brick_soft'))
        .alignItems(HorizontalAlign.Center)

        Column() {
          Text(`${this.soonCount}`)
            .fontSize(30)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.widget_amber'))
          Text('即将到期')
            .fontSize(11)
            .fontColor($r('app.color.widget_text_sub'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .padding({ top: 10, bottom: 10 })
        .borderRadius(14)
        .backgroundColor($r('app.color.widget_amber_soft'))
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .margin({ top: 8 })

      if (this.alerts.length > 0) {
        Row({ space: 4 }) {
          Column()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.alerts[0].isExpired ? $r('app.color.widget_brick') : $r('app.color.widget_amber'))
            .flexShrink(0)
          Text(this.alerts[0].name)
            .fontSize(11.5)
            .fontColor($r('app.color.widget_text_main'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.alerts[0].daysText)
            .fontSize(10.5)
            .fontColor(this.alerts[0].isExpired ? $r('app.color.widget_brick') : $r('app.color.widget_amber'))
            .maxLines(1)
            .flexShrink(0)
        }
        .width('100%')
        .constraintSize({ minHeight: 22 })
        .margin({ top: 6 })
        .alignItems(VerticalAlign.Center)
      } else {
        Text('暂无临期物品')
          .fontSize(11)
          .fontColor($r('app.color.widget_text_sub'))
          .margin({ top: 8 })
      }
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Start)
  }

  @Builder
  WideView() {
    Row() {
      Column() {
        Text('临期提醒')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_text_main'))
        Text(`追踪 ${this.totalTracked} 件`)
          .fontSize(10)
          .fontColor($r('app.color.widget_text_aux'))
          .margin({ top: 2 })
        Row({ space: 6 }) {
          Column() {
            Text(`${this.expiredCount}`)
              .fontSize(30)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.widget_brick'))
            Text('已过期')
              .fontSize(11)
              .fontColor($r('app.color.widget_text_sub'))
              .margin({ top: 2 })
          }
          .layoutWeight(1)
          .padding({ top: 10, bottom: 10 })
          .borderRadius(14)
          .backgroundColor($r('app.color.widget_brick_soft'))
          .alignItems(HorizontalAlign.Center)

          Column() {
            Text(`${this.soonCount}`)
              .fontSize(30)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.widget_amber'))
            Text('即将到期')
              .fontSize(11)
              .fontColor($r('app.color.widget_text_sub'))
              .margin({ top: 2 })
          }
          .layoutWeight(1)
          .padding({ top: 10, bottom: 10 })
          .borderRadius(14)
          .backgroundColor($r('app.color.widget_amber_soft'))
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .margin({ top: 8 })
      }
      .width('44%')
      .alignItems(HorizontalAlign.Start)

      Column() {
        if (this.alerts.length === 0) {
          Text('暂无临期物品')
            .fontSize(12)
            .fontColor($r('app.color.widget_text_sub'))
        } else {
          ForEach(this.alerts, (row: WidgetAlertRow) => {
            this.AlertLine(row)
          }, (row: WidgetAlertRow): string => `${row.itemId}_${row.name}_${row.boxName}_${row.daysText}_${row.isExpired}`)
        }
      }
      .layoutWeight(1)
      .margin({ left: 12 })
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack() {
      Column() {
        if (this.formDimension === '4*4') {
          Column({ space: 8 }) {
            Row() {
              Text('临期提醒').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.widget_text_main'))
              Blank()
              Text(this.updatedLabel).fontSize(11).fontColor($r('app.color.widget_text_aux'))
            }.width('100%')
            Row({ space: 8 }) {
              Text('已过期  ' + this.expiredCount).fontColor($r('app.color.widget_brick'))
                .padding(10).borderRadius(12).backgroundColor($r('app.color.widget_brick_soft')).layoutWeight(1)
              Text('即将到期  ' + this.soonCount).fontColor($r('app.color.widget_amber'))
                .padding(10).borderRadius(12).backgroundColor($r('app.color.widget_amber_soft')).layoutWeight(1)
            }.width('100%')
            if (!this.alerts.length) {
              Text('暂无临期物品').fontSize(14).fontColor($r('app.color.widget_text_sub')).layoutWeight(1)
            }
            ForEach(this.alerts, (row: WidgetAlertRow) => {
              Column() {
                this.AlertLine(row)
                Text(row.boxName).maxLines(1).fontSize(11).fontColor($r('app.color.widget_text_sub'))
              }.alignItems(HorizontalAlign.Start).layoutWeight(1).width('100%')
            }, (row: WidgetAlertRow) => JSON.stringify(row))
          }.width('100%').height('100%').padding(16)
        } else if (this.formDimension === '2*4') {
          this.WideView()
        } else {
          this.CompactView()
        }
      }
      .width('100%')
      .height('100%')
      .borderRadius(20)
      .backgroundColor($r('app.color.widget_bg'))
      .border({ width: 1, color: $r('app.color.widget_stroke') })
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .onClick(() => {
      this.onCardTap();
    })
  }
}
