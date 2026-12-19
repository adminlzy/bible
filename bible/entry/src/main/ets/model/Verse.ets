/** 经典和合本中与上一节合排的节位在源数据里用此占位文本表示，不是经文。 */
export const MERGED_PLACEHOLDER_TEXT: string = '并于上节';

export function isMergedPlaceholder(text: string): boolean {
  return text.trim() === MERGED_PLACEHOLDER_TEXT;
}

export interface Verse {
  bookId: number;
  chapter: number;
  verse: number;
  text: string;
  pinyin?: string;
}

/** 过滤「并于上节」占位节后的可显示/可朗读经文列表。 */
export function visibleVerses(verses: Verse[]): Verse[] {
  return verses.filter((item: Verse) => !isMergedPlaceholder(item.text));
}

/** 把占位节的节号回退到上一可读节；非占位节原样返回。 */
export function resolveVerseNumber(verses: Verse[], target: number): number {
  if (target <= 0 || verses.length === 0) {
    return target;
  }
  let lastVisible = 0;
  for (const item of verses) {
    if (item.verse === target) {
      return isMergedPlaceholder(item.text) && lastVisible > 0 ? lastVisible : target;
    }
    if (!isMergedPlaceholder(item.text)) {
      lastVisible = item.verse;
    }
  }
  return target;
}
