import { ThemePalette } from '../common/ThemeCatalog';
import { curves } from '@kit.ArkUI';
import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { HelpEntry } from './HelpEntry';
import { HelpTopicIds } from '../common/HelpCatalog';

interface OnboardingStepMeta {
  index: number;
  tag: string;
  title: string;
  subtitle: string;
  accentColor: string;
  accentSoft: string;
  linkedTab: number;
  dockCue: string;
  wideCue: string;
}

/** 精简为 4 页：空间收纳 / 离线抠图贴纸 / NFC 与二维码 / 卡片、提醒与备份 */


const STEP_INDICES: Array<number> = [0, 1, 2, 3];

@Component
export struct OnboardingOverlay {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  private steps(): Array<OnboardingStepMeta> {
    return [
      {
        index: 0,
        tag: '01 · 空间收纳',
        title: '空间收纳',
        subtitle: '按「收纳处 → 收纳盒 → 物品」整理，离线也能秒搜定位。',
        accentColor: this.colors().PRIMARY,
        accentSoft: this.colors().PRIMARY_SOFT,
        linkedTab: 0,
        dockCue: '下方「空间」页管理收纳处与收纳盒',
        wideCue: '左侧「空间」页管理收纳处与收纳盒'
      },
      {
        index: 1,
        tag: '02 · 贴纸',
        title: '离线抠图贴纸',
        subtitle: '拍照或选图，本机抠图生成贴纸，全程零上传。',
        accentColor: this.colors().GREEN,
        accentSoft: this.colors().GREEN_SOFT,
        linkedTab: 0,
        dockCue: '进入收纳盒即可拍照添加贴纸',
        wideCue: '进入收纳盒即可拍照添加贴纸'
      },
      {
        index: 2,
        tag: '03 · NFC 与二维码',
        title: 'NFC 与二维码',
        subtitle: '贴上标签，一碰直达；二维码贴纸扫码也能找到。',
        accentColor: this.colors().PRIMARY,
        accentSoft: this.colors().PRIMARY_SOFT,
        linkedTab: 0,
        dockCue: '底部正中 NFC 键写入标签或生码',
        wideCue: '左下角 NFC 入口写入标签或生码'
      },
      {
        index: 3,
        tag: '04 · 卡片与备份',
        title: '卡片、提醒与备份',
        subtitle: '桌面临期卡片提前提醒；数据仅存本机，可离线备份。',
        accentColor: this.colors().AMBER,
        accentSoft: this.colors().AMBER_SOFT,
        linkedTab: 1,
        dockCue: '「临期」看预警，「备份」导出与恢复',
        wideCue: '「临期」看预警，「备份」导出与恢复'
      }
    ];
  }
  @Prop isWide: boolean = false;
  @Prop safeTopVp: number = 0;
  @Prop safeBottomVp: number = 0;
  @Prop isReplay: boolean = false;
  onStepChange: (step: number, linkedTab: number) => void = (_step: number, _linkedTab: number) => {
  };
  onFinish: () => void = () => {
  };
  onSkip: () => void = () => {
  };

  @State step: number = 0;
  @State scrimOpacity: number = 0;
  @State cardScale: number = Motion.ONBOARDING_CARD_START_SCALE;
  @State cardOffsetY: number = Motion.ONBOARDING_CARD_START_OFFSET_Y;
  @State cardOpacity: number = 0;
  @State contentOffsetX: number = 0;
  @State contentOpacity: number = 1;
  @State nextBtnPressed: boolean = false;
  @State pointerBounceY: number = 0;

  // 页 0：三级空间层级入场动效
  @State s0Layer0Y: number = 18;
  @State s0Layer0Op: number = 0;
  @State s0Layer1Y: number = 22;
  @State s0Layer1Op: number = 0;
  @State s0Layer2Y: number = 24;
  @State s0Layer2Op: number = 0;
  @State s0FloatY: number = 0;

  // 页 1：离线抠图扫描光束与白边贴纸弹出动效
  @State s1ScanY: number = -46;
  @State s1ScanOp: number = 0;
  @State s1StickerScale: number = 0.78;
  @State s1StickerRotate: number = 0;
  @State s1StickerOp: number = 0.2;
  @State s1BadgeScale: number = 0.6;
  @State s1BadgeOp: number = 0;

