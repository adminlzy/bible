#!/usr/bin/env python3
"""Verify built bible.db verse text against the source USFX for sampled chapters.

Usage:
  python3 tools/verify_chapters.py --source data/chi-cuv-simp.usfx.xml \
      --db entry/src/main/resources/rawfile/bible.db
"""
import argparse
import re
import sqlite3
import sys
import xml.etree.ElementTree as ET

NOTE_RE = re.compile(r'〔[^〕]*〕')
SPACE_RE = re.compile(r'[ \t]{2,}')
DEFAULT_SAMPLE = [
    ('GEN', 1), ('PSA', 23), ('ISA', 53), ('MAT', 5), ('JHN', 3),
    ('ROM', 8), ('1CO', 13), ('HEB', 11), ('JAS', 1), ('REV', 22),
]


def clean(text):
    return SPACE_RE.sub(' ', NOTE_RE.sub('', text)).strip()


def load_source(path, codes):
    code_to_id = {'GEN': 1, 'EXO': 2, 'LEV': 3, 'NUM': 4, 'DEU': 5, 'JOS': 6, 'JDG': 7, 'RUT': 8,
                  '1SA': 9, '2SA': 10, '1KI': 11, '2KI': 12, '1CH': 13, '2CH': 14, 'EZR': 15, 'NEH': 16,
                  'EST': 17, 'JOB': 18, 'PSA': 19, 'PRO': 20, 'ECC': 21, 'SNG': 22, 'ISA': 23, 'JER': 24,
                  'LAM': 25, 'EZE': 26, 'EZK': 26, 'DAN': 27, 'HOS': 28, 'JOL': 29, 'AMO': 30, 'OBA': 31,
                  'JON': 32, 'MIC': 33, 'NAM': 34, 'HAB': 35, 'ZEP': 36, 'HAG': 37, 'ZEC': 38, 'MAL': 39,
                  'MAT': 40, 'MRK': 41, 'LUK': 42, 'JHN': 43, 'ACT': 44, 'ROM': 45, '1CO': 46, '2CO': 47,
                  'GAL': 48, 'EPH': 49, 'PHP': 50, 'COL': 51, '1TH': 52, '2TH': 53, '1TI': 54, '2TI': 55,
                  'TIT': 56, 'PHM': 57, 'HEB': 58, 'JAS': 59, '1PE': 60, '2PE': 61, '1JN': 62, '2JN': 63,
                  '3JN': 64, 'JUD': 65, 'REV': 66}
    verses = {}
    for book in ET.parse(path).getroot().iter('book'):
        code = book.get('id', '')
        if code not in codes:
            continue
        book_id = code_to_id[code]
        state = {'chapter': None, 'verse': None}
        buf = []

        def flush():
            if state['verse'] is not None:
                verses[(book_id, state['chapter'], state['verse'])] = clean(''.join(buf))
            buf.clear()

        def walk(el):
            if el.tag == 'c':
                flush()
                state['chapter'] = int(el.get('id'))
            elif el.tag == 'v':
                flush()
                state['verse'] = int(el.get('id').split('-')[0])
                if el.text:
                    buf.append(el.text)
            elif el.tag == 've':
                return
            elif el.tag not in ('book', 'h') and el.text and state['verse'] is not None:
                buf.append(el.text)
            for child in el:
                walk(child)
            if el.tag not in ('book', 'c', 've') and el.tail and state['verse'] is not None:
                buf.append(el.tail)

        walk(book)
        flush()
    return verses


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--source', required=True)
    ap.add_argument('--db', required=True)
    args = ap.parse_args()

    codes = {code for code, _ in DEFAULT_SAMPLE}
    src = load_source(args.source, codes)
    conn = sqlite3.connect(args.db)
    checked = 0
    mismatches = []
    for code, chapter in DEFAULT_SAMPLE:
        book_id = {'GEN': 1, 'PSA': 19, 'ISA': 23, 'MAT': 40, 'JHN': 43,
                   'ROM': 45, '1CO': 46, 'HEB': 58, 'JAS': 59, 'REV': 66}[code]
        for verse, text in conn.execute(
                'SELECT verse, text FROM verses WHERE book_id = ? AND chapter = ? ORDER BY verse',
                (book_id, chapter)):
            checked += 1
            expected = src.get((book_id, chapter, verse))
            if expected is None or expected != text:
                mismatches.append((code, chapter, verse))
    conn.close()
    print(f'chapters={len(DEFAULT_SAMPLE)} verses={checked} mismatches={len(mismatches)}')
    for item in mismatches[:10]:
        print('  mismatch', item)
    return 1 if mismatches else 0


if __name__ == '__main__':
    sys.exit(main())
