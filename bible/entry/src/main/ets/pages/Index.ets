import { Constants } from '../common/Constants';
import { Palette, Theme } from '../common/Theme';
import { ChaptersParams, ReaderParams } from '../model/RouteParams';
import { BooksPage } from './BooksPage';
import { BookmarksPage } from './BookmarksPage';
import { ChaptersPage } from './ChaptersPage';
import { HomePage } from './HomePage';
import { ReaderPage } from './ReaderPage';
import { SearchPage } from './SearchPage';
import { SettingsPage } from './SettingsPage';

@Entry
@Component
struct Index {
  private pathStack: NavPathStack = new NavPathStack();
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  @Builder
  PageMap(name: string, param: object) {
    if (name === Constants.ROUTE_BOOKS) {
      BooksPage({ pathStack: this.pathStack })
    } else if (name === Constants.ROUTE_BOOKMARKS) {
      BookmarksPage({ pathStack: this.pathStack })
    } else if (name === Constants.ROUTE_SETTINGS) {
      SettingsPage()
    } else if (name === Constants.ROUTE_SEARCH) {
      SearchPage({ pathStack: this.pathStack })
    } else if (name === Constants.ROUTE_CHAPTERS) {
      ChaptersPage({ pathStack: this.pathStack, bookId: (param as ChaptersParams).bookId })
    } else if (name === Constants.ROUTE_READER) {
      ReaderPage({ pathStack: this.pathStack, params: param as ReaderParams })
    }
  }

  build() {
    Navigation(this.pathStack) {
      HomePage({ pathStack: this.pathStack })
    }
    .navDestination(this.PageMap)
    .mode(NavigationMode.Stack)
    .hideTitleBar(true)
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().background)
    // 仅延伸绘制到状态栏/导航区，页面内容仍保持在安全区内
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
