import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { ensureDatabase } from '../data/Database';
import { SettingsStore } from '../data/SettingsStore';

const DOMAIN = 0x0000;
const KEY_IS_DARK = 'theme.isDark';
const STORE_NAME = 'bible_settings';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    SettingsStore.ensureDefaults();
    // 兜底初值：init 完成前保证 AppStorage 有 false，init 完成后会写入持久化值
    AppStorage.setOrCreate(SettingsStore.KEY_IMMERSIVE, false);
    SettingsStore.init(this.context).catch((e: Error) => {
      hilog.error(DOMAIN, 'testTag', 'Settings init failed: %{public}s', e.message);
    });
    this.syncDarkMode(this.context.config);
    AppStorage.setOrCreate('progress.flushRequest', 0);
    AppStorage.setOrCreate('reader.position', '');
    AppStorage.setOrCreate('bookmarks.changed', 0);
    AppStorage.setOrCreate('home.refresh', 0);
    ensureDatabase(this.context).catch((e: Error) => {
      hilog.error(DOMAIN, 'testTag', 'Database preload failed: %{public}s', e.message);
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    this.syncDarkMode(newConfig);
  }

  /** 把系统深浅色写入 AppStorage，供页面 @StorageProp('theme.isDark') 响应。 */
  private syncDarkMode(config: Configuration): void {
    const isDark: boolean = config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate(KEY_IS_DARK, isDark);
    hilog.info(DOMAIN, 'testTag', 'theme.isDark -> %{public}s', isDark ? 'true' : 'false');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      this.restoreImmersive(windowStage);
    });

    let theme = 'system';
    try {
      const store = preferences.getPreferencesSync(this.context, { name: STORE_NAME });
      theme = store.getSync(SettingsStore.KEY_THEME, 'system') as string;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'testTag', 'read theme failed: %{public}s', err.message);
    }
    this.applyAppColorMode(theme);
  }

  /** 让系统组件（状态栏图标、NavDestination 标题栏）跟随应用主题，而非系统主题。 */
  applyAppColorMode(theme: string): void {
    let mode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    if (theme === 'dark') {
      mode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } else if (theme === 'light' || theme === 'sepia') {
      mode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    try {
      this.context.getApplicationContext().setColorMode(mode);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  /** 启动时读取已保存的沉浸开关并立即应用到主窗口；读取失败时保持默认（不隐藏系统栏）。 */
  private restoreImmersive(windowStage: window.WindowStage): void {
    let immersive = false;
    try {
      const store = preferences.getPreferencesSync(this.context, { name: STORE_NAME });
      immersive = store.getSync(SettingsStore.KEY_IMMERSIVE, false) as boolean;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'testTag', 'read immersive failed: %{public}s', err.message);
    }
    AppStorage.setOrCreate(SettingsStore.KEY_IMMERSIVE, immersive === true);
    try {
      this.applyImmersive(windowStage.getMainWindowSync(), immersive === true);
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'testTag', 'apply immersive failed: %{public}s', err.message);
    }
  }

  /** 沉浸开：全屏布局并隐藏状态栏/导航条；关：恢复系统栏。 */
  private applyImmersive(win: window.Window, immersive: boolean): void {
    const bars: Array<'status' | 'navigation'> = immersive ? [] : ['status', 'navigation'];
    win.setWindowLayoutFullScreen(immersive).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'testTag', 'setWindowLayoutFullScreen failed: %{public}s', err.message);
    });
    win.setWindowSystemBarEnable(bars).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'testTag', 'setWindowSystemBarEnable failed: %{public}s', err.message);
    });
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
    AppStorage.setOrCreate('progress.flushRequest', Date.now());
  }
}