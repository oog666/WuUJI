import { abilityAccessCtrl, bundleManager, Context, Permissions } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { computePcmVolumeLevel, sanitizeVoiceHotwords } from '../common/VoiceCommandRules';

export interface VoiceListenCallbacks {
  onPreparing?: () => void;
  onReady?: () => void;
  onPartial?: (text: string) => void;
  onVolume?: (level: number) => void;
  onFinal?: (text: string) => void;
  onError?: (message: string) => void;
  onPermissionDenied?: (message: string) => void;
  onStateChange?: (listening: boolean) => void;
}

export interface VoicePermissionResult {
  granted: boolean;
  needSetting: boolean;
  message: string;
}

const HILOG_DOMAIN: number = 0x0000;
const HILOG_TAG: string = 'SpotBoxVoice';
const MIC_PERMISSION: Permissions = 'ohos.permission.MICROPHONE';
const PCM_CHUNK_BYTES: number = 1280;
const MAX_PENDING_PCM_BYTES: number = 32000;
const MAX_LISTEN_MS: number = 15000;
const TAIL_SILENCE_MS: number = 1800;
const VOLUME_EMIT_INTERVAL_MS: number = 80;
const ASR_START_TIMEOUT_MS: number = 3000;
const ASR_BUSY_CODE: number = 1002200006;
const ASR_DESTROYING_CODE: number = 1002200008;

/**
 * 端侧离线语音识别服务。
 * - 仅使用系统原生离线模型（online: 1），零联网。
 * - 采集的 PCM 音频仅在内存分片直传 speechRecognizer，严禁落盘。
 * - 所有引擎与 AudioCapturer 句柄成对释放，并由 stopAll() 串行兜底。
 */
export class VoiceSpeechService {
  private static asrEngine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private static capturer: audio.AudioCapturer | null = null;
  private static readDataBound: boolean = false;
  private static activeSessionId: string = '';
  private static listenSeq: number = 0;
  private static listening: boolean = false;
  private static finishing: boolean = false;
  private static pendingPcm: Uint8Array = new Uint8Array(0);
  private static lastTranscript: string = '';
  private static callbacks: VoiceListenCallbacks | null = null;
  private static volumeListener: ((level: number) => void) | null = null;
  private static maxTimerId: number = -1;
  private static silenceTimerId: number = -1;
  private static lastVolumeEmitMs: number = 0;
  private static smoothedVolume: number = 0;
  private static opChain: Promise<void> = Promise.resolve();
  private static sessionCounter: number = 0;

  static isAsrSupported(): boolean {
    try {
      return canIUse('SystemCapability.AI.SpeechRecognizer');
    } catch {
      return false;
    }
  }

  static isListening(): boolean {
    return VoiceSpeechService.listening;
  }

  static setVolumeListener(listener: ((level: number) => void) | null): void {
    VoiceSpeechService.volumeListener = listener;
  }

  static hasMicrophonePermission(): boolean {
    try {
      const bundleInfo: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
      );
      const tokenId: number = bundleInfo.appInfo.accessTokenId;
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const status: abilityAccessCtrl.GrantStatus = atManager.checkAccessTokenSync(tokenId, MIC_PERMISSION);
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch {
      return false;
    }
  }

  static async requestMicrophonePermission(context: Context): Promise<VoicePermissionResult> {
    if (VoiceSpeechService.hasMicrophonePermission()) {
      return { granted: true, needSetting: false, message: '已获得麦克风权限' };
    }
    try {
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const result = await atManager.requestPermissionsFromUser(context, [MIC_PERMISSION]);
      const granted: boolean = result.authResults.length > 0 &&
        result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
      if (granted) {
        return { granted: true, needSetting: false, message: '已获得麦克风权限' };
      }
      const dialogShown: boolean = result.dialogShownResults !== undefined &&
        result.dialogShownResults.length > 0 && result.dialogShownResults[0] === true;
      if (!dialogShown) {
        const settingGranted: boolean = await VoiceSpeechService.openMicrophonePermissionSetting(context);
        if (settingGranted) {
          return { granted: true, needSetting: false, message: '已获得麦克风权限' };
        }
        return { granted: false, needSetting: true, message: '未开启麦克风权限' };
      }
      return { granted: false, needSetting: true, message: '未开启麦克风权限' };
    } catch (err) {
      const code: number = VoiceSpeechService.errorCode(err);
      hilog.warn(HILOG_DOMAIN, HILOG_TAG, 'requestMicrophonePermission failed code=%{public}d', code);
      return { granted: false, needSetting: true, message: '无法申请麦克风权限' };
    }
  }

