import { hilog } from '@kit.PerformanceAnalysisKit';
import { ChapterTarget, idleSnapshot, PlaybackHost, PlaybackSnapshot, TtsState } from '../model/PlaybackState';
import { Verse } from '../model/Verse';
import { SettingsStore } from './SettingsStore';
import { TtsService, TtsSink, TTS_CODE_OK } from './TtsService';

const DOMAIN = 0x0000;
const TAG = 'TtsPlayer';
// complete/stop 之后的去抖窗口，抑制重复投递导致的跳节
const DEBOUNCE_MS = 200;
// 看门狗：8 s 内无任何回调判定服务无响应
const WATCHDOG_MS = 8000;
// 自动跨章时槽加载兜底超时
const CHAPTER_LOAD_TIMEOUT_MS = 5000;
// CompleteResponse.type：1 = 播放完成（0 为合成完成，不能据此推进）
const PLAYBACK_COMPLETE = 1;

/**
 * 播放控制器（全应用单例）：持有会话/节/引擎状态，做回调守卫与跨章判定，
 * 只通过 PlaybackHost 与 UI 交互，不渲染、不弹 Toast、不查数据库。
 */
export class TtsPlayer implements TtsSink {
  private static shared: TtsPlayer | undefined = undefined;

  private service: TtsService = TtsService.instance();
  private host: PlaybackHost | undefined = undefined;
  // 导航栈中可能同时存活多个 ReaderView；只有栈顶（当前可见）宿主能控制播放器，
  // 下层宿主在顶层销毁后恢复接管。
  private hosts: PlaybackHost[] = [];

  private state: TtsState = TtsState.Idle;
  private verses: Verse[] = [];
  private index: number = 0;
  private bookId: number = 0;
  private chapter: number = 0;
  private errorText: string = '';

  private sessionId: number = 0;
  private seq: number = 0;
  private inflightId: string = '';
  private inflightStarted: boolean = false;
  private lastFinishedId: string = '';
  private lastFinishedAt: number = 0;
  private watchdogTimer: number = -1;

  private pendingNext: boolean = false;
  private pendingTarget: ChapterTarget | undefined = undefined;
  private pendingPlay: boolean = false;
  private loadTimer: number = -1;

  static instance(): TtsPlayer {
    if (TtsPlayer.shared === undefined) {
      TtsPlayer.shared = new TtsPlayer();
    }
    return TtsPlayer.shared;
  }

  constructor() {
    this.service.bindSink(this);
  }

  /** 宿主挂载：成为栈顶；旧会话若仍活跃先作废，避免两个阅读页同时出声。 */
  bindHost(host: PlaybackHost): void {
    if (this.host === host) {
      this.emit();
      return;
    }
    const previous = this.host;
    const existing = this.hosts.indexOf(host);
    if (existing >= 0) {
      this.hosts.splice(existing, 1);
    }
    this.hosts.push(host);
    const hadSession = this.state !== TtsState.Idle;
    this.host = host;
    if (hadSession) {
      hilog.info(DOMAIN, TAG, 'host rebind: stop previous session');
      this.stopSession('host-rebind');
    }
    // 旧阅读页仍在导航栈中：必须同步清空它的播放条，避免返回后显示“伪播放中”
    if (previous !== undefined && previous !== host) {
      previous.onSnapshot(idleSnapshot());
    }
    this.emit();
  }

  /** 宿主销毁：仅当自己是当前宿主时才停止会话，并由下层宿主恢复接管。 */
  detachHost(host: PlaybackHost): void {
    const existing = this.hosts.indexOf(host);
    if (existing >= 0) {
      this.hosts.splice(existing, 1);
    }
    if (this.host !== host) {
      return;
    }
    this.stopSession('host-detach');
    this.host = this.hosts.length > 0 ? this.hosts[this.hosts.length - 1] : undefined;
    if (this.host !== undefined) {
      this.emit();
    }
  }

  /** 只有当前栈顶宿主可以停止会话；隐藏的旧阅读页不得误停活跃朗读。 */
  stopFromHost(host: PlaybackHost | undefined, reason: string): void {
    if (host === undefined || this.host !== host) {
      return;
    }
    this.stopSession(reason);
  }

  isActive(): boolean {
    return this.state !== TtsState.Idle;
  }

