#!/usr/bin/env python3
"""Build bible.db from seven1m/open-bibles `chi-cuv-simp.usfx.xml`
(classic Chinese Union Version, simplified, Public Domain).

Usage:
  python3 tools/build_bible_db.py \
      --source data/chi-cuv-simp.usfx.xml \
      --out entry/src/main/resources/rawfile/bible.db \
      [--corrections tools/corrections.json] [--report build/bible-db-report.json]
"""
import argparse
import collections
import datetime
import hashlib
import json
import os
import re
import sqlite3
import sys
import xml.etree.ElementTree as ET

try:
    import pinyin_annotate
except ImportError:
    sys.exit("缺少依赖：pip install pypinyin（tools/pinyin_annotate.py 生成逐字注音）")

SCHEMA_VERSION = 3

BOOKS = [
    ("GEN", "创世记", "创", 1, 50), ("EXO", "出埃及记", "出", 1, 40), ("LEV", "利未记", "利", 1, 27),
    ("NUM", "民数记", "民", 1, 36), ("DEU", "申命记", "申", 1, 34), ("JOS", "约书亚记", "书", 1, 24),
    ("JDG", "士师记", "士", 1, 21), ("RUT", "路得记", "得", 1, 4), ("1SA", "撒母耳记上", "撒上", 1, 31),
    ("2SA", "撒母耳记下", "撒下", 1, 24), ("1KI", "列王纪上", "王上", 1, 22), ("2KI", "列王纪下", "王下", 1, 25),
    ("1CH", "历代志上", "代上", 1, 29), ("2CH", "历代志下", "代下", 1, 36), ("EZR", "以斯拉记", "拉", 1, 10),
    ("NEH", "尼希米记", "尼", 1, 13), ("EST", "以斯帖记", "斯", 1, 10), ("JOB", "约伯记", "伯", 1, 42),
    ("PSA", "诗篇", "诗", 1, 150), ("PRO", "箴言", "箴", 1, 31), ("ECC", "传道书", "传", 1, 12),
    ("SNG", "雅歌", "歌", 1, 8), ("ISA", "以赛亚书", "赛", 1, 66), ("JER", "耶利米书", "耶", 1, 52),
    ("LAM", "耶利米哀歌", "哀", 1, 5), ("EZE", "以西结书", "结", 1, 48), ("DAN", "但以理书", "但", 1, 12),
    ("HOS", "何西阿书", "何", 1, 14), ("JOL", "约珥书", "珥", 1, 3), ("AMO", "阿摩司书", "摩", 1, 9),
    ("OBA", "俄巴底亚书", "俄", 1, 1), ("JON", "约拿书", "拿", 1, 4), ("MIC", "弥迦书", "弥", 1, 7),
    ("NAM", "那鸿书", "鸿", 1, 3), ("HAB", "哈巴谷书", "哈", 1, 3), ("ZEP", "西番雅书", "番", 1, 3),
    ("HAG", "哈该书", "该", 1, 2), ("ZEC", "撒迦利亚书", "亚", 1, 14), ("MAL", "玛拉基书", "玛", 1, 4),
    ("MAT", "马太福音", "太", 2, 28), ("MRK", "马可福音", "可", 2, 16), ("LUK", "路加福音", "路", 2, 24),
    ("JHN", "约翰福音", "约", 2, 21), ("ACT", "使徒行传", "徒", 2, 28), ("ROM", "罗马书", "罗", 2, 16),
    ("1CO", "哥林多前书", "林前", 2, 16), ("2CO", "哥林多后书", "林后", 2, 13), ("GAL", "加拉太书", "加", 2, 6),
    ("EPH", "以弗所书", "弗", 2, 6), ("PHP", "腓立比书", "腓", 2, 4), ("COL", "歌罗西书", "西", 2, 4),
    ("1TH", "帖撒罗尼迦前书", "帖前", 2, 5), ("2TH", "帖撒罗尼迦后书", "帖后", 2, 3), ("1TI", "提摩太前书", "提前", 2, 6),
    ("2TI", "提摩太后书", "提后", 2, 4), ("TIT", "提多书", "多", 2, 3), ("PHM", "腓利门书", "门", 2, 1),
    ("HEB", "希伯来书", "来", 2, 13), ("JAS", "雅各书", "雅", 2, 5), ("1PE", "彼得前书", "彼前", 2, 5),
    ("2PE", "彼得后书", "彼后", 2, 3), ("1JN", "约翰一书", "约壹", 2, 5), ("2JN", "约翰二书", "约贰", 2, 1),
    ("3JN", "约翰三书", "约叁", 2, 1), ("JUD", "犹大书", "犹", 2, 1), ("REV", "启示录", "启", 2, 22),
]
CODE_TO_ID = {b[0]: i for i, b in enumerate(BOOKS, 1)}
CODE_ALIASES = {"EZK": "EZE"}
# Classic CUV keeps the Textus-Receptus verses in the running text; these must exist.
SAMPLE_VERSES = [("MAT", 18, 11), ("MAT", 17, 21), ("MRK", 16, 20), ("ACT", 8, 37), ("1JN", 5, 7), ("REV", 22, 21)]

