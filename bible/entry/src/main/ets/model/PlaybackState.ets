import { Verse } from './Verse';

/** 朗读状态机（stopped 为一次性事件态，推给 UI 后立即回落 idle）。 */
export enum TtsState {
  Idle = 'idle',
  Starting = 'starting',
  Playing = 'playing',
  Paused = 'paused',
  Error = 'error',
  Stopped = 'stopped'
}

/** 播放器推给 UI 的只读快照，UI 不自行推断状态。 */
export interface PlaybackSnapshot {
  state: TtsState;
  bookId: number;
  chapter: number;
  /** 当前朗读位置（章节内可读节序 1..total；跳过「并于上节」占位节后连续递增）。 */
  verse: number;
  /** 当前节在 verses 中的下标（0 基）。 */
  index: number;
  total: number;
  errorText: string;
  visible: boolean;
}

/** 跨章目标（播放器向宿主请求切章时使用）。 */
export interface ChapterTarget {
  bookId: number;
  chapter: number;
}

/**
 * 宿主（ReaderView）能力集合：播放器不直接操作 UI / Toast / 翻章。
 * 用类 + 函数属性承载，宿主挂载时逐项绑定实现。
 */
export class PlaybackHost {
  centerVerses: () => Verse[] = (): Verse[] => [];
  visibleVerse: () => number = (): number => 0;
  nextChapterTarget: () => ChapterTarget | undefined = (): ChapterTarget | undefined => undefined;
  onSpeakingVerse: (bookId: number, chapter: number, verse: number) => void = (): void => {
  };
  onSnapshot: (snapshot: PlaybackSnapshot) => void = (): void => {
  };
  onAutoAdvance: (bookId: number, chapter: number) => void = (): void => {
  };
  onToast: (message: string) => void = (): void => {
  };
}

export function idleSnapshot(): PlaybackSnapshot {
  const snapshot: PlaybackSnapshot = {
    state: TtsState.Idle,
    bookId: 0,
    chapter: 0,
    verse: 0,
    index: 0,
    total: 0,
    errorText: '',
    visible: false
  };
  return snapshot;
}
