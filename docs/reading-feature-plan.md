# 圣经朗读（TTS）— 阶段 1 PRD（可执行级）

| 字段 | 内容 |
|---|---|
| 版本 | v1.0（已冻结；2026-12-03 模拟器验收通过，真机听感/后台待验） |
| 日期 | 2026-12-02（冻结与复核修正见第 14 章） |
| 负责人 | 阶段 1（产品需求 + 技术预研） |
| 依据 | [reading-feature-feasibility.md](./reading-feature-feasibility.md)（模拟器实测） |
| 约束 | 不推翻 PM 已定方向；硬技术阻碍与替代方案见第 12 章 |

---

## 1. 产品目标

让用户「不离开阅读位置就能把这一段听完」：一键从当前可见处开始，逐节连续朗读，读完自动续下一章，暂停后回到原节继续，全程离线、不联网、不引第三方引擎。

**成功判据**：在模拟器上完成「点朗读 → 播放条出现 → 逐节推进 → 暂停/继续 → 关闭」闭环；在任何失败情况下不崩溃、有可读错误文案、可随时退出；朗读中的正文位置与高亮始终与音频节一致。

### 1.1 用户故事

| # | 故事 | 验收要点 |
|---|---|---|
| US-1 | 读到一半想听，点顶栏「朗读」，从当前看到的那一节开始念 | 起始节 = 当前可见首节；高亮并滚动到可视区 |
| US-2 | 做家务时想连续听，让它自己一节一节、一章一章往下念 | 逐节自动下一节；章末按设置自动进下一章；全书末停止 |
| US-3 | 被打断时点暂停，回来点继续，从刚才那一节重新念 | 暂停保留当前节；继续从该节重读（不用 API 26 的 pause） |
| US-4 | 只想听某一节 | 长按经文 →「从此节朗读」 |
| US-5 | 手动翻章时不想继续念 | 滑动/上一章/下一章/目录/侧栏切章即停 |
| US-6 | 设备不支持或引擎出错时不要闪退 | 播放条显示不可用文案与错误码，可关闭，可重试 |
| US-7 | 听的时候屏幕别灭 | 朗读期间常亮，停止/离开阅读页恢复 |

## 2. 范围

### 2.1 v1 必做

1. 系统离线 TTS（`textToSpeech.createEngine({language:'zh-CN', person:13, online:1})`；`import { textToSpeech } from '@kit.CoreSpeechKit'`），不联网、不引第三方。
2. 顶栏「朗读」入口（`listenBtn`，40×40）。
3. 迷你播放条 `playbackBar`：播放/暂停、上一节、下一节、关闭、状态文案、错误文案。
4. 逐节播报 + `onComplete` 自动下一节 + 章末自动下一章（`settings.tts.autoNext` 默认 true）+ 全书末停止。
5. 当前朗读节高亮（复用 `palette().highlight`）并自动滚动到可视区。
6. 长按经文菜单新增「从此节朗读」。
7. 手动切章即停；进入搜索/书签页保持朗读；返回首页停止。
8. 暂停 = `stop()` 保留当前节；继续 = 从当前节重读。
9. 设置页「朗读」分组：连续朗读下一章开关（持久化）。
10. 朗读期间屏幕常亮（`window.setWindowKeepScreenOn`）。
11. 异常降级：不可用文案 + 不崩溃。
12. 可测性：全部关键控件带 `id` 与无障碍语义。

### 2.2 P1（本阶段只写清边界，不实现）

- 后台/锁屏播放（`isBackStage:true` + `ohos.permission.KEEP_BACKGROUND_RUNNING` + `backgroundModes: ['audioPlayback']` + 连续任务通知），见可行性 3 章。
- 语速调节（仅当 SDK 提供 rate 能力后；见 4.8）。
- 音色选择（男声 21 需 `downloadVoice` 联网下载，涉及联网与授权，不同步进 v1）。
- 定时关闭（睡眠定时）、朗读进度记忆（下次从上次朗读处继续）、锁屏/通知栏控制。

### 2.3 明确不做

- 任何在线 TTS、第三方 TTS、云端合成、音频缓存/离线音频包。
- 逐字/逐句卡拉 OK 式高亮，声纹/情感参数。
- 朗读历史列表、分享音频、导出。
- 修改现有阅读/翻章/书签/搜索行为（除本 PRD 明示的停止联动）。

## 3. 术语与状态

| 术语 | 定义 |
|---|---|
| 朗读节 | 当前正在播报的节（`bookId/chapter/verse`） |
| 可见首节 | ReaderView 的 `currentVerse`（`onCenterScroll` 首个可见节），为 0 时视为本章第 1 节 |
| 自动续章 | 章内最后一节完成且开关开启时，自动加载并朗读下一章第 1 节 |
| 会话 | 一次「进入朗读 → 停止/关闭」；每会话有独立 `sessionId`，用于 requestId 唯一化 |

## 4. 交互规格

### 4.1 入口：顶栏朗读按钮

