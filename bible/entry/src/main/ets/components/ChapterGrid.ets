import { Palette, Theme } from '../common/Theme';

// FR-7：章号格在 720vp 限宽内居中，列数随断点变化（sm 6 / md 8 / lg 10）
const GRID_MAX_WIDTH = 720;

@Component
export struct ChapterGrid {
  chapters: number[] = [];
  currentChapter: number = 0;
  unitLabel: string = '章';
  onSelect: (chapter: number) => void = (chapter: number) => {
  };

  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  /** 在读章号使用 accent 柔光投影，未选中章号不投影。 */
  private chipShadow(selected: boolean): ShadowOptions {
    if (!selected) {
      return { radius: 0, color: Theme.TRANSPARENT, offsetX: 0, offsetY: 0 };
    }
    return { radius: 8, color: '#333B6FE0', offsetX: 0, offsetY: 3 };
  }

  build() {
    this.Content();
  }

  @Builder
  Content() {
    Scroll() {
      GridRow({ columns: { sm: 6, md: 8, lg: 10 }, gutter: { x: 8, y: 8 } }) {
        ForEach(this.chapters, (chapter: number) => {
          GridCol({ span: 1 }) {
            Text(chapter.toString())
              .fontSize(15)
              .fontWeight(chapter === this.currentChapter ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(chapter === this.currentChapter ? this.palette().onAccent : this.palette().text)
              .textAlign(TextAlign.Center)
              .width('100%')
              .height(46)
              .borderRadius(14)
              .backgroundColor(chapter === this.currentChapter ? this.palette().accent : this.palette().surface)
              .border({
                width: chapter === this.currentChapter ? 0 : 0.5,
                color: this.palette().cardBorder
              })
              .shadow(this.chipShadow(chapter === this.currentChapter))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .accessibilityText(`第 ${chapter} ${this.unitLabel}`)
              .accessibilityDescription(chapter === this.currentChapter ? '当前章' : '')
              .onClick(() => {
                this.onSelect(chapter);
              })
          }
        }, (chapter: number) => chapter.toString())
      }
      .width('100%')
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 10, bottom: 20 })
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: GRID_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Fade)
  }
}