  /** 从 startVerse（0 表示可见首节）开始朗读。 */
  start(startVerse: number): void {
    const host = this.host;
    if (host === undefined) {
      return;
    }
    if (this.state !== TtsState.Idle) {
      this.stopSession('restart');
    }
    const verses = host.centerVerses();
    if (verses.length === 0) {
      host.onToast('章节尚未加载');
      return;
    }
    const target = startVerse > 0 ? startVerse : host.visibleVerse();
    let index = 0;
    if (target > 0) {
      const found = verses.findIndex((item: Verse) => item.verse >= target);
      if (found >= 0) {
        index = found;
      }
    }
    this.verses = verses;
    this.index = index;
    this.bookId = verses[index].bookId;
    this.chapter = verses[index].chapter;
    this.errorText = '';
    this.sessionId += 1;
    this.seq = 0;
    this.state = TtsState.Starting;
    hilog.info(DOMAIN, TAG, 'start book=%{public}d chapter=%{public}d verse=%{public}d session=%{public}d',
      this.bookId, this.chapter, verses[index].verse, this.sessionId);
    this.emit();
    this.speakCurrent();
  }

  /** 播放条/顶栏统一开关动作；error 时等同重试。 */
  toggle(): void {
    if (this.state === TtsState.Error) {
      this.retry();
      return;
    }
    if (this.state === TtsState.Paused) {
      this.resume();
      return;
    }
    if (this.state === TtsState.Playing || this.state === TtsState.Starting) {
      this.pause();
      return;
    }
    this.start(0);
  }

  pause(): void {
    if (this.state !== TtsState.Playing && this.state !== TtsState.Starting) {
      return;
    }
    this.state = TtsState.Paused;
    this.service.stop();
    this.clearInflight();
    this.emit();
    if (this.pendingNext) {
      this.pendingPlay = false;
    }
    hilog.info(DOMAIN, TAG, 'pause at index=%{public}d', this.index);
  }

  resume(): void {
    if (this.state !== TtsState.Paused) {
      return;
    }
    if (this.pendingNext) {
      // 正在等下一章槽：恢复为“加载完成后继续播放”
      this.pendingPlay = true;
      this.state = TtsState.Playing;
      this.emit();
      return;
    }
    if (this.verses.length === 0) {
      this.start(0);
      return;
    }
    this.state = TtsState.Starting;
    this.emit();
    this.speakCurrent();
  }

  prevVerse(): void {
    if (this.state === TtsState.Idle || this.state === TtsState.Error) {
      return;
    }
    if (this.pendingNext) {
      this.toast('正在切换章节');
      return;
    }
    if (this.index <= 0) {
      this.toast('已是本章第一节');
      return;
    }
    this.index -= 1;
    this.afterManualMove();
  }

  nextVerse(): void {
    if (this.state === TtsState.Idle || this.state === TtsState.Error) {
      return;
    }
    if (this.pendingNext) {
      this.toast('正在切换章节');
      return;
    }
    if (this.index + 1 < this.verses.length) {
      this.index += 1;
      this.afterManualMove();
      return;
    }
    const host = this.host;
    if (host === undefined) {
      return;
    }
    const target = host.nextChapterTarget();
    if (target === undefined) {
      host.onToast('已读完最后一章');
      this.stopSession('book-end');
      return;
    }
    if (!this.autoNextEnabled()) {
      host.onToast('已是本章最后一节');
      return;
    }
    // 章末手动“下一节”时当前句可能仍在播：先停掉并作废在飞请求，避免跨章双声道叠播。
    // 先记录播放意图，避免 stop 引发的 onStop 把状态改成 paused 后误判。
    const keepPlaying = this.state !== TtsState.Paused;
    this.service.stop();
    this.clearInflight();
    this.requestAdvance(target, keepPlaying);
  }

  close(): void {
    this.stopSession('close');
  }

  /** 外部停止（切章/离开阅读页）：一律作废当前会话。 */
  stop(reason: string): void {
    this.stopSession(reason);
  }

  /** 宿主在 CENTER 槽数据就绪时回调，用于自动跨章续播。 */
  onChapterReady(bookId: number, chapter: number, verses: Verse[]): void {
    if (!this.pendingNext || verses.length === 0) {
      return;
    }
    const target = this.pendingTarget;
    if (target === undefined || target.bookId !== bookId || target.chapter !== chapter) {
      return;
    }
    this.pendingNext = false;
    this.pendingTarget = undefined;
    this.clearLoadTimer();
    this.verses = verses;
    this.index = 0;
    this.bookId = bookId;
    this.chapter = chapter;
    this.errorText = '';
    hilog.info(DOMAIN, TAG, 'chapter ready book=%{public}d chapter=%{public}d verses=%{public}d play=%{public}s',
      bookId, chapter, verses.length, this.pendingPlay ? 'yes' : 'no');
    if (!this.pendingPlay) {
      this.state = TtsState.Paused;
      this.emit();
      this.host?.onSpeakingVerse(bookId, chapter, verses[0].verse);
      return;
    }
    this.state = TtsState.Playing;
    this.speakCurrent();
  }

  // ---- TtsSink ----