- 位置：阅读页顶栏（`ReaderView.ets` Header，934–1020）右侧，在搜索按钮**左侧**，顺序为 `[返回][书名/章号][朗读][搜索]`。
- 尺寸与样式：`40×40`、`borderRadius(20)`、`justifyContent(FlexAlign.Center)`，与 `searchBtn` 完全一致；图标 `SymbolGlyph($r('sys.symbol.speaker_wave_2'))`、21vp、`palette().secondaryText`（朗读中切换为 `palette().accent`）。
- 属性：`id('listenBtn')`，`accessibilityText('朗读本章')`。
- 点击行为：
  - 状态 `idle/stopped`：以「可见首节」为起点开始朗读（`starting`）。
  - 状态 `playing`：等同 `playbackToggle`（暂停）。
  - 状态 `paused`：等同继续播放。
  - 状态 `starting`：忽略重复点击（防抖 500 ms）。
  - 状态 `error`：重新尝试创建引擎并朗读（错误条不消失，直到成功或关闭）。
- 不改变顶栏高度（58vp）与标题点击区（书名 30vp）。

### 4.2 播放条结构

位置：正文（`ChapterSwiper`）与底部工具栏（`Toolbar`）之间，即 `ReaderView.Content` 中 `ChapterSwiper()` 之后、`Toolbar()` 之前（对应 `ReaderView.ets` 771–774）。
显隐：`state ∈ {starting, playing, paused, error}` 时显示；`idle/stopped` 隐藏。随 `chromeVisible` 一起显隐（轻点正文隐藏工具栏时同步隐藏播放条，音频不中断；再轻点恢复）。

| 元素 | id | 尺寸/样式 | 文案与无障碍 | 行为 |
|---|---|---|---|---|
| 容器 | `playbackBar` | 全宽，高 56vp，`palette().surface` 底，顶部 0.5vp `palette().divider` 发丝线；正文宽屏时内容 `constraintSize({maxWidth:720})` 居中 | 不用 `accessibilityGroup`（否则四个按钮会被合并成一个节点、读屏无法单独操作），仅根节点 `accessibilityText('朗读控制条')`；各按钮保留自身语义 | — |
| 状态文案 | `playbackStatus` | 13vp `palette().secondaryText`，`maxLines(1)`，`textOverflow(Ellipsis)`，`layoutWeight(1)`，左内边距 16vp | 文案见下；`accessibilityText` = 「正在朗读，第 x 节，共 y 节」（暂停时前缀「已暂停，」） | 无点击 |
| 上一节 | `playPrevVerse` | 40×40 点击区，图标 `sys.symbol.chevron_left` 20vp `secondaryText` | `accessibilityText('上一节')` | 见 4.5 |
| 播放/暂停 | `playbackToggle` | 44×44 点击区，图标 `sys.symbol.pause_fill` / `sys.symbol.play_fill` 26vp，颜色 `palette().accent`（不做实心圆底，避免新色块） | `accessibilityText('暂停朗读' / '继续朗读')` | 播放→暂停；暂停→继续；error→重试 |
| 下一节 | `playNextVerse` | 40×40，`sys.symbol.chevron_right` 20vp `secondaryText` | `accessibilityText('下一节')` | 见 4.5 |
| 关闭 | `playbackClose` | 40×40，`sys.symbol.xmark` 18vp `tertiaryText`，右内边距 8vp | `accessibilityText('关闭朗读')` | 停止并关闭播放条（`stopped → idle`） |
| 错误文案 | `playbackError` | 14vp `palette().secondaryText`，最多 2 行；**替换**状态文案位置，播放/上一节/下一节隐藏，仅保留关闭 | 文案见 8.2；`accessibilityText` 同文案 | 无点击 |

`playbackStatus` 文案（固定，不新增其他措辞）：

| 状态 | 文案 |
|---|---|
| starting | `准备朗读…` |
| playing | `第 x/y 节`（x=当前章节内的节序号 1..y，y=本章节数） |
| paused | `已暂停 · 第 x/y 节` |
| error | 见 8.2（展示于 `playbackError`，不占 `playbackStatus`） |

### 4.3 状态机

```
idle ──点击 listenBtn / 菜单「从此节朗读」──> starting
starting ──引擎就绪且已 send──> playing（收到 onStart）
starting ──onError / createEngine 失败 / 8s 无回调──> error
playing ──点击 toggle──> paused（stop 引擎，保留节）
playing ──最后一个完成──> stopped（隐藏/收起）
paused ──点击 toggle──> starting（对当前节重新 speak）──> playing
paused ──点击上一/下一节──> paused（更新节、高亮、滚动，保持暂停）
error ──点击 toggle──> starting（重试）
任意 ──关闭 / 手动切章 / 离开阅读页 / 全书末──> stopped ──> idle（隐藏）
```

实现约束：

- `starting` 在 `createEngine` 阶段显示 200–1000 ms，必须立即出播放条，禁止无反馈。
- `stopped` 是「一次性事件态」：触发清理（`stop()`→延时 100 ms→`shutdown()`→`keepScreenOn(false)`）后立刻回到 `idle`，不作为可见 UI 状态。
- 状态由 `TtsPlayer` 单一持有并通过一次 `onUpdate(snapshot)` 推给 UI，UI 不自行推断。

### 4.4 逐节与跨章规则

