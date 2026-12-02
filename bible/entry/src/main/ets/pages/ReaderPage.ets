import { ReaderView } from '../components/ReaderView';
import { ReaderParams } from '../model/RouteParams';

@Component
export struct ReaderPage {
  pathStack: NavPathStack = new NavPathStack();
  params: ReaderParams = { bookId: 1, chapter: 1 };

  build() {
    NavDestination() {
      ReaderView({
        bookId: this.params.bookId,
        chapter: this.params.chapter,
        verse: this.params.verse ?? 0,
        showBack: true,
        pathStack: this.pathStack
      })
    }
    .hideTitleBar(true)
  }
}
