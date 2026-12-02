"""Chinese pinyin annotation aligned per character.

tokens(text) returns one entry per character of text:
  - Han characters -> pinyin syllable with tone marks
  - anything else  -> '' (rendered as the character without ruby)
"""
from pypinyin import pinyin, Style

# Whole-word corrections for Biblical names/terms where the generic dictionary errs.
WORD_OVERRIDES = {
    '吗哪': 'mǎ nǎ',
    '阿们': 'ā mén',
    '拿撒勒': 'ná sā lè',
    '革尼撒勒': 'gé ní sā lè',
    '别西卜': 'bié xī bǔ',
    '帖撒罗尼迦': 'tiě sā luó ní jiā',
}

# Per-character corrections applied to every occurrence (CUV readings).
CHAR_FORCE = {
    '耶': 'yē',
    '血': 'xuè',
}

_OVERRIDE_ORDER = sorted(WORD_OVERRIDES, key=len, reverse=True)


def is_han(c):
    return '\u4e00' <= c <= '\u9fff' or '\u3400' <= c <= '\u4dbf'


def tokens(text):
    raw = [item[0] for item in pinyin(text, style=Style.TONE)]
    out = []
    i = 0
    for tok in raw:
        if i >= len(text):
            break
        if is_han(text[i]):
            out.append(tok)
            i += 1
        else:
            if tok and text.startswith(tok, i):
                out.extend([''] * len(tok))
                i += len(tok)
            else:
                out.append('')
                i += 1
    if i < len(text):
        out.extend([''] * (len(text) - i))
    for idx, ch in enumerate(text):
        if ch in CHAR_FORCE and is_han(ch):
            out[idx] = CHAR_FORCE[ch]
    for word in _OVERRIDE_ORDER:
        start = text.find(word)
        while start >= 0 and is_han(word[0]):
            parts = WORD_OVERRIDES[word].split(' ')
            if len(parts) == len(word):
                out[start:start + len(word)] = parts
            start = text.find(word, start + len(word))
    return out


def validate(text, toks):
    if len(toks) != len(text):
        return f'length {len(toks)} != {len(text)}'
    for ch, py in zip(text, toks):
        if is_han(ch) and not py:
            return f'missing pinyin for {ch}'
        if not is_han(ch) and py:
            return f'unexpected pinyin {py} for {ch}'
    return None