1. 起点：`chapter` 的 `verses` 数组；`startIndex = max(0, currentVerse - 1)`（按 `verse` 号匹配，找不到则 0）。
2. 播报文本：`verse.text`（原样，不含节号；正文已无 `〔〕` 注）。
3. `onComplete` → `index+1` → speak 下一节；`onError` → `error`；不要用定时器估算时长。
4. 章内最后一节完成：
   - `autoNext === true` 且存在下一章（跨卷时下一卷首章）→ 播放器驱动切章：保持播放条与播放意图，`applyChapter(next)`，CENTER 槽数据就绪后从第 1 节播放。
   - `autoNext === false` 或已是全书末章 → `stopped`，并 Toast（`autoNext` 关：`本章已读完`；全书末：`已读完最后一章`）。
5. 自动跨章**不得**弹出对话框、不得改变字号/主题/拼音状态；允许 Swiper 正常翻章动画。
6. 全书末（启 22:21 完成）：`stopped` + Toast `已读完最后一章`。
7. **已预载槽（PM 冻结新增）**：CENTER 的下一章通常已被三页窗口预取，`applyChapter` 后该槽 `verses` 已就绪、不会触发 `updateSlotVerses`。此时播放器必须直接以该槽 `verses` 从第 1 节续播，不能等待加载事件；只有槽仍在加载时才挂起等待，并设 5 s 超时 → `stopped` + Toast `下一章加载失败`。

### 4.5 暂停、继续、上一节、下一节

| 操作 | 行为 |
|---|---|
| 暂停 | `engine.stop()`；保留 `index` 与高亮；`state=paused`；`keepScreenOn` 保持 true（用户仍在本页朗读语境） |
| 继续 | `state=starting` → 对**当前节** `speak()` 从头读；不从中间恢复（不使用 `pause()/resume()`，因其 `@since 26.0.1`，compatibleSdk 为 24） |
| 上一节 | `index-1`；若已是第 1 节：Toast `已是本章第一节` 并保持原状态；播放中则继续播新节，暂停中则停在新的节（高亮+滚动） |
| 下一节 | `index+1`；若已是本章最后 1 节：按 4.4 第 4 条处理（autoNext 开则跨章并从第 1 节续播；否则 Toast `已是本章最后一节` 且保持） |
| 关闭 | `stopped`：`stop()`、`shutdown()`、隐藏播放条、`keepScreenOn(false)` |

### 4.6 与滑动/切章/目录/长按菜单/设置页的关系

| 场景 | 规格 |
|---|---|
| 横滑翻章（`onSwipeChange`） | 先 `stopPlayback('chapter')`：停引擎、隐藏播放条、常亮恢复；再执行原有翻章 |
| 工具栏上一章/下一章（`goChapter`） | 同上 |
| 目录侧栏选章（`selectSidebarChapter`）/ 切换书卷（`selectSidebarBook`） | 同上 |
| 顶栏书名/章号跳目录后选章 | 目标 ReaderView 为新实例 → 旧实例 `aboutToDisappear` 时停止；同时 `reader.position` 变化会触发旧实例 `onExternalPosition`，该路径同样视为手动切章 → 停止 |
| 播放器自动跨章 | 内部置 `autoDriven=true` 后再 `applyChapter`，`applyChapter/onExternalPosition` 中据此跳过停止逻辑，完成后复位 |
| 进入搜索页（顶栏搜索） | **保持朗读**（ReaderPage 仍在导航栈）；音频继续；播放条随页面不可见，返回后状态与节不变 |
| 进入书签页（工具栏书签） | 同上，保持朗读 |
| 从阅读页返回首页（pop ReaderPage） | `aboutToDisappear` → 停止 + `shutdown` + 常亮恢复 |
| 长按经文菜单 | 在原「复制经文」「添加书签」之后追加「从此节朗读」（`MenuItem`，`id('verseListenItem')`）；点击后关闭菜单，从该节开始朗读并高亮滚动；若当前正在朗读则切换起点（stop 后重新开始，不弹确认） |
| 设置页（阅读设置半模态 / Settings 页） | 朗读不中断；关闭开关只影响后续章节边界，不影响当前章 |
| 拼音注音开启 | 朗读不受影响；高亮作用在 ListItem 容器上，拼音模式同样高亮 |
| 沉浸模式 | 无影响；播放条在安全区内 |
| 大屏分栏 | 播放条只出现在正文列（右侧），不跨侧栏 |

### 4.7 高亮与自动滚动

- 新增 `@State speakingVerse: number = 0`；`playing/starting/paused` 期间等于当前朗读节号，`idle/stopped` 归 0。
- ListItem 背景判定（`ReaderView.ets` 1150–1151）改为优先级：`speakingVerse` → `highlightVerse` → 透明；颜色均为 `palette().highlight`，不引入新色值、不加边框/灰色块。
- 与现有「按节跳转闪烁高亮」（2500 ms 自动清除）互不干扰：闪烁高亮仍用 `highlightVerse`。
- 滚动：CENTER 列表 `scrollers[CENTER].scrollToIndex(index, true, ScrollAlign.AUTO)`（最小滚动，避免每节把正文顶到顶部）；滚动失败 try/catch 忽略，不影响播报。
- 仅在节变更时滚动；暂停/继续/重播同一节不重复滚动（同一 index 直接跳过）。

