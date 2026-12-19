import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { pasteboard } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';
import { LoadStatus } from '../common/LoadStatus';
import { Palette, Theme } from '../common/Theme';
import { BibleRepository } from '../data/BibleRepository';
import { BookmarkRepository } from '../data/BookmarkRepository';
import { ensureDatabase } from '../data/Database';
import { ProgressStore, ReadingPosition } from '../data/ProgressStore';
import { SettingsStore } from '../data/SettingsStore';
import { TtsPlayer } from '../data/TtsPlayer';
import { Book } from '../model/Book';
import { ChapterTarget, idleSnapshot, PlaybackHost, PlaybackSnapshot, TtsState } from '../model/PlaybackState';
import { ChaptersParams } from '../model/RouteParams';
import { resolveVerseNumber, Verse, visibleVerses } from '../model/Verse';
import { PlaybackBar } from './PlaybackBar';
import { RubyText } from './RubyText';

const DOMAIN = 0x0000;
const PAGE_COUNT = 3;
const CENTER = 1;
const PAGE_INDEXES: number[] = [0, 1, 2];
// FR-7：平板/横屏下正文最大行宽（vp），标题栏与工具栏保持全宽
const READER_MAX_WIDTH = 720;
// 翻章方向锁：竖向移动超过该距离即锁定本次手势不翻章；横向需明显大于纵向才允许翻章
const SWIPE_VERTICAL_LOCK_SLOP = 8;
const SWIPE_HORIZONTAL_RATIO = 1.5;

interface ChapterRef {
  bookId: number;
  chapter: number;
}

interface PageSlot {
  bookId: number;
  chapter: number;
  exists: boolean;
  loading: boolean;
  errorMsg: string;
  verses: Verse[];
  bookmarked: number[];
}

@Component
export struct ReaderView {
  bookId: number = 1;
  chapter: number = 1;
  verse: number = 0;
  showBack: boolean = false;
  resume: boolean = false;
  pathStack: NavPathStack = new NavPathStack();

  @State status: LoadStatus = LoadStatus.Loading;
  @State errorMsg: string = '';
  @State bookName: string = '';
  @State currentBookId: number = 1;
  @State currentChapter: number = 1;
  @State slots: PageSlot[] = [];
  @State pageGeneration: number = 0;
  @State highlightVerse: number = 0;
  @StorageLink('reader.position') @Watch('onExternalPosition') positionKey: string = '';
  @StorageLink('progress.flushRequest') @Watch('onFlushRequest') flushRequest: number = 0;
  @StorageLink('bookmarks.changed') @Watch('onBookmarksChanged') bookmarksChanged: number = 0;
  @StorageLink('settings.fontSize') fontSize: number = 17;
  @StorageLink('settings.lineHeight') lineHeightRatio: number = 1.5;
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageLink('settings.pinyin') pinyinOn: boolean = false;
  @StorageProp('theme.isDark') isDark: boolean = false;
  @State chromeVisible: boolean = true;
  @State readingSheet: boolean = false;
  @State wideMode: boolean = false;
  @State sidebarOpen: boolean = true;
  @State bookSheet: boolean = false;
  @State currentVerse: number = 0;
  @State snapshot: PlaybackSnapshot = idleSnapshot();
  @State speakingVerse: number = 0;
  @State swipeLocked: boolean = false;
  /** 底部工具栏当前按压项：显式跟踪，避免 stateStyles pressed 在弹层/跳转后残留。 */
  @State toolbarPressed: string = '';
  /** 当前章已向下滚动，显示右下角「置顶」按钮。 */
  @State showScrollTop: boolean = false;
  @State scrollTopPressed: boolean = false;
  private swipeUnlockTimer: number = -1;
  private sideScroller: Scroller = new Scroller();

  private touchStartX: number = 0;
  private touchStartY: number = 0;
  private touchStartAt: number = 0;
  private books: Book[] = [];
  private pendingVerse: number = 0;
  private repo: BibleRepository | undefined = undefined;
  private bookmarkRepo: BookmarkRepository | undefined = undefined;
  private swiperController: SwiperController = new SwiperController();
  private scrollers: Scroller[] = [new Scroller(), new Scroller(), new Scroller()];
  private loadingKeys: Set<string> = new Set<string>();
  private abilityContext: common.UIAbilityContext | undefined = undefined;
  private progressTimer: number = -1;
  private pendingPosition: ReadingPosition | undefined = undefined;
  private highlightTimer: number = -1;
  private jumpVerse: number = 0;
  private jumpClearTimer: number = -1;
  private player: TtsPlayer = TtsPlayer.instance();
  private host: PlaybackHost | undefined = undefined;
  private autoDriven: boolean = false;
  private autoDrivenTimer: number = -1;
  private autoTarget: ChapterRef | undefined = undefined;
  private speakingScrolledVerse: number = 0;
  private keepScreenOnState: boolean = false;

  aboutToAppear(): void {
    this.currentBookId = this.bookId;
    this.currentChapter = this.chapter;
    this.pendingVerse = this.verse;
    const host = new PlaybackHost();
    host.centerVerses = (): Verse[] => this.centerVerses();
    host.visibleVerse = (): number => this.currentVerse;
    host.nextChapterTarget = (): ChapterTarget | undefined => this.nextChapterTarget();
    host.onSpeakingVerse = (bookId: number, chapter: number, verse: number): void => {
      this.onSpeakingVerse(bookId, chapter, verse);
    };
    host.onSnapshot = (snapshot: PlaybackSnapshot): void => {
      this.onSnapshot(snapshot);
    };
    host.onAutoAdvance = (bookId: number, chapter: number): void => {
      this.onAutoAdvance(bookId, chapter);
    };
    host.onToast = (message: string): void => {
      this.toast(message);
    };
    this.host = host;
    hilog.info(DOMAIN, 'ReaderView', 'mount %{public}d:%{public}d', this.bookId, this.chapter);
    // 新阅读页挂载：若仍有旧会话在播（另一阅读页未被销毁），立即作废，避免幽灵音频
    this.player.bindHost(host);
    this.load();
  }

  aboutToDisappear(): void {
    hilog.info(DOMAIN, 'ReaderView', 'unmount %{public}d:%{public}d', this.currentBookId, this.currentChapter);
    this.toolbarPressed = '';
    if (this.progressTimer !== -1) {
      clearTimeout(this.progressTimer);
      this.progressTimer = -1;
    }
    this.clearJumpAnchor();
    if (this.swipeUnlockTimer !== -1) {
      clearTimeout(this.swipeUnlockTimer);
      this.swipeUnlockTimer = -1;
    }
    if (this.autoDrivenTimer !== -1) {
      clearTimeout(this.autoDrivenTimer);
      this.autoDrivenTimer = -1;
    }
    this.autoDriven = false;
    this.autoTarget = undefined;
    this.applyKeepScreenOn(false);
    const host = this.host;
    if (host !== undefined) {
      this.player.detachHost(host);
      this.host = undefined;
    }
    this.flushProgress();
    // 回到首页时刷新「继续阅读」卡片
    AppStorage.setOrCreate('home.refresh', Date.now());
  }