  static async openMicrophonePermissionSetting(context: Context): Promise<boolean> {
    try {
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const states: Array<abilityAccessCtrl.GrantStatus> =
        await atManager.requestPermissionOnSetting(context, [MIC_PERMISSION]);
      return states.length > 0 && states[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (err) {
      const code: number = VoiceSpeechService.errorCode(err);
      hilog.warn(HILOG_DOMAIN, HILOG_TAG, 'requestPermissionOnSetting failed code=%{public}d', code);
      return false;
    }
  }

  static async startListening(
    context: Context,
    callbacks: VoiceListenCallbacks,
    hotwords?: Array<string>
  ): Promise<boolean> {
    if (!VoiceSpeechService.isAsrSupported()) {
      callbacks.onError?.('当前设备不支持离线语音');
      return false;
    }
    const perm: VoicePermissionResult = await VoiceSpeechService.requestMicrophonePermission(context);
    if (!perm.granted) {
      if (perm.needSetting && callbacks.onPermissionDenied !== undefined) {
        callbacks.onPermissionDenied(perm.message);
      } else {
        callbacks.onError?.(perm.message);
      }
      return false;
    }

    const mySeq: number = ++VoiceSpeechService.listenSeq;
    let started: boolean = false;
    await VoiceSpeechService.enqueueOp(async () => {
      if (mySeq !== VoiceSpeechService.listenSeq) {
        return;
      }
      await VoiceSpeechService.releaseListenResourcesInternal(true);
      if (mySeq !== VoiceSpeechService.listenSeq) {
        return;
      }

      VoiceSpeechService.callbacks = callbacks;
      VoiceSpeechService.pendingPcm = new Uint8Array(0);
      VoiceSpeechService.lastTranscript = '';
      VoiceSpeechService.lastVolumeEmitMs = 0;
      VoiceSpeechService.smoothedVolume = 0;
      VoiceSpeechService.finishing = false;
      const sessionId: string = VoiceSpeechService.nextSessionId();
      VoiceSpeechService.activeSessionId = sessionId;
      callbacks.onPreparing?.();

      let localEngine: speechRecognizer.SpeechRecognitionEngine | null = null;
      let localCapturer: audio.AudioCapturer | null = null;
      try {
        const safeHotwords: Array<string> = sanitizeVoiceHotwords(hotwords);
        localEngine = await VoiceSpeechService.createAsrEngineWithFallback(safeHotwords);
        if (mySeq !== VoiceSpeechService.listenSeq) {
          VoiceSpeechService.safeShutdownAsr(localEngine);
          return;
        }
        VoiceSpeechService.asrEngine = localEngine;

        let startSettled: boolean = false;
        let resolveStart: () => void = () => {};
        let rejectStart: (reason: Object) => void = (_reason: Object) => {};
        const startReady: Promise<void> = new Promise<void>((resolve, reject) => {
          resolveStart = (): void => {
            if (!startSettled) {
              startSettled = true;
              resolve();
            }
          };
          rejectStart = (reason: Object): void => {
            if (!startSettled) {
              startSettled = true;
              reject(reason);
            }
          };
        });
        const startTimeoutId: number = setTimeout(() => {
          // 某些固件下 startListening 同步就绪不回 onStart，超时后放行继续采集
          resolveStart();
        }, ASR_START_TIMEOUT_MS);

        localEngine.setListener(VoiceSpeechService.buildAsrListener(
          mySeq,
          sessionId,
          () => {
            clearTimeout(startTimeoutId);
            resolveStart();
          },
          (errCode: number, errMsg: string): boolean => {
            if (!startSettled) {
              clearTimeout(startTimeoutId);
              const startErr: BusinessError = {
                code: errCode,
                name: 'AsrStartError',
                message: errMsg
              };
              rejectStart(startErr);
              return true;
            }
            return false;
          }
        ));

        const startParams: speechRecognizer.StartParams = {
          sessionId: sessionId,
          audioInfo: {
            audioType: 'pcm',
            sampleRate: 16000,
            soundChannel: 1,
            sampleBit: 16
          },
          extraParams: {
            'recognitionMode': 1,
            'online': 1
          }
        };
        localEngine.startListening(startParams);
        await startReady;
        clearTimeout(startTimeoutId);

        if (mySeq !== VoiceSpeechService.listenSeq) {
          await VoiceSpeechService.releaseListenResourcesInternal(true);
          return;
        }

        const capturerOptions: audio.AudioCapturerOptions = {
          streamInfo: {
            samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
            channels: audio.AudioChannel.CHANNEL_1,
            sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
            encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
          },
          capturerInfo: {
            source: audio.SourceType.SOURCE_TYPE_MIC,
            capturerFlags: 0
          }
        };
        localCapturer = await audio.createAudioCapturer(capturerOptions);
        if (mySeq !== VoiceSpeechService.listenSeq) {
          await VoiceSpeechService.safeReleaseCapturer(localCapturer);
          VoiceSpeechService.safeCancelAndShutdownAsr(localEngine, sessionId);
          VoiceSpeechService.asrEngine = null;
          return;
        }
        VoiceSpeechService.capturer = localCapturer;
        localCapturer.on('readData', VoiceSpeechService.onReadAudioData);
        VoiceSpeechService.readDataBound = true;
        await localCapturer.start();

        if (mySeq !== VoiceSpeechService.listenSeq) {
          await VoiceSpeechService.releaseListenResourcesInternal(true);
          return;
        }
        VoiceSpeechService.listening = true;
        VoiceSpeechService.armMaxTimer(mySeq);
        callbacks.onStateChange?.(true);
        callbacks.onReady?.();
        started = true;
      } catch (err) {
        const code: number = VoiceSpeechService.errorCode(err);
        const msg: string = VoiceSpeechService.errorMessage(err);
        hilog.warn(HILOG_DOMAIN, HILOG_TAG, 'startListening failed code=%{public}d msg=%{public}s', code, msg);
        if (localCapturer !== null && localCapturer !== VoiceSpeechService.capturer) {
          await VoiceSpeechService.safeReleaseCapturer(localCapturer);
        }
        if (localEngine !== null && localEngine !== VoiceSpeechService.asrEngine) {
          VoiceSpeechService.safeCancelAndShutdownAsr(localEngine, sessionId);
        }
        await VoiceSpeechService.releaseListenResourcesInternal(true);
        VoiceSpeechService.listening = false;
        VoiceSpeechService.volumeListener?.(0);
        callbacks.onStateChange?.(false);
        callbacks.onError?.(VoiceSpeechService.formatStartError(code));
      }
    });
    return started;
  }

  static async stopListening(): Promise<void> {
    const mySeq: number = VoiceSpeechService.listenSeq;
    await VoiceSpeechService.enqueueOp(async () => {
      if (mySeq !== VoiceSpeechService.listenSeq) {
        return;
      }
      await VoiceSpeechService.finishListeningInternal(mySeq);
    });
  }

  static async cancelListening(): Promise<void> {
    VoiceSpeechService.listenSeq++;
    await VoiceSpeechService.enqueueOp(async () => {
      const cb: VoiceListenCallbacks | null = VoiceSpeechService.callbacks;
      const wasListening: boolean = VoiceSpeechService.listening;
      await VoiceSpeechService.releaseListenResourcesInternal(true);
      VoiceSpeechService.listening = false;
      VoiceSpeechService.finishing = false;
      VoiceSpeechService.callbacks = null;
      VoiceSpeechService.volumeListener?.(0);
      if (wasListening) {
        cb?.onStateChange?.(false);
      }
    });
  }

  /**
   * 幂等、串行释放全部语音与麦克风资源（供页面销毁与 EntryAbility.onBackground 调用）。
   */
  static async stopAll(): Promise<void> {
    VoiceSpeechService.listenSeq++;
    await VoiceSpeechService.enqueueOp(async () => {
      const cb: VoiceListenCallbacks | null = VoiceSpeechService.callbacks;
      const wasListening: boolean = VoiceSpeechService.listening;
      VoiceSpeechService.clearTimers();
      try {
        await VoiceSpeechService.releaseListenResourcesInternal(true);
      } finally {
        VoiceSpeechService.listening = false;
        VoiceSpeechService.finishing = false;
        VoiceSpeechService.callbacks = null;
        VoiceSpeechService.pendingPcm = new Uint8Array(0);
        VoiceSpeechService.volumeListener?.(0);
        if (wasListening) {
          cb?.onStateChange?.(false);
        }
      }
    });
  }

  private static async createAsrEngineWithFallback(
    safeHotwords: Array<string>
  ): Promise<speechRecognizer.SpeechRecognitionEngine> {
    const buildParams = (withHotwords: boolean): speechRecognizer.CreateEngineParams => {
      const engineExtra: Record<string, Object> = {
        'locate': 'CN',
        'recognizerMode': 'short'
      };
      if (withHotwords && safeHotwords.length > 0) {
        engineExtra['sysGeneralLexicon'] = safeHotwords;
      }
      return {
        language: 'zh-CN',
        online: 1,
        extraParams: engineExtra
      };
    };

    try {
      return await speechRecognizer.createEngine(buildParams(safeHotwords.length > 0));
    } catch (firstErr) {
      const firstCode: number = VoiceSpeechService.errorCode(firstErr);
      hilog.warn(
        HILOG_DOMAIN,
        HILOG_TAG,
        'createEngine primary failed code=%{public}d hotwords=%{public}d, retrying',
        firstCode,
        safeHotwords.length
      );
      if (firstCode === ASR_BUSY_CODE || firstCode === ASR_DESTROYING_CODE) {
        await VoiceSpeechService.delayMs(260);
        return await speechRecognizer.createEngine(buildParams(false));
      }
      if (safeHotwords.length > 0) {
        return await speechRecognizer.createEngine(buildParams(false));
      }
      throw firstErr as Error;
    }
  }

  private static delayMs(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private static formatStartError(code: number): string {
    if (code === ASR_BUSY_CODE || code === ASR_DESTROYING_CODE) {
      return '语音引擎正忙，请稍候重试';
    }
    return '语音启动失败，请重试';
  }

  private static enqueueOp(task: () => Promise<void>): Promise<void> {
    const next: Promise<void> = VoiceSpeechService.opChain.then(task, task);
    VoiceSpeechService.opChain = next.catch(() => {
      // 保持串行队列不被单次失败阻断
    });
    return next;
  }

  private static nextSessionId(): string {
    VoiceSpeechService.sessionCounter = (VoiceSpeechService.sessionCounter + 1) % 1000000;
    return `sbv_${Date.now()}_${VoiceSpeechService.sessionCounter}`;
  }

  private static buildAsrListener(
    seq: number,
    sessionId: string,
    onEngineStarted: () => void,
    onStartPhaseError: (errorCode: number, errorMessage: string) => boolean
  ): speechRecognizer.RecognitionListener {
    return {
      onStart: (sid: string, _msg: string): void => {
        if (seq !== VoiceSpeechService.listenSeq || sid !== sessionId) {
          return;
        }
        onEngineStarted();
      },
      onEvent: (sid: string, eventCode: number, _msg: string): void => {
        if (seq !== VoiceSpeechService.listenSeq || sid !== sessionId) {
          return;
        }
        if (eventCode === 3 && VoiceSpeechService.listening && !VoiceSpeechService.finishing) {
          VoiceSpeechService.armSilenceTimer(seq, 600);
        }
      },
      onResult: (sid: string, result: speechRecognizer.SpeechRecognitionResult): void => {
        if (seq !== VoiceSpeechService.listenSeq || sid !== sessionId) {
          return;
        }
        const text: string = result.result.trim();
        if (text.length > 0) {
          VoiceSpeechService.lastTranscript = text;
          VoiceSpeechService.callbacks?.onPartial?.(text);
          if (!result.isFinal && !VoiceSpeechService.finishing) {
            VoiceSpeechService.armSilenceTimer(seq, TAIL_SILENCE_MS);
          }
        }
        if (result.isFinal || result.isLast) {
          const finalText: string = VoiceSpeechService.lastTranscript;
          VoiceSpeechService.completeFromListener(seq, finalText);
        }
      },
      onComplete: (sid: string, _msg: string): void => {
        if (seq !== VoiceSpeechService.listenSeq || sid !== sessionId) {
          return;
        }
        VoiceSpeechService.completeFromListener(seq, VoiceSpeechService.lastTranscript);
      },
      onError: (sid: string, errorCode: number, msg: string): void => {
        if (seq !== VoiceSpeechService.listenSeq || sid !== sessionId) {
          return;
        }
        hilog.warn(HILOG_DOMAIN, HILOG_TAG, 'asr onError code=%{public}d msg=%{public}s', errorCode, msg);
        if (onStartPhaseError(errorCode, msg)) {
          return;
        }
        const cb: VoiceListenCallbacks | null = VoiceSpeechService.callbacks;
        VoiceSpeechService.listenSeq++;
        VoiceSpeechService.enqueueOp(async () => {
          await VoiceSpeechService.releaseListenResourcesInternal(true);
          VoiceSpeechService.listening = false;
          VoiceSpeechService.finishing = false;
          VoiceSpeechService.callbacks = null;
          VoiceSpeechService.smoothedVolume = 0;
          VoiceSpeechService.volumeListener?.(0);
          cb?.onStateChange?.(false);
          cb?.onError?.('未能识别语音，请重试');
        });
      }
    };
  }

  private static completeFromListener(seq: number, finalText: string): void {
    if (seq !== VoiceSpeechService.listenSeq) {
      return;
    }
    const cb: VoiceListenCallbacks | null = VoiceSpeechService.callbacks;
    VoiceSpeechService.listenSeq++;
    VoiceSpeechService.enqueueOp(async () => {
      await VoiceSpeechService.releaseListenResourcesInternal(false);
      VoiceSpeechService.listening = false;
      VoiceSpeechService.finishing = false;
      VoiceSpeechService.callbacks = null;
      VoiceSpeechService.smoothedVolume = 0;
      VoiceSpeechService.volumeListener?.(0);
      cb?.onStateChange?.(false);
      cb?.onFinal?.(finalText);
    });
  }

  private static readonly onReadAudioData = (buffer: ArrayBuffer): void => {
    if (!VoiceSpeechService.listening || VoiceSpeechService.finishing) {
      return;
    }
    const engine: speechRecognizer.SpeechRecognitionEngine | null = VoiceSpeechService.asrEngine;
    const sessionId: string = VoiceSpeechService.activeSessionId;
    if (engine === null || sessionId.length === 0 || buffer.byteLength === 0) {
      return;
    }
    const incoming: Uint8Array = new Uint8Array(buffer);
    const nowMs: number = Date.now();
    if (nowMs - VoiceSpeechService.lastVolumeEmitMs >= VOLUME_EMIT_INTERVAL_MS) {
      VoiceSpeechService.lastVolumeEmitMs = nowMs;
      const rawLevel: number = computePcmVolumeLevel(incoming);
      const prev: number = VoiceSpeechService.smoothedVolume;
      const next: number = rawLevel >= prev
        ? (prev * 0.3 + rawLevel * 0.7)
        : (prev * 0.62 + rawLevel * 0.38);
      VoiceSpeechService.smoothedVolume = next < 0.01 ? 0 : next;
      VoiceSpeechService.volumeListener?.(VoiceSpeechService.smoothedVolume);
      VoiceSpeechService.callbacks?.onVolume?.(VoiceSpeechService.smoothedVolume);
    }
    const merged: Uint8Array = new Uint8Array(VoiceSpeechService.pendingPcm.length + incoming.length);
    merged.set(VoiceSpeechService.pendingPcm, 0);
    merged.set(incoming, VoiceSpeechService.pendingPcm.length);

    let offset: number = 0;
    try {
      while (offset + PCM_CHUNK_BYTES <= merged.length) {
        const chunk: Uint8Array = new Uint8Array(PCM_CHUNK_BYTES);
        chunk.set(merged.subarray(offset, offset + PCM_CHUNK_BYTES), 0);
        engine.writeAudio(sessionId, chunk);
        offset += PCM_CHUNK_BYTES;
      }
      const remain: Uint8Array = merged.subarray(offset);
      VoiceSpeechService.pendingPcm = remain.length > MAX_PENDING_PCM_BYTES
        ? remain.subarray(remain.length - MAX_PENDING_PCM_BYTES).slice()
        : remain.slice();
    } catch (err) {
      const code: number = VoiceSpeechService.errorCode(err);
      hilog.warn(HILOG_DOMAIN, HILOG_TAG, 'writeAudio failed code=%{public}d', code);
      VoiceSpeechService.pendingPcm = new Uint8Array(0);
    }
  };

  private static async finishListeningInternal(seq: number): Promise<void> {
    if (!VoiceSpeechService.listening || VoiceSpeechService.finishing) {
      return;
    }
    VoiceSpeechService.finishing = true;
    VoiceSpeechService.clearTimers();
    VoiceSpeechService.smoothedVolume = 0;
    VoiceSpeechService.volumeListener?.(0);
    VoiceSpeechService.callbacks?.onVolume?.(0);

    const localCapturer: audio.AudioCapturer | null = VoiceSpeechService.capturer;
    VoiceSpeechService.capturer = null;
    if (localCapturer !== null) {
      await VoiceSpeechService.safeReleaseCapturer(localCapturer);
    }

    const engine: speechRecognizer.SpeechRecognitionEngine | null = VoiceSpeechService.asrEngine;
    const sessionId: string = VoiceSpeechService.activeSessionId;
    if (engine !== null && sessionId.length > 0) {
      try {
        if (VoiceSpeechService.pendingPcm.length >= 640) {
          const tailChunk: Uint8Array = new Uint8Array(640);
          tailChunk.set(VoiceSpeechService.pendingPcm.subarray(0, 640), 0);
          engine.writeAudio(sessionId, tailChunk);
        }
        VoiceSpeechService.pendingPcm = new Uint8Array(0);
        engine.finish(sessionId);
      } catch (err) {
        const code: number = VoiceSpeechService.errorCode(err);
        hilog.warn(HILOG_DOMAIN, HILOG_TAG, 'asr finish failed code=%{public}d', code);
        VoiceSpeechService.completeFromListener(seq, VoiceSpeechService.lastTranscript);
        return;
      }
      // 兜底：若底层未回调 onComplete，1.5s 后自动收口并释放句柄
      VoiceSpeechService.maxTimerId = setTimeout(() => {
        VoiceSpeechService.completeFromListener(seq, VoiceSpeechService.lastTranscript);
      }, 1500);
    } else {
      VoiceSpeechService.completeFromListener(seq, VoiceSpeechService.lastTranscript);
    }
  }

  private static async releaseListenResourcesInternal(cancelAsr: boolean): Promise<void> {
    VoiceSpeechService.clearTimers();
    VoiceSpeechService.pendingPcm = new Uint8Array(0);
    const localCapturer: audio.AudioCapturer | null = VoiceSpeechService.capturer;
    VoiceSpeechService.capturer = null;
    if (localCapturer !== null) {
      await VoiceSpeechService.safeReleaseCapturer(localCapturer);
    }
    const engine: speechRecognizer.SpeechRecognitionEngine | null = VoiceSpeechService.asrEngine;
    const sessionId: string = VoiceSpeechService.activeSessionId;
    VoiceSpeechService.asrEngine = null;
    VoiceSpeechService.activeSessionId = '';
    if (engine !== null) {
      if (cancelAsr && sessionId.length > 0) {
        VoiceSpeechService.safeCancelAndShutdownAsr(engine, sessionId);
      } else {
        VoiceSpeechService.safeShutdownAsr(engine);
      }
    }
  }

  private static async safeReleaseCapturer(capturer: audio.AudioCapturer): Promise<void> {
    try {
      if (VoiceSpeechService.readDataBound) {
        capturer.off('readData', VoiceSpeechService.onReadAudioData);
        VoiceSpeechService.readDataBound = false;
      }
    } catch {
      VoiceSpeechService.readDataBound = false;
    }
    try {
      if (capturer.state === audio.AudioState.STATE_RUNNING || capturer.state === audio.AudioState.STATE_PAUSED) {
        await capturer.stop();
      }
    } catch {
      // 忽略状态竞态
    } finally {
      try {
        if (capturer.state !== audio.AudioState.STATE_RELEASED) {
          await capturer.release();
        }
      } catch {
        // 已释放
      }
    }
  }

  private static safeCancelAndShutdownAsr(engine: speechRecognizer.SpeechRecognitionEngine, sessionId: string): void {
    try {
      if (engine.isBusy()) {
        engine.cancel(sessionId);
      }
    } catch {
      // 忽略取消异常
    } finally {
      VoiceSpeechService.safeShutdownAsr(engine);
    }
  }

  private static safeShutdownAsr(engine: speechRecognizer.SpeechRecognitionEngine | null): void {
    if (engine === null) {
      return;
    }
    try {
      engine.shutdown();
    } catch {
      // 忽略销毁异常
    }
  }

  private static armMaxTimer(seq: number): void {
    if (VoiceSpeechService.maxTimerId !== -1) {
      clearTimeout(VoiceSpeechService.maxTimerId);
    }
    VoiceSpeechService.maxTimerId = setTimeout(() => {
      if (seq === VoiceSpeechService.listenSeq) {
        VoiceSpeechService.stopListening();
      }
    }, MAX_LISTEN_MS);
  }

  private static armSilenceTimer(seq: number, delayMs: number): void {
    if (VoiceSpeechService.silenceTimerId !== -1) {
      clearTimeout(VoiceSpeechService.silenceTimerId);
    }
    VoiceSpeechService.silenceTimerId = setTimeout(() => {
      if (seq === VoiceSpeechService.listenSeq && VoiceSpeechService.listening && !VoiceSpeechService.finishing) {
        VoiceSpeechService.stopListening();
      }
    }, delayMs);
  }

  private static clearTimers(): void {
    if (VoiceSpeechService.maxTimerId !== -1) {
      clearTimeout(VoiceSpeechService.maxTimerId);
      VoiceSpeechService.maxTimerId = -1;
    }
    if (VoiceSpeechService.silenceTimerId !== -1) {
      clearTimeout(VoiceSpeechService.silenceTimerId);
      VoiceSpeechService.silenceTimerId = -1;
    }
  }

  private static errorCode(err: Object | null | undefined): number {
    if (err !== null && err !== undefined) {
      const be: BusinessError = err as BusinessError;
      if (typeof be.code === 'number') {
        return be.code;
      }
    }
    return -1;
  }

  private static errorMessage(err: Object | null | undefined): string {
    if (err !== null && err !== undefined) {
      const be: BusinessError = err as BusinessError;
      if (typeof be.message === 'string') {
        return be.message;
      }
    }
    return '';
  }
}