### 4.8 语速：v1 不提供（依据）

- `SpeakParams` 在 SDK 声明中只有 `requestId` 与 `extraParams`；`extraParams` 文档仅列 `style/locate/name/isBackStage`，**没有 speed/rate/pitch/volume 字段**（`@hms.ai.textToSpeech.d.ts` 348–400 行）。
- 因此 **v1 不提供语速调节**，设置页不出现语速控件、不出现可点但无效的入口；仅在「朗读」分组下用一行说明文字：`音色 聆小珊（女声） · 语速 固定`（13vp `tertiaryText`，不可点，与 Q4 决议一致）。
- 若后续 SDK 新增 rate 能力，再作为 P1 增补；不得以「调 extraParams 猜测参数」方式实现。

### 4.9 屏幕常亮

- 仅在 `starting/playing` 时调用 `window.setWindowKeepScreenOn(true)`；`paused/stopped/error`、离开阅读页、页面销毁时 `setWindowKeepScreenOn(false)`（PM 冻结：暂停即释放常亮，避免长时间 pause 徒耗电）。
- 实现：`ReaderView` 通过 `getUIContext().getHostContext()` 取 `UIAbilityContext`，`context.windowStage.getMainWindowSync()`，全部 `try/catch` + `hilog.warn`，失败不影响朗读。
- 退到后台不额外处理（v1 前台闭环）；回前台若仍在播放，常亮保持。

## 5. 视觉规格

| 项 | 规格 |
|---|---|
| 底色 | 播放条 `palette().surface`；不新增灰色块、不使用 `Theme.UNSELECTED_BG` 作容器底 |
| 分隔 | 顶部 0.5vp `palette().divider`；与工具栏之间不重复加线（工具栏已有 2vp 进度线） |
| 图标色 | 播放/暂停 `accent`；上一/下一节 `secondaryText`；关闭 `tertiaryText`；朗读中顶栏入口 `accent` |
| 文字 | 状态 13vp / 错误 14vp；均为 `secondaryText`（错误不用红色，避免新色板；不改变语义可读性） |
| 点击区 | 全部 ≥40×40；图标视觉尺寸 18–26vp；相邻点击区间距 ≥8vp |
| 高度 | 播放条 56vp；出现/消失用 180 ms `Curve.EaseOut` 透明度过渡（条件渲染下不做高度动画） |
| 宽度 | 内容最大 720vp 居中（与工具栏一致）；正文 `PageContent` 左右 22vp 不变 |
| 深色/米黄 | 只用 `Theme.palette()`，三套色板下自动适配；禁止硬编码色值 |
| 无障碍字号 | 状态文案允许被系统字体缩放到 1.3 倍不截断（`maxLines(1)` + `textOverflow`），错误文案 `maxLines(2)` |

## 6. 技术架构

### 6.1 类职责

| 文件（新增） | 职责 | 不做什么 |
|---|---|---|
| `data/TtsService.ets` | 封装 `textToSpeech`：单例引擎创建/复用、`setListener` 常驻、`speak/stop/shutdown`、把 `onStart/onComplete/onStop/onError` 归一化为 `TtsEvent`；错误码转文案；保证 `shutdown` 后不再触达引擎 | 不持有节列表、不知道 UI、不决定下一节 |
| `data/TtsPlayer.ets` | 播放控制器：会话、`state`、`verses`、`index`、`sessionId/seq` 生成 requestId；回调守卫（id 匹配、必须见 start、去抖）；自动下一节/跨章判定；把快照推给宿主（`PlaybackHost`） | 不直接操作数据库、不渲染、不弹 Toast |
| `model/PlaybackState.ets` | `TtsState` 枚举、`PlaybackSnapshot`（`state/ bookId/ chapter/ verse/ index/ total/ errorCode/ errorText/ visible`）、`PlaybackHost` 接口 | 无逻辑 |
| `components/PlaybackBar.ets` | 纯 UI：`@Prop snapshot` + 5 个回调（toggle/prev/next/close/retry）；负责 id、语义、视觉 | 不持有引擎、不改状态 |

`PlaybackHost`（由 `ReaderView` 实现）：

```ts
interface PlaybackHost {
  centerVerses(): Verse[];                 // 当前 CENTER 槽的节
  visibleVerse(): number;                  // currentVerse，0 表示章首
  onSpeakingVerse(bookId: number, chapter: number, verse: number): void; // 高亮 + 滚动
  onSnapshot(snapshot: PlaybackSnapshot): void;                          // 驱动 UI
  onAutoAdvance(bookId: number, chapter: number): void;                  // 播放器请求切章
  onToast(message: string): void;
}
```

### 6.2 回调驱动状态与守卫（开发必读，来自实测）

