import { AppConstants } from '../../common/Constants';

interface RouteData {
  quickAction?: string;
  boxId?: string;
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
struct BoxPeekWidgetCard {
  @State failed: string[] = [];
  @LocalStorageProp('boxName') boxName: string = '未绑定收纳盒';
  @LocalStorageProp('boxId') boxId: string = '';
  @LocalStorageProp('isLocked') isLocked: boolean = false;
  @LocalStorageProp('stickers') stickers: string[] = [];
  @LocalStorageProp('formDimension') formDimension: string = '2*2';

  private open(params: RouteData): void {
    const route: WidgetRoute = { action: 'router', bundleName: AppConstants.BUNDLE_NAME,
      abilityName: AppConstants.ABILITY_NAME, params: params };
    postCardAction(this, route);
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('收纳盒一览').fontSize(12).fontColor($r('app.color.widget_text_sub'))
        Blank()
        Text(this.isLocked ? '🔒' : (this.boxId ? '打开 ›' : '待设置'))
          .fontSize(12).fontColor($r('app.color.widget_amber'))
      }.width('100%')
      Text(this.boxName).fontSize(19).fontWeight(FontWeight.Bold).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.widget_text_main'))
      if (this.boxId && !this.isLocked && this.stickers.length) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.stickers, (uri: string, i: number) => {
            Stack() {
              Text(this.boxName.slice(0, 1)).fontSize(24).fontColor($r('app.color.widget_amber'))
              if (uri && !this.failed.includes(uri)) {
                Image(uri).width('100%').height('100%').objectFit(ImageFit.Contain)
                  .backgroundColor($r('app.color.widget_amber_soft'))
                  .onError(() => { this.failed = this.failed.slice(-3).concat([uri]); })
              }
            }.width(this.formDimension === '4*4' ? '50%' : '25%')
            .height(this.formDimension === '4*4' ? '50%' : '100%')
            .padding(5).borderRadius(14).backgroundColor($r('app.color.widget_amber_soft'))
            .border({ width: 3, color: $r('app.color.widget_bg') })
          }, (uri: string, i: number) => this.failed.includes(uri) + '_' + this.boxName + '_' +
            this.formDimension + '_' + i + '_' + uri)
        }.width('100%').layoutWeight(1)
      } else {
        Text(this.isLocked ? '请在应用内验证身份' : (this.boxId ? '暂无物品贴纸' : '在「外观与主题」中绑定收纳盒'))
          .fontSize(13).fontColor($r('app.color.widget_text_sub')).layoutWeight(1)
      }
    }.width('100%').height('100%').padding(15).alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.widget_bg')).borderRadius(20)
    .onClick(() => {
      if (this.boxId && !this.isLocked) this.open({ boxId: this.boxId });
      else this.open({});
    })
  }
}
