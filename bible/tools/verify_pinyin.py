#!/usr/bin/env python3
"""Validate the pinyin column shipped in bible.db.

Usage:
  python3 tools/verify_pinyin.py --db entry/src/main/resources/rawfile/bible.db
"""
import argparse
import sqlite3
import sys

SPOT = {
    '神爱世人': ['shén', 'ài', 'shì', 'rén'],
    '吗哪': ['mǎ', 'nǎ'],
    '阿们': ['ā', 'mén'],
    '耶路撒冷': ['yē', 'lù', 'sā', 'lěng'],
}


def is_han(c):
    return '\u4e00' <= c <= '\u9fff' or '\u3400' <= c <= '\u4dbf'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--db', required=True)
    args = ap.parse_args()
    conn = sqlite3.connect(args.db)
    version = conn.execute("SELECT value FROM meta WHERE key='schema_version'").fetchone()
    if version is None or version[0] != '2':
        sys.exit('unexpected schema_version: %r' % (version,))
    rows = conn.execute('SELECT book_id, chapter, verse, text, pinyin FROM verses').fetchall()
    if len(rows) != 31100:
        sys.exit('verse count %d != 31100' % len(rows))
    errors = []
    han_chars = 0
    for b, c, v, text, py in rows:
        toks = py.split(' ')
        if len(toks) != len(text):
            errors.append(f'{b}:{c}:{v} tokens {len(toks)} != chars {len(text)}')
            continue
        for ch, tok in zip(text, toks):
            if is_han(ch):
                han_chars += 1
                if not tok:
                    errors.append(f'{b}:{c}:{v} missing pinyin for {ch}')
                    break
            elif tok:
                errors.append(f'{b}:{c}:{v} unexpected pinyin {tok} for {ch}')
                break
    spot_checked = 0
    all_text = ' '.join(r[3] for r in rows)
    for word, expected in SPOT.items():
        idx = all_text.find(word)
        if idx < 0:
            errors.append(f'spot word missing: {word}')
            continue
        row = next(r for r in rows if word in r[3])
        i = row[3].find(word)
        actual = row[4].split(' ')[i:i + len(word)]
        if actual != expected:
            errors.append(f'{word}: {actual} != {expected}')
        spot_checked += 1
    if errors:
        print('FAILED (%d):' % len(errors))
        for e in errors[:10]:
            print(' ', e)
        return 1
    print(f'PINYIN OK: verses={len(rows)} han_chars={han_chars} spot_words={spot_checked}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