1. 只用**一个**常驻 listener（在引擎创建成功后立即 `setListener`，之后不再重复设置）。
2. requestId 规则：`bible-<sessionId>-<seq>`，`seq` 单调递增；回调 `id !== 当前在飞 requestId` → 记录 warn 后丢弃。
3. 必须「已收到当前 id 的 `onStart`」才接受其 `onComplete`（实测出现过上一句的 complete 迟到投递，见可行性 2.3）。
4. `onComplete/onStop` 处理后立即清空在飞 id，并置 200 ms 去抖窗口，窗口内重复回调丢弃。
5. `isBusy()` 不作为状态依据（`speak()` 后立即读仍是 false）。
6. 启动看门狗：`speak()` 后 8 s 内未收到 `onStart` → 判定失败（`error`），文案用通用「朗读服务无响应」；收到 `onStart` 即解除（长句不被误杀）。`onStart` 之后若引擎再无 `type=1` complete 且不报错，当前无二次看门狗，属已知残余风险（需真机长跑验证）。
7. 停止顺序：`stop()` → 100 ms → `shutdown()`；`shutdown()` 后不再调用引擎方法。
8. 错误码映射：`1002300001` 文本长度异常、`1002300002` 语言不支持、`1002300003` 音色不支持、`1002300005` 引擎创建失败、`1002300007` 服务未初始化/已关闭、其他 → 「朗读服务异常（code）」。
9. **会话失效（PM 冻结新增）**：每次 `stopPlayback` 递增 `sessionId`；回调的 requestId 前缀不是当前会话一律丢弃，确保「停止/切章后」迟到的 onStart/onComplete 不会把播放条重新拉起或推进节号。
10. 重新 `createEngine` 必须串行（Promise 互斥）；创建中再次点击/重试只复用同一 Promise，禁止并发创建引擎。

### 6.3 与 ReaderView 的集成点（文件级定位）

| 位置（当前行号） | 改动 |
|---|---|
| `Header()` 934–1020 | 在 `searchBtn`（996–1009）前插入 `listenBtn` 40×40 |
| `Content()` 756–797 | 在 `ChapterSwiper()` 与 `if (this.chromeVisible) { this.Toolbar() }` 之间插入 `PlaybackBar({...})`；新增 `@State snapshot` / `player` 成员；`aboutToDisappear` 调 `stopPlayback()` |
| `applyChapter()` 185–209 | 入口加 `if (!this.autoDriven) { this.stopPlayback('chapter'); }`；结束后若 `autoDriven` 保留播放意图 |
| `onSwipeChange()` 381–396 | 调用 `stopPlayback('swipe')` |
| `goChapter()` 462–469、`selectSidebarChapter()` 420–425、`selectSidebarBook()` 427–441 | 调用 `stopPlayback('manual')` |
| `onExternalPosition()` 587–602 | 非 `autoDriven` 时 `stopPlayback('external')` |
| `updateSlotVerses()` 244–268 | 若 CENTER 槽更新且 `autoDriven` 待播 → `player.onChapterLoaded(verses)`；否则若正在朗读本章节，忽略 |
| `PageContent()` ListItem 1113–1152 | 背景优先级加入 `speakingVerse`；ListItem 增加 `id('verse-<verse>')`（可选，便于测试，不影响现有 id） |
| `VerseMenu()` 1060–1071 | 追加 `MenuItem({content:'从此节朗读'})` + `id('verseListenItem')` |
| 新方法 | `startPlayback(startVerse)`、`pausePlayback()`、`resumePlayback()`、`stepVerse(delta)`、`closePlayback()`、`stopPlayback(reason)`、`setKeepScreenOn(on)`、`onSnapshot()`（实现 `PlaybackHost`） |

### 6.4 文件级改动清单

**新增**

- `bible/entry/src/main/ets/data/TtsService.ets`
- `bible/entry/src/main/ets/data/TtsPlayer.ets`
- `bible/entry/src/main/ets/model/PlaybackState.ets`
- `bible/entry/src/main/ets/components/PlaybackBar.ets`

**修改**

- `bible/entry/src/main/ets/components/ReaderView.ets`（入口、播放条、高亮滚动、菜单、停止联动、常亮、生命周期）
- `bible/entry/src/main/ets/data/SettingsStore.ets`（新增 `KEY_TTS_AUTO_NEXT`、默认值 true、`ensureDefaults/init` 读写与归一化）
- `bible/entry/src/main/ets/pages/SettingsPage.ets`（新增「朗读」分组）
- `bible/tools/runtime_smoke.py`（阶段 5 新增断言；本阶段只给断言口径，见 11.2）

**不改**

- `docs/requirements.md`、`docs/implementation-plan.md`、`docs/acceptance.md`、`README.md`（按阶段 8 再同步）、数据库 schema、现有路由与翻章逻辑。

## 7. 数据与持久化

| 键 | 类型 | 默认 | 归属 | 说明 |
|---|---|---|---|---|
| `settings.tts.autoNext` | boolean | `true` | prefs `bible_settings` + AppStorage | 章末连续朗读下一章 |
| `SettingsStore.KEY_TTS_AUTO_NEXT` | string 常量 | `'settings.tts.autoNext'` | 代码 | — |
| AppStorage `tts.playing`（可选） | boolean | false | 运行时 | 供入口图标着色；非持久化 |

- 朗读位置、播放条状态**不持久化**（v1 无「续听」）；进度仍走既有 `ProgressStore`（随滚动自动更新）。
- 无新增权限、无网络请求、无新增数据库表。

