import { AppColors } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { LABEL_TEMPLATES, LabelTemplateMeta, LabelTemplateId, LabelColorMode } from '../common/LabelLayoutRules';

@Component
export struct LabelOptionsPanel {
  @StorageProp('themeRev') themeRev: number = 0;
  @Prop templateId: LabelTemplateId = 'classic';
  @Prop colorMode: LabelColorMode = 'color';
  onTemplate: (id: LabelTemplateId) => void = () => {};
  onColor: (mode: LabelColorMode) => void = () => {};

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 4 }) {
        ForEach(LABEL_TEMPLATES, (item: LabelTemplateMeta) => {
          Button(item.id === 'classic' ? '经典' : item.id === 'visual_grid4' ? '可视四图' :
            item.id === 'big_code' ? '大字编号' : '药箱警示')
            .layoutWeight(1).height(36).fontSize(12)
            .backgroundColor(this.templateId === item.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
            .fontColor(this.templateId === item.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
            .onClick(() => this.onTemplate(item.id))
        }, (item: LabelTemplateMeta): string => `${this.themeRev}_${item.id}_${this.templateId}`)
      }
      Row({ space: 6 }) {
        Button('彩打暖纸').layoutWeight(1).height(36).fontSize(13)
          .backgroundColor(this.colorMode === 'color' ? this.colors().PRIMARY : this.colors().INPUT_BG)
          .fontColor(this.colorMode === 'color' ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
          .onClick(() => this.onColor('color'))
        Button('纯净黑白高对比').layoutWeight(1).height(36).fontSize(13)
          .backgroundColor(this.colorMode === 'thermal_bw' ? this.colors().PRIMARY : this.colors().INPUT_BG)
          .fontColor(this.colorMode === 'thermal_bw' ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
          .onClick(() => this.onColor('thermal_bw'))
      }
    }.width('100%')
  }
}
