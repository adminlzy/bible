import { common2D, drawing } from '@kit.ArkGraphics2D';
import { deviceInfo } from '@kit.BasicServicesKit';
import { Palette, Theme } from '../common/Theme';

/**
 * 逐字注音排版：每个字格宽固定为 1em，拼音在字格上方居中绘制、允许轻微溢出到相邻字格，
 * 折行、标点避头尾由 Text 的段落排版处理。标点并入前一字所在的 Span，保证不会出现在行首。
 */

interface RubyUnit {
  /** 首个字符 + 紧随其后的无拼音字符（标点等）。 */
  chars: string;
  /** 拼音；行首标点等无拼音单元为空串。 */
  py: string;
}

interface RubyGlyph {
  blob: drawing.TextBlob;
  width: number;
  ascent: number;
  descent: number;
}

const GLYPH_CACHE: Map<string, RubyGlyph> = new Map<string, RubyGlyph>();
const BRUSH_CACHE: Map<string, drawing.Brush> = new Map<string, drawing.Brush>();
const GLYPH_CACHE_LIMIT = 8000;
// textToGlyphsWithFallback 自 API 26.0.1 提供，低版本设备跳过回退（仅影响扩展区生僻字）
const SUPPORTS_FALLBACK: boolean = deviceInfo.sdkApiVersion >= 26;

function toChars(text: string): string[] {
  const out: string[] = [];
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      out.push(text.substring(i, i + 2));
      i++;
    } else {
      out.push(text.charAt(i));
    }
  }
  return out;
}

function parseColor(hex: string): common2D.Color {
  let value = hex;
  if (value.startsWith('#')) {
    value = value.substring(1);
  }
  if (value.length === 6) {
    value = `FF${value}`;
  }
  return {
    alpha: parseInt(value.substring(0, 2), 16),
    red: parseInt(value.substring(2, 4), 16),
    green: parseInt(value.substring(4, 6), 16),
    blue: parseInt(value.substring(6, 8), 16)
  };
}

function brushFor(color: string): drawing.Brush {
  let brush = BRUSH_CACHE.get(color);
  if (brush !== undefined) {
    return brush;
  }
  brush = new drawing.Brush();
  brush.setColor(parseColor(color));
  BRUSH_CACHE.set(color, brush);
  return brush;
}

/** 单字在默认字体缺字形时，返回可绘制该字的系统回退字体。 */
function fallbackTypeface(font: drawing.Font, text: string): drawing.Typeface | undefined {
  if (!SUPPORTS_FALLBACK || toChars(text).length !== 1) {
    return undefined;
  }
  const glyphIds = font.textToGlyphs(text);
  if (glyphIds.length === 0 || glyphIds[0] !== 0) {
    return undefined;
  }
  const infos = font.textToGlyphsWithFallback(text);
  for (let i = 0; i < infos.length; i++) {
    if (infos[i].glyphIds.length > 0 && infos[i].glyphIds[0] !== 0) {
      return infos[i].typeface;
    }
  }
  return undefined;
}

function glyphFor(text: string, fontPx: number): RubyGlyph {
  const key = `${fontPx.toFixed(1)}|${text}`;
  const cached = GLYPH_CACHE.get(key);
  if (cached !== undefined) {
    return cached;
  }
  const font = new drawing.Font();
  font.setSize(fontPx);
  const fallback = fallbackTypeface(font, text);
  if (fallback !== undefined) {
    font.setTypeface(fallback);
  }
  const metrics = font.getMetrics();
  const glyph: RubyGlyph = {
    blob: drawing.TextBlob.makeFromString(text, font, drawing.TextEncoding.TEXT_ENCODING_UTF8),
    width: font.measureText(text, drawing.TextEncoding.TEXT_ENCODING_UTF8),
    ascent: Math.abs(metrics.ascent),
    descent: Math.abs(metrics.descent)
  };
  if (GLYPH_CACHE.size >= GLYPH_CACHE_LIMIT) {
    GLYPH_CACHE.clear();
  }
  GLYPH_CACHE.set(key, glyph);
  return glyph;
}

class RubySpan extends CustomSpan {
  private charList: string[];
  private py: string;
  private cellVp: number;
  private bodyPx: number;
  private pyPx: number;
  private pyLinePx: number;
  private bodyLinePx: number;
  private heightVp: number;
  private textColor: string;
  private pyColor: string;
  private ui: UIContext;

