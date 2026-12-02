export interface BookmarkItem {
  id: number;
  bookId: number;
  chapter: number;
  verse: number;
  bookName: string;
  preview: string;
  /** 完整经文，展开卡片时显示。 */
  text: string;
  /** 经文长度超过预览上限，可展开查看全文。 */
  hasMore: boolean;
  /** 添加时间（毫秒时间戳），用于列表展示相对日期。 */
  createdAt: number;
}
