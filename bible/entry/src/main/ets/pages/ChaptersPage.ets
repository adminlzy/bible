import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';
import { LoadStatus } from '../common/LoadStatus';
import { Palette, Theme } from '../common/Theme';
import { ChapterGrid } from '../components/ChapterGrid';
import { BibleRepository } from '../data/BibleRepository';
import { ensureDatabase } from '../data/Database';
import { ProgressStore, ReadingPosition } from '../data/ProgressStore';
import { ReaderParams } from '../model/RouteParams';
import { isMergedPlaceholder, Verse } from '../model/Verse';

const DOMAIN = 0x0000;
// FR-7：内容最大宽度，平板/横屏下居中（章号网格内部同样限宽）
const CONTENT_MAX_WIDTH = 720;

@Component
export struct ChaptersPage {
  pathStack: NavPathStack = new NavPathStack();
  bookId: number = 1;

  @State status: LoadStatus = LoadStatus.Loading;
  @State errorMsg: string = '';
  @State bookName: string = '';
  @State chapters: number[] = [];
  @State lastChapter: number = 0;
  @State lastVerse: number = 0;
  @State lastPosChapter: number = 0;
  @State verseSelectEnabled: boolean = true;
  @State pickingChapter: number = 0;
  @State pickerVerses: number[] = [];
  @State pickerTargets: number[] = [];
  @State pickerLoading: boolean = false;
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;

  private repo: BibleRepository | undefined = undefined;

  aboutToAppear(): void {
    this.load();
  }