NOTE_RE = re.compile(r"〔([^〕]*)〕")


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_usfx(path, stats):
    tree = ET.parse(path)
    root = tree.getroot()
    verses = {}
    notes = []
    header_mismatch = {}
    for book in root.iter("book"):
        code = book.get("id", "")
        code = CODE_ALIASES.get(code, code)
        if code not in CODE_TO_ID:
            raise SystemExit("unknown book id: %r" % code)
        book_id = CODE_TO_ID[code]
        h = book.find("h")
        header = (h.text or "").strip() if h is not None else ""
        expected = BOOKS[book_id - 1][1]
        if header and header != expected:
            header_mismatch[code] = header
        chapter = None
        verse = None
        buf = []

        def flush():
            nonlocal verse, buf
            if verse is not None:
                text = "".join(buf).strip()
                for m in NOTE_RE.finditer(text):
                    notes.append({"book_id": book_id, "chapter": chapter, "verse": verse,
                                  "text": m.group(1).strip()})
                text = NOTE_RE.sub("", text)
                text = re.sub(r"[ \t]{2,}", " ", text).strip()
                verses[(book_id, chapter, verse)] = text
            verse = None
            buf = []

        def walk(el):
            nonlocal chapter, verse, buf
            if el.tag == "c":
                flush()
                chapter = int(el.get("id"))
            elif el.tag == "v":
                flush()
                verse = int(el.get("id").split("-")[0])
                if el.text:
                    buf.append(el.text)
            elif el.tag == "ve":
                return
            elif el.tag not in ("book", "h") and el.text:
                buf.append(el.text)
            for child in el:
                walk(child)
            if el.tag not in ("book", "c", "ve") and el.tail:
                buf.append(el.tail)

        walk(book)
        flush()
        if any(book_id == k for (k, _c, _v) in verses):
            continue
        raise SystemExit("no verses parsed for book %s" % code)

    stats["header_mismatch"] = header_mismatch
    return verses, notes


def apply_corrections(verses, path, stats):
    if not path or not os.path.exists(path):
        stats["corrections"] = []
        return
    with open(path, encoding="utf-8") as f:
        rules = json.load(f)
    applied = []
    for rule in rules.get("move_verse", []):
        src_book, src_ch, src_v = rule["from"].split(".")
        src = (CODE_TO_ID[src_book], int(src_ch), int(src_v))
        if src not in verses:
            raise SystemExit("correction source missing: %s" % rule["from"])
        dst_book = CODE_TO_ID[rule["to_book"]]
        dst_ch = int(rule["to_chapter"])
        insert_at = int(rule["insert_at"])
        chapter_verses = {v: t for (b, c, v), t in verses.items() if b == dst_book and c == dst_ch}
        if not chapter_verses:
            raise SystemExit("correction target chapter missing: %s.%s" % (rule["to_book"], dst_ch))
        text = verses.pop(src)
        moved = {}
        for v, t in chapter_verses.items():
            moved[v + 1 if v >= insert_at else v] = t
        moved[insert_at] = text
        for v in chapter_verses:
            del verses[(dst_book, dst_ch, v)]
        for v, t in moved.items():
            verses[(dst_book, dst_ch, v)] = t
        applied.append(rule)
    for rule in rules.get("text_replacements", []):
        book, ch, v = rule["ref"].split(".")
        key = (CODE_TO_ID[book], int(ch), int(v))
        if key not in verses:
            raise SystemExit("replacement target missing: %s" % rule["ref"])
        if rule["old"] not in verses[key]:
            raise SystemExit("replacement pattern not found: %s %r" % (rule["ref"], rule["old"]))
        verses[key] = verses[key].replace(rule["old"], rule["new"], 1)
        applied.append(rule)
    stats["corrections"] = applied