  onStart(requestId: string): void {
    if (requestId !== this.inflightId) {
      hilog.warn(DOMAIN, TAG, 'drop late start id=%{public}s', requestId);
      return;
    }
    this.inflightStarted = true;
    // 只守卫「speak 后迟迟没有任何回调」；已开工的长句不得被看门狗打断
    this.clearWatchdog();
    if (this.state === TtsState.Starting) {
      this.state = TtsState.Playing;
      hilog.info(DOMAIN, TAG, 'playing verse=%{public}d', this.currentVerseNumber());
      this.emit();
    }
  }

  onComplete(requestId: string, completeType: number): void {
    // 实测每句回调两次：0=合成完成（音频还在播），1=播放完成；只把 1 当作“读完”
    if (completeType !== PLAYBACK_COMPLETE) {
      return;
    }
    if (requestId !== this.inflightId || !this.inflightStarted || this.isDebounced(requestId)) {
      hilog.warn(DOMAIN, TAG, 'drop complete id=%{public}s inflight=%{public}s', requestId, this.inflightId);
      return;
    }
    this.clearInflight();
    this.advance();
  }

  onStop(requestId: string): void {
    if (requestId !== this.inflightId || this.isDebounced(requestId)) {
      return;
    }
    this.clearInflight();
    // 引擎主动 stop（如音频焦点丢失）时不能停留在 playing 死态，回落到可继续的 paused
    if (this.state === TtsState.Starting || this.state === TtsState.Playing) {
      this.state = TtsState.Paused;
      hilog.info(DOMAIN, TAG, 'engine stopped -> paused at index=%{public}d', this.index);
      this.emit();
    }
  }

  onError(requestId: string, code: number, message: string): void {
    // 实测存在空 requestId 的全局错误；在飞请求存在时按当前请求失败处理
    if (requestId === '') {
      if (this.inflightId === '') {
        return;
      }
    } else if (requestId !== this.inflightId) {
      hilog.warn(DOMAIN, TAG, 'drop error id=%{public}s inflight=%{public}s', requestId, this.inflightId);
      return;
    }
    hilog.error(DOMAIN, TAG, 'onError code=%{public}d msg=%{public}s', code, message);
    this.fail(code);
  }

  // ---- 内部 ----

  private currentVerseNumber(): number {
    if (this.index < 0 || this.index >= this.verses.length) {
      return 0;
    }
    return this.verses[this.index].verse;
  }

  private speakCurrent(): void {
    const verse = this.verses[this.index];
    const host = this.host;
    if (verse === undefined || host === undefined) {
      this.fail(0);
      return;
    }
    const session = this.sessionId;
    this.seq += 1;
    const requestId = `bible-${session}-${this.seq}`;
    this.inflightId = requestId;
    this.inflightStarted = false;
    this.armWatchdog();
    this.emit();
    host.onSpeakingVerse(this.bookId, this.chapter, verse.verse);
    this.service.ensureReady().then((code: number) => {
      // 会话已失效或已被新请求替换：迟到回调不得重新拉起播放
      if (session !== this.sessionId || this.inflightId !== requestId) {
        return;
      }
      if (code !== TTS_CODE_OK) {
        this.fail(code);
        return;
      }
      const speakCode = this.service.speak(requestId, verse.text);
      if (speakCode !== TTS_CODE_OK) {
        this.fail(speakCode);
      }
    });
  }

  private advance(): void {
    if (this.index + 1 < this.verses.length) {
      this.index += 1;
      this.speakCurrent();
      return;
    }
    this.finishChapter();
  }

  private finishChapter(): void {
    const host = this.host;
    if (host === undefined) {
      this.stopSession('no-host');
      return;
    }
    const target = host.nextChapterTarget();
    if (target === undefined) {
      host.onToast('已读完最后一章');
      this.stopSession('book-end');
      return;
    }
    if (!this.autoNextEnabled()) {
      host.onToast('本章已读完');
      this.stopSession('chapter-end');
      return;
    }
    this.requestAdvance(target, true);
  }

  private requestAdvance(target: ChapterTarget, play: boolean): void {
    const host = this.host;
    if (host === undefined) {
      return;
    }
    this.pendingNext = true;
    this.pendingTarget = target;
    this.pendingPlay = play;
    this.clearLoadTimer();
    this.loadTimer = setTimeout(() => {
      this.loadTimer = -1;
      if (!this.pendingNext) {
        return;
      }
      hilog.warn(DOMAIN, TAG, 'next chapter load timeout');
      host.onToast('下一章加载失败');
      this.stopSession('load-timeout');
    }, CHAPTER_LOAD_TIMEOUT_MS);
    hilog.info(DOMAIN, TAG, 'request advance book=%{public}d chapter=%{public}d play=%{public}s',
      target.bookId, target.chapter, play ? 'yes' : 'no');
    host.onAutoAdvance(target.bookId, target.chapter);
  }