## 8. 异常与降级

### 8.1 故障矩阵

| 故障 | 行为 |
|---|---|
| `createEngine` 失败/超时（>3 s） | `error`；播放条保留、状态区替换为 `playbackError`；`playbackToggle` 重试；关闭可用；不崩溃 |
| `speak()` 抛异常 | 同 `error`，文案带 code |
| `onError` 回调 | 停止链路，`error`，文案带 code；不回退自动重试（避免死循环） |
| 8 s 无 `onStart`（启动看门狗） | `error`，文案「朗读服务无响应」 |
| 下一章加载失败（DB 异常） | 停止，Toast `下一章加载失败`；不崩溃 |
| 屏幕常亮设置失败 | 忽略（warn 日志），朗读继续 |
| 引擎被系统回收（`1002300007`） | `error`；重试时重新 `createEngine` |

### 8.2 错误文案（`playbackError`）

- 引擎不可用：`朗读服务不可用（1002300005）`
- 语言/音色不支持：`当前设备不支持中文朗读（1002300002/1002300003）`
- 服务未初始化/被回收：`朗读服务已中断，请重试（1002300007）`
- 无响应：`朗读服务无响应，请重试`
- 未知：`朗读失败（code）`
- 统一规则：文案不超过 2 行，末尾不拼长 message（完整 message 仅 `hilog.error`）。

### 8.3 模拟器无 TTS 时如何验收（降级标准）

若某台模拟器/真机 `createEngine` 失败（判定：点击朗读后 3 s 内出现 `playbackError`）：

| 检查 | 期望 |
|---|---|
| 播放条出现 | `playbackBar` 存在，`playbackError` 文案含错误码或「不可用」 |
| 控件 | `playbackToggle/playPrevVerse/playNextVerse` 不显示；`playbackClose` 可点 |
| 关闭 | 点击后播放条消失，阅读页可继续滑动/长按/收藏 |
| 重试 | 再点 `listenBtn` 不崩溃、不叠加播放条，仍显示错误（或恢复播放） |
| 不崩溃 | 连续点 5 次、切章、进出搜索/书签页，进程存活 |
| 音频类断言 | **不做**（音质/语速/时长只能真机验收） |

在此降级模式下，验收只覆盖「错误可见、可退出、不崩溃」，其余自动化断言（逐节推进、暂停、跨章）标记为「不可执行」并记录设备原因，不得判为功能失败。

## 9. 无障碍

- `listenBtn`：`朗读本章`（不写「本段」，避免与长按菜单「从此节朗读」混淆；PM 若要求「朗读本段」文案仅需改 `accessibilityText`，不影响实现）。
- `playbackStatus`：`正在朗读，第 x 节，共 y 节`（暂停时 `已暂停，第 x 节，共 y 节`）。
- 按钮语义见 4.2；`playbackBar` **不使用** `accessibilityGroup`（避免把四个按钮合并成一个读屏节点），各按钮保留独立语义。
- 高亮不改变读屏顺序；朗读不抢占焦点（不主动 `requestFocus`）。
- 错误文案可被读屏聚焦一次（`accessibilityLevel('yes')`）。

## 10. 性能与资源

- 引擎全应用单例；离开阅读页 `shutdown()`，再次进入重建（实测 200–963 ms，可接受）。
- 每句一次 `speak`，无音频缓冲/文件；单章 100 节以内无内存增长（只持有当前章 `Verse[]`）。
- 自动跨章时复用现有 `applyChapter` 与相邻章预取，不新增数据库查询路径（CENTER 槽数据由既有 `getChapter` 提供）。
- 播放条是轻量 Row，无阴影、无模糊，不影响滚动帧率。
- 日志：`hilog` tag `TtsService/TtsPlayer`，仅在状态迁移与错误时打印，避免每节刷日志。

## 11. 验收标准

### 11.1 功能验收（人工 + 自动化混合，可勾选）

