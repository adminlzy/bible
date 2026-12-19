import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';
import { LoadStatus } from '../common/LoadStatus';
import { Palette, Theme } from '../common/Theme';
import { BibleRepository } from '../data/BibleRepository';
import { bookPinyin } from '../data/BookPinyin';
import { ensureDatabase } from '../data/Database';
import { SettingsStore } from '../data/SettingsStore';
import { Book } from '../model/Book';
import { ChaptersParams } from '../model/RouteParams';

const DOMAIN = 0x0000;
// FR-7：列表内容最大宽度，平板/横屏下居中，页面背景仍全宽
const CONTENT_MAX_WIDTH = 720;

interface BookSection {
  letter: string;
  books: Book[];
}

@Component
export struct BooksPage {
  pathStack: NavPathStack = new NavPathStack();

  @State status: LoadStatus = LoadStatus.Loading;
  @State errorMsg: string = '';
  @State otBooks: Book[] = [];
  @State ntBooks: Book[] = [];
  @State activeTestament: number = 1;
  @StorageLink('books.grid') gridMode: boolean = false;
  @StorageLink('books.pinyin') pinyinSort: boolean = false;
  @State activeLetter: string = '';
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;

  private repo: BibleRepository | undefined = undefined;
  private listScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.load();
  }

  async load(): Promise<void> {
    this.status = LoadStatus.Loading;
    this.errorMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.repo = new BibleRepository(await ensureDatabase(context));
      const books = await this.repo.getBooks();
      this.otBooks = books.filter((book: Book) => book.testament === 1);
      this.ntBooks = books.filter((book: Book) => book.testament === 2);
      this.status = LoadStatus.Ready;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'BooksPage', 'load failed: %{public}s', err.message);
      this.errorMsg = err.message;
      this.status = LoadStatus.Error;
    }
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  private jumpToTestament(testament: number): void {
    this.activeTestament = testament;
    const leavingPinyin = this.pinyinSort;
    if (leavingPinyin) {
      this.pinyinSort = false;
      this.activeLetter = '';
      this.savePinyinSort(false);
    }
    const scroll = (): void => {
      try {
        this.listScroller.scrollToIndex(testament === 1 ? 0 : 1, true, ScrollAlign.START);
      } catch (e) {
        const err = e as Error;
        hilog.warn(DOMAIN, 'BooksPage', 'scroll testament failed: %{public}s', err.message);
      }
    };
    // 拼音分组切换回两段分组需要等列表重建完成后再滚动
    setTimeout(scroll, leavingPinyin ? 80 : 0);
  }

  private isPinyinView(): boolean {
    return this.pinyinSort && !this.gridMode;
  }

  private isTestamentActive(testament: number): boolean {
    return !this.isPinyinView() && this.activeTestament === testament;
  }

  private selectPinyinSort(): void {
    if (this.pinyinSort) {
      return;
    }
    this.pinyinSort = true;
    const letters = this.pinyinLetters();
    this.activeLetter = letters.length > 0 ? letters[0] : '';
    this.savePinyinSort(true);
    setTimeout(() => {
      try {
        this.listScroller.scrollToIndex(0);
      } catch (e) {
        hilog.warn(DOMAIN, 'BooksPage', 'scroll pinyin list failed');
      }
    }, 50);
  }

  private savePinyinSort(enabled: boolean): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    SettingsStore.save(context, SettingsStore.KEY_BOOKS_PINYIN, enabled).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'BooksPage', 'save pinyin sort failed: %{public}s', err.message);
    });
  }

  /** 按无调全拼排序并合并为首字母分组，用于列表模式下的拼音排序。 */
  private pinyinSections(): BookSection[] {
    const all: Book[] = this.otBooks.concat(this.ntBooks);
    const sorted = all.slice();
    sorted.sort((a: Book, b: Book) => {
      const pa = bookPinyin(a.id);
      const pb = bookPinyin(b.id);
      if (pa !== pb) {
        return pa < pb ? -1 : 1;
      }
      return a.id - b.id;
    });
    const sections: BookSection[] = [];
    for (const book of sorted) {
      const pinyin = bookPinyin(book.id);
      const letter = pinyin.length > 0 ? pinyin.charAt(0).toUpperCase() : '#';
      let section: BookSection | undefined = undefined;
      for (const current of sections) {
        if (current.letter === letter) {
          section = current;
          break;
        }
      }
      if (section === undefined) {
        section = { letter: letter, books: [] };
        sections.push(section);
      }
      section.books.push(book);
    }
    return sections;
  }

  private pinyinLetters(): string[] {
    return this.pinyinSections().map((section: BookSection) => section.letter);
  }

  /** 未手动选过字母时默认高亮首组，兼顾重启后直接进入拼音视图。 */
  private currentLetter(): string {
    if (this.activeLetter !== '') {
      return this.activeLetter;
    }
    const letters = this.pinyinLetters();
    return letters.length > 0 ? letters[0] : '';
  }

  private jumpToLetter(letter: string): void {
    const sections = this.pinyinSections();
    const index = sections.findIndex((section: BookSection) => section.letter === letter);
    if (index < 0) {
      return;
    }
    this.activeLetter = letter;
    try {
      this.listScroller.scrollToIndex(index, true, ScrollAlign.START);
    } catch (e) {
      hilog.warn(DOMAIN, 'BooksPage', 'scroll pinyin letter failed');
    }
  }

  toggleViewMode(): void {
    this.gridMode = !this.gridMode;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    SettingsStore.save(context, SettingsStore.KEY_BOOKS_GRID, this.gridMode).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'BooksPage', 'save view mode failed: %{public}s', err.message);
    });
  }

  @Builder
  ViewModeMenu() {
    Row() {
      SymbolGlyph(this.gridMode ? $r('sys.symbol.list_bullet') : $r('sys.symbol.square_grid_2x2'))
        .fontSize(20)
        .fontColor([this.palette().secondaryText])
    }
    .width(40)
    .height(40)
    .borderRadius(20)
    .justifyContent(FlexAlign.Center)
    .id('bookViewToggle')
    .accessibilityText(this.gridMode ? '切换为列表显示' : '切换为栅格显示')
    .onClick(() => {
      this.toggleViewMode();
    })
  }

  build() {
    this.Content();
  }

  @Builder
  Content() {
    NavDestination() {
      Column() {
        if (this.status === LoadStatus.Loading) {
          this.LoadingView()
        } else if (this.status === LoadStatus.Error) {
          this.ErrorView()
        } else {
          this.BookList()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().background)
    }
    .title('圣经目录')
    .menus(this.ViewModeMenu)
    .backgroundColor(this.palette().background)
  }

  @Builder
  BookList() {
    Column() {
      this.SearchEntry()
      this.TestamentTabs()
      Stack({ alignContent: Alignment.End }) {
        List({ scroller: this.listScroller }) {
          if (this.isPinyinView()) {
            ForEach(this.pinyinSections(), (section: BookSection) => {
              ListItemGroup({ header: this.GroupHeader(`${section.letter} · ${section.books.length} 卷`) }) {
                ForEach(section.books, (book: Book) => {
                  ListItem() {
                    this.BookRow(book)
                  }
                }, (book: Book) => book.id.toString())
              }
              .divider({
                strokeWidth: 0.5,
                color: this.palette().divider,
                startMargin: Theme.PAGE_PADDING,
                endMargin: Theme.PAGE_PADDING
              })
            }, (section: BookSection) => section.letter)
          } else {
            this.BookGroup(1, this.otBooks)
            this.BookGroup(2, this.ntBooks)
          }
        }
        .width('100%')
        .height('100%')
        .sticky(StickyStyle.Header)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Fade)
        .onScrollIndex((first: number) => {
          if (!this.isPinyinView() && first >= 0) {
            this.activeTestament = first >= 1 ? 2 : 1;
          }
        })
        if (this.isPinyinView()) {
          this.PinyinIndex()
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
    .backgroundColor(this.palette().background)
  }

  @Builder
  SearchEntry() {
    Column() {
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
      .accessibilityGroup(true)
      .accessibilityText('搜索经文或书卷')
      .onClick(() => {
        this.pathStack.pushPathByName(Constants.ROUTE_SEARCH, null);
      })
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 10, bottom: 6 })
  }

  @Builder
  TestamentTabs() {
    Column() {
      Row({ space: 4 }) {
        this.TestamentChip('旧约', this.otBooks.length, 1)
        this.TestamentChip('新约', this.ntBooks.length, 2)
        if (!this.gridMode) {
          this.PinyinChip()
        }
      }
      .width('100%')
      .padding(4)
      .borderRadius(22)
      .backgroundColor(this.palette().surface)
      .border({ width: 0.5, color: this.palette().cardBorder })
      .shadow(this.palette().cardShadow)
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 4, bottom: 6 })
  }

  @Builder
  TestamentChip(label: string, count: number, testament: number) {
    Text(`${label} · ${count} 卷`)
      .fontSize(13)
      .fontWeight(this.isTestamentActive(testament) ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.isTestamentActive(testament) ? this.palette().onAccent : this.palette().secondaryText)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(36)
      .borderRadius(18)
      .backgroundColor(this.isTestamentActive(testament) ? this.palette().accent : Theme.TRANSPARENT)
      .id(testament === 1 ? 'testamentOtBtn' : 'testamentNtBtn')
      .accessibilityText(`定位到${label}`)
      .accessibilityDescription(this.isTestamentActive(testament) ? '当前分组' : '')
      .onClick(() => {
        this.jumpToTestament(testament);
      })
  }

  @Builder
  PinyinChip() {
    Text('拼音排序')
      .fontSize(13)
      .fontWeight(this.isPinyinView() ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.isPinyinView() ? this.palette().onAccent : this.palette().secondaryText)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(36)
      .borderRadius(18)
      .backgroundColor(this.isPinyinView() ? this.palette().accent : Theme.TRANSPARENT)
      .id('booksPinyinSortBtn')
      .accessibilityText('按拼音首字母排序')
      .accessibilityDescription(this.isPinyinView() ? '当前排序' : '')
      .onClick(() => {
        this.selectPinyinSort();
      })
  }

  @Builder
  PinyinIndex() {
    Column() {
      ForEach(this.pinyinLetters(), (letter: string) => {
        Text(letter)
          .fontSize(10)
          .fontWeight(this.currentLetter() === letter ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.currentLetter() === letter ? this.palette().onAccent : this.palette().secondaryText)
          .textAlign(TextAlign.Center)
          .width(26)
          .height(21)
          .borderRadius(7)
          .backgroundColor(this.currentLetter() === letter ? this.palette().accent : Theme.TRANSPARENT)
          .stateStyles({
            pressed: {
              .backgroundColor(Theme.UNSELECTED_BG)
            }
          })
          .id(`pinyinLetter-${letter}`)
          .accessibilityText(`定位到 ${letter} 开头的书卷`)
          .onClick(() => {
            this.jumpToLetter(letter);
          })
      }, (letter: string) => letter)
    }
    .padding({ left: 2, right: 2, top: 5, bottom: 5 })
    .borderRadius(13)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow(this.palette().cardShadow)
    .margin({ right: 2, bottom: 12 })
  }

  @Builder
  GroupHeader(text: string) {
    Text(text)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.palette().tertiaryText)
      .letterSpacing(1)
      .width('100%')
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 18, bottom: 8 })
      .backgroundColor(this.palette().background)
  }

  @Builder
  BookGroup(testament: number, books: Book[]) {
    ListItemGroup({ header: this.GroupHeader(`${testament === 1 ? '旧约' : '新约'} · ${books.length} 卷`) }) {
      if (this.gridMode) {
        ListItem() {
          GridRow({ columns: { sm: 3, md: 4, lg: 5 }, gutter: { x: 10, y: 10 } }) {
            ForEach(books, (book: Book) => {
              GridCol({ span: 1 }) {
                this.BookTile(book)
              }
            }, (book: Book) => book.id.toString())
          }
          .width('100%')
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 2, bottom: 8 })
        }
      } else {
        ForEach(books, (book: Book) => {
          ListItem() {
            this.BookRow(book)
          }
        }, (book: Book) => book.id.toString())
      }
    }
    .divider({
      strokeWidth: 0.5,
      color: this.palette().divider,
      startMargin: Theme.PAGE_PADDING,
      endMargin: Theme.PAGE_PADDING
    })
  }

  @Builder
  BookTile(book: Book) {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text(book.shortName)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
          .padding({ left: 7, right: 7, top: 4, bottom: 4 })
          .borderRadius(8)
          .backgroundColor(this.palette().accentSoft)
        Blank()
        Text(`${book.chapterCount} 章`)
          .fontSize(11)
          .fontColor(this.palette().tertiaryText)
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(book.name)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().text)
        .lineHeight(21)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .height(100)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.SpaceBetween)
    .borderRadius(16)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
    .id(`bookTile-${book.id}`)
    .accessibilityGroup(true)
    .accessibilityText(`${book.name}，${book.chapterCount} 章`)
    .onClick(() => {
      const params: ChaptersParams = { bookId: book.id };
      this.pathStack.pushPathByName(Constants.ROUTE_CHAPTERS, params);
    })
  }

  @Builder
  BookRow(book: Book) {
    Row({ space: 12 }) {
      Row() {
        Text(book.shortName)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
          .maxLines(1)
      }
      .width(44)
      .height(44)
      .borderRadius(13)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().accentSoft)

      Text(book.name)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(`${book.chapterCount} 章`)
        .fontSize(12)
        .fontColor(this.palette().tertiaryText)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(14)
        .fontColor([this.palette().tertiaryText])
    }
    .width('100%')
    .height(58)
    .padding({ left: Theme.PAGE_PADDING, right: this.isPinyinView() ? 46 : Theme.PAGE_PADDING })
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
    .accessibilityGroup(true)
    .accessibilityText(`${book.name}，${book.chapterCount} 章`)
    .onClick(() => {
      const params: ChaptersParams = { bookId: book.id };
      this.pathStack.pushPathByName(Constants.ROUTE_CHAPTERS, params);
    })
  }

  @Builder
  LoadingView() {
    Column({ space: 16 }) {
      LoadingProgress()
        .width(48)
        .height(48)
      Text('正在加载目录…')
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
      Text('目录加载失败')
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
