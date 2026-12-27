import { curves } from '@kit.ArkUI';
import { CardRect } from '../common/Types';
import { ThemePalette } from '../common/ThemeCatalog';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';

export const SPLASH_BRAND_ICON_ID: string = 'wuji_home_brand_icon';
export const SPLASH_BRAND_TITLE_ID: string = 'wuji_home_brand_title';
const SPLASH_ROOT_ID: string = 'wuji_splash_root';
const SPLASH_CENTER_ID: string = 'wuji_splash_center';

@Component
export struct WujiSplashOverlay {
  @StorageProp('themeRev') themeRev: number = 0;
  @Prop isWide: boolean = false;
  onFinished: () => void = () => {};
  onRevealChrome: () => void = () => {};
  onRevealContent: () => void = () => {};

  @State outerScale: number = 1.17;
  @State outerX: number = -7;
  @State outerY: number = -4;
  @State outerOpacity: number = 0;
  @State innerScale: number = 0.58;
  @State innerX: number = 8;
  @State innerY: number = 11;
  @State innerOpacity: number = 0;
  @State spotScale: number = 0.38;
  @State spotX: number = 14;
  @State spotY: number = -17;
  @State spotOpacity: number = 0;

  @State markX: number = 0;
  @State markY: number = Motion.SPLASH_MARK_OFFSET_Y;
  @State markScale: number = 1;
  @State tileOpacity: number = 0;
  @State titleX: number = 0;
  @State titleY: number = Motion.SPLASH_TITLE_OFFSET_Y + 7;
  @State titleScale: number = 1.4;
  @State titleOpacity: number = 0;
  @State brandOpacity: number = 1;
  @State backdropOpacity: number = 1;

