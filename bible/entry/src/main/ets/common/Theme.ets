/**
 * 主题配色：集中管理白 / 米黄 / 深色三套色板，页面同时读取
 * AppStorage 'settings.theme'（light | sepia | dark | system）与 'theme.isDark'（系统深浅色）。
 * palette() 返回模块级常量引用，不产生额外对象分配。
 */

export interface Palette {
  background: string;
  surface: string;
  text: string;
  secondaryText: string;
  tertiaryText: string;
  divider: string;
  accent: string;
  onAccent: string;
  highlight: string;
  /** 卡片按压态底色（极轻），用于行/卡片的 stateStyles。 */
  pressed: string;
  /** 卡片柔和投影；深色主题使用透明阴影靠描边区分层级。 */
  cardShadow: ShadowOptions;
}

const PALETTE_LIGHT: Palette = {
  background: '#F6F4EF',
  surface: '#FFFFFF',
  text: '#22262B',
  secondaryText: '#5B6169',
  tertiaryText: '#98A0A8',
  divider: '#14000000',
  accent: '#3B6FE0',
  onAccent: '#FFFFFF',
  highlight: '#FFF0B8',
  pressed: '#0D000000',
  cardShadow: { radius: 16, color: '#12322A1E', offsetX: 0, offsetY: 5 }
};

const PALETTE_SEPIA: Palette = {
  background: '#F2E7CF',
  surface: '#FBF4E3',
  text: '#42341F',
  secondaryText: '#75633F',
  tertiaryText: '#A08D68',
  divider: '#263B2F1E',
  accent: '#8B5E34',
  onAccent: '#FFFFFF',
  highlight: '#F7E3A1',
  pressed: '#153B2F1E',
  cardShadow: { radius: 16, color: '#1A5A400F', offsetX: 0, offsetY: 5 }
};

const PALETTE_DARK: Palette = {
  background: '#141517',
  surface: '#1D1F23',
  text: '#E8E9EB',
  secondaryText: '#A7ADB4',
  tertiaryText: '#767C85',
  divider: '#1FFFFFFF',
  accent: '#7AA2FF',
  onAccent: '#10141C',
  highlight: '#3C3520',
  pressed: '#14FFFFFF',
  cardShadow: { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
};

export class Theme {
  static readonly MODE_LIGHT: string = 'light';
  static readonly MODE_SEPIA: string = 'sepia';
  static readonly MODE_DARK: string = 'dark';
  static readonly MODE_SYSTEM: string = 'system';

  /** 页面统一左右留白（标题、卡片、列表外边缘均对齐此值）。 */
  static readonly PAGE_PADDING: number = 16;
  /** 卡片内部统一左右留白。 */
  static readonly CARD_PADDING: number = 16;

  /** 未选中胶囊 / 章号格的半透明中性底，浅色与深色下均可见。 */
  static readonly UNSELECTED_BG: string = '#14808080';
  static readonly TRANSPARENT: string = '#00000000';

  static palette(mode: string, isDark: boolean): Palette {
    if (mode === Theme.MODE_LIGHT) {
      return PALETTE_LIGHT;
    }
    if (mode === Theme.MODE_SEPIA) {
      return PALETTE_SEPIA;
    }
    if (mode === Theme.MODE_DARK) {
      return PALETTE_DARK;
    }
    // 'system' 及任何非法值均回落为跟随系统
    return isDark ? PALETTE_DARK : PALETTE_LIGHT;
  }
}
