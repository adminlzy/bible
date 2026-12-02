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
  }

  @Builder
  HomeContent() {
    Scroll() {
      Column({ space: 16 }) {
        this.Header()
        this.ResumeCard()
        this.SearchEntry()
        this.CatalogCard()
        this.BookmarksSection()
      }
      .width('100%')
      .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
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
    Column({ space: 4 }) {
      Text('圣经')
        .fontSize(30)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette().text)
        .letterSpacing(1)
      Text(`和合本 · ${Constants.EXPECTED_BOOK_COUNT} 卷 · ${Constants.EXPECTED_CHAPTER_COUNT} 章`)
        .fontSize(12)
        .fontColor(this.palette().tertiaryText)
        .letterSpacing(0.5)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 2, bottom: 2 })
  }

  @Builder
  ResumeCard() {
    Row({ space: 14 }) {
      Column({ space: 6 }) {
        Text(this.hasProgress ? '继续阅读' : '开始阅读')
          .fontSize(12)
          .fontColor(this.palette().accent)
          .letterSpacing(1)
        Text(`${this.resumeBookName} 第 ${this.resumeChapter} 章`)
          .fontSize(23)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.resumeSubtitle())
          .fontSize(13)
          .fontColor(this.palette().secondaryText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row() {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(20)
          .fontColor([this.palette().onAccent])
      }
      .width(44)
      .height(44)
      .borderRadius(22)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().accent)
    }
    .width('100%')
    .padding(Theme.CARD_PADDING)
    .borderRadius(20)
    .backgroundColor(this.palette().surface)
    .shadow(this.palette().cardShadow)
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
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
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(17)
        .fontColor([this.palette().tertiaryText])
      Text('搜索经文或书卷')
        .fontSize(14)
        .fontColor(this.palette().tertiaryText)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(44)
    .padding({ left: Theme.CARD_PADDING, right: Theme.CARD_PADDING })
    .borderRadius(14)
    .backgroundColor(this.palette().surface)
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
      .width(40)
      .height(40)
      .borderRadius(12)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(Theme.UNSELECTED_BG)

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
    .borderRadius(16)
    .backgroundColor(this.palette().surface)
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
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('书签')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().text)
        if (this.totalBookmarks > 0) {
          Text(`${this.totalBookmarks}`)
            .fontSize(11)
            .fontColor(this.palette().secondaryText)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(8)
            .backgroundColor(Theme.UNSELECTED_BG)
        }
        Blank()
        if (this.totalBookmarks > 0) {
          Row({ space: 2 }) {
            Text('全部')
              .fontSize(13)
              .fontColor(this.palette().accent)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([this.palette().accent])
          }
          .height(32)
          .padding({ left: 8 })
          .borderRadius(8)
          .id('homeBookmarksAll')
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
        Column({ space: 8 }) {
          ForEach(this.bookmarks, (item: BookmarkItem) => {
            BookmarkCard({
              item: item,
              compact: true,
              onOpen: (target: BookmarkItem) => {
                this.openBookmark(target);
              }
            })
          }, (item: BookmarkItem) => item.id.toString())
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ top: 6 })
  }

  @Builder
  BookmarksEmpty() {
    Column({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.bookmark'))
        .fontSize(24)
        .fontColor([this.palette().tertiaryText])
        .margin({ bottom: 2 })
      Text('还没有书签')
        .fontSize(14)
        .fontColor(this.palette().secondaryText)
      Text('在阅读页长按经文即可添加')
        .fontSize(12)
        .fontColor(this.palette().tertiaryText)
    }
    .width('100%')
    .padding({ top: 20, bottom: 20 })
    .borderRadius(16)
    .backgroundColor(this.palette().surface)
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
