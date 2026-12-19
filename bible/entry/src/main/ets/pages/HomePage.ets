import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';
import { LoadStatus } from '../common/LoadStatus';
import { Palette, Theme } from '../common/Theme';
import { BookmarkCard } from '../components/BookmarkCard';
import { BibleRepository } from '../data/BibleRepository';
import { BookmarkRepository } from '../data/BookmarkRepository';
import { ensureDatabase } from '../data/Database';
import { ProgressStore, ReadingPosition } from '../data/ProgressStore';
import { Book } from '../model/Book';
import { BookmarkItem } from '../model/Bookmark';
import { ReaderParams } from '../model/RouteParams';

const DOMAIN = 0x0000;
// FR-7：内容最大宽度，平板/横屏下居中，背景仍全宽
const CONTENT_MAX_WIDTH = 720;
const CONTENT_WIDE_WIDTH = 1040;
const RECENT_BOOKMARK_LIMIT = 5;
const DEFAULT_BOOK_ID = 1;

@Component
export struct HomePage {
  pathStack: NavPathStack = new NavPathStack();

  @State status: LoadStatus = LoadStatus.Loading;
  @State errorMsg: string = '';
  @State hasProgress: boolean = false;
  @State resumeBookId: number = DEFAULT_BOOK_ID;
  @State resumeBookName: string = '';
  @State resumeChapter: number = 1;
  @State resumeVerse: number = 0;
  @State bookmarks: BookmarkItem[] = [];
  @State totalBookmarks: number = 0;
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;
  @StorageLink('home.refresh') @Watch('onExternalChange') homeRefresh: number = 0;
  @StorageLink('bookmarks.changed') @Watch('onExternalChange') bookmarksChanged: number = 0;
  @State wideMode: boolean = false;

  private repo: BibleRepository | undefined = undefined;
  private bookmarkRepo: BookmarkRepository | undefined = undefined;
  private refreshing: boolean = false;

  aboutToAppear(): void {
    this.load();
  }

