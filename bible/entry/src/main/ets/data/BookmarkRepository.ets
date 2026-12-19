import { relationalStore } from '@kit.ArkData';
import { BookmarkGroup, BookmarkItem } from '../model/Bookmark';

export class BookmarkRepository {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  async list(): Promise<BookmarkItem[]> {
    const resultSet = await this.store.querySql(
      'SELECT bm.id, bm.book_id, bm.chapter, bm.verse, b.name, substr(v.text, 1, 30), length(v.text), ' +
      'bm.created_at, v.text, bm.group_id, g.name ' +
      'FROM bookmarks bm ' +
      'JOIN books b ON b.id = bm.book_id ' +
      'LEFT JOIN bookmark_groups g ON g.id = bm.group_id ' +
      'LEFT JOIN verses v ON v.book_id = bm.book_id AND v.chapter = bm.chapter AND v.verse = bm.verse ' +
      'ORDER BY bm.created_at DESC, bm.id DESC');
    const items: BookmarkItem[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const previewText = resultSet.isColumnNull(5) ? '' : resultSet.getString(5);
        const textLength = resultSet.isColumnNull(6) ? 0 : resultSet.getLong(6);
        const text = resultSet.isColumnNull(8) ? '' : resultSet.getString(8);
        const item: BookmarkItem = {
          id: resultSet.getLong(0),
          bookId: resultSet.getLong(1),
          chapter: resultSet.getLong(2),
          verse: resultSet.getLong(3),
          bookName: resultSet.getString(4),
          preview: textLength > 30 ? `${previewText}…` : previewText,
          text: text,
          hasMore: textLength > 30,
          createdAt: resultSet.getLong(7),
          groupId: resultSet.getLong(9),
          groupName: resultSet.isColumnNull(10) ? '' : resultSet.getString(10)
        };
        items.push(item);
      }
    } finally {
      resultSet.close();
    }
    return items;
  }

  async listGroups(): Promise<BookmarkGroup[]> {
    const resultSet = await this.store.querySql(
      'SELECT id, name, created_at FROM bookmark_groups ORDER BY created_at ASC, id ASC');
    const groups: BookmarkGroup[] = [];
    try {
      while (resultSet.goToNextRow()) {
        groups.push({
          id: resultSet.getLong(0),
          name: resultSet.getString(1),
          createdAt: resultSet.getLong(2)
        });
      }
    } finally {
      resultSet.close();
    }
    return groups;
  }

  async createGroup(name: string): Promise<number> {
    await this.store.executeSql(
      'INSERT INTO bookmark_groups (name, created_at) VALUES (?, ?)', [name, Date.now()]);
    const resultSet = await this.store.querySql('SELECT id FROM bookmark_groups WHERE name = ?', [name]);
    let id = 0;
    try {
      if (resultSet.goToFirstRow()) {
        id = resultSet.getLong(0);
      }
    } finally {
      resultSet.close();
    }
    return id;
  }

  async renameGroup(id: number, name: string): Promise<void> {
    await this.store.executeSql('UPDATE bookmark_groups SET name = ? WHERE id = ?', [name, id]);
  }

  /** 删除分组，组内书签回流到未分组。 */
  async deleteGroup(id: number): Promise<void> {
    await this.store.executeSql('UPDATE bookmarks SET group_id = 0 WHERE group_id = ?', [id]);
    await this.store.executeSql('DELETE FROM bookmark_groups WHERE id = ?', [id]);
  }

  async setBookmarkGroup(bookmarkId: number, groupId: number): Promise<void> {
    await this.store.executeSql('UPDATE bookmarks SET group_id = ? WHERE id = ?', [groupId, bookmarkId]);
  }

  async getVerseNumbers(bookId: number, chapter: number): Promise<number[]> {
    const resultSet = await this.store.querySql(
      'SELECT verse FROM bookmarks WHERE book_id = ? AND chapter = ? ORDER BY verse', [bookId, chapter]);
    const verses: number[] = [];
    try {
      while (resultSet.goToNextRow()) {
        verses.push(resultSet.getLong(0));
      }
    } finally {
      resultSet.close();
    }
    return verses;
  }

  async add(bookId: number, chapter: number, verse: number): Promise<void> {
    await this.store.executeSql(
      'INSERT OR IGNORE INTO bookmarks (book_id, chapter, verse, created_at) VALUES (?, ?, ?, ?)',
      [bookId, chapter, verse, Date.now()]);
  }

  async remove(bookId: number, chapter: number, verse: number): Promise<void> {
    await this.store.executeSql(
      'DELETE FROM bookmarks WHERE book_id = ? AND chapter = ? AND verse = ?', [bookId, chapter, verse]);
  }

  async removeById(id: number): Promise<void> {
    await this.store.executeSql('DELETE FROM bookmarks WHERE id = ?', [id]);
  }
}
