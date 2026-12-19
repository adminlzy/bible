import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Palette, Theme } from '../common/Theme';
import { SettingsStore } from '../data/SettingsStore';

const DOMAIN = 0x0000;

// FR-7：设置内容最大宽度，平板/横屏下居中，页面背景仍全宽
const CONTENT_MAX_WIDTH = 720;

interface ThemeOption {
  value: string;
  label: string;
}

interface AboutRow {
  label: string;
  value: string;
}

const LINE_HEIGHTS: number[] = [1.2, 1.5, 1.8];

const THEME_OPTIONS: ThemeOption[] = [
  { value: 'light', label: '白' },
  { value: 'sepia', label: '米黄' },
  { value: 'dark', label: '深色' },
  { value: 'system', label: '跟随系统' }
];

const ABOUT_ROWS: AboutRow[] = [
  { label: '应用名', value: '圣经阅读' },
  { label: '版本', value: '0.1.0' },
  { label: '经文', value: '和合本（经典版，简体）' },
  { label: '数据来源', value: 'seven1m/open-bibles · chi-cuv-simp.usfx.xml' },
  { label: '许可', value: '公有领域' },
  { label: '规模', value: '66 卷 · 1189 章 · 31,100 节' },
  { label: '隐私', value: '纯离线，不收集任何数据' }
];

@Component
export struct SettingsPage {
  @StorageLink('settings.fontSize') fontSize: number = 17;
  @StorageLink('settings.lineHeight') lineHeight: number = 1.5;
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageLink('settings.immersive') immersive: boolean = false;
  @StorageLink('settings.pinyin') pinyinOn: boolean = false;
  @StorageLink('settings.tts.autoNext') autoNext: boolean = true;
  @StorageProp('theme.isDark') isDark: boolean = false;

  private context: common.UIAbilityContext | undefined = undefined;

  aboutToAppear(): void {
    this.context = this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  onFontSizeChange(value: number, mode: SliderChangeMode): void {
    const next = Math.round(value);
    AppStorage.setOrCreate(SettingsStore.KEY_FONT_SIZE, next);
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.persist(SettingsStore.KEY_FONT_SIZE, next);
    }
  }

  selectLineHeight(ratio: number): void {
    AppStorage.setOrCreate(SettingsStore.KEY_LINE_HEIGHT, ratio);
    this.persist(SettingsStore.KEY_LINE_HEIGHT, ratio);
  }

  onPinyinChange(isOn: boolean): void {
    AppStorage.setOrCreate(SettingsStore.KEY_PINYIN, isOn);
    this.persist(SettingsStore.KEY_PINYIN, isOn);
  }

  onTtsAutoNextChange(isOn: boolean): void {
    AppStorage.setOrCreate(SettingsStore.KEY_TTS_AUTO_NEXT, isOn);
    this.persist(SettingsStore.KEY_TTS_AUTO_NEXT, isOn);
  }

  selectTheme(value: string): void {
    AppStorage.setOrCreate(SettingsStore.KEY_THEME, value);
    this.persist(SettingsStore.KEY_THEME, value);
    this.applyAppColorMode(value);
  }

  /** 让状态栏图标与原生标题栏跟随应用主题，而不是系统主题。 */
  private applyAppColorMode(theme: string): void {
    const context = this.context;
    if (context === undefined) {
      return;
    }
    let mode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    if (theme === 'dark') {
      mode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } else if (theme === 'light' || theme === 'sepia') {
      mode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    try {
      context.getApplicationContext().setColorMode(mode);
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'SettingsPage', 'setColorMode failed: %{public}s', err.message);
    }
  }

  onImmersiveChange(isOn: boolean): void {
    AppStorage.setOrCreate(SettingsStore.KEY_IMMERSIVE, isOn);
    this.persist(SettingsStore.KEY_IMMERSIVE, isOn);
    this.applyImmersive(isOn);
  }

