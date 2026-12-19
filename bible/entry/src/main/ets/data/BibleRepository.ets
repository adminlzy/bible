import { relationalStore } from '@kit.ArkData';
import { Book } from '../model/Book';
import { SearchResult } from '../model/SearchResult';
import { MERGED_PLACEHOLDER_TEXT, Verse } from '../model/Verse';

export class BibleRepository {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  async getBooks(): Promise<Book[]> {
    const resultSet = await this.store.querySql(
      'SELECT id, name, short_name, testament, sort_order, chapter_count FROM books ORDER BY sort_order');
    const books: Book[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const book: Book = {
          id: resultSet.getLong(0),
          name: resultSet.getString(1),
          shortName: resultSet.getString(2),
          testament: resultSet.getLong(3),
          sortOrder: resultSet.getLong(4),
          chapterCount: resultSet.getLong(5)
        };
        books.push(book);
      }
    } finally {
      resultSet.close();
    }
    return books;
  }

  async getBook(bookId: number): Promise<Book | undefined> {
    const resultSet = await this.store.querySql(
      'SELECT id, name, short_name, testament, sort_order, chapter_count FROM books WHERE id = ?', [bookId]);
    try {
      if (!resultSet.goToFirstRow()) {
        return undefined;
      }
      const book: Book = {
        id: resultSet.getLong(0),
        name: resultSet.getString(1),
        shortName: resultSet.getString(2),
        testament: resultSet.getLong(3),
        sortOrder: resultSet.getLong(4),
        chapterCount: resultSet.getLong(5)
      };
      return book;
    } finally {
      resultSet.close();
    }
  }

  async getLastChapter(bookId: number): Promise<number> {
    const resultSet = await this.store.querySql(
      'SELECT last_chapter FROM progress WHERE book_id = ?', [bookId]);
    try {
      if (!resultSet.goToFirstRow()) {
        return 0;
      }
      return resultSet.getLong(0);
    } finally {
      resultSet.close();
    }
  }

  async saveBookProgress(bookId: number, chapter: number): Promise<void> {
    await this.store.executeSql(
      'INSERT OR REPLACE INTO progress (book_id, last_chapter, updated_at) VALUES (?, ?, ?)',
      [bookId, chapter, Date.now()]);
  }

  async search(term: string, limit: number): Promise<SearchResult[]> {
    const pattern = `%${this.escapeLike(term)}%`;
    const resultSet = await this.store.querySql(
      'SELECT v.book_id, v.chapter, v.verse, v.text, b.name FROM verses v ' +
      'JOIN books b ON b.id = v.book_id ' +
      `WHERE v.text LIKE ? ESCAPE '\\' AND v.text <> ? ORDER BY v.book_id, v.chapter, v.verse LIMIT ?`,
      [pattern, MERGED_PLACEHOLDER_TEXT, limit]);
    const results: SearchResult[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const item: SearchResult = {
          bookId: resultSet.getLong(0),
          chapter: resultSet.getLong(1),
          verse: resultSet.getLong(2),
          text: resultSet.getString(3),
          bookName: resultSet.getString(4)
        };
        results.push(item);
      }
    } finally {
      resultSet.close();
    }
    return results;
  }

  private escapeLike(term: string): string {
    return term.replace(/\\/g, '\\\\').replace(/%/g, '\\%').replace(/_/g, '\\_');
  }

  async getChapter(bookId: number, chapter: number): Promise<Verse[]> {
    const resultSet = await this.store.querySql(
      'SELECT book_id, chapter, verse, text, pinyin FROM verses WHERE book_id = ? AND chapter = ? ORDER BY verse',
      [bookId, chapter]);
    const verses: Verse[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const verse: Verse = {
          bookId: resultSet.getLong(0),
          chapter: resultSet.getLong(1),
          verse: resultSet.getLong(2),
          text: resultSet.getString(3),
          pinyin: resultSet.getString(4)
        };
        verses.push(verse);
      }
    } finally {
      resultSet.close();
    }
    return verses;
  }
}