def validate(verses, stats):
    chapters = collections.defaultdict(set)
    for (b, c, v) in verses:
        chapters[(b, c)].add(v)
    if len({b for (b, _c, _v) in verses}) != 66:
        raise SystemExit("expected 66 books")
    for idx, (code, name, _a, _t, nchap) in enumerate(BOOKS, 1):
        actual = sum(1 for (b, _c) in chapters if b == idx)
        if actual != nchap:
            raise SystemExit("%s chapter count %d != %d" % (name, actual, nchap))
    for (b, c), vs in chapters.items():
        if vs != set(range(1, max(vs) + 1)):
            raise SystemExit("verse gap at %d:%d: %s" % (b, c, sorted(set(range(1, max(vs) + 1)) - vs)))
    for code, c, v in SAMPLE_VERSES:
        key = (CODE_TO_ID[code], c, v)
        if key not in verses or not verses[key]:
            raise SystemExit("expected classic verse missing: %s %d:%d" % (code, c, v))
    empties = [k for k, t in verses.items() if not t]
    if empties:
        raise SystemExit("empty verses after note extraction: %s" % empties[:5])
    dup_punct = [k for k, t in verses.items() if re.search(r"([，。；：！？、])\1", t)]
    if dup_punct:
        raise SystemExit("duplicated punctuation at: %s" % dup_punct[:5])
    stats["chapter_count"] = len(chapters)
    stats["verse_count"] = len(verses)
    ot = {i for i, b in enumerate(BOOKS, 1) if b[3] == 1}
    stats["ot_verse_count"] = sum(1 for (b, _c, _v) in verses if b in ot)
    stats["nt_verse_count"] = stats["verse_count"] - stats["ot_verse_count"]
    per_book = collections.Counter(b for (b, _c, _v) in verses)
    stats["per_book_verses"] = {b[0]: per_book[i] for i, b in enumerate(BOOKS, 1)}


def annotate_verses(verses, stats):
    annotated = {}
    errors = []
    total_bytes = 0
    for key, text in verses.items():
        toks = pinyin_annotate.tokens(text)
        problem = pinyin_annotate.validate(text, toks)
        if problem is not None:
            errors.append((key, problem))
            continue
        joined = " ".join(toks)
        annotated[key] = joined
        total_bytes += len(joined.encode("utf-8"))
    if errors:
        raise SystemExit("pinyin annotation failed: %s" % errors[:5])
    stats["pinyin_bytes"] = total_bytes
    stats["pinyin_verse_count"] = len(annotated)
    return annotated


