import { AppColors } from '../common/Constants';
import { Motion } from '../common/Motion';
import { ThemePalette } from '../common/ThemeCatalog';
import { resolveLiveIntentBadge } from '../common/VoiceCommandRules';
import { VoiceSpeechService } from '../services/VoiceSpeechService';

const WAVE_WEIGHTS: Array<number> = [0.36, 0.56, 0.78, 0.94, 1.0, 0.94, 0.78, 0.56, 0.36];
const WAVE_INDICES: Array<number> = [0, 1, 2, 3, 4, 5, 6, 7, 8];
const IDLE_SCALES: Array<number> = [0.22, 0.28, 0.34, 0.4, 0.46, 0.4, 0.34, 0.28, 0.22];
const MAX_LISTEN_SEC: number = 15;
const BAR_FIXED_HEIGHT: number = 44;

/**
 * 全屏离线收音与实时字幕浮层（GPU 合成级流畅版）：
 * - 纯色主题背景，无全屏 backdropBlur 与大尺寸 blur；
 * - 声浪柱固定高度，仅通过 scaleY 变换驱动；
 * - 双层呼吸光环由单次无限循环 animateTo 交由 RenderService 硬件插值；
 * - 直接订阅 VoiceSpeechService 音量回调至非响应式字段，避免高频穿透重渲染。
 */
@Component
export struct VoiceListeningOverlay {
  @StorageProp('themeRev') themeRev: number = 0;

  /** 'preparing' | 'listening' | 'finishing' */
  @Prop phase: string = 'listening';
  @Prop @Watch('onTranscriptChanged') transcript: string = '';
  @Prop safeTopVp: number = 0;
  @Prop safeBottomVp: number = 0;
  @Prop isWide: boolean = false;

  onFinish: () => void = () => {};
  onCancel: () => void = () => {};

  @State private elapsedSec: number = 0;
  @State private ringExpanded: boolean = false;
  @State private barScales: Array<number> = IDLE_SCALES.slice();

