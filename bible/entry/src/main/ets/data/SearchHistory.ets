import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'SearchHistory';
const STORE_NAME = 'bible_search_history';
const MAX_COUNT = 8;
const KEY_COUNT = 'recent.count';

/**
 * 最近搜索：按 "recent.count" + "recent.0".."recent.7" 键值对持久化，
 * 避免 JSON 字符串解析在不同版本 preferences 下的兼容问题。
 */
export class SearchHistory {
  private static keyOf(index: number): string {
    return `recent.${index}`;
  }

  static async load(context: common.Context): Promise<string[]> {
    try {
      const store = await preferences.getPreferences(context, { name: STORE_NAME });
      return await SearchHistory.readTerms(store);
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, TAG, 'load failed: %{public}s', err.message);
      return [];
    }
  }

  /** 去重后置顶、截断为最多 8 条，返回最新列表。 */
  static async add(context: common.Context, term: string): Promise<string[]> {
    const normalized = term.trim();
    if (normalized === '') {
      return SearchHistory.load(context);
    }
    try {
      const store = await preferences.getPreferences(context, { name: STORE_NAME });
      const existing = await SearchHistory.readTerms(store);
      const merged: string[] = [normalized];
      for (let i = 0; i < existing.length; i++) {
        const value = existing[i];
        if (value !== normalized && merged.length < MAX_COUNT) {
          merged.push(value);
        }
      }
      for (let i = 0; i < MAX_COUNT; i++) {
        store.putSync(SearchHistory.keyOf(i), i < merged.length ? merged[i] : '');
      }
      store.putSync(KEY_COUNT, merged.length);
      await store.flush();
      return merged;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, TAG, 'add failed: %{public}s', err.message);
      return SearchHistory.load(context);
    }
  }

  static async clear(context: common.Context): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: STORE_NAME });
      store.putSync(KEY_COUNT, 0);
      await store.flush();
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, TAG, 'clear failed: %{public}s', err.message);
    }
  }

  private static async readTerms(store: preferences.Preferences): Promise<string[]> {
    const count = store.getSync(KEY_COUNT, 0) as number;
    const total = count < 0 ? 0 : (count > MAX_COUNT ? MAX_COUNT : count);
    const terms: string[] = [];
    for (let i = 0; i < total; i++) {
      const value = store.getSync(SearchHistory.keyOf(i), '') as string;
      if (value !== '') {
        terms.push(value);
      }
    }
    return terms;
  }
}
