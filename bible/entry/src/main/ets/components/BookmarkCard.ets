import { formatRelativeDate } from '../common/DateFormat';
import { Palette, Theme } from '../common/Theme';
import { BookmarkItem } from '../model/Bookmark';

@Component
export struct BookmarkCard {
  item: BookmarkItem = {
    id: 0,
    bookId: 0,
    chapter: 0,
    verse: 0,
    bookName: '',
    preview: '',
    text: '',
    hasMore: false,
    createdAt: 0
  };
  /** 首页使用紧凑样式（2 行预览 + 右侧箭头），书签页使用完整样式（3 行预览 + 删除）。 */
  compact: boolean = false;
  showDelete: boolean = false;
  onOpen: (item: BookmarkItem) => void = (item: BookmarkItem) => {
  };
  onDelete: (item: BookmarkItem) => void = (item: BookmarkItem) => {
  };

  @State expanded: boolean = false;
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  private toggleExpanded(): void {
    animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
      this.expanded = !this.expanded;
    });
  }

  build() {
    Row({ space: 10 }) {
      Column({ space: this.compact ? 5 : 8 }) {
        this.ReferenceRow()
        this.VerseText()
        this.ExpandToggle()
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.compact) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([this.palette().tertiaryText])
      }
    }
    .width('100%')
    .padding({
      left: Theme.CARD_PADDING,
      right: Theme.CARD_PADDING,
      top: this.compact ? 12 : 16,
      bottom: this.compact ? 12 : 16
    })
    .borderRadius(this.compact ? 14 : 16)
    .backgroundColor(this.palette().surface)
    .shadow(this.palette().cardShadow)
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
    .accessibilityGroup(true)
    .accessibilityText(`书签 ${this.item.bookName} ${this.item.chapter}:${this.item.verse}`)
    .onClick(() => {
      this.onOpen(this.item);
    })
  }

  @Builder
  ReferenceRow() {
    Row({ space: 6 }) {
      Text(`${this.item.bookName} ${this.item.chapter}:${this.item.verse}`)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accent)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.item.createdAt > 0) {
        Text(formatRelativeDate(this.item.createdAt))
          .fontSize(11)
          .fontColor(this.palette().tertiaryText)
          .maxLines(1)
      }
      if (this.showDelete) {
        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(16)
            .fontColor([this.palette().tertiaryText])
        }
        .width(24)
        .height(24)
        .justifyContent(FlexAlign.Center)
        .margin({ right: -4 })
        .accessibilityText('删除书签')
        .onClick(() => {
          this.onDelete(this.item);
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  VerseText() {
    Text(this.expanded ? this.item.text : this.item.preview)
      .fontSize(this.compact ? 14 : 15)
      .lineHeight(this.compact ? 21 : 23)
      .fontColor(this.palette().text)
      .maxLines(this.expanded ? 1000 : (this.compact ? 2 : 3))
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .width('100%')
  }

  /** 仅当预览被 30 字上限截断时提供展开；展开后显示完整经文并自然撑高卡片。 */
  @Builder
  ExpandToggle() {
    if (this.item.hasMore) {
      Row({ space: 3 }) {
        Text(this.expanded ? '收起' : '展开')
          .fontSize(12)
          .fontColor(this.palette().accent)
        SymbolGlyph(this.expanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .fontSize(9)
          .fontColor([this.palette().accent])
      }
      .height(24)
      .padding({ left: 8, right: 8 })
      .borderRadius(12)
      .backgroundColor(Theme.UNSELECTED_BG)
      .alignSelf(ItemAlign.Start)
      .id(`bookmarkExpand-${this.item.id}`)
      .accessibilityGroup(true)
      .accessibilityText(this.expanded ? '收起经文' : '展开完整经文')
      .onClick(() => {
        this.toggleExpanded();
      })
    }
  }
}