  private afterManualMove(): void {
    if (this.state === TtsState.Playing || this.state === TtsState.Starting) {
      this.service.stop();
      this.clearInflight();
      this.speakCurrent();
      return;
    }
    this.emit();
    const host = this.host;
    const verse = this.currentVerseNumber();
    if (host !== undefined && verse > 0) {
      host.onSpeakingVerse(this.bookId, this.chapter, verse);
    }
  }

  private retry(): void {
    if (this.verses.length === 0) {
      this.start(0);
      return;
    }
    this.errorText = '';
    this.state = TtsState.Starting;
    this.sessionId += 1;
    this.seq = 0;
    this.emit();
    this.speakCurrent();
  }

  private fail(code: number): void {
    // 看门狗/错误发生时引擎可能仍在合成或播报，先 stop 防止迟到音频与重试叠播；
    // 同时释放引擎，使 1002300007（服务被回收）等故障在用户重试时能重新 createEngine。
    this.service.release();
    this.clearInflight();
    this.clearLoadTimer();
    this.pendingNext = false;
    this.pendingTarget = undefined;
    this.errorText = TtsService.errorText(code);
    this.state = TtsState.Error;
    hilog.error(DOMAIN, TAG, 'fail code=%{public}d text=%{public}s', code, this.errorText);
    this.emit();
  }

  /** 会话作废 + 停止引擎 + 常亮回收；推一次性 stopped 快照后回落 idle。 */
  private stopSession(reason: string): void {
    this.invalidateSession();
    const wasActive = this.state !== TtsState.Idle;
    this.state = TtsState.Stopped;
    this.errorText = '';
    this.verses = [];
    this.index = 0;
    this.pendingPlay = false;
    if (wasActive) {
      this.emit();
    }
    this.state = TtsState.Idle;
    this.service.release();
    hilog.info(DOMAIN, TAG, 'stop reason=%{public}s session=%{public}d', reason, this.sessionId);
  }

  /** 会话失效：sessionId 递增 + 在飞请求作废，迟到回调一律被丢弃。 */
  private invalidateSession(): void {
    this.sessionId += 1;
    this.inflightId = '';
    this.inflightStarted = false;
    this.lastFinishedId = '';
    this.lastFinishedAt = 0;
    this.clearWatchdog();
    this.clearLoadTimer();
    this.pendingNext = false;
    this.pendingTarget = undefined;
    this.pendingPlay = false;
  }

  private clearInflight(): void {
    // 只对「同一个 requestId 的重复投递」去抖（实测每句 complete/stop 会重复投递）
    this.lastFinishedId = this.inflightId;
    this.lastFinishedAt = Date.now();
    this.inflightId = '';
    this.inflightStarted = false;
    this.clearWatchdog();
  }

  private isDebounced(requestId: string): boolean {
    return requestId === this.lastFinishedId && Date.now() - this.lastFinishedAt < DEBOUNCE_MS;
  }

  private armWatchdog(): void {
    this.clearWatchdog();
    this.watchdogTimer = setTimeout(() => {
      this.watchdogTimer = -1;
      if (this.inflightId === '') {
        return;
      }
      if (this.state === TtsState.Idle || this.state === TtsState.Paused) {
        return;
      }
      hilog.warn(DOMAIN, TAG, 'watchdog fired for %{public}s', this.inflightId);
      this.fail(0);
    }, WATCHDOG_MS);
  }

  private clearWatchdog(): void {
    if (this.watchdogTimer !== -1) {
      clearTimeout(this.watchdogTimer);
      this.watchdogTimer = -1;
    }
  }

  private clearLoadTimer(): void {
    if (this.loadTimer !== -1) {
      clearTimeout(this.loadTimer);
      this.loadTimer = -1;
    }
  }

  private autoNextEnabled(): boolean {
    const value = AppStorage.get<boolean>(SettingsStore.KEY_TTS_AUTO_NEXT);
    return value !== false;
  }

  private toast(message: string): void {
    const host = this.host;
    if (host !== undefined) {
      host.onToast(message);
    }
  }

  private snapshot(): PlaybackSnapshot {
    const verse = this.verses.length > 0 ? this.index + 1 : 0;
    const snapshot: PlaybackSnapshot = {
      state: this.state,
      bookId: this.bookId,
      chapter: this.chapter,
      verse: verse,
      index: this.index,
      total: this.verses.length,
      errorText: this.errorText,
      visible: this.state !== TtsState.Idle && this.state !== TtsState.Stopped
    };
    return snapshot;
  }

  private emit(): void {
    const host = this.host;
    if (host !== undefined) {
      host.onSnapshot(this.snapshot());
    }
  }
}