  private timerIds: number[] = [];
  private dismissed: boolean = false;
  private finished: boolean = false;
  private destroyed: boolean = false;
  private handoffCompleted: boolean = false;
  private exitElapsed: boolean = false;
  private handoffRoot: CardRect | null = null;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    if (Motion.lite()) {
      this.applyStaticPose();
    } else {
      this.startEntrance();
    }
    this.later(Motion.splashDismissDelayMs(), () => { this.dismiss(true); });
  }

  aboutToDisappear(): void {
    this.destroyed = true;
    this.clearTimers();
  }

  private applyStaticPose(): void {
    this.outerScale = 1;
    this.outerX = 0;
    this.outerY = 0;
    this.outerOpacity = 1;
    this.innerScale = 1;
    this.innerX = 0;
    this.innerY = 0;
    this.innerOpacity = 1;
    this.spotScale = 1;
    this.spotX = 0;
    this.spotY = 0;
    this.spotOpacity = 1;
    this.titleY = Motion.SPLASH_TITLE_OFFSET_Y;
    this.titleOpacity = 1;
  }

  private later(delay: number, action: () => void): void {
    this.timerIds.push(setTimeout(() => {
      if (!this.destroyed && !this.finished) action();
    }, delay));
  }

  private clearTimers(): void {
    for (const id of this.timerIds) clearTimeout(id);
    this.timerIds = [];
  }

  private startEntrance(): void {
    this.later(Motion.SPLASH_OUTER_DELAY_MS, () => {
      this.getUIContext().animateTo({ duration: Motion.SPLASH_OUTER_ENTER_MS, curve: Curve.EaseOut }, () => {
        this.outerScale = 1;
        this.outerX = 0;
        this.outerY = 0;
        this.outerOpacity = 1;
      });
    });
    this.later(Motion.SPLASH_INNER_DELAY_MS, () => {
      this.getUIContext().animateTo({ duration: Motion.SPLASH_INNER_ENTER_MS, curve: Curve.EaseOut }, () => {
        this.innerScale = 1.035;
        this.innerX = 0;
        this.innerY = 0;
        this.innerOpacity = 1;
      });
    });
    this.later(Motion.SPLASH_INNER_DELAY_MS + Motion.SPLASH_INNER_ENTER_MS, () => {
      this.getUIContext().animateTo({ duration: Motion.SPLASH_INNER_SETTLE_MS, curve: Curve.EaseOut }, () => {
        this.innerScale = 1;
      });
    });
    this.later(Motion.SPLASH_SPOT_DELAY_MS, () => {
      this.getUIContext().animateTo({ duration: Motion.SPLASH_SPOT_ENTER_MS, curve: Curve.EaseOut }, () => {
        this.spotScale = 1.05;
        this.spotX = 0;
        this.spotY = 0;
        this.spotOpacity = 1;
      });
    });
    this.later(Motion.SPLASH_SPOT_DELAY_MS + Motion.SPLASH_SPOT_ENTER_MS, () => {
      this.getUIContext().animateTo({ duration: Motion.SPLASH_SPOT_SETTLE_MS, curve: Curve.EaseOut }, () => {
        this.spotScale = 1;
      });
    });
    this.later(Motion.SPLASH_TITLE_DELAY_MS, () => {
      this.getUIContext().animateTo({ duration: Motion.SPLASH_TITLE_ENTER_MS, curve: Curve.EaseOut }, () => {
        this.titleY = Motion.SPLASH_TITLE_OFFSET_Y;
        this.titleOpacity = 1;
      });
    });
  }

  private measure(id: string): CardRect | null {
    try {
      const ui = this.getUIContext();
      const info = ui.getComponentUtils().getRectangleById(id);
      const rect: CardRect = {
        x: ui.px2vp(info.windowOffset.x), y: ui.px2vp(info.windowOffset.y),
        width: ui.px2vp(info.size.width), height: ui.px2vp(info.size.height)
      };
      if (rect.width > 0 && rect.height > 0 && Number.isFinite(rect.x) && Number.isFinite(rect.y)) {
        return rect;
      }
    } catch {
      // 尚无布局时直接使用淡入退场。
    }
    return null;
  }

  private dismiss(automatic: boolean): void {
    if (this.dismissed || this.finished || this.destroyed) return;
    this.dismissed = true;
    this.clearTimers();
    if (Motion.reduced()) {
      this.notifyFinished();
      return;
    }

    const root: CardRect | null = this.measure(SPLASH_ROOT_ID);
    const center: CardRect | null = this.measure(SPLASH_CENTER_ID);
    const icon: CardRect | null = this.measure(SPLASH_BRAND_ICON_ID);
    const title: CardRect | null = this.measure(SPLASH_BRAND_TITLE_ID);
    if (!automatic || Motion.lowPerf() || root === null || center === null || icon === null || title === null ||
      icon.x < root.x || icon.y < root.y || icon.x + icon.width > root.x + root.width ||
      icon.y + icon.height > root.y + root.height || title.x < root.x || title.y < root.y ||
      title.x + title.width > root.x + root.width || title.y + title.height > root.y + root.height) {
      this.fadeOut();
      return;
    }
    this.handoffRoot = root;
    this.transferToHeader(center, icon, title);
  }

  private transferToHeader(center: CardRect, icon: CardRect, title: CardRect): void {
    // 使用实际的 Stack 居中参考点，兼容沉浸式窗口与安全区的布局差异。
    const centerX: number = center.x + center.width / 2;
    const centerY: number = center.y + center.height / 2;
    const ui = this.getUIContext();
    ui.animateTo({ duration: Motion.SPLASH_BACKDROP_EXIT_MS, curve: Curve.EaseInOut }, () => {
      this.backdropOpacity = 0;
    });
    ui.animateTo({ duration: Motion.SPLASH_HANDOFF_MS, curve: Curve.EaseInOut,
      onFinish: () => {
        this.handoffCompleted = true;
        this.finishHandoffWhenReady();
      }
    }, () => {
      this.markX = icon.x + icon.width / 2 - centerX;
      this.markY = icon.y + icon.height / 2 - centerY;
      this.markScale = icon.width / Motion.SPLASH_MARK_SIZE;
      this.tileOpacity = 1;
    });
    // 文字略晚于图标加速，在抵达时与真实标题使用相同字号、字距和中心。
    ui.animateTo({ duration: Motion.SPLASH_HANDOFF_MS,
      curve: curves.cubicBezierCurve(0.48, 0, 0.64, 1) }, () => {
      this.titleX = title.x + title.width / 2 - centerX;
      this.titleY = title.y + title.height / 2 - centerY;
      this.titleScale = 1;
    });
    this.later(Motion.SPLASH_CHROME_DELAY_MS, this.onRevealChrome);
    this.later(Motion.SPLASH_CONTENT_DELAY_MS, this.onRevealContent);
    this.later(Motion.SPLASH_EXIT_MS, () => {
      this.exitElapsed = true;
      this.finishHandoffWhenReady();
    });
  }

  private finishHandoffWhenReady(): void {
    if (this.handoffCompleted && this.exitElapsed) this.notifyFinished();
  }

  private fadeOut(): void {
    this.onRevealChrome();
    this.onRevealContent();
    this.getUIContext().animateTo({ duration: Motion.splashExitDuration(), curve: Curve.EaseInOut,
      onFinish: () => { this.notifyFinished(); }
    }, () => {
      this.backdropOpacity = 0;
      this.brandOpacity = 0;
    });
  }

  private notifyFinished(): void {
    if (this.finished || this.destroyed) return;
    this.finished = true;
    this.clearTimers();
    this.onFinished();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().PAGE_BG)
        .opacity(this.backdropOpacity)

      Column()
        .id(SPLASH_CENTER_ID)
        .width(1)
        .height(1)
        .opacity(0)

      Stack({ alignContent: Alignment.Center }) {
        Image($r('app.media.background'))
          .width('100%')
          .height('100%')
          .borderRadius(this.isWide ? 41.7 : 40)
          .border({ width: this.isWide ? 2.27 : 2.4, color: this.colors().PRIMARY_BORDER })
          .opacity(this.tileOpacity)
        Image($r('app.media.splash_outer'))
          .width('100%').height('100%').objectFit(ImageFit.Contain)
          .scale({ x: this.outerScale, y: this.outerScale })
          .translate({ x: this.outerX, y: this.outerY })
          .opacity(this.outerOpacity)
        Image($r('app.media.splash_inner'))
          .width('100%').height('100%').objectFit(ImageFit.Contain)
          .scale({ x: this.innerScale, y: this.innerScale })
          .translate({ x: this.innerX, y: this.innerY })
          .opacity(this.innerOpacity)
        Image($r('app.media.splash_spot'))
          .width('100%').height('100%').objectFit(ImageFit.Contain)
          .scale({ x: this.spotScale, y: this.spotScale, centerX: '73.4375%', centerY: '26.5625%' })
          .translate({ x: this.spotX, y: this.spotY })
          .opacity(this.spotOpacity)
      }
      .width(Motion.SPLASH_MARK_SIZE)
      .height(Motion.SPLASH_MARK_SIZE)
      .scale({ x: this.markScale, y: this.markScale })
      .translate({ x: this.markX, y: this.markY })
      .opacity(this.brandOpacity)

      Text('物迹')
        .fontSize(this.isWide ? 21 : 20)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors().TEXT_MAIN)
        .letterSpacing(1.0)
        .scale({ x: this.titleScale, y: this.titleScale })
        .translate({ x: this.titleX, y: this.titleY })
        .opacity(this.titleOpacity * this.brandOpacity)
    }
    .id(SPLASH_ROOT_ID)
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_old: Area, area: Area) => {
      const root: CardRect | null = this.handoffRoot;
      if (root !== null && (Math.abs(Number(area.width) - root.width) > 1 ||
        Math.abs(Number(area.height) - root.height) > 1)) {
        this.notifyFinished();
      }
    })
    .onClick(() => { this.dismiss(false); })
  }
}
