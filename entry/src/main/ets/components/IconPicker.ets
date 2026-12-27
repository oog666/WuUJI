import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { IconCatalog } from '../common/IconCatalog';

@Component
export struct IconPicker {
  @StorageProp('themeRev') themeRev: number = 0;
  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }
  @Link icon: string;
  @Link color: string;
  @Prop space: boolean = false;

  build() {
    Column({ space: 8 }) {
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.space ? IconCatalog.spaces : IconCatalog.boxes, (key: string) => {
            Column({ space: 3 }) {
              SymbolGlyph(IconCatalog.symbol(key)).fontSize(20).fontColor([this.color])
              Text(IconCatalog.label(key)).fontSize(11).fontColor(this.colors().TEXT_MAIN)
            }.width(52).height(54).justifyContent(FlexAlign.Center).borderRadius(12)
            .backgroundColor(this.icon === key ? this.colors().PRIMARY_SOFT : this.colors().CHIP_BG)
            .border({ width: this.icon === key ? 1 : 0, color: this.colors().PRIMARY })
            .onClick(() => { this.icon = key; })
          }, (key: string): string => key + this.icon + this.color + this.themeRev)
        }
      }.scrollable(ScrollDirection.Horizontal).width('100%').scrollBar(BarState.Off)
      Scroll() {
        Row({ space: 8 }) {
          ForEach(IconCatalog.colors.includes(this.color) ? IconCatalog.colors : [this.color].concat(IconCatalog.colors),
            (value: string) => {
              Row().width(30).height(30).borderRadius(15).backgroundColor(value)
                .border({ width: this.color === value ? 3 : 0, color: this.colors().TEXT_MAIN })
                .onClick(() => { this.color = value; })
            }, (value: string): string => value + this.color + this.themeRev)
        }
      }.scrollable(ScrollDirection.Horizontal).width('100%').scrollBar(BarState.Off)
    }.width('100%').margin({ top: 10 })
  }
}