  // 页 2：NFC 双环波纹脉冲与一碰直达卡弹起动效
  @State s2Wave1Scale: number = 0.68;
  @State s2Wave1Op: number = 0.72;
  @State s2Wave2Scale: number = 0.68;
  @State s2Wave2Op: number = 0.45;
  @State s2CardOffsetY: number = 12;
  @State s2CardScale: number = 0.94;

  private timers: Array<number> = [];
  private loopTimer: number = -1;
  private pointerTimer: number = -1;
  private stepSlideTimer: number = -1;
  private stepSlideSeq: number = 0;
  private dismissing: boolean = false;
  private destroyed: boolean = false;
  private finishedNotified: boolean = false;
  private panStartX: number = 0;
  private animEpoch: number = 0;

  aboutToAppear(): void {
    if (!Motion.reduced() && Motion.lowPerf()) {
      // 低性能设备：卡片不做缩放/位移动画，仅保留淡入
      this.cardScale = 1.0;
      this.cardOffsetY = 0;
    }
    const enterTimer: number = setTimeout(() => {
      if (this.dismissing || this.destroyed) {
        return;
      }
      this.notifyStep(0);
      if (Motion.reduced()) {
        // 减弱动效：直接呈现最终形态，不播放入场动画
        this.scrimOpacity = 1;
        this.cardScale = 1.0;
        this.cardOffsetY = 0;
        this.cardOpacity = 1;
        this.playStepMotion(0);
        return;
      }
      this.getUIContext().animateTo({
        duration: Motion.onboardingScrimDuration(),
        curve: Curve.EaseOut
      }, () => {
        this.scrimOpacity = 1;
      });
      if (Motion.lowPerf()) {
        this.getUIContext().animateTo({
          duration: Motion.onboardingScrimDuration(),
          curve: Curve.FastOutSlowIn
        }, () => {
          this.cardOpacity = 1;
        });
      } else {
        this.getUIContext().animateTo({ curve: Motion.onboardingCardCurve() }, () => {
          this.cardScale = 1.0;
          this.cardOffsetY = 0;
          this.cardOpacity = 1;
        });
      }
      this.playStepMotion(0);
      this.startPointerBounce();
    }, Motion.onboardingEnterDelayMs());
    this.timers.push(enterTimer);
  }

  aboutToDisappear(): void {
    // 销毁：作废旧回调与全部定时器/循环动画，避免过期回调回写
    this.destroyed = true;
    this.dismissing = true;
    this.animEpoch++;
    this.stepSlideSeq++;
    this.clearAllTimers();
  }

  private clearStepTimers(): void {
    for (let i = 0; i < this.timers.length; i++) {
      clearTimeout(this.timers[i]);
    }
    this.timers = [];
    if (this.loopTimer >= 0) {
      clearInterval(this.loopTimer);
      this.loopTimer = -1;
    }
  }

  private clearStepSlideTimer(): void {
    if (this.stepSlideTimer >= 0) {
      clearTimeout(this.stepSlideTimer);
      this.stepSlideTimer = -1;
    }
  }

  private clearAllTimers(): void {
    this.clearStepTimers();
    this.clearStepSlideTimer();
    if (this.pointerTimer >= 0) {
      clearInterval(this.pointerTimer);
      this.pointerTimer = -1;
    }
  }

  private schedule(delayMs: number, epoch: number, fn: () => void): void {
    const id: number = setTimeout(() => {
      if (this.dismissing || this.destroyed || epoch !== this.animEpoch) {
        return;
      }
      fn();
    }, delayMs);
    this.timers.push(id);
  }

  private startPointerBounce(): void {
    if (this.pointerTimer >= 0) {
      clearInterval(this.pointerTimer);
      this.pointerTimer = -1;
    }
    if (!Motion.onboardingDemoFull()) {
      // 减弱动效 / 低性能设备：不播放底部提示浮标的循环弹跳
      this.pointerBounceY = 0;
      return;
    }
    let down: boolean = true;
    this.pointerTimer = setInterval(() => {
      if (this.dismissing || this.destroyed) {
        return;
      }
      this.getUIContext().animateTo({ duration: 520, curve: Curve.EaseInOut }, () => {
        this.pointerBounceY = down ? 5 : 0;
      });
      down = !down;
    }, 560);
  }

