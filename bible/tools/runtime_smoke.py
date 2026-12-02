#!/usr/bin/env python3
"""Emulator runtime smoke test over hdc.

Usage:
  python3 tools/runtime_smoke.py --fresh              # uninstall first, then install/launch
  python3 tools/runtime_smoke.py --hap path/to.hap
Requires a connected HarmonyOS device/emulator and hdc on PATH (or HDC env var).
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time

HDC = os.environ.get('HDC', '/Applications/DevEco-Studio.app/contents/sdk/default/openharmony/toolchains/hdc')
HDC_TARGET = os.environ.get('HDC_TARGET', '')
BUNDLE = 'com.example.bible'
LOCAL_LAYOUT = '/tmp/bible_smoke_layout.json'
REMOTE_LAYOUT = '/data/local/tmp/bible_smoke_layout.json'

failures = []


def hdc(*args, timeout=60):
    cmd = [HDC]
    if HDC_TARGET:
        cmd += ['-t', HDC_TARGET]
    return subprocess.run([*cmd, *args], capture_output=True, text=True, timeout=timeout)


def layout():
    hdc('shell', 'uitest', 'dumpLayout', '-p', REMOTE_LAYOUT)
    time.sleep(0.3)
    hdc('file', 'recv', REMOTE_LAYOUT, LOCAL_LAYOUT)
    with open(LOCAL_LAYOUT, encoding='utf-8') as f:
        return json.load(f)


def flatten(node, out):
    attrs = node.get('attributes', {})
    text = attrs.get('text', '')
    bounds = attrs.get('bounds', '')
    if text and bounds:
        nums = re.findall(r'-?\d+', bounds)
        if len(nums) == 4:
            x1, y1, x2, y2 = (int(v) for v in nums)
            out.append({'text': text, 'x1': x1, 'y1': y1, 'x2': x2, 'y2': y2})
    for child in node.get('children', []):
        flatten(child, out)
    return out


def nodes():
    return flatten(layout(), [])


def find_by_id(node_id):
    def walk(node):
        attrs = node.get('attributes', {})
        if attrs.get('id') == node_id and attrs.get('bounds'):
            return attrs['bounds']
        for child in node.get('children', []):
            found = walk(child)
            if found is not None:
                return found
        return None
    return walk(layout())


def click_id(node_id):
    bounds = find_by_id(node_id)
    if bounds is None:
        check(False, f'id not found: {node_id}')
        return False
    nums = re.findall(r'-?\d+', bounds)
    x = (int(nums[0]) + int(nums[2])) // 2
    y = (int(nums[1]) + int(nums[3])) // 2
    hdc('shell', 'uitest', 'uiInput', 'click', str(x), str(y))
    time.sleep(1.2)
    return True


def find_type(kind):
    def walk(node):
        attrs = node.get('attributes', {})
        if attrs.get('type') == kind and attrs.get('bounds'):
            return attrs['bounds']
        for child in node.get('children', []):
            found = walk(child)
            if found is not None:
                return found
        return None
    return walk(layout())


def type_center(kind, fallback):
    bounds = find_type(kind)
    if bounds is None:
        return fallback
    nums = re.findall(r'-?\d+', bounds)
    if len(nums) != 4:
        return fallback
    x1, y1, x2, y2 = (int(v) for v in nums)
    return (x1 + x2) // 2, (y1 + y2) // 2


def status_bar_visible():
    return any(n['y1'] < 130 and len(n['text']) == 2 and n['text'].isdigit() for n in nodes())


def open_settings_page():
    click_id('settingsBtn')
    if find('阅读设置') is not None:
        tap_text('更多设置（沉浸、关于）')
    return wait_text('关于', 6)


def normalize_immersive():
    if status_bar_visible():
        return True
    open_settings_page()
    if not click_toggle_row('沉浸阅读', 'immersiveToggle', False):
        return False
    relaunch()
    return status_bar_visible()


def find(text, exact=False, min_y=0):
    for n in nodes():
        match = n['text'] == text if exact else text in n['text']
        if match and n['y1'] >= min_y:
            return n
    return None


def wait_reader_chapter(book, chapter, timeout=8.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if find(book) is not None and find(f'第 {chapter} 章') is not None:
            return True
        time.sleep(0.4)
    return False


def wait_text(text, timeout=6.0, min_y=0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if find(text, min_y=min_y) is not None:
            return True
        time.sleep(0.4)
    return False


def wait_home(timeout=10.0):
    return wait_text('和合本 · 66 卷', timeout)


def back_to_home(max_presses=6):
    for _ in range(max_presses):
        if find('和合本 · 66 卷') is not None:
            return True
        hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
        time.sleep(0.9)
    return find('和合本 · 66 卷') is not None


def tap_text(text, min_y=0, exact=False):
    n = find(text, exact=exact, min_y=min_y)
    if n is None:
        check(False, f'tap target not found: {text}')
        return False
    x = (n['x1'] + n['x2']) // 2
    y = (n['y1'] + n['y2']) // 2
    hdc('shell', 'uitest', 'uiInput', 'click', str(x), str(y))
    time.sleep(1.2)
    return True


def swipe(x1, y1, x2, y2, duration=400):
    hdc('shell', 'uitest', 'uiInput', 'swipe', str(x1), str(y1), str(x2), str(y2), str(duration))
    time.sleep(1.5)


def shot(name, shots_dir):
    remote = f'/data/local/tmp/{name}.jpeg'
    local = os.path.join(shots_dir, f'{name}.jpeg')
    hdc('shell', 'snapshot_display', '-f', remote)
    hdc('file', 'recv', remote, local)


def toggle_checked(toggle_id):
    def walk(node):
        attrs = node.get('attributes', {})
        if attrs.get('type') == 'Toggle' and attrs.get('id') == toggle_id:
            return attrs.get('checked') == 'true'
        for child in node.get('children', []):
            found = walk(child)
            if found is not None:
                return found
        return None
    return walk(layout())


def wait_toggle(toggle_id, expected, timeout=8.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if toggle_checked(toggle_id) == expected:
            return True
        time.sleep(0.5)
    return False


def click_toggle_row(label, toggle_id, expected):
    row = find(label)
    if row is None:
        check(False, f'toggle row not found: {label}')
        return False
    hdc('shell', 'uitest', 'uiInput', 'click', '1100', str((row['y1'] + row['y2']) // 2))
    return wait_toggle(toggle_id, expected)


def relaunch():
    hdc('shell', 'aa', 'force-stop', BUNDLE)
    hdc('shell', 'aa', 'start', '-b', BUNDLE, '-a', 'EntryAbility')
    if not wait_home(10):
        check(False, 'home relaunched')
        return
    click_id('homeResumeCard')
    check(wait_text('上一章', 10), 'reader reopened from home')


def input_at(x, y, value):
    hdc('shell', 'uitest', 'uiInput', 'click', str(x), str(y))
    time.sleep(0.6)
    hdc('shell', 'uitest', 'uiInput', 'inputText', str(x), str(y), value)
    time.sleep(1.2)


def check(ok, message):
    print(('  PASS  ' if ok else '  FAIL  ') + message)
    if not ok:
        failures.append(message)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--hap', default='entry/build/default/outputs/default/entry-default-unsigned.hap')
    ap.add_argument('--fresh', action='store_true')
    ap.add_argument('--shots', default='/tmp/bible_smoke_shots')
    args = ap.parse_args()
    os.makedirs(args.shots, exist_ok=True)

    if args.fresh:
        print('uninstall ' + BUNDLE)
        hdc('uninstall', BUNDLE)
    print('install ' + args.hap)
    r = hdc('install', '-r', args.hap, timeout=120)
    check('successfully' in r.stdout, 'install hap')

    hdc('shell', 'aa', 'force-stop', BUNDLE)
    r = hdc('shell', 'aa', 'start', '-b', BUNDLE, '-a', 'EntryAbility')
    check('successfully' in r.stdout, 'launch EntryAbility')
    check(wait_home(10), 'home ready after launch')
    check(find('继续阅读') is not None or find('开始阅读') is not None, 'home shows reading entry')
    check(find('书签') is not None, 'home shows bookmarks section')
    shot('00_home', args.shots)

    check(click_id('homeSearchEntry'), 'home search entry')
    check(wait_text('输入关键词搜索全书', 6) or wait_text('最近搜索', 2), 'home search opens search page')
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(0.9)
    check(wait_home(6), 'back to home from search')

    check(click_id('homeCatalogBtn'), 'home catalog button')
    check(wait_text('旧约 · 39 卷', 6), 'home catalog opens books')
    if find_by_id('bookTile-1') is not None:
        click_id('bookViewToggle')
        time.sleep(0.8)
    check(find_by_id('bookTile-1') is None, 'books list view ready')
    check(click_id('bookViewToggle'), 'books switch to grid view')
    check(find_by_id('bookTile-1') is not None, 'books grid tiles shown')
    check(click_id('bookViewToggle'), 'books switch to list view')
    check(find_by_id('bookTile-1') is None, 'books list rows restored')
    check(click_id('testamentOtBtn'), 'books testament order ready')
    time.sleep(0.6)
    check(click_id('booksPinyinSortBtn'), 'books pinyin sort on')
    check(wait_text('A · 1 卷', 6), 'pinyin letter sections shown')
    check(find('阿摩司书') is not None, 'pinyin A section lists Amos')
    check(click_id('pinyinLetter-S'), 'pinyin letter S jump')
    check(wait_text('S · 7 卷', 5), 'pinyin S section shown')
    check(click_id('testamentOtBtn'), 'books back to testament order')
    time.sleep(1.0)
    check(find('A · 1 卷') is None, 'pinyin sections cleared')
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(0.9)
    check(wait_home(6), 'back to home from books')
    check(click_id('homeResumeCard'), 'home continue card')
    check(wait_text('上一章', 10), 'reader ready (toolbar visible)')
    check(normalize_immersive(), 'system bars visible (immersive normalized)')
    shot('01_reader', args.shots)

    hdc('shell', 'uitest', 'uiInput', 'click', '8', '700')
    time.sleep(0.9)
    check(find('上一章') is None, 'tap hides reader chrome')
    hdc('shell', 'uitest', 'uiInput', 'click', '8', '700')
    time.sleep(0.9)
    check(wait_text('上一章', 3), 'tap restores reader chrome')

    hdc('shell', 'uitest', 'uiInput', 'click', '640', '700')
    time.sleep(0.9)
    check(find('复制经文') is None and find('添加书签') is None, 'quick tap does not open verse menu')
    hdc('shell', 'uitest', 'uiInput', 'click', '640', '700')
    time.sleep(0.9)
    check(wait_text('上一章', 3), 'quick tap still restores reader chrome')
    hdc('shell', 'uitest', 'uiInput', 'longClick', '640', '700')
    time.sleep(1.2)
    check(find('复制经文') is not None and find('添加书签') is not None, 'long press opens verse menu')
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(0.8)
    check(find('复制经文') is None, 'back closes verse menu')

    click_id('catalogBtn')
    check(wait_text('圣经目录'), 'books page opened')
    check(find('旧约 · 39 卷') is not None, 'OT group shown (39)')
    shot('02_books', args.shots)

    tap_text('新约 · 27 卷')
    check(wait_text('马太福音', 4), 'NT quick jump shows Matthew')
    tap_text('旧约 · 39 卷')
    check(wait_text('出埃及记', 4), 'OT quick jump shows Exodus')

    tap_text('创世记', exact=True, min_y=600)
    check(wait_text('上次读到') or wait_text('共 50 章'), 'chapters page opened (Genesis 50)')
    check(toggle_checked('verseSelectToggle') is True, 'verse select switch on by default')
    shot('03_chapters', args.shots)

    tap_text('3', exact=True, min_y=400)
    check(wait_text('选择小节', 4), 'chapter tap opens verse picker')
    shot('03b_verse_picker', args.shots)
    tap_text('3', exact=True, min_y=400)
    check(wait_reader_chapter('创世记', 3), 'verse picker jumps to Genesis 3')
    shot('04_ch3', args.shots)

    swipe(1000, 1400, 150, 1400)
    check(wait_reader_chapter('创世记', 4), 'swipe next -> Genesis 4')
    shot('05_ch4', args.shots)

    swipe(150, 1400, 1000, 1400)
    check(wait_reader_chapter('创世记', 3, 4.0), 'swipe back -> Genesis 3')

    check(back_to_home(6), 'back to home from reader')
    check(wait_text('创世记 第 3 章', 6), 'home shows last reading position')
    check(click_id('homeResumeCard'), 'home resume card after reading')
    check(wait_text('上一章', 8) and wait_reader_chapter('创世记', 3), 'home resume reopens Genesis 3')

    click_id('bookmarksBtn')
    check(wait_text('还没有书签', 6) or wait_text('条书签', 6), 'bookmarks page opened')
    shot('06_bookmarks', args.shots)

    relaunch()
    click_id('searchBtn')
    check(wait_text('输入关键词搜索全书') or wait_text('最近搜索', 2), 'search page opened')
    input_at(*type_center('TextInput', (640, 450)), '神爱世人')
    check(wait_text('约翰福音 3:16', 8), 'keyword search hit John 3:16')
    shot('07_search', args.shots)
    tap_text('神爱世人，甚至')
    check(wait_text('上一章', 8) and wait_reader_chapter('约翰福音', 3), 'result tap jumps to reader')

    relaunch()
    click_id('searchBtn')
    wait_text('最近搜索', 2) or wait_text('输入关键词搜索全书', 2)
    input_at(*type_center('TextInput', (640, 450)), '约3:16')
    check(wait_text('跳转 约翰福音 3:16', 8), 'citation card shown')
    tap_text('跳转 约翰福音 3:16')
    check(wait_text('上一章', 8) and wait_reader_chapter('约翰福音', 3), 'citation jump to John 3')

    relaunch()
    check(open_settings_page(), 'settings page with about section')
    shot('08_settings', args.shots)

    check(find('拼音注音') is not None, 'pinyin row present')
    if toggle_checked('pinyinToggle') is True:
        click_toggle_row('拼音注音', 'pinyinToggle', False)
    check(click_toggle_row('拼音注音', 'pinyinToggle', True), 'pinyin switch on')
    shot('09_settings_pinyin', args.shots)

    relaunch()
    # 注音为 CustomSpan 自绘，布局树中不再有「shén」文本节点，改以稳定 id 判定
    check(find_by_id('pinyinVerse') is not None, 'reader shows pinyin after relaunch')
    shot('10_reader_pinyin', args.shots)
    open_settings_page()
    check(click_toggle_row('拼音注音', 'pinyinToggle', False), 'pinyin switch off')
    relaunch()
    check(find_by_id('pinyinVerse') is None and find('上一章') is not None, 'reader plain text after pinyin off')
    check(open_settings_page(), 'settings reopened')

    check(find('沉浸阅读') is not None, 'immersive row present')
    if toggle_checked('immersiveToggle') is True:
        click_toggle_row('沉浸阅读', 'immersiveToggle', False)
    check(click_toggle_row('沉浸阅读', 'immersiveToggle', True), 'immersive switch on')
    shot('11_immersive', args.shots)

    relaunch()
    open_settings_page()
    check(wait_toggle('immersiveToggle', True), 'immersive persists after relaunch')
    check(click_toggle_row('沉浸阅读', 'immersiveToggle', False),
          'immersive switch off restores system bars')

    # 旧「按节定位」入口已移除；关闭小节开关后点章号直接进入
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(1.0)
    check(wait_text('上一章', 6), 'back to reader from settings')
    click_id('catalogBtn')
    check(wait_text('圣经目录', 6), 'books reopened for picker checks')
    tap_text('创世记', exact=True, min_y=600)
    check(wait_text('章节后选择小节', 4), 'chapters shown for picker checks')
    check(find('按节定位') is None, 'legacy verse locate entry removed')
    check(click_id('verseSelectToggle'), 'verse select switch clicked')
    check(wait_toggle('verseSelectToggle', False), 'verse select switch off')
    tap_text('2', exact=True, min_y=600)
    check(wait_text('上一章', 8) and wait_reader_chapter('创世记', 2),
          'switch off jumps straight to chapter')

    print()
    if failures:
        print(f'SMOKE FAILED ({len(failures)}): ' + '; '.join(failures))
        return 1
    print('SMOKE PASSED')
    return 0


if __name__ == '__main__':
    sys.exit(main())
