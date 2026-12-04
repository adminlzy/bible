import { Palette, Theme } from '../common/Theme';
import { PlaybackSnapshot, TtsState } from '../model/PlaybackState';

/**
 * 迷你朗读播放条：纯 UI，状态与动作全部由宿主（ReaderView）通过 snapshot / 回调驱动。
 * 位置：正文 ChapterSwiper 与底部工具栏之间。
 */
@Component
export struct PlaybackBar {
  @Prop snapshot: PlaybackSnapshot;
  onToggle: () => void = () => {};
  onPrev: () => void = () => {};
  onNext: () => void = () => {};
  onClose: () => void = () => {};

  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  private statusText(): string {
    const snapshot = this.snapshot;
    if (snapshot.state === TtsState.Starting) {
      return '准备朗读…';
    }
    if (snapshot.state === TtsState.Paused) {
      return `已暂停 · 第 ${snapshot.verse}/${snapshot.total} 节`;
    }
    return `第 ${snapshot.verse}/${snapshot.total} 节`;
  }

  private statusA11y(): string {
    const snapshot = this.snapshot;
    if (snapshot.state === TtsState.Starting) {
      return '正在准备朗读';
    }
    const prefix = snapshot.state === TtsState.Paused ? '已暂停，' : '正在朗读，';
    return `${prefix}第 ${snapshot.verse} 节，共 ${snapshot.total} 节`;
  }

  private playingGlyph(): Resource {
    return this.snapshot.state === TtsState.Paused
      ? $r('sys.symbol.play_fill')
      : $r('sys.symbol.pause_fill');
  }

  private toggleA11y(): string {
    return this.snapshot.state === TtsState.Paused ? '继续朗读' : '暂停朗读';
  }

  build() {
    Row() {
      if (this.snapshot.state === TtsState.Error) {
        Text(this.snapshot.errorText)
          .fontSize(14)
          .fontColor(this.palette().secondaryText)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .padding({ left: 16, right: 8 })
          .id('playbackError')
          .accessibilityText(this.snapshot.errorText)
          .accessibilityLevel('yes')
      } else {
        Text(this.statusText())
          .fontSize(13)
          .fontColor(this.palette().secondaryText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .padding({ left: 16, right: 8 })
          .id('playbackStatus')
          .accessibilityText(this.statusA11y())
        Row() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([this.palette().secondaryText])
        }
        .width(40)
        .height(40)
        .justifyContent(FlexAlign.Center)
        .id('playPrevVerse')
        .accessibilityText('上一节')
        .onClick(() => {
          this.onPrev();
        })
        Row() {
          SymbolGlyph(this.playingGlyph())
            .fontSize(26)
            .fontColor([this.palette().accent])
        }
        .width(44)
        .height(44)
        .justifyContent(FlexAlign.Center)
        .id('playbackToggle')
        .accessibilityText(this.toggleA11y())
        .onClick(() => {
          this.onToggle();
        })
        Row() {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(20)
            .fontColor([this.palette().secondaryText])
        }
        .width(40)
        .height(40)
        .justifyContent(FlexAlign.Center)
        .id('playNextVerse')
        .accessibilityText('下一节')
        .onClick(() => {
          this.onNext();
        })
      }
      Row() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(18)
          .fontColor([this.palette().tertiaryText])
      }
      .width(40)
      .height(40)
      .margin({ right: 8 })
      .justifyContent(FlexAlign.Center)
      .id('playbackClose')
      .accessibilityText('关闭朗读')
      .onClick(() => {
        this.onClose();
      })
    }
    .width('100%')
    .height(56)
    .constraintSize({ maxWidth: 720 })
    .alignSelf(ItemAlign.Center)
    .backgroundColor(this.palette().surface)
    .border({ width: { top: 0.5 }, color: this.palette().divider })
    .id('playbackBar')
    .accessibilityText('朗读控制条')
    .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
  }
}
