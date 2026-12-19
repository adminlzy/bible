import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';
import { LoadStatus } from '../common/LoadStatus';
import { Palette, Theme } from '../common/Theme';
import { BibleRepository } from '../data/BibleRepository';
import { ensureDatabase } from '../data/Database';
import { SearchHistory } from '../data/SearchHistory';
import { Book } from '../model/Book';
import { CitationMatch, SearchResult, SnippetParts } from '../model/SearchResult';
import { ReaderParams } from '../model/RouteParams';

const DOMAIN = 0x0000;
// FR-7：搜索栏与结果在 720vp 限宽内居中，页面背景仍全宽
const CONTENT_MAX_WIDTH = 720;

@Component
export struct SearchPage {
  pathStack: NavPathStack = new NavPathStack();

  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;
  @State status: LoadStatus = LoadStatus.Loading;
  @State errorMsg: string = '';
  @State query: string = '';
  @State searching: boolean = false;
  @State searched: boolean = false;
  @State results: SearchResult[] = [];
  @State citationLabel: string = '';
  @State recentSearches: string[] = [];

  private repo: BibleRepository | undefined = undefined;
  private books: Book[] = [];
  private timer: number = -1;
  private citationRef: CitationMatch | undefined = undefined;

  aboutToAppear(): void {
    this.load();
  }

  aboutToDisappear(): void {
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  async load(): Promise<void> {
    this.status = LoadStatus.Loading;
    this.errorMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.repo = new BibleRepository(await ensureDatabase(context));
      this.books = await this.repo.getBooks();
      this.recentSearches = await SearchHistory.load(context);
      this.status = LoadStatus.Ready;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'SearchPage', 'load failed: %{public}s', err.message);
      this.errorMsg = err.message;
      this.status = LoadStatus.Error;
    }
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  private stopTimer(): void {
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  onQueryChange(value: string): void {
    this.query = value;
    this.stopTimer();
    const term = value.trim();
    if (term === '') {
      this.results = [];
      this.searched = false;
      this.searching = false;
      this.citationLabel = '';
      this.citationRef = undefined;
      return;
    }
    this.timer = setTimeout(() => {
      this.timer = -1;
      this.runSearch(term);
    }, 300);
  }

  /** 键盘提交：立即搜索并写入最近搜索，输入防抖期间不写历史。 */
  submitSearch(text: string): void {
    const term = text.trim();
    if (term === '') {
      return;
    }
    this.stopTimer();
    this.query = term;
    this.runSearch(term);
    this.rememberSearch(term);
  }

  /** 点击最近搜索词条：回填查询并立即搜索。 */
  useRecent(term: string): void {
    const value = term.trim();
    if (value === '') {
      return;
    }
    this.stopTimer();
    this.query = value;
    this.runSearch(value);
  }

  clearRecentSearches(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    SearchHistory.clear(context).then(() => {
      this.recentSearches = [];
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'SearchPage', 'clear history failed: %{public}s', err.message);
    });
  }

  private rememberSearch(term: string): void {
    const normalized = term.trim();
    if (normalized === '') {
      return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    SearchHistory.add(context, normalized).then((terms: string[]) => {
      this.recentSearches = terms;
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'SearchPage', 'save history failed: %{public}s', err.message);
    });
  }