- [ ] A1 阅读页顶栏搜索按钮左侧出现朗读按钮，40×40，`id=listenBtn`，语义「朗读本章」。
- [ ] A2 点击后播放条出现于正文与工具栏之间，`id=playbackBar`，状态文案先 `准备朗读…` 后 `第 x/y 节`。
- [ ] A3 起始节 = 当前可见首节；若未滚动则从第 1 节开始；该节高亮（`palette().highlight`）且滚动到可视区。
- [ ] A4 逐节自动推进：状态文案的 `x` 单调不减，直到章末；期间不出现重复推进（同一次完成只前进一节）。
- [ ] A5 章末自动进入下一章（`autoNext=true`）：跨章后状态回到 `第 1/y 节` 并继续播报；跨卷（如创世记 50 → 出埃及记 1）同样成立。
- [ ] A6 关闭 `settings.tts.autoNext` 后章末停止，Toast `本章已读完`，播放条消失。
- [ ] A7 全书末（启 22 章末节）完成后停止并 Toast `已读完最后一章`。
- [ ] A8 暂停：点击 `playbackToggle` 后立即静音、文案变 `已暂停 · 第 x/y 节`、高亮保留；继续后从**同一节**重读（不是下一节）。
- [ ] A9 上一节/下一节：`playPrevVerse/playNextVerse` 生效并同步高亮+滚动；第 1 节再上一节给 Toast；本章末节再下一节按 A5/A6 规则处理。
- [ ] A10 关闭：`playbackClose` 后播放条消失、音频停止、屏幕常亮恢复。
- [ ] A11 手动切章（横滑、上一章、下一章、侧栏选章、切换书卷、外部位置跳转）任一路径都立即停止朗读并隐藏播放条。
- [ ] A12 顶栏进入搜索页 / 工具栏进书签页：朗读不中断，返回后仍为同一节、播放条状态不变。
- [ ] A13 从阅读页返回首页：朗读停止，首页正常显示进度（不出现残留音频）。
- [ ] A14 长按经文菜单出现三项（复制经文 / 添加/取消书签 / 从此节朗读），点第三项从该节开始朗读并高亮。
- [ ] A15 朗读中改变字号/行距/主题/拼音：播放不中断，高亮随渲染更新。
- [ ] A16 朗读中轻点正文隐藏工具栏：播放条同时隐藏，音频继续；再轻点恢复，状态与节不变。
- [ ] A17 设置页存在「朗读」分组与开关（`id=ttsAutoNextToggle`），默认开，修改后重启保持；同组显示「语速 固定 · 跟随系统默认」不可点说明。
- [ ] A18 朗读期间屏幕不自动熄灭（真机/模拟器观察 ≥60 s）；关闭后恢复系统超时。
- [ ] A19 反复「开始→暂停→继续→关闭」10 次，无崩溃、无叠加播放条、无残留音频。
- [ ] A20 自动跨章连续读 3 章（如诗篇 23 → 24 → 25），状态、高亮、滚动始终一致，无空窗卡死。

### 11.2 自动化断言口径（`tools/runtime_smoke.py`，阶段 5 实现）

建议新增约 14–18 条，全部基于 id 与文本，不依赖音频时长：

1. 进入阅读页后 `find_by_id('listenBtn')` 存在。
2. `click_id('listenBtn')` → `find_by_id('playbackBar')` 存在。
3. `wait_text('第 1/')`（或正则 `第 \d+/\d+ 节`）出现 → 状态文案格式正确。
4. 轮询 8 s，`playbackStatus` 文本中的 `x` 非递减（解析 `第 x/y 节`）。
5. `click_id('playbackToggle')` → `wait_text('已暂停 · 第')`。
6. 暂停期间 2 s 内 `x` 不变。
7. `click_id('playbackToggle')` → 文案回到 `第 x/y 节` 且 `x` 与暂停时相同（允许 +0）。
8. `click_id('playPrevVerse')` / `click_id('playNextVerse')` 后 `x` 相应变化（若越界则 Toast 文案出现）。
9. `click_id('playbackClose')` → `find_by_id('playbackBar')` 为空。
10. `click_id('listenBtn')` 后 `longClick` 经文 → 菜单出现「从此节朗读」。
11. 长按菜单点「从此节朗读」→ 播放条出现，且 `x` 等于所点节号。
12. 朗读中 `click_id('nextChapter')` → 播放条消失且章节已切换。
13. 朗读中 `click_id('searchBtn')` → 返回后播放条仍在（同一 `x`）。
14. 设置页存在 `ttsAutoNextToggle`，切换后 `relaunch()` 仍保持；结束恢复原值（与现有 pinyin/immersive 用例同风格）。
15. 全书末/章末场景：关掉 autoNext 后用短章（诗篇 117，2 节）验证 15 s 内播放条消失（降级为 `wait_text` 判断）。
16. 全程断言进程存活：`hdc shell ps -ef | grep com.example.bible` 有输出。

> 模拟器注意：complete 可能在 100 ms 级返回（见可行性 2.2），断言必须使用「格式匹配 + 非递减」而非固定节号或固定等待；短章（诗篇 117）用于快速到章末。

### 11.3 回归（不得破坏既有能力）

- [ ] 既有冒烟全部通过（朗读断言追加在末尾、不改旧断言；当前 debug/release 均 113 项，2 项 SKIP 需真机）。
- [ ] 顶栏布局在 320–1280vp 宽度下不换行、不遮挡书名/章号。
- [ ] 三主题 × 深色 × 拼音开/关下播放条对比度与高亮可见。
- [ ] 搜索/书签/目录/设置返回路径与朗读状态互不污染。

## 12. 风险与待真机验证