  async load(): Promise<void> {
    this.status = LoadStatus.Loading;
    this.errorMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const store = await ensureDatabase(context);
      this.repo = new BibleRepository(store);
      this.bookmarkRepo = new BookmarkRepository(store);
      await this.loadResume(context);
      await this.loadBookmarks();
      this.status = LoadStatus.Ready;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'HomePage', 'load failed: %{public}s', err.message);
      this.errorMsg = err.message;
      this.status = LoadStatus.Error;
    }
  }

  /** 读取全局进度；无进度时回落到创世记开头，保证首页始终有入口。 */
  private async loadResume(context: common.UIAbilityContext): Promise<void> {
    const repo = this.repo;
    if (repo === undefined) {
      return;
    }
    const position: ReadingPosition | undefined = await ProgressStore.load(context);
    if (position !== undefined) {
      const book = await repo.getBook(position.bookId);
      if (book !== undefined && position.chapter >= 1 && position.chapter <= book.chapterCount) {
        this.hasProgress = true;
        this.resumeBookId = book.id;
        this.resumeBookName = book.name;
        this.resumeChapter = position.chapter;
        this.resumeVerse = position.verse;
        return;
      }
    }
    const genesis = await repo.getBook(DEFAULT_BOOK_ID);
    this.hasProgress = false;
    this.resumeBookId = DEFAULT_BOOK_ID;
    this.resumeBookName = genesis === undefined ? '创世记' : genesis.name;
    this.resumeChapter = 1;
    this.resumeVerse = 0;
  }

  private async loadBookmarks(): Promise<void> {
    const repo = this.bookmarkRepo;
    if (repo === undefined) {
      return;
    }
    const all = await repo.list();
    this.totalBookmarks = all.length;
    this.bookmarks = all.slice(0, RECENT_BOOKMARK_LIMIT);
  }

  /** 阅读页退出 / 书签变化后静默刷新，不打断首页展示。 */
  private async refreshData(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.loadResume(context);
      await this.loadBookmarks();
    } catch (e) {
      const err = e as Error;
      hilog.warn(DOMAIN, 'HomePage', 'refresh failed: %{public}s', err.message);
    } finally {
      this.refreshing = false;
    }
  }

  onExternalChange(): void {
    if (this.status !== LoadStatus.Ready) {
      return;
    }
    this.refreshData();
  }

  openResume(): void {
    const params: ReaderParams = {
      bookId: this.resumeBookId,
      chapter: this.resumeChapter,
      verse: this.resumeVerse > 0 ? this.resumeVerse : 1
    };
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  openCatalog(): void {
    this.pathStack.pushPathByName(Constants.ROUTE_BOOKS, null);
  }

  openAllBookmarks(): void {
    this.pathStack.pushPathByName(Constants.ROUTE_BOOKMARKS, null);
  }

  openBookmark(item: BookmarkItem): void {
    const params: ReaderParams = { bookId: item.bookId, chapter: item.chapter, verse: item.verse };
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  build() {
    Column() {
      if (this.status === LoadStatus.Loading) {
        this.LoadingView()
      } else if (this.status === LoadStatus.Error) {
        this.ErrorView()
      } else {
        this.HomeContent()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().background)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const width = parseFloat(String(newValue.width));
      this.wideMode = width >= 840;
    })
  }

  @Builder
  HomeContent() {
    Scroll() {
      Column({ space: 18 }) {
        this.Header()
        if (this.wideMode) {
          Row({ space: 24 }) {
            Column({ space: 16 }) {
              this.ResumeCard()
              this.SearchEntry()
              this.CatalogCard()
            }
            .layoutWeight(3)

            Column({ space: 12 }) {
              this.BookmarksSection()
            }
            .layoutWeight(2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        } else {
          Column({ space: 16 }) {
            this.ResumeCard()
            this.SearchEntry()
            this.CatalogCard()
            this.BookmarksSection()
          }
          .width('100%')
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: this.wideMode ? CONTENT_WIDE_WIDTH : CONTENT_MAX_WIDTH })
      .alignSelf(ItemAlign.Center)
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 20, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Fade)
  }

  @Builder
  Header() {
    Row({ space: 12 }) {
      Row() {
        Text('经')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().heroText)
      }
      .width(44)
      .height(44)
      .borderRadius(14)
      .justifyContent(FlexAlign.Center)
      .linearGradient({
        angle: 135,
        colors: [[this.palette().heroStart, 0.0], [this.palette().heroEnd, 1.0]]
      })
      .shadow(this.palette().heroShadow)

      Column({ space: 3 }) {
        Text('圣经')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().text)
          .letterSpacing(1)
        Text(`和合本 · ${Constants.EXPECTED_BOOK_COUNT} 卷 · ${Constants.EXPECTED_CHAPTER_COUNT} 章`)
          .fontSize(12)
          .fontColor(this.palette().tertiaryText)
          .letterSpacing(0.5)
      }
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: 4, bottom: 2 })
  }

  @Builder
  ResumeCard() {
    Row({ space: 14 }) {
      Column({ space: 6 }) {
        Text(this.hasProgress ? '继续阅读' : '开始阅读')
          .fontSize(12)
          .fontColor(this.palette().heroMuted)
          .letterSpacing(1)
        Text(`${this.resumeBookName} 第 ${this.resumeChapter} 章`)
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().heroText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.resumeSubtitle())
          .fontSize(13)
          .fontColor(this.palette().heroMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row() {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(22)
          .fontColor([this.palette().heroText])
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().heroButtonBg)
      .border({ width: 1, color: this.palette().heroButtonBg })
    }
    .width('100%')
    .padding(20)
    .borderRadius(22)
    .linearGradient({
      angle: 135,
      colors: [[this.palette().heroStart, 0.0], [this.palette().heroEnd, 1.0]]
    })
    .shadow(this.palette().heroShadow)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .id('homeResumeCard')
    .accessibilityGroup(true)
    .accessibilityText(`${this.hasProgress ? '继续阅读' : '开始阅读'} ${this.resumeBookName} 第 ${this.resumeChapter} 章`)
    .onClick(() => {
      this.openResume();
    })
  }

  private resumeSubtitle(): string {
    if (!this.hasProgress) {
      return '从创世记开始';
    }
    return this.resumeVerse > 0 ? `读至第 ${this.resumeVerse} 节` : '上次阅读位置';
  }

  @Builder
  SearchEntry() {
    Row({ space: 10 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(17)
          .fontColor([this.palette().accent])
      }
      .width(32)
      .height(32)
      .borderRadius(10)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().accentSoft)

      Text('搜索经文或书卷')
        .fontSize(14)
        .fontColor(this.palette().tertiaryText)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.wideMode) {
        Text('书卷 · 经文 · 约3:16')
          .fontSize(11)
          .fontColor(this.palette().tertiaryText)
          .maxLines(1)
      }
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: Theme.CARD_PADDING })
    .borderRadius(16)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow(this.palette().cardShadow)
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
    .id('homeSearchEntry')
    .accessibilityGroup(true)
    .accessibilityText('搜索经文或书卷')
    .onClick(() => {
      this.pathStack.pushPathByName(Constants.ROUTE_SEARCH, null);
    })
  }

  @Builder
  CatalogCard() {
    Row({ space: 14 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.list_bullet'))
          .fontSize(20)
          .fontColor([this.palette().accent])
      }
      .width(42)
      .height(42)
      .borderRadius(13)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().accentSoft)

      Column({ space: 3 }) {
        Text('圣经目录')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().text)
        Text('旧约 39 卷 · 新约 27 卷')
          .fontSize(12)
          .fontColor(this.palette().tertiaryText)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([this.palette().tertiaryText])
    }
    .width('100%')
    .padding({ left: Theme.CARD_PADDING, right: Theme.CARD_PADDING, top: 16, bottom: 16 })
    .borderRadius(Theme.RADIUS_CARD)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow(this.palette().cardShadow)
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
    .id('homeCatalogBtn')
    .accessibilityGroup(true)
    .accessibilityText('圣经目录，旧约 39 卷，新约 27 卷')
    .onClick(() => {
      this.openCatalog();
    })
  }

  @Builder
  BookmarksSection() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Row()
          .width(4)
          .height(18)
          .borderRadius(2)
          .backgroundColor(this.palette().accent)
        Text('书签')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().text)
        if (this.totalBookmarks > 0) {
          Text(`${this.totalBookmarks}`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accent)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(9)
            .backgroundColor(this.palette().accentSoft)
        }
        Blank()
        if (this.totalBookmarks > 0) {
          Row({ space: 2 }) {
            Text('全部')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accent)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(11)
              .fontColor([this.palette().accent])
          }
          .height(30)
          .padding({ left: 10, right: 6 })
          .borderRadius(15)
          .backgroundColor(this.palette().accentSoft)
          .id('homeBookmarksAll')
          .accessibilityGroup(true)
          .accessibilityText('查看全部书签')
          .onClick(() => {
            this.openAllBookmarks();
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.bookmarks.length === 0) {
        this.BookmarksEmpty()
      } else {
        Column({ space: 10 }) {
          ForEach(this.bookmarks, (item: BookmarkItem) => {
            BookmarkCard({
              item: item,
              compact: true,
              onOpen: (target: BookmarkItem) => {
                this.openBookmark(target);
              }
            })
          }, (item: BookmarkItem) => `${item.id}-${item.groupId}-${item.groupName}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ top: 4 })
  }

  @Builder
  BookmarksEmpty() {
    Column({ space: 6 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.bookmark'))
          .fontSize(26)
          .fontColor([this.palette().accent])
      }
      .width(56)
      .height(56)
      .borderRadius(28)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().accentSoft)
      .margin({ bottom: 4 })
      Text('还没有书签')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().secondaryText)
      Text('在阅读页长按经文即可添加')
        .fontSize(12)
        .fontColor(this.palette().tertiaryText)
    }
    .width('100%')
    .padding({ top: 26, bottom: 26 })
    .borderRadius(Theme.RADIUS_CARD)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow(this.palette().cardShadow)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  LoadingView() {
    Column({ space: 16 }) {
      LoadingProgress()
        .width(48)
        .height(48)
      Text('正在准备经文…')
        .fontSize(16)
        .fontColor(this.palette().secondaryText)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  ErrorView() {
    Column({ space: 16 }) {
      Text('首页加载失败')
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().text)
      Text(this.errorMsg)
        .fontSize(14)
        .fontColor(this.palette().tertiaryText)
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32 })
      Button('重试')
        .onClick(() => {
          this.load();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }
}
