import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'ProgressStore';
const STORE_NAME = 'bible_progress';
const KEY_BOOK = 'progress.lastBookId';
const KEY_CHAPTER = 'progress.lastChapter';
const KEY_VERSE = 'progress.lastVerse';

export interface ReadingPosition {
  bookId: number;
  chapter: number;
  verse: number;
}

export class ProgressStore {
  static async load(context: common.Context): Promise<ReadingPosition | undefined> {
    try {
      const store = await preferences.getPreferences(context, { name: STORE_NAME });
      const bookId = store.getSync(KEY_BOOK, 0) as number;
      const chapter = store.getSync(KEY_CHAPTER, 0) as number;
      const verse = store.getSync(KEY_VERSE, 0) as number;
      if (bookId < 1 || chapter < 1) {
        return undefined;
      }
      const position: ReadingPosition = { bookId: bookId, chapter: chapter, verse: verse };
      return position;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, TAG, 'load failed: %{public}s', err.message);
      return undefined;
    }
  }

  static async save(context: common.Context, position: ReadingPosition): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: STORE_NAME });
      store.putSync(KEY_BOOK, position.bookId);
      store.putSync(KEY_CHAPTER, position.chapter);
      store.putSync(KEY_VERSE, position.verse);
      store.flushSync();
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, TAG, 'save failed: %{public}s', err.message);
    }
  }
}