| # | 风险 / 待验证 | 说明 | 应对 |
|---|---|---|---|
| 1 | 真机音质、语速、停顿、专名读音 | 模拟器只有 120 ms 级 complete，无法评估 | 真机走查诗篇 23、创世记 1、启 22，记录听感 |
| 2 | 回调迟到/重复（已实测） | 可能跳节/重复推进 | 6.2 守卫规则 + 阶段 5 断言 4「非递减」+ 日志核对 |
| 3 | 部分设备无中文离线音色 / 21 号未下载 | createEngine `1002300005` | 固定 13 号；错误态降级验收 |
| 4 | 后台/锁屏播放 | `isBackStage` 已被接受，但需连续任务与权限，模拟器无法验证 | 单列 P1，独立评估 |
| 5 | 自动跨章的视觉跳变 | 播放器驱动 `applyChapter` 会触发现有翻章动画与滚动复位 | 允许动画；若真机观感突兀，P1 改为「预加载下一章 + 无缝切换」 |
| 6 | 朗读与手动滚动的冲突 | 用户手动滚动到别处时高亮仍跳回朗读节 | v1 接受；P1 可加「跟随朗读/自由浏览」开关 |
| 7 | 播放条与工具栏同显隐的取舍 | 隐藏 chrome 时看不到暂停 | 已决：随 chrome 显隐，轻点恢复 |
| 8 | `onStart` 后无二次看门狗 | 若引擎只回 `type=0` 且不报错，可能停在 playing 无音频；`onStop` 与空 requestId 错误已收敛为 paused/失败 | v1 接受；真机长跑验证，必要时加基于 `isBusy()` 的滞后探活 |
| 9 | `createEngine` 与 `release` 竞态 | 极少数快速关闭时，新引擎可能保留到下次释放；无叠播、无用户可见 | 单例复用；后续可加 generation 取消 |

## 13. 决策记录与待 PM 确认

**已由本 PRD 定稿（可在评审时推翻）**

1. 入口语义取「朗读本章」（「本段」语义与长按菜单区分度低）。
2. `person` 固定 13（21 号需下载；实测 createEngine 失败 `1002300005`）。
3. v1 不提供语速调节，依据 `SpeakParams` 无 speed/rate 字段。
4. 暂停 = `stop` 并保留节，继续 = 从该节重读；不使用 API 26 的 `pause/resume`（compatibleSdk 24）。
5. 播放条随 `chromeVisible` 显隐（音频不中断）。
6. 手动 `playNextVerse` 走到章末时按 `autoNext` 规则跨章（与自动续章一致）。
7. 错误态不自动重试，避免死循环；由用户点 `playbackToggle`/`listenBtn` 重试。
8. 自动跨章不改设置、不弹确认；全书末给 Toast。

**待 PM 确认**

- ~~Q1~~ 已决：随 `chromeVisible` 显隐，音频不中断。
- ~~Q2~~ 已决：v1 不暂停/不跟随；仅节变更时滚动，接受手动浏览与朗读高亮的短暂冲突。
- ~~Q3~~ 已决：只保留 `本章已读完` / `已读完最后一章` 两条，不增加。
- ~~Q4~~ 已决：展示一行 `音色 聆小珊（女声） · 语速 固定`（13vp tertiaryText，不可点）。

---

## 14. PM 评审冻结决议（2026-12-02）

**范围冻结**：按第 2.1 节实现；P1（后台/锁屏、语速、音色选择、睡眠定时、续听）全部不进本阶段。

**追加约束（开发必守）**

1. 暂停不保持屏幕常亮；`starting/playing` 才开启常亮。
2. 自动跨章必须兼容「下一章槽已预载」：直接使用现有 `verses` 续播，不得干等加载事件（另加 5 s 加载超时兜底）。
3. `stopPlayback` 必须使会话失效（sessionId 递增）；迟到回调只能被丢弃，不能重启播放或推进节。
4. `createEngine` 串行化，失败后用户重试复用/重建均可，但不得并发创建。
5. 不新增权限、不联网、不改数据库、不改既有冒烟断言顺序；新增断言只能追加在文件末尾。
6. 图标可直接使用已确认存在的系统 symbol：`speaker_wave_2`、`play_fill`、`pause_fill`、`xmark`、`chevron_left`、`chevron_right`。
7. 播放条与顶栏入口的点击区、字号沿用第 5 章，不得引入灰色胶囊或实心圆底。
8. 文档修正：无障碍状态文案统一为「正在朗读，第 x 节，共 y 节」；常亮规则以 4.9 最新版为准。

**阶段 4 复核修正（2026-12-02）**

9. 章末手动「下一节」在播放中触发时，必须先 `stop()` 当前句并作废在飞请求，再请求跨章，避免双声道叠播。
10. 宿主切换（搜索/书签结果打开新阅读页）时，必须向**旧宿主**推一帧 idle 快照，避免返回旧阅读页后残留「伪播放中」播放条；播放器维护宿主栈，只有栈顶宿主可停止会话（`stopFromHost` 归属校验），下层宿主在顶层销毁后自动恢复接管。
11. `fail()`（看门狗/onError/speak 异常）必须释放引擎（内部先 stop），既防止迟到音频与重试叠播，也保证 1002300007 等故障在重试时重新 createEngine。
12. 跨章加载期间（pendingNext）点上一节/下一节统一 Toast「正在切换章节」并忽略，避免与在途切章竞争。
13. 播放条容器**不使用** `accessibilityGroup`，否则四个按钮会合并为一个节点、读屏无法单独操作。
14. 自动跨章窗口只豁免「目标章本身」的滑动/外部位置事件；用户滑向其它章仍立即停播。
15. 引擎主动 `onStop`（如音频焦点丢失）时从 playing 回落到 paused，不留在无音频的 playing 死态；空 requestId 的 `onError` 在存在在飞请求时按当前请求失败处理。
