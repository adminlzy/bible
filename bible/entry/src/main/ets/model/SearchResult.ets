export interface SearchResult {
  bookId: number;
  chapter: number;
  verse: number;
  bookName: string;
  text: string;
}

export interface CitationMatch {
  bookId: number;
  chapter: number;
  verse: number;
  label: string;
}

export interface SnippetParts {
  before: string;
  match: string;
  after: string;
}
