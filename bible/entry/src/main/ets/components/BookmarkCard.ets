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
    createdAt: 0,
    groupId: 0,
    groupName: ''
  };
  /** 首页使用紧凑样式（2 行预览 + 右侧箭头），书签页使用完整样式（3 行预览 + 删除）。 */
  compact: boolean = false;
  showDelete: boolean = false;
  /** 书签页显示分组标签并支持点击调整分组；首页仅在有分组时静态展示标签。 */
  showGroup: boolean = false;
  onOpen: (item: BookmarkItem) => void = (item: BookmarkItem) => {
  };
  onDelete: (item: BookmarkItem) => void = (item: BookmarkItem) => {
  };
  onChangeGroup: (item: BookmarkItem) => void = (item: BookmarkItem) => {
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
        this.GroupTag()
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
    .borderRadius(this.compact ? 16 : Theme.RADIUS_CARD)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow(this.palette().cardShadow)
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
  }

  @Builder
  ReferenceRow() {
    Row({ space: 8 }) {
      Row({ space: 8 }) {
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
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
      .accessibilityGroup(true)
      .accessibilityText(`书签 ${this.item.bookName} ${this.item.chapter}:${this.item.verse}，点击打开`)
      .onClick(() => {
        this.onOpen(this.item);
      })
      if (this.showDelete) {
        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(18)
            .fontColor([this.palette().tertiaryText])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .justifyContent(FlexAlign.Center)
        .margin({ right: -10 })
        .stateStyles({
          pressed: {
            .backgroundColor(this.palette().pressed)
          }
        })
        .accessibilityGroup(true)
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
  GroupTag() {
    if (this.showGroup) {
      Row({ space: 4 }) {
        Text(this.item.groupName === '' ? '未分组' : this.item.groupName)
          .fontSize(13)
          .fontColor(this.item.groupName === '' ? this.palette().tertiaryText : this.palette().accent)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(10)
          .fontColor([this.item.groupName === '' ? this.palette().tertiaryText : this.palette().accent])
      }
      .height(38)
      .padding({ left: 14, right: 12 })
      .borderRadius(19)
      .backgroundColor(this.item.groupName === '' ? this.palette().field : this.palette().accentSoft)
      .stateStyles({
        pressed: {
          .backgroundColor(this.palette().pressed)
        }
      })
      .alignSelf(ItemAlign.Start)
      .id(`bookmarkGroup-${this.item.id}`)
      .accessibilityGroup(true)
      .accessibilityText(`分组：${this.item.groupName === '' ? '未分组' : this.item.groupName}，点击修改`)
      .onClick(() => {
        this.onChangeGroup(this.item);
      })
    } else if (this.item.groupName !== '') {
      Text(this.item.groupName)
        .fontSize(12)
        .fontColor(this.palette().accent)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .height(30)
        .padding({ left: 12, right: 12 })
        .borderRadius(14)
        .backgroundColor(this.palette().accentSoft)
        .alignSelf(ItemAlign.Start)
    }
  }

  @Builder
  VerseText() {
    Text(this.expanded ? this.item.text : this.item.preview)
      .fontSize(this.compact ? 14 : 15)
      .lineHeight(this.compact ? 22 : 24)
      .fontColor(this.palette().text)
      .maxLines(this.expanded ? 1000 : (this.compact ? 2 : 3))
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .width('100%')
      .onClick(() => {
        this.onOpen(this.item);
      })
  }

  /** 仅当预览被 30 字上限截断时提供展开；展开后显示完整经文并自然撑高卡片。 */
  @Builder
  ExpandToggle() {
    if (this.item.hasMore) {
      Row({ space: 4 }) {
        Text(this.expanded ? '收起' : '展开')
          .fontSize(13)
          .fontColor(this.palette().accent)
        SymbolGlyph(this.expanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .fontSize(10)
          .fontColor([this.palette().accent])
      }
      .height(38)
      .padding({ left: 16, right: 14 })
      .borderRadius(19)
      .stateStyles({
        pressed: {
          .backgroundColor(this.palette().pressed)
        }
      })
      .backgroundColor(this.palette().accentSoft)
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