def build_db(out_path, verses, notes, meta, stats):
    pinyin_by_verse = annotate_verses(verses, stats)
    if os.path.exists(out_path):
        os.remove(out_path)
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    conn = sqlite3.connect(out_path)
    try:
        conn.execute("PRAGMA journal_mode=DELETE")
        conn.executescript(
            """
            CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            CREATE TABLE books (
              id INTEGER PRIMARY KEY,
              name TEXT NOT NULL,
              short_name TEXT NOT NULL,
              testament INTEGER NOT NULL,
              sort_order INTEGER NOT NULL,
              chapter_count INTEGER NOT NULL
            );
            CREATE TABLE verses (
              book_id INTEGER NOT NULL,
              chapter INTEGER NOT NULL,
              verse INTEGER NOT NULL,
              text TEXT NOT NULL,
              pinyin TEXT NOT NULL,
              PRIMARY KEY (book_id, chapter, verse)
            ) WITHOUT ROWID;
            CREATE INDEX idx_verses_chapter ON verses (book_id, chapter);
            CREATE TABLE notes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              book_id INTEGER NOT NULL,
              chapter INTEGER NOT NULL,
              verse INTEGER NOT NULL,
              text TEXT NOT NULL
            );
            CREATE INDEX idx_notes_ref ON notes (book_id, chapter, verse);
            CREATE TABLE bookmark_groups (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL UNIQUE,
              created_at INTEGER NOT NULL
            );
            CREATE TABLE bookmarks (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              book_id INTEGER NOT NULL,
              chapter INTEGER NOT NULL,
              verse INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              group_id INTEGER NOT NULL DEFAULT 0,
              UNIQUE (book_id, chapter, verse)
            );
            CREATE TABLE progress (
              book_id INTEGER PRIMARY KEY,
              last_chapter INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            );
            """
        )
        conn.executemany(
            "INSERT INTO books VALUES (?,?,?,?,?,?)",
            [(i, b[1], b[2], b[3], i, b[4]) for i, b in enumerate(BOOKS, 1)],
        )
        conn.executemany(
            "INSERT INTO verses VALUES (?,?,?,?,?)",
            [(b, c, v, t, pinyin_by_verse[(b, c, v)]) for (b, c, v), t in sorted(verses.items())],
        )
        conn.executemany(
            "INSERT INTO notes (book_id, chapter, verse, text) VALUES (?,?,?,?)",
            [(n["book_id"], n["chapter"], n["verse"], n["text"]) for n in notes],
        )
        meta_rows = dict(meta)
        meta_rows.update({
            "schema_version": str(SCHEMA_VERSION),
            "built_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "book_count": "66",
            "chapter_count": str(stats["chapter_count"]),
            "verse_count": str(stats["verse_count"]),
            "note_count": str(len(notes)),
            "pinyin_engine": "pypinyin TONE (per-char aligned)",
            "pinyin_bytes": str(stats["pinyin_bytes"]),
            "ot_verse_count": str(stats["ot_verse_count"]),
            "nt_verse_count": str(stats["nt_verse_count"]),
        })
        conn.executemany("INSERT INTO meta VALUES (?,?)", sorted(meta_rows.items()))
        conn.commit()
        conn.execute("VACUUM")
    finally:
        conn.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", required=True, help="chi-cuv-simp.usfx.xml")
    ap.add_argument("--out", required=True, help="output bible.db path")
    ap.add_argument("--corrections", default=os.path.join(os.path.dirname(__file__), "corrections.json"))
    ap.add_argument("--report", help="optional JSON report path")
    args = ap.parse_args()

    stats = {}
    verses, notes = parse_usfx(args.source, stats)
    before = len(verses)
    apply_corrections(verses, args.corrections, stats)
    if len(verses) != before:
        raise SystemExit("corrections must not change the verse count (%d -> %d)" % (before, len(verses)))
    validate(verses, stats)

    meta = {
        "translation": "和合本 (Chinese Union Version, 简体)",
        "edition": "classic 1919 text (classic versification)",
        "license": "Public Domain",
        "source_repo": "seven1m/open-bibles",
        "source_file": os.path.basename(args.source),
        "source_sha256": sha256_of(args.source),
        "corrections_file": os.path.basename(args.corrections) if args.corrections else "",
    }
    build_db(args.out, verses, notes, meta, stats)

    report = {
        "source": os.path.abspath(args.source),
        "source_sha256": meta["source_sha256"],
        "output": os.path.abspath(args.out),
        "output_bytes": os.path.getsize(args.out),
        "books": 66,
        "chapters": stats["chapter_count"],
        "verses": stats["verse_count"],
        "notes": len(notes),
        "pinyin_bytes": stats["pinyin_bytes"],
        "pinyin_verse_count": stats["pinyin_verse_count"],
        "ot_verses": stats["ot_verse_count"],
        "nt_verses": stats["nt_verse_count"],
        "header_mismatch": stats.get("header_mismatch", {}),
        "corrections": stats.get("corrections", []),
        "per_book_verses": stats["per_book_verses"],
    }
    if args.report:
        os.makedirs(os.path.dirname(os.path.abspath(args.report)), exist_ok=True)
        with open(args.report, "w", encoding="utf-8") as f:
            json.dump(report, f, ensure_ascii=False, indent=2)
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
