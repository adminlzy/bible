import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'SettingsStore';
const STORE_NAME = 'bible_settings';

const DEFAULT_FONT_SIZE = 17;
const DEFAULT_LINE_HEIGHT = 1.5;
const DEFAULT_THEME = 'system';
const DEFAULT_IMMERSIVE = false;
const DEFAULT_PINYIN = false;
const DEFAULT_BOOKS_GRID = false;
const DEFAULT_BOOKS_PINYIN = false;
const DEFAULT_BOOKMARKS_SORT = 'desc';
const DEFAULT_TTS_AUTO_NEXT = true;
const MIN_FONT_SIZE = 12;
const MAX_FONT_SIZE = 32;
const LINE_HEIGHTS: number[] = [1.2, 1.5, 1.8];
const THEMES: string[] = ['light', 'sepia', 'dark', 'system'];

export class SettingsStore {
  static readonly KEY_FONT_SIZE: string = 'settings.fontSize';
  static readonly KEY_LINE_HEIGHT: string = 'settings.lineHeight';
  static readonly KEY_THEME: string = 'settings.theme';
  static readonly KEY_IMMERSIVE: string = 'settings.immersive';
  static readonly KEY_PINYIN: string = 'settings.pinyin';
  static readonly KEY_BOOKS_GRID: string = 'books.grid';
  static readonly KEY_BOOKS_PINYIN: string = 'books.pinyin';
  static readonly KEY_BOOKMARKS_SORT: string = 'bookmarks.sort';
  static readonly KEY_TTS_AUTO_NEXT: string = 'settings.tts.autoNext';

  static ensureDefaults(): void {
    AppStorage.setOrCreate(SettingsStore.KEY_FONT_SIZE, DEFAULT_FONT_SIZE);
    AppStorage.setOrCreate(SettingsStore.KEY_LINE_HEIGHT, DEFAULT_LINE_HEIGHT);
    AppStorage.setOrCreate(SettingsStore.KEY_THEME, DEFAULT_THEME);
    AppStorage.setOrCreate(SettingsStore.KEY_IMMERSIVE, DEFAULT_IMMERSIVE);
    AppStorage.setOrCreate(SettingsStore.KEY_PINYIN, DEFAULT_PINYIN);
    AppStorage.setOrCreate(SettingsStore.KEY_BOOKS_GRID, DEFAULT_BOOKS_GRID);
    AppStorage.setOrCreate(SettingsStore.KEY_BOOKS_PINYIN, DEFAULT_BOOKS_PINYIN);
    AppStorage.setOrCreate(SettingsStore.KEY_BOOKMARKS_SORT, DEFAULT_BOOKMARKS_SORT);
    AppStorage.setOrCreate(SettingsStore.KEY_TTS_AUTO_NEXT, DEFAULT_TTS_AUTO_NEXT);
  }

  static async init(context: common.Context): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: STORE_NAME });
      const fontSize = store.getSync(SettingsStore.KEY_FONT_SIZE, DEFAULT_FONT_SIZE) as number;
      const lineHeight = store.getSync(SettingsStore.KEY_LINE_HEIGHT, DEFAULT_LINE_HEIGHT) as number;
      const theme = store.getSync(SettingsStore.KEY_THEME, DEFAULT_THEME) as string;
      const immersive = store.getSync(SettingsStore.KEY_IMMERSIVE, DEFAULT_IMMERSIVE) as boolean;
      const pinyinOn = store.getSync(SettingsStore.KEY_PINYIN, DEFAULT_PINYIN) as boolean;
      const booksGrid = store.getSync(SettingsStore.KEY_BOOKS_GRID, DEFAULT_BOOKS_GRID) as boolean;
      const booksPinyin = store.getSync(SettingsStore.KEY_BOOKS_PINYIN, DEFAULT_BOOKS_PINYIN) as boolean;
      const bookmarksSort = store.getSync(SettingsStore.KEY_BOOKMARKS_SORT, DEFAULT_BOOKMARKS_SORT) as string;
      const ttsAutoNext = store.getSync(SettingsStore.KEY_TTS_AUTO_NEXT, DEFAULT_TTS_AUTO_NEXT) as boolean;
      AppStorage.setOrCreate(SettingsStore.KEY_FONT_SIZE, SettingsStore.normalizeFontSize(fontSize));
      AppStorage.setOrCreate(SettingsStore.KEY_LINE_HEIGHT, SettingsStore.normalizeLineHeight(lineHeight));
      AppStorage.setOrCreate(SettingsStore.KEY_THEME, SettingsStore.normalizeTheme(theme));
      AppStorage.setOrCreate(SettingsStore.KEY_IMMERSIVE, immersive === true);
      AppStorage.setOrCreate(SettingsStore.KEY_PINYIN, pinyinOn === true);
      AppStorage.setOrCreate(SettingsStore.KEY_BOOKS_GRID, booksGrid === true);
      AppStorage.setOrCreate(SettingsStore.KEY_BOOKS_PINYIN, booksPinyin === true);
      AppStorage.setOrCreate(SettingsStore.KEY_BOOKMARKS_SORT,
        SettingsStore.normalizeBookmarksSort(bookmarksSort));
      AppStorage.setOrCreate(SettingsStore.KEY_TTS_AUTO_NEXT, ttsAutoNext !== false);
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, TAG, 'init failed: %{public}s', err.message);
    }
  }

  static async save(context: common.Context, key: string, value: preferences.ValueType): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: STORE_NAME });
      store.putSync(key, value);
      await store.flush();
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, TAG, 'save failed: %{public}s', err.message);
    }
  }

  private static normalizeFontSize(value: number): number {
    if (value < MIN_FONT_SIZE || value > MAX_FONT_SIZE) {
      return DEFAULT_FONT_SIZE;
    }
    return Math.round(value);
  }

  private static normalizeLineHeight(value: number): number {
    if (LINE_HEIGHTS.indexOf(value) < 0) {
      return DEFAULT_LINE_HEIGHT;
    }
    return value;
  }

  private static normalizeTheme(value: string): string {
    if (THEMES.indexOf(value) < 0) {
      return DEFAULT_THEME;
    }
    return value;
  }

  private static normalizeBookmarksSort(value: string): string {
    return value === 'asc' ? 'asc' : DEFAULT_BOOKMARKS_SORT;
  }
}
