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
  /** 主色浅底：用于图标底托、标签、分组 chip、选中项的柔和背景。 */
  accentSoft: string;
  /** 输入框、未选中分段按钮、信息条等中性填充底色。 */
  field: string;
  /** 卡片描边：浅色主题极淡，深色主题用白色细线拉开层级。 */
  cardBorder: string;
  highlight: string;
  /** 卡片按压态底色（极轻），用于行/卡片的 stateStyles。 */
  pressed: string;
  /** 卡片柔和投影；深色主题使用透明阴影靠描边区分层级。 */
  cardShadow: ShadowOptions;
  /** 首页继续阅读主卡的强调渐变与配色。 */
  heroStart: string;
  heroEnd: string;
  heroText: string;
  heroMuted: string;
  heroButtonBg: string;
  heroDecor: string;
  heroShadow: ShadowOptions;
  /** 危险操作（删除分组等）。 */
  danger: string;
  dangerSoft: string;
}

const PALETTE_LIGHT: Palette = {
  background: '#F5F2EC',
  surface: '#FFFFFF',
  text: '#1F2328',
  secondaryText: '#5B6169',
  tertiaryText: '#98A0A8',
  divider: '#14000000',
  accent: '#3B6FE0',
  onAccent: '#FFFFFF',
  accentSoft: '#E8EFFC',
  field: '#F2F0EA',
  cardBorder: '#0F000000',
  highlight: '#FFF0B8',
  pressed: '#0D000000',
  cardShadow: { radius: 16, color: '#12322A1E', offsetX: 0, offsetY: 5 },
  heroStart: '#4C7CEA',
  heroEnd: '#2E5AC8',
  heroText: '#FFFFFF',
  heroMuted: '#DDE7FF',
  heroButtonBg: '#33FFFFFF',
  heroDecor: '#14FFFFFF',
  heroShadow: { radius: 20, color: '#333B6FE0', offsetX: 0, offsetY: 8 },
  danger: '#D0564C',
  dangerSoft: '#FBEAE8'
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
  accentSoft: '#EFE2C9',
  field: '#F0E4CD',
  cardBorder: '#1A3B2F1E',
  highlight: '#F7E3A1',
  pressed: '#153B2F1E',
  cardShadow: { radius: 16, color: '#1A5A400F', offsetX: 0, offsetY: 5 },
  heroStart: '#9B6D3E',
  heroEnd: '#754A25',
  heroText: '#FFF9EE',
  heroMuted: '#F0DFC6',
  heroButtonBg: '#33FFFFFF',
  heroDecor: '#14FFFFFF',
  heroShadow: { radius: 20, color: '#2E8B5E34', offsetX: 0, offsetY: 8 },
  danger: '#C4513F',
  dangerSoft: '#F3DDD2'
};

const PALETTE_DARK: Palette = {
  background: '#121316',
  surface: '#1B1D21',
  text: '#E8E9EB',
  secondaryText: '#A7ADB4',
  tertiaryText: '#767C85',
  divider: '#1FFFFFFF',
  accent: '#7EA5FF',
  onAccent: '#10141C',
  accentSoft: '#232E48',
  field: '#25282D',
  cardBorder: '#24FFFFFF',
  highlight: '#3C3520',
  pressed: '#14FFFFFF',
  cardShadow: { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 },
  heroStart: '#34497B',
  heroEnd: '#1F2D50',
  heroText: '#F4F7FD',
  heroMuted: '#B9C6E0',
  heroButtonBg: '#26FFFFFF',
  heroDecor: '#10FFFFFF',
  heroShadow: { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 },
  danger: '#F07A70',
  dangerSoft: '#3A2321'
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
  /** 卡片 / 弹层统一圆角。 */
  static readonly RADIUS_CARD: number = 18;
  /** 卡片内次级块统一圆角。 */
  static readonly RADIUS_INNER: number = 12;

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
