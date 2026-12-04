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
    # 新增「朗读」分组后「关于」被推到首屏外，就绪判定改用首屏稳定元素（朗读分组首行）
    return wait_text('连续朗读下一章', 6)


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


# ---------- 朗读专项辅助（阶段 5 追加，只新增，不改动既有断言） ----------

STATUS_RE = re.compile(r'第 (\d+)/(\d+) 节')


def ui_nodes():
    """一次 dump 同时保留 text / id / bounds，减少轮询时的重复抓取。"""
    result = []

    def walk(node):
        attrs = node.get('attributes', {})
        nums = re.findall(r'-?\d+', attrs.get('bounds', ''))
        if len(nums) == 4:
            result.append({'text': attrs.get('text', ''), 'id': attrs.get('id', ''),
                           'x1': int(nums[0]), 'y1': int(nums[1]),
                           'x2': int(nums[2]), 'y2': int(nums[3])})
        for child in node.get('children', []):
            walk(child)

    walk(layout())
    return result


def ui_state():
    """返回 (章节号, playbackBar 节点数, status 文案, status 节号 x, status 总节数 y)。"""
    chapter = -1
    bars = 0
    status = None
    verse = 0
    total = 0
    for n in ui_nodes():
        if n['id'] == 'playbackBar':
            bars += 1
        if chapter < 0 and n['y1'] < 420:
            m = re.match(r'^第 (\d+) 章$', n['text'])
            if m:
                chapter = int(m.group(1))
        if status is None and len(n['text']) <= 24:
            m = STATUS_RE.search(n['text'])
            if m:
                status = n['text']
                verse = int(m.group(1))
                total = int(m.group(2))
    return chapter, bars, status, verse, total


def wait_ui(predicate, timeout=6.0):
    deadline = time.time() + timeout
    state = ui_state()
    while time.time() < deadline:
        if predicate(state):
            return state
        time.sleep(0.3)
        state = ui_state()
    return state


def count_id(node_id):
    return sum(1 for n in ui_nodes() if n['id'] == node_id)


def wait_id(node_id, timeout=6.0, present=True):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if (find_by_id(node_id) is not None) == present:
            return True
        time.sleep(0.3)
    return (find_by_id(node_id) is not None) == present


def bounds_size(node_id):
    bounds = find_by_id(node_id)
    if bounds is None:
        return (0, 0)
    nums = re.findall(r'-?\d+', bounds)
    return (int(nums[2]) - int(nums[0]), int(nums[3]) - int(nums[1]))


def tap_id_now(node_id):
    """点击后立即返回（不等待），用于捕获停留约 1.5 s 的 Toast。"""
    bounds = find_by_id(node_id)
    if bounds is None:
        return False
    nums = re.findall(r'-?\d+', bounds)
    x = (int(nums[0]) + int(nums[2])) // 2
    y = (int(nums[1]) + int(nums[3])) // 2
    hdc('shell', 'uitest', 'uiInput', 'click', str(x), str(y))
    return True