  private subtitleScroller: Scroller = new Scroller();
  private waveTimer: number = -1;
  private elapsedTimer: number = -1;
  private wavePhase: number = 0;
  private latestVolume: number = 0;
  private ringLoopStarted: boolean = false;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    VoiceSpeechService.setVolumeListener((lv: number) => {
      this.latestVolume = lv;
    });
    this.startWaveTimer();
    this.startElapsedTimer();
  }

  aboutToDisappear(): void {
    VoiceSpeechService.setVolumeListener(null);
    this.stopTimers();
  }

  private onTranscriptChanged(): void {
    try {
      this.subtitleScroller.scrollEdge(Edge.Bottom);
    } catch {
      // 忽略首次布局前的滚动异常
    }
  }

  private startRingLoop(): void {
    if (this.ringLoopStarted || Motion.reduced()) {
      return;
    }
    this.ringLoopStarted = true;
    this.getUIContext().animateTo(
      {
        duration: 1100,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate
      },
      () => {
        this.ringExpanded = true;
      }
    );
  }

  private startWaveTimer(): void {
    if (Motion.reduced()) {
      this.barScales = IDLE_SCALES.slice();
      return;
    }
    this.waveTimer = setInterval(() => {
      this.stepWaveBars();
    }, 95);
  }

  private startElapsedTimer(): void {
    this.elapsedSec = 0;
    this.elapsedTimer = setInterval(() => {
      if (this.phase === 'listening' && this.elapsedSec < MAX_LISTEN_SEC) {
        this.elapsedSec++;
      }
    }, 1000);
  }

  private stopTimers(): void {
    if (this.waveTimer >= 0) {
      clearInterval(this.waveTimer);
      this.waveTimer = -1;
    }
    if (this.elapsedTimer >= 0) {
      clearInterval(this.elapsedTimer);
      this.elapsedTimer = -1;
    }
  }

  private stepWaveBars(): void {
    this.wavePhase = (this.wavePhase + 0.42) % (Math.PI * 2);
    const listening: boolean = this.isListeningPhase();
    const vol: number = listening ? Math.max(0, Math.min(1, this.latestVolume)) : 0;
    const nextScales: Array<number> = [];
    for (let i = 0; i < WAVE_WEIGHTS.length; i++) {
      const weight: number = WAVE_WEIGHTS[i];
      if (!listening) {
        nextScales.push(0.22 + weight * 0.14);
      } else {
        const ripple: number = 0.5 + 0.5 * Math.sin(this.wavePhase + i * 0.78);
        const raw: number = 0.22 + (0.14 + vol * 0.68) * (0.45 + ripple * 0.55) * weight;
        nextScales.push(Math.max(0.22, Math.min(1.0, raw)));
      }
    }
    this.getUIContext().animateTo({ duration: 180, curve: Curve.Smooth }, () => {
      this.barScales = nextScales;
    });
  }

  private isListeningPhase(): boolean {
    return this.phase === 'listening';
  }

  private isFinishingPhase(): boolean {
    return this.phase === 'finishing';
  }

  private statusLabel(): string {
    if (this.phase === 'preparing') {
      return '准备中…';
    }
    if (this.phase === 'finishing') {
      return '识别中…';
    }
    return '正在收音';
  }

  private formatElapsed(): string {
    const sec: number = Math.max(0, Math.min(MAX_LISTEN_SEC, this.elapsedSec));
    const secStr: string = sec < 10 ? `0${sec}` : `${sec}`;
    return `00:${secStr}`;
  }

  private subtitleFontSize(): number {
    const len: number = this.transcript.trim().length;
    if (len > 36) {
      return 22;
    }
    if (len > 18) {
      return 25;
    }
    return 28;
  }

  private subtitleLineHeight(): number {
    const len: number = this.transcript.trim().length;
    if (len > 36) {
      return 32;
    }
    if (len > 18) {
      return 36;
    }
    return 40;
  }

  private liveIntentLabel(): string {
    return resolveLiveIntentBadge(this.transcript);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().PAGE_BG)
        .opacity(0.98)

      Column() {
        Row({ space: 10 }) {
          Row({ space: 8 }) {
            Column()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.isListeningPhase() ? this.colors().BRICK : this.colors().PRIMARY)
              .opacity(this.ringExpanded ? 1 : 0.45)
            Text(this.statusLabel())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.isListeningPhase()) {
              Text(this.formatElapsed())
                .fontSize(12)
                .fontColor(this.colors().TEXT_SUB)
            }
          }
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(999)
          .backgroundColor(this.colors().CARD_BG)
          .border({ width: 1, color: this.colors().PRIMARY_BORDER })

          Blank()

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([this.colors().TEXT_SUB])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.colors().CARD_BG)
          .border({ width: 1, color: this.colors().CARD_STROKE })
          .accessibilityText('取消')
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(Motion.pressEffect())
          .onClick(() => {
            this.onCancel();
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: 720 })
        .alignItems(VerticalAlign.Center)

        Column({ space: 14 }) {
          if (this.transcript.trim().length > 0) {
            if (this.liveIntentLabel().length > 0) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.waveform'))
                  .fontSize(13)
                  .fontColor([this.colors().PRIMARY])
                Text(this.liveIntentLabel())
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors().PRIMARY_DEEP)
              }
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .borderRadius(999)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .border({ width: 1, color: this.colors().PRIMARY_BORDER })
            }

            Scroll(this.subtitleScroller) {
              Column() {
                Text() {
                  Span(this.transcript.trim())
                    .fontSize(this.subtitleFontSize())
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.colors().TEXT_MAIN)
                  if (this.isListeningPhase()) {
                    Span(' ▍')
                      .fontSize(this.subtitleFontSize() - 3)
                      .fontWeight(FontWeight.Normal)
                      .fontColor(this.colors().PRIMARY)
                  }
                }
                .lineHeight(this.subtitleLineHeight())
                .textAlign(TextAlign.Center)
                .wordBreak(WordBreak.BREAK_ALL)
                .width('100%')
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 10, bottom: 10 })
            }
            .width('100%')
            .constraintSize({ maxHeight: this.isWide ? 240 : 280 })
            .scrollBar(BarState.Off)
          } else {
            Text(this.phase === 'preparing' ? '准备收音…' : '请说话')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors().TEXT_MAIN)
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 640 })
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 12, right: 12, top: 16, bottom: 12 })

        Column({ space: 18 }) {
          Row({ space: 7 }) {
            ForEach(WAVE_INDICES, (idx: number) => {
              Column()
                .width(5.5)
                .height(BAR_FIXED_HEIGHT)
                .borderRadius(3)
                .backgroundColor(this.colors().PRIMARY)
                .scale({ x: 1, y: this.barScales[idx] })
                .opacity(0.42 + this.barScales[idx] * 0.58)
            }, (idx: number): string => `${this.themeRev}_wv_${idx}`)
          }
          .height(BAR_FIXED_HEIGHT + 8)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)

          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width(114)
              .height(114)
              .borderRadius(57)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .opacity(this.ringExpanded ? 0.54 : 0.18)
              .scale({
                x: this.ringExpanded ? 1.15 : 0.94,
                y: this.ringExpanded ? 1.15 : 0.94
              })

            Column()
              .width(92)
              .height(92)
              .borderRadius(46)
              .backgroundColor(this.colors().PRIMARY_SOFT)
              .border({ width: 1, color: this.colors().PRIMARY_BORDER })
              .opacity(this.ringExpanded ? 0.78 : 0.36)
              .scale({
                x: this.ringExpanded ? 1.08 : 0.96,
                y: this.ringExpanded ? 1.08 : 0.96
              })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.isListeningPhase() ? $r('sys.symbol.waveform') : $r('sys.symbol.mic_fill'))
                .fontSize(28)
                .fontColor([this.colors().ON_PRIMARY])
            }
            .width(72)
            .height(72)
            .borderRadius(36)
            .backgroundColor(this.colors().PRIMARY)
            .accessibilityText('完成')
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(Motion.pressEffect())
            .enabled(this.isListeningPhase())
            .onClick(() => {
              this.onFinish();
            })
          }
          .width(124)
          .height(124)

          Row({ space: 12 }) {
            Button('取消')
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().TEXT_MAIN)
              .backgroundColor(this.colors().CARD_BG)
              .border({ width: 1, color: this.colors().CARD_STROKE })
              .borderRadius(22)
              .padding({ left: 24, right: 24 })
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onCancel();
              })

            Button(this.isFinishingPhase() ? '识别中…' : '完成')
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().ON_PRIMARY)
              .backgroundColor(this.colors().PRIMARY)
              .borderRadius(22)
              .padding({ left: 28, right: 28 })
              .opacity(this.isListeningPhase() ? 1 : 0.65)
              .enabled(this.isListeningPhase())
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onFinish();
              })
          }
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .padding({
        left: this.isWide ? 32 : 20,
        right: this.isWide ? 32 : 20,
        top: this.isWide ? 24 : (this.safeTopVp + 14),
        bottom: this.isWide ? 32 : Math.max(24, this.safeBottomVp + 18)
      })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAppear(() => {
      this.startRingLoop();
    })
    .transition(Motion.reduced()
      ? TransitionEffect.OPACITY
      : TransitionEffect.OPACITY.animation({ duration: 160, curve: Curve.EaseOut }))
    .onClick(() => {
      // 拦截穿透点击
    })
  }
}