  private currentMeta(): OnboardingStepMeta {
    if (this.step >= 0 && this.step < this.steps().length) {
      return this.steps()[this.step];
    }
    return this.steps()[0];
  }

  private notifyStep(target: number): void {
    const meta: OnboardingStepMeta = target >= 0 && target < this.steps().length ? this.steps()[target] : this.steps()[0];
    this.onStepChange(target, meta.linkedTab);
  }

  private goToStep(target: number): void {
    if (this.dismissing || this.destroyed || target < 0 || target >= this.steps().length || target === this.step) {
      return;
    }
    const dir: number = target > this.step ? 1 : -1;
    this.step = target;
    this.notifyStep(target);
    this.playStepMotion(target);
    if (Motion.reduced()) {
      // 减弱动效：瞬时切换步骤内容，无位移与淡入
      this.stepSlideSeq++;
      this.clearStepSlideTimer();
      this.contentOffsetX = 0;
      this.contentOpacity = 1;
      return;
    }
    this.runContentSlide(dir);
  }

  /** 步骤内容横移淡入：先以初始态渲染一帧再过渡；快速滑动 / 连点时只保留最后一次 */
  private runContentSlide(dir: number): void {
    const seq: number = ++this.stepSlideSeq;
    this.clearStepSlideTimer();
    this.getUIContext().animateTo({ duration: 0 }, () => {
      this.contentOffsetX = dir * Motion.ONBOARDING_STEP_OFFSET_X;
      this.contentOpacity = 0.14;
    });
    this.stepSlideTimer = setTimeout(() => {
      this.stepSlideTimer = -1;
      if (seq !== this.stepSlideSeq || this.dismissing || this.destroyed) {
        return;
      }
      this.getUIContext().animateTo({
        duration: Motion.onboardingStepDuration(),
        curve: Curve.FastOutSlowIn
      }, () => {
        this.contentOffsetX = 0;
        this.contentOpacity = 1;
      });
    }, 16);
  }

  private finishOnce(finish: boolean): void {
    if (this.finishedNotified || this.destroyed) {
      return;
    }
    this.finishedNotified = true;
    if (finish) {
      this.onFinish();
    } else {
      this.onSkip();
    }
  }

  private dismissWith(finish: boolean): void {
    if (this.dismissing || this.destroyed) {
      return;
    }
    this.dismissing = true;
    this.animEpoch++;
    this.stepSlideSeq++;
    this.clearAllTimers();
    if (Motion.reduced()) {
      // 减弱动效：瞬时关闭并立即完成回调
      this.scrimOpacity = 0;
      this.cardOpacity = 0;
      this.cardScale = Motion.ONBOARDING_EXIT_SCALE;
      this.cardOffsetY = Motion.ONBOARDING_EXIT_OFFSET_Y;
      this.finishOnce(finish);
      return;
    }
    this.getUIContext().animateTo({
      duration: Motion.onboardingExitDuration(),
      curve: Curve.EaseInOut,
      onFinish: () => {
        this.finishOnce(finish);
      }
    }, () => {
      this.scrimOpacity = 0;
      this.cardOpacity = 0;
      this.cardScale = Motion.ONBOARDING_EXIT_SCALE;
      this.cardOffsetY = Motion.ONBOARDING_EXIT_OFFSET_Y;
    });
  }

  /** 减弱动效 / 低性能设备：静态功能演示（无循环、无连续缩放、无多层叠加动画） */
  private applyStaticStage(target: number): void {
    if (target === 0) {
      this.s0Layer0Y = 0;
      this.s0Layer0Op = 1;
      this.s0Layer1Y = 0;
      this.s0Layer1Op = 1;
      this.s0Layer2Y = 0;
      this.s0Layer2Op = 1;
      this.s0FloatY = 0;
      return;
    }
    if (target === 1) {
      this.s1ScanY = 0;
      this.s1ScanOp = 0;
      this.s1StickerScale = 1.0;
      this.s1StickerRotate = -4;
      this.s1StickerOp = 1;
      this.s1BadgeScale = 1.0;
      this.s1BadgeOp = 1;
      return;
    }
    if (target === 2) {
      this.s2Wave1Scale = 1.05;
      this.s2Wave1Op = 0.5;
      this.s2Wave2Scale = 1.24;
      this.s2Wave2Op = 0.22;
      this.s2CardOffsetY = 0;
      this.s2CardScale = 1.0;
    }
  }

