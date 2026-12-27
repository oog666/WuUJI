import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { HelpCenter } from './HelpOverlay';

/**
 * 统一小问号帮助入口：
 * - 系统 SymbolGlyph 问号图标（questionmark_circle），视觉尺寸默认 16vp（14–18vp）；
 * - 外层点击热区默认 32×32vp，便于触屏点击；低对比度暖灰色与标题协调；
 * - 点击后只负责打开对应帮助主题，不修改宿主卡片/页面的任何状态；
 * - 子组件点击手势优先于父容器：点击问号只打开帮助，不触发父卡片的点击 / 长按菜单；
 *   同时在图标区域内吞掉长按手势，保证长按问号也不会误触父卡片菜单。
 */
@Component
export struct HelpEntry {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop topicId: string = '';
  @Prop iconSize: number = 16;
  @Prop hitSize: number = 32;
  @Prop iconColor: string = AppColors.TEXT_AUX;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      SymbolGlyph($r('sys.symbol.questionmark_circle'))
        .fontSize(this.iconSize)
        .fontColor([this.iconColor])
    }
    .width(this.hitSize)
    .height(this.hitSize)
    .borderRadius(this.hitSize / 2)
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(Motion.pressEffect())
    .onClick(() => {
      HelpCenter.open(this.topicId);
    })
    .gesture(LongPressGesture({ repeat: false, duration: 380 }).onAction(() => {
      // 仅拦截长按，避免长按问号触发父卡片的长按菜单
    }))
  }
}