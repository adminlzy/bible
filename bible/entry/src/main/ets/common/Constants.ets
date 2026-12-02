export class Constants {
  static readonly DB_NAME: string = 'bible.db';
  static readonly DB_SCHEMA_VERSION: string = '2';
  static readonly EXPECTED_BOOK_COUNT: number = 66;
  static readonly EXPECTED_CHAPTER_COUNT: number = 1189;
  static readonly EXPECTED_VERSE_COUNT: number = 31100;

  static readonly ROUTE_READER: string = 'Reader';
  static readonly ROUTE_BOOKS: string = 'Books';
  static readonly ROUTE_CHAPTERS: string = 'Chapters';
  static readonly ROUTE_BOOKMARKS: string = 'Bookmarks';
  static readonly ROUTE_SETTINGS: string = 'Settings';
  static readonly ROUTE_SEARCH: string = 'Search';
}