  private playStepMotion(target: number): void {
    this.clearStepTimers();
    const epoch: number = ++this.animEpoch;
    if (!Motion.onboardingDemoFull()) {
      // 减弱动效 / 低性能设备：使用静态功能演示，不启动任何定时器与循环动画
      this.applyStaticStage(target);
      return;
    }

    if (target === 0) {
      this.s0Layer0Y = 16;
      this.s0Layer0Op = 0;
      this.s0Layer1Y = 20;
      this.s0Layer1Op = 0;
      this.s0Layer2Y = 22;
      this.s0Layer2Op = 0;
      this.s0FloatY = 0;

      this.schedule(40, epoch, () => {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.80) }, () => {
          this.s0Layer0Y = 0;
          this.s0Layer0Op = 1;
        });
      });
      this.schedule(160, epoch, () => {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.80) }, () => {
          this.s0Layer1Y = 0;
          this.s0Layer1Op = 1;
        });
      });
      this.schedule(290, epoch, () => {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.78) }, () => {
          this.s0Layer2Y = 0;
          this.s0Layer2Op = 1;
        });
      });
      let up: boolean = true;
      this.loopTimer = setInterval(() => {
        if (this.dismissing || epoch !== this.animEpoch) {
          return;
        }
        this.getUIContext().animateTo({ duration: 900, curve: Curve.EaseInOut }, () => {
          this.s0FloatY = up ? -3.5 : 1.5;
        });
        up = !up;
      }, 960);
      return;
    }

    if (target === 1) {
      const runScanCycle = (): void => {
        this.s1ScanY = -44;
        this.s1ScanOp = 0.92;
        this.s1StickerScale = 0.84;
        this.s1StickerRotate = 0;
        this.s1StickerOp = 0.45;
        this.s1BadgeScale = 0.65;
        this.s1BadgeOp = 0;

        this.schedule(40, epoch, () => {
          this.getUIContext().animateTo({ duration: 640, curve: Curve.EaseInOut }, () => {
            this.s1ScanY = 46;
          });
        });
        this.schedule(560, epoch, () => {
          this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
            this.s1ScanOp = 0;
          });
          this.getUIContext().animateTo({ curve: curves.springMotion(0.34, 0.72) }, () => {
            this.s1StickerScale = 1.04;
            this.s1StickerRotate = -4;
            this.s1StickerOp = 1;
          });
        });
        this.schedule(740, epoch, () => {
          this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.76) }, () => {
            this.s1StickerScale = 1.0;
            this.s1BadgeScale = 1.0;
            this.s1BadgeOp = 1;
          });
        });
      };
      runScanCycle();
      this.loopTimer = setInterval(() => {
        if (this.dismissing || epoch !== this.animEpoch) {
          return;
        }
        runScanCycle();
      }, 2800);
      return;
    }

    if (target === 2) {
      const runNfcPulse = (): void => {
        this.s2Wave1Scale = 0.66;
        this.s2Wave1Op = 0.78;
        this.s2Wave2Scale = 0.66;
        this.s2Wave2Op = 0.56;
        this.s2CardOffsetY = 10;
        this.s2CardScale = 0.94;

        this.schedule(30, epoch, () => {
          this.getUIContext().animateTo({ duration: 1050, curve: Curve.EaseOut }, () => {
            this.s2Wave1Scale = 1.62;
            this.s2Wave1Op = 0;
          });
        });
        this.schedule(240, epoch, () => {
          this.getUIContext().animateTo({ duration: 1050, curve: Curve.EaseOut }, () => {
            this.s2Wave2Scale = 1.85;
            this.s2Wave2Op = 0;
          });
          this.getUIContext().animateTo({ curve: curves.springMotion(0.34, 0.76) }, () => {
            this.s2CardOffsetY = 0;
            this.s2CardScale = 1.0;
          });
        });
      };
      runNfcPulse();
      this.loopTimer = setInterval(() => {
        if (this.dismissing || epoch !== this.animEpoch) {
          return;
        }
        runNfcPulse();
      }, 1850);
    }
  }

  private pointerAlignment(): HorizontalAlign {
    if (this.step === 0 || this.step === 1) {
      return HorizontalAlign.Start;
    }
    return HorizontalAlign.Center;
  }

  private pointerLeftMargin(): number {
    if (this.step === 0 || this.step === 1) {
      return 16;
    }
    return 0;
  }

  @Builder
  StageSpaceHierarchy() {
    Column({ space: 8 }) {
      // 第一层：收纳处
      Row({ space: 8 }) {
        Column() {
          SymbolGlyph($r('sys.symbol.house_fill'))
            .fontSize(15)
            .fontColor([this.colors().ON_PRIMARY])
        }
        .width(28)
        .height(28)
        .borderRadius(9)
        .backgroundColor(this.colors().PRIMARY)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text('收纳处')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().TEXT_MAIN)
          .layoutWeight(1)

        Text('第 1 层')
          .fontSize(10)
          .fontColor(this.colors().PRIMARY)
          .backgroundColor(this.colors().PRIMARY_SOFT)
          .borderRadius(999)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(14)
      .backgroundColor(this.colors().CARD_BG)
      .border({ width: 1, color: this.colors().CARD_STROKE })
      .translate({ y: this.s0Layer0Y })
      .opacity(this.s0Layer0Op)

      // 第二层：收纳盒
      Row({ space: 8 }) {
        Column() {
          SymbolGlyph($r('sys.symbol.archivebox_fill'))
            .fontSize(14)
            .fontColor([this.colors().GREEN])
        }
        .width(28)
        .height(28)
        .borderRadius(9)
        .backgroundColor(this.colors().GREEN_SOFT)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text('收纳盒')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().TEXT_MAIN)
          .layoutWeight(1)

        Text('第 2 层')
          .fontSize(10)
          .fontColor(this.colors().GREEN)
          .backgroundColor(this.colors().GREEN_SOFT)
          .borderRadius(999)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      }
      .width('92%')
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(14)
      .backgroundColor(this.colors().CARD_BG)
      .border({ width: 1, color: this.colors().SUCCESS_BORDER })
      .translate({ y: this.s0Layer1Y })
      .opacity(this.s0Layer1Op)

      // 第三层：物品贴纸胶囊
      Row({ space: 8 }) {
        Row({ space: 5 }) {
          Column()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.colors().PRIMARY)
          Text('物品贴纸')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(999)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1.5, color: this.colors().CARD_BG })
        .shadow({ radius: 10, color: this.colors().SHADOW_COLOR, offsetY: 3 })
        .rotate({ angle: -2 })
        .translate({ y: this.s0FloatY })

        Row({ space: 5 }) {
          Column()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.colors().GREEN)
          Text('分类 · 效期')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(999)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1.5, color: this.colors().CARD_BG })
        .shadow({ radius: 10, color: this.colors().SHADOW_COLOR, offsetY: 3 })
        .rotate({ angle: 2 })
        .translate({ y: -this.s0FloatY })
      }
      .justifyContent(FlexAlign.Center)
      .translate({ y: this.s0Layer2Y })
      .opacity(this.s0Layer2Op)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  StageStickerCutout() {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        // 底层原始取景卡
        Column()
          .width(126)
          .height(104)
          .borderRadius(16)
          .backgroundColor(this.colors().CHIP_BG)
          .border({ width: 1, color: this.colors().CARD_STROKE, style: BorderStyle.Dashed })

        // 抠图生成的白边手账贴纸
        Column({ space: 6 }) {
          Column() {
            SymbolGlyph($r('sys.symbol.archivebox_fill'))
              .fontSize(30)
              .fontColor([this.colors().PRIMARY])
          }
          .width(54)
          .height(54)
          .borderRadius(16)
          .backgroundColor(this.colors().PRIMARY_SOFT)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Text('贴纸')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
        }
        .width(106)
        .height(94)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .borderRadius(18)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 3.5, color: this.colors().CARD_BG })
        .shadow({ radius: 16, color: this.colors().SHADOW_COLOR, offsetY: 6 })
        .scale({ x: this.s1StickerScale, y: this.s1StickerScale })
        .rotate({ angle: this.s1StickerRotate })
        .opacity(this.s1StickerOp)

        // AI 端侧扫描光束
        Row()
          .width(134)
          .height(3)
          .borderRadius(2)
          .linearGradient({
            angle: 90,
            colors: [
              [this.colors().CLEAR, 0.0],
              [this.colors().PRIMARY, 0.5],
              [this.colors().CLEAR, 1.0]
            ]
          })
          .shadow({ radius: 8, color: this.colors().PRIMARY_BORDER })
          .translate({ y: this.s1ScanY })
          .opacity(this.s1ScanOp)

        // 右上角离线抠图完成角标
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(12)
            .fontColor([this.colors().GREEN])
          Text('端侧抠图')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().GREEN)
        }
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(999)
        .backgroundColor(this.colors().GREEN_SOFT)
        .border({ width: 1, color: this.colors().SUCCESS_BORDER })
        .offset({ x: 54, y: -42 })
        .scale({ x: this.s1BadgeScale, y: this.s1BadgeScale })
        .opacity(this.s1BadgeOp)
      }
      .width('100%')
      .height(114)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  StageNfcRadar() {
    Row({ space: 14 }) {
      // 左侧：NFC 同心波纹脉冲雷达
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(56)
          .height(56)
          .borderRadius(28)
          .border({ width: 1.5, color: this.colors().PRIMARY })
          .scale({ x: this.s2Wave2Scale, y: this.s2Wave2Scale })
          .opacity(this.s2Wave2Op)

        Column()
          .width(56)
          .height(56)
          .borderRadius(28)
          .backgroundColor(this.colors().PRIMARY_BORDER)
          .border({ width: 1.5, color: this.colors().PRIMARY })
          .scale({ x: this.s2Wave1Scale, y: this.s2Wave1Scale })
          .opacity(this.s2Wave1Op)

        Column() {
          SymbolGlyph($r('sys.symbol.nfc_fill'))
            .fontSize(24)
            .fontColor([this.colors().ON_PRIMARY])
        }
        .width(52)
        .height(52)
        .borderRadius(26)
        .backgroundColor(this.colors().PRIMARY)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .shadow({ radius: 14, color: this.colors().PRIMARY_BORDER, offsetY: 4 })
      }
      .width(108)
      .height(108)

      // 右侧：一碰直达箱盒预览卡 + 二维码双模标签
      Column({ space: 8 }) {
        Column({ space: 4 }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
              .fontSize(12)
              .fontColor([this.colors().PRIMARY])
            Text('一碰直达箱盒')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
          }
          Text('spotbox://open?boxId=A-01')
            .fontSize(9.5)
            .fontColor(this.colors().TEXT_AUX)
            .wordBreak(WordBreak.BREAK_ALL)
        }
        .width('100%')
        .padding(10)
        .borderRadius(14)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().PRIMARY_BORDER })
        .shadow({ radius: 12, color: this.colors().PRIMARY_BORDER, offsetY: 4 })
        .alignItems(HorizontalAlign.Start)
        .translate({ y: this.s2CardOffsetY })
        .scale({ x: this.s2CardScale, y: this.s2CardScale })

        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.qrcode'))
            .fontSize(13)
            .fontColor([this.colors().TEXT_SUB])
          Text('二维码贴纸')
            .fontSize(11)
            .lineHeight(15)
            .fontColor(this.colors().TEXT_SUB)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .borderRadius(12)
        .backgroundColor(this.colors().CHIP_BG)
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 4, right: 4 })
    .alignItems(VerticalAlign.Center)
  }

  /** 页 3 精简示意：卡片 / 离线 / 提醒三枚图标卡（静态，不再叠加复杂动效） */
  @Builder
  StageCardsBackup() {
    Row({ space: 8 }) {
      Column({ space: 6 }) {
        Column() {
          SymbolGlyph($r('sys.symbol.clock_fill'))
            .fontSize(16)
            .fontColor([this.colors().AMBER])
        }
        .width(34)
        .height(34)
        .borderRadius(11)
        .backgroundColor(this.colors().AMBER_SOFT)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        Text('临期卡片')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().TEXT_MAIN)
      }
      .layoutWeight(1)
      .padding({ top: 12, bottom: 12 })
      .borderRadius(14)
      .backgroundColor(this.colors().CARD_BG)
      .border({ width: 1, color: this.colors().CARD_STROKE })
      .alignItems(HorizontalAlign.Center)

      Column({ space: 6 }) {
        Column() {
          SymbolGlyph($r('sys.symbol.externaldrive_fill'))
            .fontSize(16)
            .fontColor([this.colors().GREEN])
        }
        .width(34)
        .height(34)
        .borderRadius(11)
        .backgroundColor(this.colors().GREEN_SOFT)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        Text('本地备份')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().TEXT_MAIN)
      }
      .layoutWeight(1)
      .padding({ top: 12, bottom: 12 })
      .borderRadius(14)
      .backgroundColor(this.colors().CARD_BG)
      .border({ width: 1, color: this.colors().CARD_STROKE })
      .alignItems(HorizontalAlign.Center)

      Column({ space: 6 }) {
        Column() {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(16)
            .fontColor([this.colors().PRIMARY])
        }
        .width(34)
        .height(34)
        .borderRadius(11)
        .backgroundColor(this.colors().PRIMARY_SOFT)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        Text('仅存本机')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().TEXT_MAIN)
      }
      .layoutWeight(1)
      .padding({ top: 12, bottom: 12 })
      .borderRadius(14)
      .backgroundColor(this.colors().CARD_BG)
      .border({ width: 1, color: this.colors().CARD_STROKE })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
  }

  @Builder
  ActiveStageView() {
    Column() {
      if (this.step === 0) {
        this.StageSpaceHierarchy()
      } else if (this.step === 1) {
        this.StageStickerCutout()
      } else if (this.step === 2) {
        this.StageNfcRadar()
      } else {
        this.StageCardsBackup()
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 158 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 12, right: 12, top: 12, bottom: 12 })
    .borderRadius(18)
    .backgroundColor(this.colors().SURFACE_SOFT)
    .border({ width: 1, color: this.colors().SURFACE_TRAY })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      // 半透明暖色遮罩，透出真实首页与底部导航的实时联动
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().SCRIM)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .opacity(this.scrimOpacity)
        .onClick(() => {
          // 拦截底层误触，确保引导流程稳定
        })

      Column() {
        Blank()

        // 居中引导主卡片（支持左右滑手势切换步骤）
        Column({ space: 14 }) {
          // 顶部状态栏：步骤胶囊 + 完整教程问号 + 跳过按钮
          Row() {
            Row({ space: 6 }) {
              Column()
                .width(7)
                .height(7)
                .borderRadius(3.5)
                .backgroundColor(this.currentMeta().accentColor)
              Text(this.isReplay ? `重看引导 · ${this.currentMeta().tag}` : this.currentMeta().tag)
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.currentMeta().accentColor)
            }
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(999)
            .backgroundColor(this.currentMeta().accentSoft)

            HelpEntry({ topicId: HelpTopicIds.ONBOARDING, iconSize: 16, hitSize: 30, iconColor: this.colors().TEXT_AUX })
              .margin({ left: 4 })

            Blank()

            Text('跳过')
              .fontSize(12.5)
              .fontColor(this.colors().TEXT_AUX)
              .padding({ left: 10, right: 6, top: 4, bottom: 4 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                this.dismissWith(false);
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 动态可视化舞台 + 文案（随步骤平滑横向切换）
          Column({ space: 12 }) {
            this.ActiveStageView()

            Column({ space: 6 }) {
              Text(this.currentMeta().title)
                .fontSize(18.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.colors().TEXT_MAIN)
                .width('100%')

              Text(this.currentMeta().subtitle)
                .fontSize(13)
                .lineHeight(20)
                .fontColor(this.colors().TEXT_SUB)
                .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .translate({ x: this.contentOffsetX })
          .opacity(this.contentOpacity)

          // 弹性变形步骤指示点（支持点击直达任意步骤）
          Row({ space: 7 }) {
            ForEach(STEP_INDICES, (idx: number) => {
              Column()
                .width(this.step === idx ? 22 : 7)
                .height(7)
                .borderRadius(3.5)
                .backgroundColor(this.step === idx ? this.currentMeta().accentColor : this.colors().CARD_STROKE)
                .animation(Motion.reduced() ? { duration: 0 } : { curve: curves.springMotion(0.32, 0.78) })
                .onClick(() => {
                  this.goToStep(idx);
                })
            }, (idx: number): string => this.themeRev + '_' + (`dot_${idx}`))
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 2, bottom: 2 })

          // 底部控制按钮区
          Row({ space: 10 }) {
            if (this.step > 0) {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.chevron_left'))
                  .fontSize(13)
                  .fontColor([this.colors().TEXT_SUB])
                Text('上一步')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().TEXT_SUB)
              }
              .height(44)
              .padding({ left: 14, right: 16 })
              .borderRadius(14)
              .backgroundColor(this.colors().CHIP_BG)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                this.goToStep(this.step - 1);
              })
            }

            Row({ space: 5 }) {
              Text(this.step === this.steps().length - 1
                ? (this.isReplay ? '完成重看' : '开始整理')
                : '下一步')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().ON_PRIMARY)
              if (this.step < this.steps().length - 1) {
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(13)
                  .fontColor([this.colors().ON_PRIMARY])
              }
            }
            .layoutWeight(1)
            .height(44)
            .borderRadius(14)
            .backgroundColor(this.step === this.steps().length - 1 ? this.colors().GREEN : this.colors().PRIMARY)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .shadow({
              radius: 12,
              color: this.step === this.steps().length - 1 ? this.colors().SUCCESS_BORDER : this.colors().PRIMARY_BORDER,
              offsetY: 4
            })
            .scale({
              x: this.nextBtnPressed && !Motion.reduced() ? 0.96 : 1.0,
              y: this.nextBtnPressed && !Motion.reduced() ? 0.96 : 1.0
            })
            .animation(Motion.reduced() ? { duration: 0 } : { curve: curves.springMotion(0.30, 0.76) })
            .hoverEffect(HoverEffect.Highlight)
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.nextBtnPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.nextBtnPressed = false;
              }
            })
            .onClick(() => {
              if (this.step < this.steps().length - 1) {
                this.goToStep(this.step + 1);
              } else {
                this.dismissWith(true);
              }
            })
          }
          .width('100%')
        }
        .width('90%')
        .constraintSize({ maxWidth: 420 })
        .padding({ left: 18, right: 18, top: 16, bottom: 18 })
        .borderRadius(24)
        .backgroundColor(this.colors().CARD_BG)
        .border({ width: 1, color: this.colors().SURFACE_TRAY })
        .shadow({ radius: 28, color: this.colors().SHADOW_COLOR, offsetY: 10 })
        .scale({ x: this.cardScale, y: this.cardScale })
        .translate({ y: this.cardOffsetY })
        .opacity(this.cardOpacity)
        .gesture(
          PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
            .onActionStart((event: GestureEvent) => {
              this.panStartX = event.offsetX;
            })
            .onActionEnd((event: GestureEvent) => {
              const dx: number = event.offsetX - this.panStartX;
              if (dx < -40 && this.step < this.steps().length - 1) {
                this.goToStep(this.step + 1);
              } else if (dx > 40 && this.step > 0) {
                this.goToStep(this.step - 1);
              }
            })
        )

        Blank()

        // 底部/侧边真实导航联动提示浮标（带柔和上下弹跳动效，呼应真实 Dock/侧栏位置）
        Column() {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.hand_tap'))
              .fontSize(13)
              .fontColor([this.colors().SNACK_TEXT])
            Text(this.isWide ? this.currentMeta().wideCue : this.currentMeta().dockCue)
              .fontSize(11.5)
              .lineHeight(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().SNACK_TEXT)
          }
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(999)
          .backgroundColor(this.colors().SNACK_BG)
          .border({ width: 0.8, color: this.colors().GLASS_BG })
          .shadow({ radius: 12, color: this.colors().SHADOW_COLOR, offsetY: 4 })
          .margin({
            left: this.isWide ? 0 : this.pointerLeftMargin(),
            right: 0
          })
          .translate({ y: this.pointerBounceY })
        }
        .width('100%')
        .alignItems(this.isWide ? HorizontalAlign.Center : this.pointerAlignment())
        .padding({
          left: 14,
          right: 14,
          bottom: this.isWide ? Math.max(24, this.safeBottomVp + 16) : Math.max(88, this.safeBottomVp + 80)
        })
        .opacity(this.cardOpacity)
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.isWide ? 20 : (this.safeTopVp + 10) })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
  }
}