  constructor(chars: string, py: string, fontSizeVp: number, lineRatio: number,
    textColor: string, pyColor: string, ui: UIContext) {
    super();
    this.charList = toChars(chars);
    this.py = py;
    this.cellVp = fontSizeVp;
    this.textColor = textColor;
    this.pyColor = pyColor;
    this.ui = ui;
    this.bodyPx = ui.vp2px(fontSizeVp);
    const pySizeVp = Math.max(7, Math.round(fontSizeVp * 0.42));
    this.pyPx = ui.vp2px(pySizeVp);
    this.pyLinePx = this.pyPx * 1.35;
    this.bodyLinePx = ui.vp2px(fontSizeVp * lineRatio);
    this.heightVp = ui.px2vp(this.pyLinePx + this.bodyLinePx);
  }

  onMeasure(measureInfo: CustomSpanMeasureInfo): CustomSpanMetrics {
    return { width: this.cellVp * this.charList.length, height: this.heightVp };
  }

  onDraw(context: DrawContext, info: CustomSpanDrawInfo): void {
    const canvas = context.canvas;
    const cellPx = this.ui.vp2px(this.cellVp);
    if (this.py !== '') {
      let pyGlyph = glyphFor(this.py, this.pyPx);
      const maxWidth = cellPx * 1.05;
      if (pyGlyph.width > maxWidth) {
        pyGlyph = glyphFor(this.py, this.pyPx * maxWidth / pyGlyph.width);
      }
      const baseline = info.lineTop +
        (this.pyLinePx - pyGlyph.ascent - pyGlyph.descent) / 2 + pyGlyph.ascent;
      const x = info.x + cellPx / 2 - pyGlyph.width / 2;
      canvas.attachBrush(brushFor(this.pyColor));
      canvas.drawTextBlob(pyGlyph.blob, x, baseline);
      canvas.detachBrush();
    }
    const bodyMetrics = glyphFor(this.charList[0], this.bodyPx);
    const baseline = info.lineTop + this.pyLinePx +
      (this.bodyLinePx - bodyMetrics.ascent - bodyMetrics.descent) / 2 + bodyMetrics.ascent;
    canvas.attachBrush(brushFor(this.textColor));
    let cursor = info.x;
    for (let i = 0; i < this.charList.length; i++) {
      const glyph = glyphFor(this.charList[i], this.bodyPx);
      canvas.drawTextBlob(glyph.blob, cursor + (cellPx - glyph.width) / 2, baseline);
      cursor += cellPx;
    }
    canvas.detachBrush();
  }
}

function splitUnits(text: string, pinyin: string): RubyUnit[] {
  const chars = toChars(text);
  const syllables = pinyin === '' ? [] : pinyin.split(' ');
  const units: RubyUnit[] = [];
  for (let i = 0; i < chars.length; i++) {
    const py = i < syllables.length ? syllables[i] : '';
    if (py === '' && units.length > 0) {
      units[units.length - 1].chars += chars[i];
    } else {
      units.push({ chars: chars[i], py: py });
    }
  }
  return units;
}

@Component
export struct RubyText {
  @Prop text: string = '';
  @Prop pinyin: string = '';
  @StorageLink('settings.fontSize') @Watch('onStyleDirty') fontSize: number = 17;
  @StorageLink('settings.lineHeight') @Watch('onStyleDirty') lineRatio: number = 1.5;
  @StorageLink('settings.theme') @Watch('onStyleDirty') theme: string = 'system';
  @StorageProp('theme.isDark') @Watch('onStyleDirty') isDark: boolean = false;
  private controller: TextController = new TextController();
  private signature: string = '';
  private built: boolean = false;

  onDidBuild(): void {
    this.built = true;
    this.applyIfChanged();
  }

  onStyleDirty(): void {
    if (!this.built) {
      return;
    }
    this.applyIfChanged();
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  private applyIfChanged(): void {
    const sig = `${this.text.length}:${this.pinyin.length}:${this.fontSize}:${this.lineRatio}:${this.theme}:${this.isDark}`;
    if (sig === this.signature) {
      return;
    }
    this.signature = sig;
    const ui = this.getUIContext();
    const palette = this.palette();
    const units = splitUnits(this.text, this.pinyin);
    if (units.length === 0) {
      return;
    }
    const styled = new MutableStyledString(this.rubySpan(units[0], palette, ui));
    for (let i = 1; i < units.length; i++) {
      styled.appendStyledString(new StyledString(this.rubySpan(units[i], palette, ui)));
    }
    this.controller.setStyledString(styled);
  }

  private rubySpan(unit: RubyUnit, palette: Palette, ui: UIContext): RubySpan {
    return new RubySpan(unit.chars, unit.py, this.fontSize, this.lineRatio,
      palette.text, palette.secondaryText, ui);
  }

  build() {
    Text(undefined, { controller: this.controller })
      .width('100%')
      .padding({ left: 4, right: 4 })
      // 自绘内容在无障碍树中只有占位空格，整节语义由外层 ListItem 提供
      .accessibilityLevel('no')
  }
}
