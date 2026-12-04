import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'TtsService';
const LANGUAGE = 'zh-CN';
// 13 = 中文 聆小珊女声（INSTALLED）；21 号男声需联网下载，v1 不使用
const PERSON = 13;
const ONLINE_OFFLINE = 1;
// 停止顺序：stop() → 100 ms → shutdown()
const SHUTDOWN_DELAY_MS = 100;

export const TTS_CODE_OK = 0;
export const TTS_CODE_NOT_READY = 1002300007;

/** 引擎回调汇聚口：全应用唯一常驻 listener 把事件转交播放器。 */
export interface TtsSink {
  onStart(requestId: string): void;
  /** completeType：0 = 合成完成，1 = 播放完成（实测每句各回调一次，只有 1 才是真正读完）。 */
  onComplete(requestId: string, completeType: number): void;
  onStop(requestId: string): void;
  onError(requestId: string, code: number, message: string): void;
}

/**
 * 封装系统离线 TTS：单例引擎、常驻 listener、串行 createEngine、停止后不再触达引擎。
 * 所有方法用错误码（0 表示成功）而非异常向外传播，便于播放器做状态机收敛。
 */
export class TtsService {
  private static shared: TtsService | undefined = undefined;

  private engine: textToSpeech.TextToSpeechEngine | undefined = undefined;
  private ready: boolean = false;
  private creating: Promise<number> | undefined = undefined;
  private releasing: Promise<void> = Promise.resolve();
  private sink: TtsSink | undefined = undefined;

  static instance(): TtsService {
    if (TtsService.shared === undefined) {
      TtsService.shared = new TtsService();
    }
    return TtsService.shared;
  }

  bindSink(sink: TtsSink): void {
    this.sink = sink;
  }

  static errorText(code: number): string {
    if (code === 1002300005) {
      return '朗读服务不可用（1002300005）';
    }
    if (code === 1002300002 || code === 1002300003) {
      return '当前设备不支持中文朗读（1002300002/1002300003）';
    }
    if (code === 1002300007) {
      return '朗读服务已中断，请重试（1002300007）';
    }
    if (code <= TTS_CODE_OK) {
      return '朗读服务无响应，请重试';
    }
    return `朗读失败（${code}）`;
  }

  /** 串行确保引擎可用：创建中再次调用复用同一 Promise，禁止并发创建。 */
  ensureReady(): Promise<number> {
    if (this.ready && this.engine !== undefined) {
      return Promise.resolve(TTS_CODE_OK);
    }
    const pending = this.creating;
    if (pending !== undefined) {
      return pending;
    }
    const started = this.releasing.then((): Promise<number> => {
      if (this.ready && this.engine !== undefined) {
        return Promise.resolve(TTS_CODE_OK);
      }
      return this.create();
    });
    this.creating = started;
    started.then((): void => {
      if (this.creating === started) {
        this.creating = undefined;
      }
    });
    return started;
  }

  /** 发送一句播报；返回 0 表示已提交，其余为错误码。 */
  speak(requestId: string, text: string): number {
    const engine = this.engine;
    if (!this.ready || engine === undefined) {
      return TTS_CODE_NOT_READY;
    }
    const params: textToSpeech.SpeakParams = { requestId: requestId };
    try {
      engine.speak(text, params);
      return TTS_CODE_OK;
    } catch (e) {
      const err = e as BusinessError;
      const code = err.code === undefined ? -1 : err.code;
      hilog.error(DOMAIN, TAG, 'speak failed: %{public}d %{public}s', code, err.message);
      return code;
    }
  }

  /** 仅停止当前播报，保留引擎（暂停语义）。 */
  stop(): void {
    const engine = this.engine;
    if (engine === undefined || !this.ready) {
      return;
    }
    try {
      engine.stop();
    } catch (e) {
      const err = e as Error;
      hilog.warn(DOMAIN, TAG, 'stop failed: %{public}s', err.message);
    }
  }

  /** 停止并释放引擎：stop → 100 ms → shutdown，之后不再调用引擎方法。 */
  release(): Promise<void> {
    const engine = this.engine;
    this.engine = undefined;
    this.ready = false;
    if (engine === undefined) {
      return this.releasing;
    }
    try {
      engine.stop();
    } catch (e) {
      const err = e as Error;
      hilog.warn(DOMAIN, TAG, 'stop before shutdown failed: %{public}s', err.message);
    }
    const finished = new Promise<void>((resolve: (value: void) => void) => {
      setTimeout(() => {
        try {
          engine.shutdown();
        } catch (e) {
          const err = e as Error;
          hilog.warn(DOMAIN, TAG, 'shutdown failed: %{public}s', err.message);
        }
        hilog.info(DOMAIN, TAG, 'engine released');
        resolve();
      }, SHUTDOWN_DELAY_MS);
    });
    this.releasing = finished;
    return finished;
  }

  private create(): Promise<number> {
    const params: textToSpeech.CreateEngineParams = {
      language: LANGUAGE,
      person: PERSON,
      online: ONLINE_OFFLINE
    };
    return textToSpeech.createEngine(params).then((engine: textToSpeech.TextToSpeechEngine) => {
      engine.setListener(this.listener());
      this.engine = engine;
      this.ready = true;
      hilog.info(DOMAIN, TAG, 'engine ready');
      return TTS_CODE_OK;
    }).catch((e: BusinessError) => {
      this.engine = undefined;
      this.ready = false;
      const code = e.code === undefined ? 1002300005 : e.code;
      hilog.error(DOMAIN, TAG, 'createEngine failed: %{public}d %{public}s', code, e.message);
      return code;
    });
  }

  private listener(): textToSpeech.SpeakListener {
    const listener: textToSpeech.SpeakListener = {
      onStart: (requestId: string, response: textToSpeech.StartResponse): void => {
        const sink = this.sink;
        if (sink !== undefined) {
          sink.onStart(requestId);
        }
      },
      onComplete: (requestId: string, response: textToSpeech.CompleteResponse): void => {
        const sink = this.sink;
        if (sink !== undefined) {
          sink.onComplete(requestId, response.type);
        }
      },
      onStop: (requestId: string, response: textToSpeech.StopResponse): void => {
        const sink = this.sink;
        if (sink !== undefined) {
          sink.onStop(requestId);
        }
      },
      onError: (requestId: string, errorCode: number, errorMessage: string): void => {
        const sink = this.sink;
        if (sink !== undefined) {
          sink.onError(requestId, errorCode, errorMessage);
        }
      }
    };
    return listener;
  }
}
