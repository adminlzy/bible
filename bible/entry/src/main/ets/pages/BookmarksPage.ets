import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';
import { LoadStatus } from '../common/LoadStatus';
import { Palette, Theme } from '../common/Theme';
import { BookmarkCard } from '../components/BookmarkCard';
import { BookmarkRepository } from '../data/BookmarkRepository';
import { ensureDatabase } from '../data/Database';
import { BookmarkItem } from '../model/Bookmark';
import { ReaderParams } from '../model/RouteParams';

const DOMAIN = 0x0000;
// FR-7：列表内容最大宽度，平板/横屏下居中，页面背景仍全宽
const CONTENT_MAX_WIDTH = 720;

@Component
export struct BookmarksPage {
  pathStack: NavPathStack = new NavPathStack();

  @State status: LoadStatus = LoadStatus.Loading;
  @State errorMsg: string = '';
  @State items: BookmarkItem[] = [];
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;

  private repo: BookmarkRepository | undefined = undefined;

  aboutToAppear(): void {
    this.load();
  }

  async load(): Promise<void> {
    this.status = LoadStatus.Loading;
    this.errorMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.repo = new BookmarkRepository(await ensureDatabase(context));
      this.items = await this.repo.list();
      this.status = LoadStatus.Ready;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'load failed: %{public}s', err.message);
      this.errorMsg = err.message;
      this.status = LoadStatus.Error;
    }
  }

  openBookmark(item: BookmarkItem): void {
    const params: ReaderParams = { bookId: item.bookId, chapter: item.chapter, verse: item.verse };
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  deleteBookmark(item: BookmarkItem): void {
    if (this.repo === undefined) {
      return;
    }
    this.repo.removeById(item.id).then(() => {
      AppStorage.setOrCreate('bookmarks.changed', Date.now());
      this.load();
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'delete failed: %{public}s', err.message);
    });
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
        } else if (this.items.length === 0) {
          this.EmptyView()
        } else {
          Column() {
            Text(`共 ${this.items.length} 条书签`)
              .fontSize(12)
              .fontColor(this.palette().tertiaryText)
              .width('100%')
              .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 6, bottom: 2 })
              .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
              .alignSelf(ItemAlign.Center)
            List({ space: 10 }) {
              ForEach(this.items, (item: BookmarkItem) => {
                ListItem() {
                  BookmarkCard({
                    item: item,
                    showDelete: true,
                    onOpen: (target: BookmarkItem) => {
                      this.openBookmark(target);
                    },
                    onDelete: (target: BookmarkItem) => {
                      this.deleteBookmark(target);
                    }
                  })
                }
              }, (item: BookmarkItem) => item.id.toString())
            }
            .width('100%')
            .layoutWeight(1)
            .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 12, bottom: 16 })
            .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
            .alignSelf(ItemAlign.Center)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Fade)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.palette().background)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().background)
    }
    .title('书签')
    .backgroundColor(this.palette().background)
    .onShown(() => {
      if (this.status === LoadStatus.Ready) {
        this.load();
      }
    })
  }

  @Builder
  EmptyView() {
    Column({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.bookmark'))
        .fontSize(40)
        .fontColor([this.palette().tertiaryText])
        .margin({ bottom: 2 })
      Text('还没有书签')
        .fontSize(16)
        .fontColor(this.palette().secondaryText)
      Text('长按经文即可添加书签')
        .fontSize(13)
        .fontColor(this.palette().tertiaryText)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  LoadingView() {
    Column({ space: 16 }) {
      LoadingProgress()
        .width(48)
        .height(48)
      Text('正在加载书签…')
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
      Text('书签加载失败')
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