  async load(): Promise<void> {
    this.status = LoadStatus.Loading;
    this.errorMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.abilityContext = context;
      const store = await ensureDatabase(context);
      this.repo = new BibleRepository(store);
      this.bookmarkRepo = new BookmarkRepository(store);
      this.books = await this.repo.getBooks();
      if (this.resume) {
        const saved = await ProgressStore.load(context);
        if (saved !== undefined) {
          const book = this.books.find((item: Book) => item.id === saved.bookId);
          if (book !== undefined && saved.chapter >= 1 && saved.chapter <= book.chapterCount) {
            this.currentBookId = saved.bookId;
            this.currentChapter = saved.chapter;
            if (saved.verse > 0) {
              this.pendingVerse = saved.verse;
            }
          }
        }
      }
      this.applyChapter(this.refOf(this.currentBookId, this.currentChapter), true);
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'ReaderView', 'load failed: %{public}s', err.message);
      this.errorMsg = err.message;
      this.status = LoadStatus.Error;
    }
  }

  refOf(bookId: number, chapter: number): ChapterRef {
    const ref: ChapterRef = { bookId: bookId, chapter: chapter };
    return ref;
  }

  chapterAtOffset(bookId: number, chapter: number, delta: number): ChapterRef | undefined {
    const index = this.books.findIndex((item: Book) => item.id === bookId);
    if (index < 0) {
      return undefined;
    }
    if (delta < 0) {
      if (chapter > 1) {
        return this.refOf(bookId, chapter - 1);
      }
      if (index > 0) {
        return this.refOf(this.books[index - 1].id, this.books[index - 1].chapterCount);
      }
      return undefined;
    }
    const current = this.books[index];
    if (chapter < current.chapterCount) {
      return this.refOf(bookId, chapter + 1);
    }
    if (index < this.books.length - 1) {
      return this.refOf(this.books[index + 1].id, 1);
    }
    return undefined;
  }

  slotFor(ref: ChapterRef | undefined): PageSlot {
    if (ref === undefined) {
      const boundary: PageSlot = { bookId: 0, chapter: 0, exists: false, loading: false, errorMsg: '',
        verses: [], bookmarked: [] };
      return boundary;
    }
    const existing = this.slots.find((item: PageSlot) =>
    item.exists && item.bookId === ref.bookId && item.chapter === ref.chapter);
    if (existing !== undefined) {
      return existing;
    }
    const slot: PageSlot = { bookId: ref.bookId, chapter: ref.chapter, exists: true, loading: true,
      errorMsg: '', verses: [], bookmarked: [] };
    return slot;
  }

  applyChapter(ref: ChapterRef, initial: boolean): void {
    // 手动切章即停；自动跨章（autoDriven）保留播放意图
    if (!initial && !this.autoDriven) {
      this.stopPlayback('chapter');
    }
    this.flushProgress();
    this.clearJumpAnchor();
    this.currentVerse = 0;
    this.showScrollTop = false;
    this.scrollTopPressed = false;
    this.currentBookId = ref.bookId;
    this.currentChapter = ref.chapter;
    const book = this.books.find((item: Book) => item.id === ref.bookId);
    this.bookName = book !== undefined ? book.name : '';
    AppStorage.setOrCreate('reader.position', `${ref.bookId}:${ref.chapter}`);
    const prev = this.chapterAtOffset(ref.bookId, ref.chapter, -1);
    const next = this.chapterAtOffset(ref.bookId, ref.chapter, 1);
    const slots: PageSlot[] = [this.slotFor(prev), this.slotFor(ref), this.slotFor(next)];
    this.slots = slots;
    this.pageGeneration += 1;
    if (initial) {
      this.status = LoadStatus.Ready;
    } else {
      this.swiperController.changeIndex(CENTER, false);
    }
    this.resetScrolls();
    this.ensureSlotLoaded(prev);
    this.ensureSlotLoaded(ref);
    this.ensureSlotLoaded(next);
    this.syncSidebar();
  }

  ensureSlotLoaded(ref: ChapterRef | undefined): void {
    if (ref === undefined || this.repo === undefined) {
      return;
    }
    const key = `${ref.bookId}-${ref.chapter}`;
    const slot = this.slots.find((item: PageSlot) =>
    item.exists && item.bookId === ref.bookId && item.chapter === ref.chapter);
    if (slot === undefined || !slot.loading || this.loadingKeys.has(key)) {
      return;
    }
    this.loadingKeys.add(key);
    const repo = this.repo;
    repo.getChapter(ref.bookId, ref.chapter).then(async (verses: Verse[]) => {
      let bookmarked: number[] = [];
      if (this.bookmarkRepo !== undefined) {
        try {
          bookmarked = await this.bookmarkRepo.getVerseNumbers(ref.bookId, ref.chapter);
        } catch (e) {
          const err = e as Error;
          hilog.warn(DOMAIN, 'ReaderView', 'load bookmarks failed: %{public}s', err.message);
        }
      }
      this.loadingKeys.delete(key);
      this.updateSlotVerses(ref, verses, bookmarked);
    }).catch((e: Object) => {
      this.loadingKeys.delete(key);
      const err = e as Error;
      hilog.error(DOMAIN, 'ReaderView', 'chapter %{public}d:%{public}d failed: %{public}s',
        ref.bookId, ref.chapter, err.message);
      this.setSlotError(ref, err.message);
    });
  }

  updateSlotVerses(ref: ChapterRef, verses: Verse[], bookmarked: number[]): void {
    const slots: PageSlot[] = [];
    let position = -1;
    for (let i = 0; i < this.slots.length; i++) {
      const slot = this.slots[i];
      if (slot.exists && slot.bookId === ref.bookId && slot.chapter === ref.chapter) {
        const updated: PageSlot = { bookId: slot.bookId, chapter: slot.chapter, exists: true, loading: false,
          errorMsg: '', verses: verses, bookmarked: bookmarked };
        slots.push(updated);
        position = i;
      } else {
        slots.push(slot);
      }
    }
    if (position < 0) {
      return;
    }
    this.slots = slots;
    this.pageGeneration += 1;
    if (this.jumpVerse > 0) {
      // 任一槽更新都会按 generation 重建子页并复位滚动，统一补一次目标节定位
      this.scheduleJumpScroll(CENTER);
    }
    this.scheduleScroll(position, verses);
    if (position === CENTER) {
      // 自动跨章时下一章槽若仍在加载，等这里就绪后续播
      this.player.onChapterReady(ref.bookId, ref.chapter, visibleVerses(verses));
    }
  }

  setSlotError(ref: ChapterRef, message: string): void {
    const slots: PageSlot[] = [];
    for (const slot of this.slots) {
      if (slot.exists && slot.bookId === ref.bookId && slot.chapter === ref.chapter) {
        const failed: PageSlot = { bookId: slot.bookId, chapter: slot.chapter, exists: true, loading: false,
          errorMsg: message, verses: [], bookmarked: slot.bookmarked };
        slots.push(failed);
      } else {
        slots.push(slot);
      }
    }
    this.slots = slots;
    this.pageGeneration += 1;
  }

  retrySlot(slot: PageSlot): void {
    const slots: PageSlot[] = [];
    for (const item of this.slots) {
      if (item.exists && item.bookId === slot.bookId && item.chapter === slot.chapter) {
        const reset: PageSlot = { bookId: item.bookId, chapter: item.chapter, exists: true, loading: true,
          errorMsg: '', verses: [], bookmarked: item.bookmarked };
        slots.push(reset);
      } else {
        slots.push(item);
      }
    }
    this.slots = slots;
    this.pageGeneration += 1;
    this.ensureSlotLoaded(this.refOf(slot.bookId, slot.chapter));
  }

  resetScrolls(): void {
    setTimeout(() => {
      for (const scroller of this.scrollers) {
        try {
          scroller.scrollToIndex(0);
        } catch (e) {
          hilog.warn(DOMAIN, 'ReaderView', 'scroll reset skipped');
        }
      }
    }, 0);
  }

  scheduleScroll(position: number, verses: Verse[]): void {
    setTimeout(() => {
      try {
        this.scrollers[position].scrollToIndex(0);
        if (position === CENTER && this.pendingVerse > 0) {
          const target = resolveVerseNumber(verses, this.pendingVerse);
          const visible = visibleVerses(verses);
          const index = visible.findIndex((item: Verse) => item.verse >= target);
          this.pendingVerse = 0;
          if (index >= 0) {
            this.jumpVerse = visible[index].verse;
            this.flashHighlight(visible[index].verse);
            this.scheduleJumpScroll(position);
            this.armJumpClear();
          }
        }
      } catch (e) {
        hilog.warn(DOMAIN, 'ReaderView', 'scroll to verse skipped');
      }
    }, 0);
  }

  /**
   * 相邻章预取完成后 Swiper 子页会按 generation 重建、滚动回到章首；
   * 在随后约 300ms 内多次重试定位，确保“按节跳转/书签跳转”停在目标节。
   */
  scheduleJumpScroll(position: number): void {
    const attempt = (): void => {
      if (this.jumpVerse <= 0 || this.slots.length <= position) {
        return;
      }
      const slot = this.slots[position];
      if (!slot.exists || slot.loading || slot.verses.length === 0) {
        return;
      }
      const target = resolveVerseNumber(slot.verses, this.jumpVerse);
      const visible = visibleVerses(slot.verses);
      const index = visible.findIndex((item: Verse) => item.verse >= target);
      if (index < 0) {
        return;
      }
      try {
        this.scrollers[position].scrollToIndex(index);
      } catch (e) {
        hilog.warn(DOMAIN, 'ReaderView', 'jump scroll skipped');
      }
    };
    setTimeout(attempt, 0);
    setTimeout(attempt, 120);
    setTimeout(attempt, 300);
    setTimeout(attempt, 600);
    setTimeout(attempt, 900);
  }

  armJumpClear(): void {
    if (this.jumpClearTimer !== -1) {
      clearTimeout(this.jumpClearTimer);
    }
    this.jumpClearTimer = setTimeout(() => {
      this.jumpClearTimer = -1;
      this.jumpVerse = 0;
    }, 1500);
  }

  clearJumpAnchor(): void {
    this.jumpVerse = 0;
    if (this.jumpClearTimer !== -1) {
      clearTimeout(this.jumpClearTimer);
      this.jumpClearTimer = -1;
    }
  }

  onSwipeChange(index: number): void {
    this.clearSwipeLock();
    if (index === CENTER) {
      return;
    }
    const target = this.slots[index];
    // 自动跨章窗口内只豁免目标章本身；用户滑向其它章仍应立即停播
    if (target === undefined || !this.isAutoTarget(target.bookId, target.chapter)) {
      this.stopPlayback('swipe');
    }
    if (target === undefined) {
      this.swiperController.changeIndex(CENTER, false);
      return;
    }
    if (!target.exists) {
      this.toast(index === 0 ? '已经是全书第一章' : '已经是全书最后一章');
      this.swiperController.changeIndex(CENTER, false);
      return;
    }
    this.applyChapter(this.refOf(target.bookId, target.chapter), false);
  }

  currentChapterCount(): number {
    const book = this.books.find((item: Book) => item.id === this.currentBookId);
    return book === undefined ? 0 : book.chapterCount;
  }

  chapterProgressPercent(): number {
    const total = this.currentChapterCount();
    if (total <= 0) {
      return 0;
    }
    return Math.min(100, Math.max(0, Math.round(this.currentChapter / total * 100)));
  }

  sidebarChapters(): number[] {
    const count = this.currentChapterCount();
    const chapters: number[] = [];
    for (let i = 1; i <= count; i++) {
      chapters.push(i);
    }
    return chapters;
  }

  selectSidebarChapter(chapter: number): void {
    if (chapter === this.currentChapter) {
      return;
    }
    this.stopPlayback('manual');
    this.applyChapter(this.refOf(this.currentBookId, chapter), false);
  }

  async selectSidebarBook(book: Book): Promise<void> {
    let chapter = 1;
    if (this.repo !== undefined) {
      try {
        const last = await this.repo.getLastChapter(book.id);
        if (last >= 1 && last <= book.chapterCount) {
          chapter = last;
        }
      } catch (e) {
        const err = e as Error;
        hilog.warn(DOMAIN, 'ReaderView', 'read last chapter failed: %{public}s', err.message);
      }
    }
    this.stopPlayback('manual');
    this.applyChapter(this.refOf(book.id, chapter), false);
  }

  syncSidebar(): void {
    if (!this.wideMode) {
      return;
    }
    const scroll = (): void => {
      if (!this.wideMode) {
        return;
      }
      try {
        this.sideScroller.scrollToIndex(Math.max(0, this.currentChapter - 1), true, ScrollAlign.CENTER);
      } catch (e) {
        const err = e as Error;
        hilog.warn(DOMAIN, 'ReaderView', 'scroll sidebar failed: %{public}s', err.message);
      }
    };
    setTimeout(scroll, 80);
    setTimeout(scroll, 260);
  }

  scrollChapterToTop(): void {
    this.scrollTopPressed = false;
    try {
      this.scrollers[CENTER].scrollToIndex(0, true, ScrollAlign.START);
    } catch (e) {
      const err = e as Error;
      hilog.warn(DOMAIN, 'ReaderView', 'scroll to top skipped: %{public}s', err.message);
    }
  }

  goChapter(delta: number): void {
    const ref = this.chapterAtOffset(this.currentBookId, this.currentChapter, delta);
    if (ref === undefined) {
      this.toast(delta < 0 ? '已经是全书第一章' : '已经是全书最后一章');
      return;
    }
    this.stopPlayback('manual');
    this.applyChapter(ref, false);
  }

  flashHighlight(verse: number): void {
    this.highlightVerse = verse;
    if (this.highlightTimer !== -1) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightVerse = 0;
    }, 2500);
  }

  /** 节高亮优先级：朗读节 speakingVerse > 跳转闪烁 highlightVerse。 */
  centerHighlight(item: Verse): boolean {
    if (this.speakingVerse > 0) {
      return item.verse === this.speakingVerse;
    }
    return item.verse === this.highlightVerse;
  }

  copyVerse(item: Verse): void {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, item.text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      this.toast('已复制');
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'ReaderView', 'copy failed: %{public}s', err.message);
      this.toast('复制失败');
    });
  }

  isBookmarked(bookId: number, chapter: number, verse: number): boolean {
    const slot = this.slots.find((item: PageSlot) =>
    item.exists && item.bookId === bookId && item.chapter === chapter);
    return slot !== undefined && slot.bookmarked.includes(verse);
  }

  onBookmarksChanged(): void {
    if (this.bookmarkRepo === undefined) {
      return;
    }
    this.refreshBookmarks();
  }

  async refreshBookmarks(): Promise<void> {
    const repo = this.bookmarkRepo;
    if (repo === undefined) {
      return;
    }
    const slots: PageSlot[] = [];
    for (const slot of this.slots) {
      if (slot.exists && !slot.loading) {
        let bookmarked = slot.bookmarked;
        try {
          bookmarked = await repo.getVerseNumbers(slot.bookId, slot.chapter);
        } catch (e) {
          const err = e as Error;
          hilog.warn(DOMAIN, 'ReaderView', 'refresh bookmarks failed: %{public}s', err.message);
        }
        const updated: PageSlot = { bookId: slot.bookId, chapter: slot.chapter, exists: true, loading: false,
          errorMsg: '', verses: slot.verses, bookmarked: bookmarked };
        slots.push(updated);
      } else {
        slots.push(slot);
      }
    }
    this.slots = slots;
  }

  async toggleBookmark(bookId: number, chapter: number, item: Verse): Promise<void> {
    if (this.bookmarkRepo === undefined) {
      return;
    }
    const bookmarked = this.isBookmarked(bookId, chapter, item.verse);
    try {
      if (bookmarked) {
        await this.bookmarkRepo.remove(bookId, chapter, item.verse);
      } else {
        await this.bookmarkRepo.add(bookId, chapter, item.verse);
      }
      const slots: PageSlot[] = [];
      for (const current of this.slots) {
        if (current.exists && current.bookId === bookId && current.chapter === chapter) {
          const next: PageSlot = {
            bookId: current.bookId,
            chapter: current.chapter,
            exists: true,
            loading: false,
            errorMsg: '',
            verses: current.verses,
            bookmarked: bookmarked
              ? current.bookmarked.filter((verse: number) => verse !== item.verse)
              : current.bookmarked.concat([item.verse]).sort((a: number, b: number) => a - b)
          };
          slots.push(next);
        } else {
          slots.push(current);
        }
      }
      this.slots = slots;
      AppStorage.setOrCreate('bookmarks.changed', Date.now());
      this.toast(bookmarked ? '已取消书签' : '已添加书签');
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'ReaderView', 'bookmark toggle failed: %{public}s', err.message);
      this.toast('书签操作失败');
    }
  }

  parsePositionKey(key: string): ChapterRef | undefined {
    if (key === '') {
      return undefined;
    }
    const parts = key.split(':');
    if (parts.length < 2) {
      return undefined;
    }
    const bookId = parseInt(parts[0], 10);
    const chapter = parseInt(parts[1], 10);
    if (isNaN(bookId) || isNaN(chapter)) {
      return undefined;
    }
    return this.refOf(bookId, chapter);
  }

  onExternalPosition(): void {
    const ref = this.parsePositionKey(this.positionKey);
    if (ref === undefined || this.status !== LoadStatus.Ready || this.books.length === 0) {
      return;
    }
    if (ref.bookId === this.currentBookId && ref.chapter === this.currentChapter) {
      return;
    }
    const book = this.books.find((item: Book) => item.id === ref.bookId);
    if (book === undefined || ref.chapter < 1 || ref.chapter > book.chapterCount) {
      return;
    }
    this.cancelPendingProgress();
    this.pendingVerse = 0;
    if (!this.isAutoTarget(ref.bookId, ref.chapter)) {
      this.stopPlayback('external');
    }
    this.applyChapter(ref, false);
  }

  /** 仅自动跨章本身触发的目标章事件可豁免“切章即停”，其余一律视为手动切章。 */
  private isAutoTarget(bookId: number, chapter: number): boolean {
    const target = this.autoTarget;
    return this.autoDriven && target !== undefined &&
      bookId === target.bookId && chapter === target.chapter;
  }

  onCenterScroll(slot: PageSlot, firstIndex: number): void {
    const verses = visibleVerses(slot.verses);
    if (verses.length === 0) {
      return;
    }
    this.showScrollTop = firstIndex > 0;
    const index = Math.min(Math.max(firstIndex, 0), verses.length - 1);
    const position: ReadingPosition = { bookId: slot.bookId, chapter: slot.chapter, verse: verses[index].verse };
    if (slot.bookId === this.currentBookId && slot.chapter === this.currentChapter &&
      position.verse !== this.currentVerse) {
      this.currentVerse = position.verse;
    }
    this.pendingPosition = position;
    if (this.progressTimer !== -1) {
      clearTimeout(this.progressTimer);
    }
    this.progressTimer = setTimeout(() => {
      this.progressTimer = -1;
      this.flushProgress();
    }, 1000);
  }

  cancelPendingProgress(): void {
    this.pendingPosition = undefined;
    if (this.progressTimer !== -1) {
      clearTimeout(this.progressTimer);
      this.progressTimer = -1;
    }
  }

  flushProgress(): void {
    const position = this.pendingPosition;
    if (position === undefined || this.abilityContext === undefined) {
      return;
    }
    this.pendingPosition = undefined;
    ProgressStore.save(this.abilityContext, position);
    if (this.repo !== undefined) {
      this.repo.saveBookProgress(position.bookId, position.chapter).catch((e: Object) => {
        const err = e as Error;
        hilog.warn(DOMAIN, 'ReaderView', 'save progress row failed: %{public}s', err.message);
      });
    }
  }

  onFlushRequest(): void {
    if (this.progressTimer !== -1) {
      clearTimeout(this.progressTimer);
      this.progressTimer = -1;
    }
    this.flushProgress();
  }

  toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  /** 仅在“短促且几乎无位移”的触摸结束时切换工具栏，避免滑动翻章误触。 */
  onReadingTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      const touch = event.touches[0];
      this.touchStartX = touch.x;
      this.touchStartY = touch.y;
      this.touchStartAt = Date.now();
      this.clearSwipeLock();
    } else if (event.type === TouchType.Move) {
      if (event.touches.length === 0) {
        return;
      }
      const touch = event.touches[0];
      const dx = Math.abs(touch.x - this.touchStartX);
      const dy = Math.abs(touch.y - this.touchStartY);
      // 竖向先动且位移超过阈值：锁定本次手势，禁止 Swiper 翻章直到抬手
      if (!this.swipeLocked && dy >= SWIPE_VERTICAL_LOCK_SLOP && dy > dx) {
        this.swipeLocked = true;
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (event.type === TouchType.Up && event.changedTouches.length > 0 && !this.swipeLocked) {
        const touch = event.changedTouches[0];
        const dx = Math.abs(touch.x - this.touchStartX);
        const dy = Math.abs(touch.y - this.touchStartY);
        const elapsed = Date.now() - this.touchStartAt;
        if (dx < 12 && dy < 12 && elapsed < 320) {
          this.toggleChrome();
        }
      }
      this.releaseSwipeLock();
    }
  }

  /** Swiper 内置横滑手势判定：竖向/斜向位移不占优时拒绝翻章。 */
  shouldAllowSwipe(event: BaseGestureEvent): GestureJudgeResult {
    if (this.swipeLocked) {
      return GestureJudgeResult.REJECT;
    }
    if (event.fingerList.length === 0) {
      return GestureJudgeResult.CONTINUE;
    }
    const finger = event.fingerList[0];
    const dx = Math.abs(finger.localX - this.touchStartX);
    const dy = Math.abs(finger.localY - this.touchStartY);
    if (dx < dy * SWIPE_HORIZONTAL_RATIO) {
      return GestureJudgeResult.REJECT;
    }
    return GestureJudgeResult.CONTINUE;
  }

  private clearSwipeLock(): void {
    if (this.swipeUnlockTimer !== -1) {
      clearTimeout(this.swipeUnlockTimer);
      this.swipeUnlockTimer = -1;
    }
    this.swipeLocked = false;
  }

  private releaseSwipeLock(): void {
    if (this.swipeUnlockTimer !== -1) {
      clearTimeout(this.swipeUnlockTimer);
      this.swipeUnlockTimer = -1;
    }
    if (!this.swipeLocked) {
      return;
    }
    // 延迟到本次触摸结束后再恢复，避免抬手瞬间被 Swiper 误判为横滑
    this.swipeUnlockTimer = setTimeout(() => {
      this.swipeUnlockTimer = -1;
      this.swipeLocked = false;
    }, 50);
  }

  toggleChrome(): void {
    animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
      this.chromeVisible = !this.chromeVisible;
    });
  }

  // ---------- 朗读（PlaybackHost 实现 + 入口动作） ----------

  centerVerses(): Verse[] {
    if (this.slots.length <= CENTER) {
      return [];
    }
    const slot = this.slots[CENTER];
    if (!slot.exists || slot.loading || slot.errorMsg !== '') {
      return [];
    }
    return visibleVerses(slot.verses);
  }

  nextChapterTarget(): ChapterTarget | undefined {
    const ref = this.chapterAtOffset(this.currentBookId, this.currentChapter, 1);
    if (ref === undefined) {
      return undefined;
    }
    const target: ChapterTarget = { bookId: ref.bookId, chapter: ref.chapter };
    return target;
  }

  onListenClick(): void {
    // starting 阶段重复点击一律忽略（createEngine 实测 200–963 ms）
    if (this.snapshot.state === TtsState.Starting) {
      return;
    }
    if (this.snapshot.state === TtsState.Idle || this.snapshot.state === TtsState.Stopped) {
      this.startPlayback(0);
      return;
    }
    this.player.toggle();
  }

  startPlayback(startVerse: number): void {
    this.speakingScrolledVerse = 0;
    this.player.start(startVerse);
  }

  stopPlayback(reason: string): void {
    this.player.stopFromHost(this.host, reason);
  }

  onSpeakingVerse(bookId: number, chapter: number, verse: number): void {
    if (bookId !== this.currentBookId || chapter !== this.currentChapter) {
      return;
    }
    this.speakingVerse = verse;
    if (verse === this.speakingScrolledVerse) {
      return;
    }
    const verses = this.centerVerses();
    const index = verses.findIndex((item: Verse) => item.verse === verse);
    if (index < 0) {
      return;
    }
    this.speakingScrolledVerse = verse;
    this.scrollToSpeaking(index, 0);
  }

  /** 仅节变更时最小滚动（ScrollAlign.AUTO），失败不影响播报。 */
  private scrollToSpeaking(index: number, attempt: number): void {
    try {
      this.scrollers[CENTER].scrollToIndex(index, true, ScrollAlign.AUTO);
    } catch (e) {
      const err = e as Error;
      hilog.warn(DOMAIN, 'ReaderView', 'speak scroll failed: %{public}s', err.message);
      if (attempt < 1) {
        setTimeout(() => {
          this.scrollToSpeaking(index, attempt + 1);
        }, 150);
      }
    }
  }

  onSnapshot(snapshot: PlaybackSnapshot): void {
    this.snapshot = snapshot;
    const highlighted = snapshot.state === TtsState.Starting || snapshot.state === TtsState.Playing ||
      snapshot.state === TtsState.Paused;
    if (!highlighted) {
      this.speakingVerse = 0;
      this.speakingScrolledVerse = 0;
    }
    this.applyKeepScreenOn(snapshot.state === TtsState.Starting || snapshot.state === TtsState.Playing);
  }

  onAutoAdvance(bookId: number, chapter: number): void {
    this.beginAutoDriven(bookId, chapter);
    this.applyChapter(this.refOf(bookId, chapter), false);
    // 三页窗口通常已预载下一章：CENTER 槽 verses 就绪时直接续播，不等待加载事件
    const verses = this.centerVerses();
    if (verses.length > 0) {
      this.player.onChapterReady(bookId, chapter, verses);
    }
    hilog.info(DOMAIN, 'ReaderView', 'auto advance to %{public}d:%{public}d preloaded=%{public}s',
      bookId, chapter, verses.length > 0 ? 'yes' : 'no');
  }

  /** 自动跨章窗口：仅豁免目标章本身的程序化事件，其余手动切章照常停播。 */
  private beginAutoDriven(bookId: number, chapter: number): void {
    this.autoDriven = true;
    this.autoTarget = this.refOf(bookId, chapter);
    if (this.autoDrivenTimer !== -1) {
      clearTimeout(this.autoDrivenTimer);
    }
    this.autoDrivenTimer = setTimeout(() => {
      this.autoDrivenTimer = -1;
      this.autoDriven = false;
      this.autoTarget = undefined;
    }, 800);
  }

  private applyKeepScreenOn(on: boolean): void {
    if (this.keepScreenOnState === on) {
      return;
    }
    this.keepScreenOnState = on;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (context === undefined) {
        return;
      }
      context.windowStage.getMainWindowSync().setWindowKeepScreenOn(on).catch((e: Object) => {
        const err = e as Error;
        hilog.warn(DOMAIN, 'ReaderView', 'keepScreenOn failed: %{public}s', err.message);
      });
    } catch (e) {
      const err = e as Error;
      hilog.warn(DOMAIN, 'ReaderView', 'keepScreenOn failed: %{public}s', err.message);
    }
  }

  private listenTint(): string {
    const state = this.snapshot.state;
    if (state === TtsState.Starting || state === TtsState.Playing || state === TtsState.Paused) {
      return this.palette().accent;
    }
    return this.palette().secondaryText;
  }

  openReadingSheet(): void {
    this.chromeVisible = true;
    this.readingSheet = true;
  }

  persistSetting(key: string, value: preferences.ValueType): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (context !== undefined) {
      SettingsStore.save(context, key, value).catch((e: Object) => {
        const err = e as Error;
        hilog.warn(DOMAIN, 'ReaderView', 'save setting failed: %{public}s', err.message);
      });
    }
  }

  adjustFont(delta: number): void {
    const next = Math.min(32, Math.max(12, Math.round(this.fontSize) + delta));
    AppStorage.setOrCreate(SettingsStore.KEY_FONT_SIZE, next);
    this.persistSetting(SettingsStore.KEY_FONT_SIZE, next);
  }

  onSheetFontSize(value: number, mode: SliderChangeMode): void {
    const next = Math.round(value);
    AppStorage.setOrCreate(SettingsStore.KEY_FONT_SIZE, next);
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.persistSetting(SettingsStore.KEY_FONT_SIZE, next);
    }
  }

  selectSheetLineHeight(ratio: number): void {
    AppStorage.setOrCreate(SettingsStore.KEY_LINE_HEIGHT, ratio);
    this.persistSetting(SettingsStore.KEY_LINE_HEIGHT, ratio);
  }

  selectSheetTheme(value: string): void {
    AppStorage.setOrCreate(SettingsStore.KEY_THEME, value);
    this.persistSetting(SettingsStore.KEY_THEME, value);
    let mode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    if (value === 'dark') {
      mode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } else if (value === 'light' || value === 'sepia') {
      mode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (context !== undefined) {
      try {
        context.getApplicationContext().setColorMode(mode);
      } catch (e) {
        const err = e as Error;
        hilog.warn(DOMAIN, 'ReaderView', 'setColorMode failed: %{public}s', err.message);
      }
    }
  }

  onSheetPinyinChange(isOn: boolean): void {
    AppStorage.setOrCreate(SettingsStore.KEY_PINYIN, isOn);
    this.persistSetting(SettingsStore.KEY_PINYIN, isOn);
  }

  togglePinyin(): void {
    const next = !this.pinyinOn;
    AppStorage.setOrCreate(SettingsStore.KEY_PINYIN, next);
    this.persistSetting(SettingsStore.KEY_PINYIN, next);
  }

  build() {
    this.Content();
  }

  @Builder
  Content() {
    Row() {
      if (this.wideMode && this.sidebarOpen && this.status === LoadStatus.Ready) {
        this.Sidebar()
      }
      Column() {
        if (this.chromeVisible) {
          this.Header()
        }
        if (this.status === LoadStatus.Loading) {
          this.LoadingView()
        } else if (this.status === LoadStatus.Error) {
          this.ErrorView()
        } else {
          Stack({ alignContent: Alignment.BottomEnd }) {
            this.ChapterSwiper()
            if (this.chromeVisible && this.showScrollTop) {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.chevron_up'))
                  .fontSize(14)
                  .fontColor([this.palette().accent])
                Text('置顶')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().accent)
              }
              .height(40)
              .padding({ left: 12, right: 14 })
              .borderRadius(20)
              .backgroundColor(this.scrollTopPressed ? this.palette().pressed : this.palette().surface)
              .border({ width: 0.5, color: this.palette().cardBorder })
              .shadow(this.palette().cardShadow)
              .margin({ right: 12, bottom: 12 })
              .id('scrollTopBtn')
              .accessibilityGroup(true)
              .accessibilityText('回到本章顶部')
              .onTouch((event: TouchEvent) => {
                if (event.type === TouchType.Down) {
                  this.scrollTopPressed = true;
                } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                  this.scrollTopPressed = false;
                }
              })
              .onClick(() => {
                this.scrollChapterToTop();
              })
            }
          }
          .width('100%')
          .layoutWeight(1)
          if (this.chromeVisible && this.snapshot.visible) {
            PlaybackBar({
              snapshot: this.snapshot,
              onToggle: (): void => {
                this.player.toggle();
              },
              onPrev: (): void => {
                this.player.prevVerse();
              },
              onNext: (): void => {
                this.player.nextVerse();
              },
              onClose: (): void => {
                this.player.close();
              }
            })
          }
          if (this.chromeVisible) {
            this.Toolbar()
          }
        }
      }
      .layoutWeight(1)
      .height('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().background)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const width = parseFloat(String(newValue.width));
      this.wideMode = width >= 840;
    })
    .bindSheet($$this.readingSheet, this.ReadingSheet(), {
      height: 344,
      dragBar: true,
      showClose: false,
      backgroundColor: this.palette().surface,
      onDisappear: () => {
        this.readingSheet = false;
      }
    })
  }

  @Builder
  Sidebar() {
    Column() {
      Row() {
        Text('目录')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().text)
        Blank()
        Text('收起')
          .fontSize(13)
          .fontColor(this.palette().tertiaryText)
          .onClick(() => {
            animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
              this.sidebarOpen = false;
            });
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 18, bottom: 6 })

      Row() {
        Column({ space: 3 }) {
          Text(this.bookName === '' ? '和合本' : this.bookName)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`共 ${this.currentChapterCount()} 章`)
            .fontSize(12)
            .fontColor(this.palette().tertiaryText)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(16)
          .fontColor([this.palette().tertiaryText])
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 12 })
      .id('sideBookRow')
      .accessibilityText('切换书卷')
      .onClick(() => {
        this.bookSheet = true;
      })

      Divider()
        .color(this.palette().divider)
        .width('100%')

      List({ scroller: this.sideScroller, initialIndex: Math.max(0, this.currentChapter - 1) }) {
        ForEach(this.sidebarChapters(), (chapter: number) => {
          ListItem() {
            Row() {
              Text(`第 ${chapter} 章`)
                .fontSize(14)
                .fontWeight(chapter === this.currentChapter ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(chapter === this.currentChapter ? this.palette().accent : this.palette().text)
              Blank()
              if (chapter === this.currentChapter) {
                Text('在读')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().accent)
                  .backgroundColor(this.palette().accentSoft)
                  .borderRadius(6)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              }
            }
            .width('100%')
            .height(44)
            .padding({ left: 10, right: 10 })
            .borderRadius(12)
            .backgroundColor(chapter === this.currentChapter ? this.palette().accentSoft : Theme.TRANSPARENT)
            .stateStyles({
              pressed: {
                .backgroundColor(this.palette().pressed)
              }
            })
          }
          .accessibilityText(`第 ${chapter} 章`)
          .onClick(() => {
            this.selectSidebarChapter(chapter);
          })
        }, (chapter: number) => `${this.currentBookId}-${chapter}`)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 8, right: 8, bottom: 8 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Fade)
    }
    .width(288)
    .height('100%')
    .backgroundColor(this.palette().surface)
    .border({ width: { right: 0.5 }, color: this.palette().divider })
    .bindSheet($$this.bookSheet, this.BookPickerSheet(), {
      height: 540,
      dragBar: true,
      showClose: true,
      title: { title: '选择书卷' },
      backgroundColor: this.palette().surface,
      onDisappear: () => {
        this.bookSheet = false;
      }
    })
  }

  @Builder
  BookPickerSheet() {
    List() {
      ForEach(this.books, (book: Book) => {
        ListItem() {
          Row() {
            Text(book.name)
              .fontSize(15)
              .fontColor(book.id === this.currentBookId ? this.palette().accent : this.palette().text)
              .fontWeight(book.id === this.currentBookId ? FontWeight.Medium : FontWeight.Normal)
            Blank()
            Text(`${book.chapterCount} 章`)
              .fontSize(12)
              .fontColor(this.palette().tertiaryText)
          }
          .width('100%')
          .height(46)
          .padding({ left: Theme.CARD_PADDING, right: Theme.CARD_PADDING })
          .backgroundColor(book.id === this.currentBookId ? this.palette().accentSoft : Theme.TRANSPARENT)
        }
        .accessibilityText(`${book.name}，${book.chapterCount} 章`)
        .onClick(() => {
          this.bookSheet = false;
          this.selectSidebarBook(book);
        })
      }, (book: Book) => book.id.toString())
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  Header() {
    Column() {
      Row() {
        if (this.showBack) {
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(21)
              .fontColor([this.palette().secondaryText])
          }
          .width(40)
          .height(40)
          .borderRadius(20)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.palette().field)
          .id('backBtn')
          .accessibilityText('返回')
          .onClick(() => {
            this.pathStack.pop();
          })
        } else {
          Row().width(10)
        }
        Column({ space: 2 }) {
          Row({ space: 3 }) {
            Text(this.bookName === '' ? '和合本' : this.bookName)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().secondaryText)
              .letterSpacing(0.3)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([this.palette().tertiaryText])
          }
          .height(30)
          .padding({ right: 10 })
          .id('titleBookBtn')
          .accessibilityText('跳转书卷选择目录')
          .onClick(() => {
            this.pathStack.pushPathByName(Constants.ROUTE_BOOKS, null);
          })
          Row({ space: 2 }) {
            Text(`第 ${this.currentChapter} 章`)
              .fontSize(19)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(13)
              .fontColor([this.palette().tertiaryText])
          }
          .id('titleChapterBtn')
          .accessibilityText('跳转当前书卷章节目录')
          .onClick(() => {
            const params: ChaptersParams = { bookId: this.currentBookId };
            this.pathStack.pushPathByName(Constants.ROUTE_CHAPTERS, params);
          })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Row() {
          SymbolGlyph($r('sys.symbol.speaker_wave_2'))
            .fontSize(21)
            .fontColor([this.listenTint()])
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.palette().field)
        .id('listenBtn')
        .accessibilityText('朗读本章')
        .onClick(() => {
          this.onListenClick();
        })
        Row() {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(21)
            .fontColor([this.palette().secondaryText])
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .margin({ left: 6 })
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.palette().field)
        .id('searchBtn')
        .accessibilityText('搜索经文')
        .onClick(() => {
          this.pathStack.pushPathByName(Constants.ROUTE_SEARCH, null);
        })
      }
      .width('100%')
      .height(58)
      .padding({ left: 8, right: 8 })
      Divider()
        .color(this.palette().divider)
        .width('100%')
    }
    .width('100%')
    .backgroundColor(this.palette().surface)
  }

  @Builder
  ChapterSwiper() {
    Swiper(this.swiperController) {
      ForEach(PAGE_INDEXES, (position: number) => {
        this.PageAt(position)
      }, (position: number) => `${this.pageGeneration}-${position}`)
    }
    .index(CENTER)
    .loop(false)
    .indicator(false)
    .cachedCount(PAGE_COUNT)
    .disableSwipe(this.swipeLocked)
    .width('100%')
    .height('100%')
    .onGestureJudgeBegin((gestureInfo: GestureInfo, event: BaseGestureEvent) => {
      return this.shouldAllowSwipe(event);
    })
    .onChange((index: number) => {
      this.onSwipeChange(index);
    })
    .onTouch((event: TouchEvent) => {
      this.onReadingTouch(event);
    })
  }

  @Builder
  PageAt(position: number) {
    if (this.slots.length > position) {
      this.PageContent(this.slots[position], position)
    } else {
      Column() {
        LoadingProgress()
          .width(40)
          .height(40)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    }
  }

  @Builder
  VerseMenu(slot: PageSlot, item: Verse) {
    Menu() {
      MenuItem({ content: '复制经文' })
        .onClick(() => {
          this.copyVerse(item);
        })
      MenuItem({ content: this.isBookmarked(slot.bookId, slot.chapter, item.verse) ? '取消书签' : '添加书签' })
        .onClick(() => {
          this.toggleBookmark(slot.bookId, slot.chapter, item);
        })
      MenuItem({ content: '从此节朗读' })
        .id('verseListenItem')
        .onClick(() => {
          if (slot.bookId === this.currentBookId && slot.chapter === this.currentChapter) {
            this.startPlayback(item.verse);
          }
        })
    }
  }

  @Builder
  PageContent(slot: PageSlot, position: number) {
    if (!slot.exists) {
      Column() {
        Text(position === 0 ? '已经是全书第一章' : '已经是全书最后一章')
          .fontSize(16)
          .fontColor(this.palette().tertiaryText)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else if (slot.errorMsg !== '') {
      Column({ space: 12 }) {
        Text('本章加载失败')
          .fontSize(16)
          .fontColor(this.palette().text)
        Text(slot.errorMsg)
          .fontSize(12)
          .fontColor(this.palette().tertiaryText)
          .textAlign(TextAlign.Center)
          .padding({ left: 32, right: 32 })
        Button('重试')
          .onClick(() => {
            this.retrySlot(slot);
          })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else if (slot.loading) {
      Column() {
        LoadingProgress()
          .width(40)
          .height(40)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      Column() {
        List({ scroller: this.scrollers[position] }) {
          ForEach(visibleVerses(slot.verses), (item: Verse) => {
            ListItem() {
              if (this.pinyinOn && position === CENTER && item.pinyin !== undefined) {
                Column({ space: 2 }) {
                  Text(`${item.verse}`)
                    .fontSize(Math.round(this.fontSize * 0.65))
                    .fontColor(this.palette().tertiaryText)
                  RubyText({
                    text: item.text,
                    pinyin: item.pinyin === undefined ? '' : item.pinyin
                  })
                }
                .id('pinyinVerse')
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .draggable(false)
                .bindContextMenu(this.VerseMenu(slot, item), ResponseType.LongPress)
              } else {
                Text() {
                  Span(`${item.verse} `)
                    .fontSize(Math.round(this.fontSize * 0.7))
                    .fontColor(this.palette().tertiaryText)
                  Span(item.text)
                }
                .fontSize(this.fontSize)
                .lineHeight(this.fontSize * this.lineHeightRatio)
                .fontColor(this.palette().text)
                .draggable(false)
                .bindContextMenu(this.VerseMenu(slot, item), ResponseType.LongPress)
              }
            }
            .padding({ left: 20, right: 22, top: 6, bottom: 6 })
            .borderRadius(10)
            .align(Alignment.TopStart)
            .accessibilityGroup(true)
            .accessibilityText(`第${item.verse}节 ${item.text}`)
            .backgroundColor(position === CENTER && this.centerHighlight(item) ?
              this.palette().highlight : Theme.TRANSPARENT)
          }, (item: Verse) => `${slot.bookId}-${slot.chapter}-${item.verse}`)
        }
        .width('100%')
        .height('100%')
        .constraintSize({ maxWidth: READER_MAX_WIDTH })
        .onScrollIndex((first: number) => {
          if (position === CENTER) {
            this.onCenterScroll(slot, first);
          }
        })
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
    }
  }

  private onToolbarTouch(key: string, event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.toolbarPressed = key;
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.toolbarPressed === key) {
        this.toolbarPressed = '';
      }
    }
  }

  private toolbarBg(key: string): string {
    return this.toolbarPressed === key ? this.palette().field : Theme.TRANSPARENT;
  }

  @Builder
  Toolbar() {
    Column() {
      Row() {
        Row()
          .width(`${this.chapterProgressPercent()}%`)
          .height(2)
          .backgroundColor(this.palette().accent)
          .borderRadius(1)
      }
      .width('100%')
      .height(2)
      .backgroundColor(this.palette().divider)
      Row() {
        Column({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(22)
            .fontColor([this.palette().secondaryText])
          Text('上一章')
            .fontSize(10)
            .fontColor(this.palette().tertiaryText)
        }
        .layoutWeight(1)
        .height(56)
        .borderRadius(12)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.toolbarBg('prev'))
        .onTouch((event: TouchEvent) => {
          this.onToolbarTouch('prev', event);
        })
        .id('prevChapter')
        .accessibilityText('上一章')
        .onClick(() => {
          this.toolbarPressed = '';
          this.goChapter(-1);
        })
        Column({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.list_bullet'))
            .fontSize(22)
            .fontColor([this.palette().secondaryText])
          Text('目录')
            .fontSize(10)
            .fontColor(this.palette().tertiaryText)
        }
        .layoutWeight(1)
        .height(56)
        .borderRadius(12)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.toolbarBg('catalog'))
        .onTouch((event: TouchEvent) => {
          this.onToolbarTouch('catalog', event);
        })
        .id('catalogBtn')
        .accessibilityText('打开圣经目录')
        .onClick(() => {
          this.toolbarPressed = '';
          if (this.wideMode) {
            animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
              this.sidebarOpen = !this.sidebarOpen;
            });
            this.syncSidebar();
          } else {
            this.pathStack.pushPathByName(Constants.ROUTE_BOOKS, null);
          }
        })
        Column({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.bookmark'))
            .fontSize(22)
            .fontColor([this.palette().secondaryText])
          Text('书签')
            .fontSize(10)
            .fontColor(this.palette().tertiaryText)
        }
        .layoutWeight(1)
        .height(56)
        .borderRadius(12)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.toolbarBg('bookmarks'))
        .onTouch((event: TouchEvent) => {
          this.onToolbarTouch('bookmarks', event);
        })
        .id('bookmarksBtn')
        .accessibilityText('查看书签')
        .onClick(() => {
          this.toolbarPressed = '';
          this.pathStack.pushPathByName(Constants.ROUTE_BOOKMARKS, null);
        })
        Column({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.textformat'))
            .fontSize(22)
            .fontColor([this.palette().secondaryText])
          Text('设置')
            .fontSize(10)
            .fontColor(this.palette().tertiaryText)
        }
        .layoutWeight(1)
        .height(56)
        .borderRadius(12)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.toolbarBg('settings'))
        .onTouch((event: TouchEvent) => {
          this.onToolbarTouch('settings', event);
        })
        .id('settingsBtn')
        .accessibilityText('阅读设置')
        .onClick(() => {
          this.toolbarPressed = '';
          this.openReadingSheet();
        })
        Column({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(22)
            .fontColor([this.palette().secondaryText])
          Text('下一章')
            .fontSize(10)
            .fontColor(this.palette().tertiaryText)
        }
        .layoutWeight(1)
        .height(56)
        .borderRadius(12)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.toolbarBg('next'))
        .onTouch((event: TouchEvent) => {
          this.onToolbarTouch('next', event);
        })
        .id('nextChapter')
        .accessibilityText('下一章')
        .onClick(() => {
          this.toolbarPressed = '';
          this.goChapter(1);
        })
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      .constraintSize({ maxWidth: 720 })
      .alignSelf(ItemAlign.Center)
    }
    .width('100%')
    .backgroundColor(this.palette().surface)
  }

  @Builder
  ReadingSheet() {
    Column({ space: 14 }) {
      Row() {
        Text('阅读设置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().text)
        Blank()
        Text('完成')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
          .onClick(() => {
            this.readingSheet = false;
          })
      }
      .width('100%')

      Row({ space: 12 }) {
        Text('字号')
          .fontSize(13)
          .fontColor(this.palette().secondaryText)
          .width(44)
        Text('A−')
          .fontSize(15)
          .fontColor(this.palette().text)
          .id('fontMinus')
          .onClick(() => {
            this.adjustFont(-1);
          })
        Slider({ value: this.fontSize, min: 12, max: 32, step: 1, style: SliderStyle.OutSet })
          .layoutWeight(1)
          .selectedColor(this.palette().accent)
          .onChange((value: number, mode: SliderChangeMode) => {
            this.onSheetFontSize(value, mode);
          })
        Text('A+')
          .fontSize(19)
          .fontColor(this.palette().text)
          .id('fontPlus')
          .onClick(() => {
            this.adjustFont(1);
          })
      }
      .width('100%')

      Row({ space: 12 }) {
        Text('行距')
          .fontSize(13)
          .fontColor(this.palette().secondaryText)
          .width(44)
        Row({ space: 8 }) {
          ForEach([1.2, 1.5, 1.8], (ratio: number) => {
            Text(ratio.toFixed(1))
              .fontSize(14)
              .textAlign(TextAlign.Center)
              .width(56)
              .height(34)
              .borderRadius(10)
              .fontColor(this.lineHeightRatio === ratio ? this.palette().onAccent : this.palette().text)
              .backgroundColor(this.lineHeightRatio === ratio ? this.palette().accent : this.palette().field)
              .accessibilityText(`行距 ${ratio.toFixed(1)}`)
              .onClick(() => {
                this.selectSheetLineHeight(ratio);
              })
          }, (ratio: number) => ratio.toString())
        }
      }
      .width('100%')

      Row({ space: 12 }) {
        Text('主题')
          .fontSize(13)
          .fontColor(this.palette().secondaryText)
          .width(44)
        Row({ space: 18 }) {
          Column({ space: 4 }) {
            Circle()
              .width(32)
              .height(32)
              .fill('#FFFFFF')
              .stroke(this.theme === 'light' ? this.palette().accent : this.palette().cardBorder)
              .strokeWidth(this.theme === 'light' ? 2 : 1)
            Text('白').fontSize(11).fontColor(this.palette().tertiaryText)
          }
          .accessibilityText('主题 白')
          .onClick(() => {
            this.selectSheetTheme('light');
          })
          Column({ space: 4 }) {
            Circle()
              .width(32)
              .height(32)
              .fill('#F5EAD3')
              .stroke(this.theme === 'sepia' ? this.palette().accent : this.palette().cardBorder)
              .strokeWidth(this.theme === 'sepia' ? 2 : 1)
            Text('米黄').fontSize(11).fontColor(this.palette().tertiaryText)
          }
          .accessibilityText('主题 米黄')
          .onClick(() => {
            this.selectSheetTheme('sepia');
          })
          Column({ space: 4 }) {
            Circle()
              .width(32)
              .height(32)
              .fill('#121212')
              .stroke(this.theme === 'dark' ? this.palette().accent : this.palette().cardBorder)
              .strokeWidth(this.theme === 'dark' ? 2 : 1)
            Text('深色').fontSize(11).fontColor(this.palette().tertiaryText)
          }
          .accessibilityText('主题 深色')
          .onClick(() => {
            this.selectSheetTheme('dark');
          })
          Column({ space: 4 }) {
            Circle()
              .width(32)
              .height(32)
              .fill('#8A8A8A')
              .stroke(this.theme === 'system' ? this.palette().accent : this.palette().cardBorder)
              .strokeWidth(this.theme === 'system' ? 2 : 1)
            Text('跟随系统').fontSize(11).fontColor(this.palette().tertiaryText)
          }
          .accessibilityText('主题 跟随系统')
          .onClick(() => {
            this.selectSheetTheme('system');
          })
        }
      }
      .width('100%')

      Row() {
        Text('拼音注音')
          .fontSize(15)
          .fontColor(this.palette().text)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.pinyinOn })
          .id('sheetPinyinToggle')
          .selectedColor(this.palette().accent)
          .accessibilityText('拼音注音开关')
          .onChange((isOn: boolean) => {
            this.onSheetPinyinChange(isOn);
          })
      }
      .width('100%')

      Divider()
        .color(this.palette().divider)
        .width('100%')

      Row() {
        Text('更多设置（沉浸、关于）')
          .fontSize(14)
          .fontColor(this.palette().accent)
        Blank()
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(16)
          .fontColor([this.palette().tertiaryText])
      }
      .width('100%')
      .onClick(() => {
        this.readingSheet = false;
        this.pathStack.pushPathByName(Constants.ROUTE_SETTINGS, null);
      })
    }
    .width('100%')
    .padding({ left: Theme.CARD_PADDING, right: Theme.CARD_PADDING, top: 10, bottom: 16 })
    .alignItems(HorizontalAlign.Start)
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
      Text('章节加载失败')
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