  /** 立即把沉浸开关应用到主窗口：开则全屏布局并隐藏系统栏，关则恢复。 */
  private applyImmersive(immersive: boolean): void {
    const context = this.context;
    if (context === undefined) {
      hilog.warn(DOMAIN, 'SettingsPage', 'immersive skipped: no ability context');
      return;
    }
    try {
      const mainWindow = context.windowStage.getMainWindowSync();
      const bars: Array<'status' | 'navigation'> = immersive ? [] : ['status', 'navigation'];
      mainWindow.setWindowLayoutFullScreen(immersive).catch((e: Object) => {
        const err = e as Error;
        hilog.error(DOMAIN, 'SettingsPage', 'setWindowLayoutFullScreen failed: %{public}s', err.message);
      });
      mainWindow.setWindowSystemBarEnable(bars).catch((e: Object) => {
        const err = e as Error;
        hilog.error(DOMAIN, 'SettingsPage', 'setWindowSystemBarEnable failed: %{public}s', err.message);
      });
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'SettingsPage', 'apply immersive failed: %{public}s', err.message);
    }
  }

  themeLabel(): string {
    const option = THEME_OPTIONS.find((item: ThemeOption) => item.value === this.theme);
    return option !== undefined ? option.label : '跟随系统';
  }

  persist(key: string, value: preferences.ValueType): void {
    const context = this.context;
    if (context === undefined) {
      return;
    }
    SettingsStore.save(context, key, value).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'SettingsPage', 'persist failed: %{public}s', err.message);
    });
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  private themeSwatch(value: string): string {
    if (value === 'light') {
      return '#FFFFFF';
    }
    if (value === 'sepia') {
      return '#F5EAD3';
    }
    if (value === 'dark') {
      return '#1B1D21';
    }
    return '#9AA3AE';
  }

  build() {
    this.Content();
  }

  @Builder
  Content() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          // 阅读
          Column() {
            this.SectionTitle('阅读')
            Column() {
              Row() {
                Text('字号')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().text)
                Blank()
                Text(`${Math.round(this.fontSize)}`)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().accent)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(8)
                  .backgroundColor(this.palette().accentSoft)
              }
              .width('100%')
              Slider({ value: this.fontSize, min: 12, max: 32, step: 1, style: SliderStyle.OutSet })
                .width('100%')
                .margin({ top: 4 })
                .selectedColor(this.palette().accent)
                .accessibilityText('字号')
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.onFontSizeChange(value, mode);
                })
              Divider()
                .color(this.palette().divider)
                .margin({ top: 8, bottom: 12 })
              Row() {
                Text('行距')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().text)
                Blank()
                Text(this.lineHeight.toFixed(1))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().accent)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(8)
                  .backgroundColor(this.palette().accentSoft)
              }
              .width('100%')
              Row({ space: 8 }) {
                ForEach(LINE_HEIGHTS, (ratio: number) => {
                  Text(ratio.toFixed(1))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.lineHeight === ratio ? this.palette().onAccent : this.palette().secondaryText)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .height(44)
                    .borderRadius(12)
                    .backgroundColor(this.lineHeight === ratio ? this.palette().accent : this.palette().field)
                    .border({
                      width: 0.5,
                      color: this.lineHeight === ratio ? Theme.TRANSPARENT : this.palette().cardBorder
                    })
                    .accessibilityText(`行距 ${ratio.toFixed(1)}`)
                    .onClick(() => {
                      this.selectLineHeight(ratio);
                    })
                }, (ratio: number) => ratio.toString())
              }
              .width('100%')
              .margin({ top: 10 })
              Divider()
                .color(this.palette().divider)
                .margin({ top: 12, bottom: 12 })
              Row() {
                Column({ space: 2 }) {
                  Text('拼音注音')
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().text)
                  Text('经文逐字显示拼音（仅阅读页）')
                    .fontSize(12)
                    .fontColor(this.palette().tertiaryText)
                }
                .alignItems(HorizontalAlign.Start)
                Blank()
                Toggle({ type: ToggleType.Switch, isOn: this.pinyinOn })
                  .id('pinyinToggle')
                  .selectedColor(this.palette().accent)
                  .accessibilityText('拼音注音开关')
                  .onChange((isOn: boolean) => {
                    this.onPinyinChange(isOn);
                  })
              }
              .width('100%')
              Divider()
                .color(this.palette().divider)
                .margin({ top: 12, bottom: 12 })
              Row() {
                Text('沉浸阅读')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().text)
                Blank()
                Toggle({ type: ToggleType.Switch, isOn: this.immersive })
                  .id('immersiveToggle')
                  .selectedColor(this.palette().accent)
                  .accessibilityText('沉浸阅读开关')
                  .onChange((isOn: boolean) => {
                    this.onImmersiveChange(isOn);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(Theme.CARD_PADDING)
            .borderRadius(Theme.RADIUS_CARD)
            .backgroundColor(this.palette().surface)
            .border({ width: 0.5, color: this.palette().cardBorder })
            .shadow(this.palette().cardShadow)
          }
          .width('100%')

          // 朗读
          Column() {
            this.SectionTitle('朗读')
            Column() {
              Row() {
                Column({ space: 2 }) {
                  Text('连续朗读下一章')
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().text)
                  Text('本章读完后自动进入下一章')
                    .fontSize(12)
                    .fontColor(this.palette().tertiaryText)
                }
                .alignItems(HorizontalAlign.Start)
                Blank()
                Toggle({ type: ToggleType.Switch, isOn: this.autoNext })
                  .id('ttsAutoNextToggle')
                  .selectedColor(this.palette().accent)
                  .accessibilityText('连续朗读下一章开关')
                  .onChange((isOn: boolean) => {
                    this.onTtsAutoNextChange(isOn);
                  })
              }
              .width('100%')
              Divider()
                .color(this.palette().divider)
                .margin({ top: 12, bottom: 12 })
              Text('音色 聆小珊（女声） · 语速 固定')
                .fontSize(13)
                .fontColor(this.palette().secondaryText)
                .width('100%')
                .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                .borderRadius(10)
                .backgroundColor(this.palette().field)
                .accessibilityText('音色 聆小珊，女声，语速固定')
            }
            .width('100%')
            .padding(Theme.CARD_PADDING)
            .borderRadius(Theme.RADIUS_CARD)
            .backgroundColor(this.palette().surface)
            .border({ width: 0.5, color: this.palette().cardBorder })
            .shadow(this.palette().cardShadow)
          }
          .width('100%')

          // 外观
          Column() {
            this.SectionTitle('外观')
            Column() {
              Row() {
                Text('主题')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().text)
                Blank()
                Text(this.themeLabel())
                  .fontSize(12)
                  .fontColor(this.palette().secondaryText)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(8)
                  .backgroundColor(this.palette().field)
              }
              .width('100%')
              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
                ForEach(THEME_OPTIONS, (option: ThemeOption) => {
                  Row({ space: 8 }) {
                    Circle()
                      .width(14)
                      .height(14)
                      .fill(this.themeSwatch(option.value))
                      .stroke(this.palette().divider)
                      .strokeWidth(0.5)
                    Text(option.label)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.theme === option.value ? this.palette().accent : this.palette().text)
                  }
                  .justifyContent(FlexAlign.Center)
                  .width('48%')
                  .height(48)
                  .borderRadius(14)
                  .margin({ top: 8 })
                  .backgroundColor(this.theme === option.value ? this.palette().accentSoft : this.palette().field)
                  .border({
                    width: this.theme === option.value ? 1.2 : 0.5,
                    color: this.theme === option.value ? this.palette().accent : this.palette().cardBorder
                  })
                  .accessibilityGroup(true)
                  .accessibilityText(`主题 ${option.label}`)
                  .onClick(() => {
                    this.selectTheme(option.value);
                  })
                }, (option: ThemeOption) => option.value)
              }
              .width('100%')
              .margin({ top: 2 })
            }
            .width('100%')
            .padding(Theme.CARD_PADDING)
            .borderRadius(Theme.RADIUS_CARD)
            .backgroundColor(this.palette().surface)
            .border({ width: 0.5, color: this.palette().cardBorder })
            .shadow(this.palette().cardShadow)
          }
          .width('100%')

          // 关于
          Column() {
            this.SectionTitle('关于')
            Column() {
              ForEach(ABOUT_ROWS, (row: AboutRow, index: number) => {
                Column() {
                  Row({ space: 12 }) {
                    Text(row.label)
                      .fontSize(13)
                      .fontColor(this.palette().tertiaryText)
                      .width(68)
                    Text(row.value)
                      .fontSize(14)
                      .fontColor(this.palette().text)
                      .lineHeight(20)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                  .padding({ top: 8, bottom: 8 })
                  if (index < ABOUT_ROWS.length - 1) {
                    Divider()
                      .color(this.palette().divider)
                  }
                }
                .width('100%')
              }, (row: AboutRow) => row.label)
            }
            .width('100%')
            .padding(Theme.CARD_PADDING)
            .borderRadius(Theme.RADIUS_CARD)
            .backgroundColor(this.palette().surface)
            .border({ width: 0.5, color: this.palette().cardBorder })
            .shadow(this.palette().cardShadow)
          }
          .width('100%')

          Text('圣经阅读 · 0.1.0')
            .fontSize(12)
            .fontColor(this.palette().tertiaryText)
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 8, bottom: 24 })
        }
        .width('100%')
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 8, bottom: 8 })
        .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().background)
      .scrollBar(BarState.Off)
    }
    .title('设置')
    .backgroundColor(this.palette().background)
  }

  @Builder
  SectionTitle(text: string) {
    Row({ space: 7 }) {
      Row()
        .width(3)
        .height(12)
        .borderRadius(1.5)
        .backgroundColor(this.palette().accent)
      Text(text)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().secondaryText)
        .letterSpacing(1)
    }
    .width('100%')
    .padding({ top: 10, bottom: 8 })
  }
}
