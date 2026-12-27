import { AppConstants } from '../../common/Constants';

interface RouteData {
  quickAction?: string;
  boxId?: string;
  autoListen?: boolean;
}

interface WidgetRoute {
  action: string;
  bundleName: string;
  abilityName: string;
  params: RouteData;
}

const storage = new LocalStorage();

@Entry(storage)
@Component
struct QuickToolsWidgetCard {
  @LocalStorageProp('formDimension') formDimension: string = '2*2';

  private open(params: RouteData): void {
    const route: WidgetRoute = { action: 'router', bundleName: AppConstants.BUNDLE_NAME,
      abilityName: AppConstants.ABILITY_NAME, params: params };
    postCardAction(this, route);
  }

  @Builder
  ActionTile(action: string, label: string, icon: Resource, background: Resource) {
    Column({ space: 3 }) {
      Image(icon)
        .width(22)
        .height(22)
        .objectFit(ImageFit.Contain)
        .fillColor($r('app.color.widget_brick'))
      Text(label)
        .fontSize(13)
        .fontColor($r('app.color.widget_text_main'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .height('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .borderRadius(13)
    .backgroundColor(background)
    .onClick(() => {
      if (action === 'voice') {
        this.open({ quickAction: 'voice', autoListen: true });
      } else {
        this.open({ quickAction: action });
      }
    })
  }

  build() {
    Column({ space: 6 }) {
      if (this.formDimension === '1*2') {
        Row({ space: 6 }) {
          this.ActionTile('voice', '语音', $r('app.media.widget_quick_voice'), $r('app.color.widget_brick_soft'))
          this.ActionTile('scan', '扫码', $r('app.media.widget_quick_scan'), $r('app.color.widget_amber_soft'))
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Row({ space: 6 }) {
          this.ActionTile('voice', '语音', $r('app.media.widget_quick_voice'), $r('app.color.widget_brick_soft'))
          this.ActionTile('search', '搜索', $r('app.media.widget_quick_search'), $r('app.color.widget_amber_soft'))
        }
        .width('100%')
        .layoutWeight(1)

        Row({ space: 6 }) {
          this.ActionTile('scan', '扫码', $r('app.media.widget_quick_scan'), $r('app.color.widget_amber_soft'))
          this.ActionTile('expiry', '临期', $r('app.media.widget_quick_expiry'), $r('app.color.widget_brick_soft'))
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .padding(7)
    .borderRadius(20)
    .backgroundColor($r('app.color.widget_bg'))
    .clip(true)
  }
}