  async load(): Promise<void> {
    this.status = LoadStatus.Loading;
    this.errorMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.repo = new BibleRepository(await ensureDatabase(context));
      const book = await this.repo.getBook(this.bookId);
      if (book === undefined) {
        throw new Error('书卷不存在');
      }
      this.bookName = book.name;
      const chapters: number[] = [];
      for (let i = 1; i <= book.chapterCount; i++) {
        chapters.push(i);
      }
      this.chapters = chapters;
      this.lastChapter = await this.repo.getLastChapter(this.bookId);
      await this.loadProgressVerse(context);
      this.status = LoadStatus.Ready;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'ChaptersPage', 'load failed: %{public}s', err.message);
      this.errorMsg = err.message;
      this.status = LoadStatus.Error;
    }
  }

  /** 读取卷内上次读到的具体节，用于信息卡与节号高亮。 */
  private async loadProgressVerse(context: common.UIAbilityContext): Promise<void> {
    const position: ReadingPosition | undefined = await ProgressStore.load(context);
    if (position !== undefined && position.bookId === this.bookId) {
      this.lastPosChapter = position.chapter;
      this.lastVerse = position.verse;
    } else {
      this.lastPosChapter = 0;
      this.lastVerse = 0;
    }
  }

  refreshProgress(): void {
    if (this.repo === undefined) {
      return;
    }
    this.repo.getLastChapter(this.bookId).then((chapter: number) => {
      this.lastChapter = chapter;
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'ChaptersPage', 'refresh progress failed: %{public}s', err.message);
    });
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.loadProgressVerse(context).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'ChaptersPage', 'refresh progress verse failed: %{public}s', err.message);
    });
  }

  openChapter(chapter: number): void {
    const params: ReaderParams = { bookId: this.bookId, chapter: chapter };
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  openChapterVerse(chapter: number, verse: number): void {
    const params: ReaderParams = { bookId: this.bookId, chapter: chapter, verse: verse };
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  /** 开关开启时点章号，在同一页切换为该章的节号网格。 */
  openVerseGrid(chapter: number): void {
    this.pickingChapter = chapter;
    this.pickerVerses = [];
    this.pickerTargets = [];
    this.pickerLoading = true;
    this.loadPickerVerses(chapter);
  }

  backToChapters(): void {
    this.pickingChapter = 0;
    this.pickerVerses = [];
    this.pickerTargets = [];
    this.pickerLoading = false;
  }

  loadPickerVerses(chapter: number): void {
    const repo = this.repo;
    if (repo === undefined) {
      return;
    }
    repo.getChapter(this.bookId, chapter).then((verses: Verse[]) => {
      if (this.pickingChapter !== chapter) {
        return;
      }
      const numbers: number[] = [];
      const targets: number[] = [];
      let lastVisible = 0;
      for (const verse of verses) {
        numbers.push(verse.verse);
        if (isMergedPlaceholder(verse.text)) {
          targets.push(lastVisible > 0 ? lastVisible : verse.verse);
        } else {
          lastVisible = verse.verse;
          targets.push(verse.verse);
        }
      }
      this.pickerVerses = numbers;
      this.pickerTargets = targets;
      this.pickerLoading = false;
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'ChaptersPage', 'load verses failed: %{public}s', err.message);
      this.pickerLoading = false;
    });
  }

  /** 点选「并于上节」占位节时定位到上一可读节。 */
  private resolvePickerTarget(verse: number): number {
    const index = this.pickerVerses.indexOf(verse);
    if (index < 0 || index >= this.pickerTargets.length) {
      return verse;
    }
    return this.pickerTargets[index];
  }

  progressLabel(): string {
    if (this.lastChapter <= 0) {
      return `共 ${this.chapters.length} 章`;
    }
    if (this.lastVerse > 0 && this.lastPosChapter === this.lastChapter) {
      return `上次读到第 ${this.lastChapter} 章 · 第 ${this.lastVerse} 节`;
    }
    return `上次读到第 ${this.lastChapter} 章`;
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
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
        } else if (this.pickingChapter > 0) {
          Column() {
            this.VersePickerCard()
          }
          .width('100%')
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 8 })
          .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
          .alignSelf(ItemAlign.Center)
          if (this.pickerLoading) {
            Column({ space: 12 }) {
              LoadingProgress()
                .width(32)
                .height(32)
              Text('正在加载节号…')
                .fontSize(12)
                .fontColor(this.palette().tertiaryText)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            ChapterGrid({
              chapters: this.pickerVerses,
              currentChapter: this.pickingChapter === this.lastPosChapter ? this.lastVerse : 0,
              unitLabel: '节',
              onSelect: (verse: number) => {
                this.openChapterVerse(this.pickingChapter, this.resolvePickerTarget(verse));
              }
            })
              .layoutWeight(1)
          }
        } else {
          Column() {
            this.InfoCard()
          }
          .width('100%')
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 8 })
          .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
          .alignSelf(ItemAlign.Center)
          ChapterGrid({
            chapters: this.chapters,
            currentChapter: this.lastChapter,
            onSelect: (chapter: number) => {
              if (this.verseSelectEnabled) {
                this.openVerseGrid(chapter);
              } else {
                this.openChapter(chapter);
              }
            }
          })
            .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().background)
    }
    .title(this.bookName === '' ? '选择章节' : this.bookName)
    .backgroundColor(this.palette().background)
    .onShown(() => {
      this.refreshProgress();
    })
    .onBackPressed(() => {
      if (this.pickingChapter > 0) {
        this.backToChapters();
        return true;
      }
      return false;
    })
  }

  @Builder
  InfoCard() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 5 }) {
          Text('阅读进度')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accent)
            .letterSpacing(1)
          Row({ space: 7 }) {
            if (this.lastChapter > 0) {
              Row() {}
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.palette().accent)
            }
            Text(this.progressLabel())
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(VerticalAlign.Center)
          .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(`共 ${this.chapters.length} 章`)
          .fontSize(12)
          .fontColor(this.palette().secondaryText)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(10)
          .backgroundColor(this.palette().field)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Divider()
        .color(this.palette().divider)
        .margin({ top: 14, bottom: 12 })

      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('章节后选择小节')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().text)
          Text('关闭后点章节直接进入')
            .fontSize(12)
            .fontColor(this.palette().tertiaryText)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.verseSelectEnabled })
          .selectedColor(this.palette().accent)
          .id('verseSelectToggle')
          .accessibilityText('章节后选择小节')
          .onChange((isOn: boolean) => {
            this.verseSelectEnabled = isOn;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(Theme.CARD_PADDING)
    .borderRadius(Theme.RADIUS_CARD)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow(this.palette().cardShadow)
  }

  @Builder
  VersePickerCard() {
    Column() {
      Row({ space: 8 }) {
        Column({ space: 8 }) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(14)
              .fontColor([this.palette().accent])
            Text('章节目录')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accent)
          }
          .height(28)
          .padding({ left: 8, right: 10 })
          .borderRadius(14)
          .backgroundColor(this.palette().accentSoft)
          .id('chapterStepBack')
          .accessibilityText('返回章节目录')
          .onClick(() => {
            this.backToChapters();
          })
          Text(`第 ${this.pickingChapter} 章 · 选择小节`)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().text)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (!this.pickerLoading) {
          Text(`共 ${this.pickerVerses.length} 节`)
            .fontSize(12)
            .fontColor(this.palette().secondaryText)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(this.palette().field)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .padding(Theme.CARD_PADDING)
    .borderRadius(Theme.RADIUS_CARD)
    .backgroundColor(this.palette().surface)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow(this.palette().cardShadow)
  }

  @Builder
  LoadingView() {
    Column({ space: 16 }) {
      LoadingProgress()
        .width(48)
        .height(48)
      Text('正在加载章号…')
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
      Text('章号加载失败')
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