  runSearch(term: string): void {
    const repo = this.repo;
    if (repo === undefined) {
      return;
    }
    const citation = this.parseCitation(term);
    this.citationRef = citation;
    this.citationLabel = citation !== undefined ? citation.label : '';
    this.searched = true;
    if (citation !== undefined) {
      this.results = [];
      this.searching = false;
      return;
    }
    this.searching = true;
    this.results = [];
    repo.search(term, 50).then((rows: SearchResult[]) => {
      this.results = rows;
      this.searching = false;
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'SearchPage', 'search failed: %{public}s', err.message);
      this.searching = false;
      this.searched = false;
      this.errorMsg = err.message;
    });
  }

  parseCitation(raw: string): CitationMatch | undefined {
    const compact = raw.replace(/[\s\u3000]/g, '').replace(/：/g, ':');
    const matched = compact.match(/^(.+?)(\d{1,3})(?::(\d{1,3}))?$/);
    if (matched === null) {
      return undefined;
    }
    const name = matched[1];
    if (name === undefined || name === '') {
      return undefined;
    }
    const chapter = parseInt(matched[2], 10);
    const verse = matched[3] !== undefined ? parseInt(matched[3], 10) : 0;
    const book = this.books.find((item: Book) => item.name === name || item.shortName === name);
    if (book === undefined || chapter < 1 || chapter > book.chapterCount) {
      return undefined;
    }
    if (verse < 0) {
      return undefined;
    }
    const label = verse > 0 ? `${book.name} ${chapter}:${verse}` : `${book.name} ${chapter}`;
    const citation: CitationMatch = { bookId: book.id, chapter: chapter, verse: verse, label: label };
    return citation;
  }

  buildSnippet(text: string, term: string): SnippetParts {
    const index = text.indexOf(term);
    if (index < 0) {
      const head = text.length > 80 ? `${text.substring(0, 80)}…` : text;
      const parts: SnippetParts = { before: head, match: '', after: '' };
      return parts;
    }
    const start = Math.max(0, index - 30);
    const end = Math.min(text.length, index + term.length + 50);
    const before = (start > 0 ? '…' : '') + text.substring(start, index);
    const after = text.substring(index + term.length, end) + (end < text.length ? '…' : '');
    const parts: SnippetParts = { before: before, match: term, after: after };
    return parts;
  }

  openCitation(): void {
    const citation = this.citationRef;
    if (citation === undefined) {
      return;
    }
    const params: ReaderParams = {
      bookId: citation.bookId,
      chapter: citation.chapter,
      verse: citation.verse > 0 ? citation.verse : 1
    };
    this.rememberSearch(this.query);
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  openResult(result: SearchResult): void {
    const params: ReaderParams = { bookId: result.bookId, chapter: result.chapter, verse: result.verse };
    this.rememberSearch(this.query);
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  build() {
    this.Content();
  }

  @Builder
  Content() {
    NavDestination() {
      Column() {
        this.SearchBar()
        if (this.status === LoadStatus.Loading) {
          this.LoadingView()
        } else if (this.status === LoadStatus.Error) {
          this.ErrorView()
        } else {
          this.Body()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().background)
    }
    .title('搜索')
    .backgroundColor(this.palette().background)
  }

  @Builder
  SearchBar() {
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

        TextInput({ text: this.query, placeholder: '搜索经文、书卷或 约3:16' })
          .fontSize(15)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().tertiaryText)
          .backgroundColor(Theme.TRANSPARENT)
          .padding({ left: 0, right: 0 })
          .height('100%')
          .layoutWeight(1)
          .maxLength(30)
          .cancelButton({ style: CancelButtonStyle.CONSTANT })
          .onChange((value: string) => {
            this.onQueryChange(value);
          })
          .onSubmit((enterKey: EnterKeyType, event: SubmitEvent) => {
            this.submitSearch(event.text);
          })
      }
      .width('100%')
      .height(50)
      .padding({ left: 10, right: 12 })
      .borderRadius(16)
      .backgroundColor(this.palette().surface)
      .border({ width: 0.5, color: this.palette().cardBorder })
      .shadow(this.palette().cardShadow)
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 8, bottom: 8 })
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
  }

  @Builder
  Body() {
    if (this.query.trim() === '') {
      if (this.recentSearches.length > 0) {
        this.RecentView()
      } else {
        this.GuideView()
      }
    } else if (this.citationLabel !== '') {
      this.CitationView()
    } else if (this.searching) {
      this.LoadingView()
    } else if (this.searched && this.results.length === 0) {
      this.EmptyView()
    } else {
      this.ResultList()
    }
  }

  @Builder
  GuideView() {
    Column({ space: 10 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(28)
          .fontColor([this.palette().accent])
      }
      .width(64)
      .height(64)
      .borderRadius(32)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().accentSoft)
      .margin({ bottom: 4 })
      Text('输入关键词搜索全书')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().text)
      Text('也可直接输入经文引用，如「约3:16」「马太福音5」「诗篇 23」')
        .fontSize(13)
        .fontColor(this.palette().tertiaryText)
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  RecentView() {
    Column() {
      Row() {
        Text('最近搜索')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .letterSpacing(1)
          .fontColor(this.palette().tertiaryText)
        Blank()
        Text('清空')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(12)
          .backgroundColor(this.palette().accentSoft)
          .accessibilityText('清空最近搜索')
          .onClick(() => {
            this.clearRecentSearches();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ bottom: 12 })

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(this.recentSearches, (term: string) => {
          Text(term)
            .fontSize(14)
            .fontColor(this.palette().text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '100%' })
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(18)
            .backgroundColor(this.palette().surface)
            .border({ width: 0.5, color: this.palette().cardBorder })
            .margin({ right: 8, bottom: 8 })
            .accessibilityText(`搜索 ${term}`)
            .onClick(() => {
              this.useRecent(term);
            })
        }, (term: string) => term)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 10 })
    .alignItems(HorizontalAlign.Start)
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
  }

  @Builder
  CitationView() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text('经文引用')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accent)
            .letterSpacing(1)
          Text(`跳转 ${this.citationLabel}`)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Row() {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([this.palette().accent])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.palette().accentSoft)
      }
      .width('100%')
      .padding(Theme.CARD_PADDING)
      .backgroundColor(this.palette().surface)
      .borderRadius(Theme.RADIUS_CARD)
      .border({ width: 0.5, color: this.palette().cardBorder })
      .shadow(this.palette().cardShadow)
      .stateStyles({
        pressed: {
          .backgroundColor(this.palette().pressed)
        }
      })
      .id('citationCard')
      .accessibilityGroup(true)
      .accessibilityText(this.citationLabel)
      .onClick(() => {
        this.openCitation();
      })
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 8 })
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
  }

  @Builder
  ResultList() {
    List({ space: 10 }) {
      ForEach(this.results, (item: SearchResult) => {
        ListItem() {
          Column({ space: 8 }) {
            Text(`${item.bookName} ${item.chapter}:${item.verse}`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accent)
              .padding({ left: 9, right: 9, top: 3, bottom: 3 })
              .borderRadius(8)
              .backgroundColor(this.palette().accentSoft)
            Text() {
              Span(this.buildSnippet(item.text, this.query.trim()).before)
                .fontColor(this.palette().secondaryText)
              Span(this.buildSnippet(item.text, this.query.trim()).match)
                .fontColor(this.palette().accent)
                .fontWeight(FontWeight.Medium)
              Span(this.buildSnippet(item.text, this.query.trim()).after)
                .fontColor(this.palette().secondaryText)
            }
            .fontSize(15)
            .lineHeight(24)
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(Theme.CARD_PADDING)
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
          .accessibilityText(`${item.bookName} ${item.chapter}:${item.verse}`)
          .onClick(() => {
            this.openResult(item);
          })
        }
      }, (item: SearchResult) => `${item.bookId}-${item.chapter}-${item.verse}`)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 8, bottom: 16 })
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Fade)
  }

  @Builder
  EmptyView() {
    Column({ space: 10 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(26)
          .fontColor([this.palette().tertiaryText])
      }
      .width(60)
      .height(60)
      .borderRadius(30)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().field)
      .margin({ bottom: 2 })
      Text('未找到相关经文')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().secondaryText)
      Text('试试更短的关键词，或用「约3:16」这样的引用')
        .fontSize(13)
        .fontColor(this.palette().tertiaryText)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  LoadingView() {
    Column({ space: 16 }) {
      LoadingProgress()
        .width(48)
        .height(48)
      Text('正在搜索…')
        .fontSize(15)
        .fontColor(this.palette().secondaryText)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  ErrorView() {
    Column({ space: 16 }) {
      Text('搜索初始化失败')
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().text)
      Text(this.errorMsg)
        .fontSize(13)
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