def wait_text_fast(text, timeout=2.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if find(text) is not None:
            return True
        time.sleep(0.2)
    return find(text) is not None



def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--hap', default='entry/build/default/outputs/default/entry-default-unsigned.hap')
    ap.add_argument('--fresh', action='store_true')
    ap.add_argument('--shots', default='/tmp/bible_smoke_shots')
    ap.add_argument('--reading-shots', default='shots/reading')
    args = ap.parse_args()
    os.makedirs(args.shots, exist_ok=True)
    os.makedirs(args.reading_shots, exist_ok=True)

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

    # ---------- B. 朗读专项（阶段 5 追加，全部为新增断言） ----------
    print('\n[朗读专项 B1-B12]')
    shots_reading = args.reading_shots

    check(wait_reader_chapter('创世记', 2), 'reading baseline: Genesis 2 ready')
    listen_w, listen_h = bounds_size('listenBtn')
    check(find_by_id('listenBtn') is not None and listen_w == listen_h and 125 <= listen_w <= 155,
          f'listenBtn present and 40x40 ({listen_w}x{listen_h}px)')

    check(click_id('listenBtn'), 'listenBtn starts playback')
    state = wait_ui(lambda s: s[1] == 1 and s[2] is not None, 8)
    check(state[1] == 1 and state[2] is not None and STATUS_RE.search(state[2]) is not None,
          f'playbackBar appears with status 第 x/y 节 ({state[2]})')

    # 模拟器 TTS 回调既可能 100-200 ms/节，也可能接近实时（数秒/节），
    # 因此只断言「x 非递减且最终前进」，不依赖固定时长或固定节号
    samples = []
    first_x = None
    progressed = False
    deadline = time.time() + 25
    while time.time() < deadline:
        _, _, text, x, _ = ui_state()
        samples.append((text, x))
        if first_x is None:
            first_x = x
        if x > first_x:
            progressed = True
            break
        time.sleep(0.25)
    xs = [item[1] for item in samples]
    non_decreasing = all(a <= b for a, b in zip(xs, xs[1:]))
    check(non_decreasing and progressed,
          f'playing verse index non-decreasing and advances ({samples})')
    check(count_id('playbackBar') == 1, 'single playbackBar node (no stacking)')
    shot('05_smoke_playing', shots_reading)

    check(click_id('playbackToggle'), 'playbackToggle clicked (pause)')
    state = wait_ui(lambda s: s[1] == 1 and s[2] is not None and s[2].startswith('已暂停'), 5)
    paused_text = state[2] if state[2] is not None else ''
    paused_x = state[3]
    check(paused_text.startswith('已暂停 · 第'), f'paused status 已暂停 · 第 x/y 节 ({paused_text})')
    time.sleep(2.0)
    after = ui_state()
    check(after[2] == paused_text and after[3] == paused_x,
          f'paused verse stays after 2s ({after[2]})')
    shot('06_smoke_paused', shots_reading)

    check(click_id('playbackToggle'), 'playbackToggle clicked (resume)')
    state = wait_ui(lambda s: s[1] == 1 and s[2] is not None and not s[2].startswith('已暂停'), 5)
    check(state[2] is not None and state[3] >= paused_x,
          f'resume from same verse (x={state[3]} >= paused x={paused_x})')

    check(click_id('playbackToggle'), 'pause again for step checks')
    state = wait_ui(lambda s: s[1] == 1 and s[2] is not None and s[2].startswith('已暂停'), 5)
    base_x = state[3]
    if base_x > 1:
        tap_id_now('playPrevVerse')
        state = wait_ui(lambda s: s[2] is not None and s[3] != base_x, 3)
        check(state[3] == base_x - 1, f'paused playPrevVerse {base_x} -> {state[3]} (expect {base_x - 1})')
        step_x = state[3]
    else:
        tap_id_now('playPrevVerse')
        first_toast = wait_text_fast('已是本章第一节', 2)
        check(first_toast, 'paused playPrevVerse at verse 1 shows 已是本章第一节 toast')
        step_x = base_x
    tap_id_now('playNextVerse')
    state = wait_ui(lambda s: s[2] is not None and s[3] > step_x, 3)
    check(state[3] == step_x + 1, f'paused playNextVerse {step_x} -> {state[3]} (expect {step_x + 1})')

    paused_text = state[2] if state[2] is not None else ''
    hdc('shell', 'uitest', 'uiInput', 'click', '8', '700')
    time.sleep(1.0)
    hidden = ui_state()
    hdc('shell', 'uitest', 'uiInput', 'click', '8', '700')
    shown = wait_ui(lambda s: s[1] == 1, 4)
    check(hidden[1] == 0 and hidden[2] is None and shown[1] == 1 and shown[2] == paused_text,
          f'chrome tap hides/restores playbackBar with same verse (hidden={hidden[2]}, shown={shown[2]})')

    search_ok = click_id('searchBtn') and wait_text('最近搜索', 4)
    bar_on_search = find_by_id('playbackBar') is not None
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(1.2)
    state = wait_ui(lambda s: s[1] == 1, 5)
    check(search_ok and not bar_on_search and state[1] == 1 and state[2] == paused_text,
          f'search roundtrip keeps playback (page={search_ok}, onSearch={bar_on_search}, back={state[2]})')

    bookmarks_ok = click_id('bookmarksBtn') and (wait_text('还没有书签', 4) or wait_text('条书签', 4))
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(1.2)
    state = wait_ui(lambda s: s[1] == 1, 5)
    check(bookmarks_ok and state[1] == 1 and state[2] == paused_text,
          f'bookmarks roundtrip keeps playback (page={bookmarks_ok}, back={state[2]})')

    chapter_before = ui_state()[0]
    check(click_id('nextChapter'), 'nextChapter clicked while paused')
    state = wait_ui(lambda s: s[1] == 0 and s[0] != chapter_before, 6)
    check(state[1] == 0 and state[0] == chapter_before + 1,
          f'manual chapter switch stops playback and advances ({chapter_before} -> {state[0]})')

    # A11 横滑路径：起播→暂停→左滑到下一章，应停播并切章
    click_id('listenBtn')
    wait_ui(lambda s: s[1] == 1 and s[2] is not None, 8)
    click_id('playbackToggle')
    wait_ui(lambda s: s[2] is not None and s[2].startswith('已暂停'), 4)
    swipe(1000, 1400, 150, 1400)
    time.sleep(1.5)
    state = ui_state()
    check(state[1] == 0 and state[0] >= chapter_before + 2,
          f'swipe chapter switch stops playback (bar={state[1]}, ch={state[0]})')

    hdc('shell', 'uitest', 'uiInput', 'longClick', '640', '700')
    time.sleep(1.2)
    menu_ok = (find('复制经文') is not None and
               (find('添加书签') is not None or find('取消书签') is not None) and
               find('从此节朗读') is not None)
    check(menu_ok, 'long press menu shows copy / bookmark / listen items')
    check(click_id('verseListenItem'), 'verseListenItem clicked')
    state = wait_ui(lambda s: s[1] == 1 and s[2] is not None, 8)
    start_ok = state[1] == 1 and STATUS_RE.search(state[2] or '') is not None
    if start_ok:
        click_id('playbackToggle')
        wait_ui(lambda s: s[2] is not None and s[2].startswith('已暂停'), 4)
        close_ok = click_id('playbackClose') and wait_id('playbackBar', 4, present=False)
    else:
        close_ok = False
    check(start_ok and close_ok,
          f'verseListenItem starts playback then pause+close hides bar (start={start_ok}, close={close_ok})')

    # B8 自动跨章：沿用「阅读页 → 搜索 → 引用跳转」真实路径（诗篇 117 仅 2 节）
    relaunch()
    search_ok = click_id('searchBtn') and (wait_text('最近搜索', 3) or wait_text('输入关键词', 2))
    if search_ok:
        input_at(*type_center('TextInput', (640, 450)), '诗117:2')
    card_ok = wait_text('跳转 诗篇 117:2', 8)
    if card_ok:
        tap_text('跳转 诗篇 117:2')
    jump_ok = wait_text('上一章', 8) and wait_reader_chapter('诗篇', 117)
    listen_ok = jump_ok and click_id('listenBtn')
    print(f'  INFO  autonext path search={search_ok} card={card_ok} jump={jump_ok} listen={listen_ok}')
    # 章末时长随模拟器 TTS 速度波动（数秒到十余秒），只看「章节前进 + 播放条保留」
    state = wait_ui(lambda s: s[0] >= 118, 30) if listen_ok else (117, 0, None, 0, 0)
    time.sleep(1.5)
    settle = ui_state()
    shot('07_smoke_chapter_jump', shots_reading)
    check(settle[0] >= 118 and settle[1] == 1,
          f'autoNext crosses chapter (ch={settle[0]}) and keeps playbackBar (bar={settle[1]}, was {state[2]})')
    if settle[1] == 1:
        tap_id_now('playbackClose')

    # B9 关闭 autoNext：章末停止 + Toast 本章已读完
    settings_ok = open_settings_page()
    toggle_ok = settings_ok and click_toggle_row('连续朗读下一章', 'ttsAutoNextToggle', False)
    check(toggle_ok, 'autoNext switched off in settings (朗读 group)')
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(1.2)
    back_ok = wait_text('上一章', 6)
    search_ok = back_ok and click_id('searchBtn') and (wait_text('最近搜索', 3) or wait_text('输入关键词', 2))
    if search_ok:
        input_at(*type_center('TextInput', (640, 450)), '诗117:2')
    card_ok = wait_text('跳转 诗篇 117:2', 8)
    if card_ok:
        tap_text('跳转 诗篇 117:2')
    jump_ok = wait_text('上一章', 8) and wait_reader_chapter('诗篇', 117)
    print(f'  INFO  autonext-off path settings={settings_ok} back={back_ok} search={search_ok} '
          f'card={card_ok} jump={jump_ok}')
    if jump_ok:
        tap_id_now('listenBtn')
    appeared = False
    gone = False
    toast_seen = False
    gone_at = 0.0
    chapter_now = 0
    deadline = time.time() + 30
    while jump_ok and time.time() < deadline:
        ns = ui_nodes()
        bars = sum(1 for n in ns if n['id'] == 'playbackBar')
        if bars > 0:
            appeared = True
        if any('本章已读完' in n['text'] for n in ns):
            toast_seen = True
        chapter_now = 0
        for n in ns:
            m = re.match(r'^第 (\d+) 章$', n['text'])
            if m and n['y1'] < 420:
                chapter_now = int(m.group(1))
                break
        if bars == 0 and chapter_now == 117 and (appeared or toast_seen):
            if not gone:
                gone = True
                gone_at = time.time()
            if toast_seen or time.time() - gone_at > 2.5:
                break
        time.sleep(0.2)
    shot('08_smoke_autonext_off', shots_reading)
    check(gone, f'autoNext off stops at chapter end (bar gone, chapter={chapter_now}, seen={appeared})')
    check(toast_seen, 'autoNext off shows toast 本章已读完')

    # B10/B11 设置持久化与朗读分组文案（结束恢复 autoNext=true）
    relaunch()
    open_settings_page()
    toggle_present = find_by_id('ttsAutoNextToggle') is not None
    rows_ok = (find('连续朗读下一章') is not None and
               find('音色 聆小珊（女声） · 语速 固定') is not None)
    check(toggle_present and rows_ok,
          f'settings 朗读 group rows present (toggle={toggle_present}, rows={rows_ok})')
    check(wait_toggle('ttsAutoNextToggle', False), 'autoNext off persists after relaunch')
    check(click_toggle_row('连续朗读下一章', 'ttsAutoNextToggle', True), 'autoNext restored on')
    shot('09_smoke_settings', shots_reading)
    relaunch()
    open_settings_page()
    check(wait_toggle('ttsAutoNextToggle', True), 'autoNext on persists after relaunch')
    hdc('shell', 'uitest', 'uiInput', 'keyEvent', '2')
    time.sleep(1.0)
    check(wait_text('上一章', 6), 'reader visible at end of reading suite')

    ps = hdc('shell', 'ps', '-ef')
    check(BUNDLE in ps.stdout, 'app process alive at end')

    print('  SKIP  错误路径/看门狗：不可执行（无法在模拟器注入引擎故障），需按 PRD 8.3 降级人工确认')
    print('  SKIP  屏幕常亮：需真机/长时观察（模拟器无法验证 ≥60 s 不熄屏）')

    print()
    if failures:
        print(f'SMOKE FAILED ({len(failures)}): ' + '; '.join(failures))
        return 1
    print('SMOKE PASSED')
    return 0


if __name__ == '__main__':
    sys.exit(main())
