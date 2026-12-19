# 圣经阅读 App — 首版实施计划

> 配套文档：[requirements.md](./requirements.md)。本计划覆盖页面结构、数据管线与分阶段任务，工作量为人日估算（单人、熟悉 ArkTS 前提）。

---

## 1. 工程结构与模块划分

当前工程为标准 Stage 模型单 HAP，入口 [EntryAbility.ets](../bible/entry/src/main/ets/entryability/EntryAbility.ets)，页面配置 [main_pages.json](../bible/entry/src/main/resources/base/profile/main_pages.json)。

目标结构调整：

```
bible/
├── tools/
│   └── build_bible_db.py          # 构建期：数据源 → bible.db（Python 标准库，无第三方依赖）
└── entry/src/main/
    ├── resources/rawfile/bible.db # 构建产物，随包内置
    └── ets/
        ├── entryability/EntryAbility.ets   # 启动时确保数据库就绪后再加载 UI
        ├── pages/
        │   ├── Index.ets          # Navigation 容器 + NavPathStack
        │   ├── HomePage.ets       # 启动首页（继续阅读/搜索/目录/书签）
        │   ├── ReaderPage.ets     # 阅读页（首页/目录/书签/搜索推入）
        │   ├── BooksPage.ets      # 书卷列表
        │   ├── ChaptersPage.ets   # 章号网格
        │   ├── BookmarksPage.ets  # 书签列表
        │   ├── SettingsPage.ets   # 阅读设置
        │   └── SearchPage.ets     # 全文搜索（P1）
        ├── components/
        │   ├── ReaderView.ets     # 阅读视图（Reader 路由使用）
        │   ├── BookmarkCard.ets   # 书签卡片（预览 / 展开全文 / 删除）
        │   ├── VerseBlock.ets     # 节号 + 经文
        │   ├── ReaderToolbar.ets  # 底部工具栏
        │   └── ChapterGrid.ets    # 章号网格
        ├── model/
        │   ├── Book.ets           # 卷
        │   ├── Verse.ets          # 节
        │   ├── Bookmark.ets
        │   └── ReaderSettings.ets # 字号/行距/主题
        ├── data/
        │   ├── Database.ets       # RDB 初始化、rawfile 复制、schema 校验
        │   ├── BibleRepository.ets
        │   ├── BookmarkRepository.ets
        │   ├── ProgressStore.ets  # preferences 读写 + 节流
        │   ├── BookPinyin.ets     # 66 卷无调全拼排序键
        │   └── SettingsStore.ets
        └── common/
            ├── Constants.ets      # 卷数/章数常量、路由名
            └── Theme.ets          # 主题色映射
```

## 2. 页面与路由

`Index.ets` 中 `Navigation` 持有 `NavPathStack`，所有页面经 `navDestination` 构建器注册。

| 路由名 | 页面 | 入参 | 入口 |
|---|---|---|---|
| 根内容 | HomePage | 无 | App 启动 |
| `Reader` | ReaderPage | `bookId, chapter, verse?` | 首页「继续阅读」/ 书签 / 搜索 / 目录 |
| `Books` | BooksPage | 无 | 首页「圣经目录」/ 阅读页底部"目录" |
| `Chapters` | ChaptersPage | `bookId` | 书卷列表 |
| `Bookmarks` | BookmarksPage | 无 | 首页书签「全部」/ 阅读页工具栏 |
| `Settings` | SettingsPage | 无 | 阅读页工具栏 |
| `Search` | SearchPage | 无 | 首页搜索入口 / 阅读页工具栏（P1） |

- 导航栈根为首页（HomePage，非路由），每次启动展示继续阅读、搜索入口、圣经目录与最近书签；阅读页由首页、书签、搜索、目录等 push 进入，返回即回首页。
- 首页在阅读页销毁（`aboutToDisappear` flush 后写 `home.refresh`）与书签变更（`bookmarks.changed`）时静默刷新，不显示加载态。
- 大屏（lg 断点，窗口宽 ≥840vp）下，阅读页内部渲染目录侧栏与正文并排；侧栏含书卷切换与章节列表，选章原地切换。

## 3. 数据管线（构建期 + 运行期）

### 3.1 构建期：`tools/build_bible_db.py`

数据源已锁定（2026-11-30）：open-bibles `chi-cuv-simp.usfx.xml`（经典和合本简体，Public Domain），对比见 [data-source-comparison.md](./data-source-comparison.md)。

```
输入 chi-cuv-simp.usfx.xml（SHA-256 记录在 meta）
  → 解析 USFX（book/c/v），复用内置 66 卷元数据（全名/缩写/约新旧约/章数）
  → 〔…〕内嵌注抽取到 notes 表，正文移除；（）保留
  → 应用 tools/corrections.json（代上 21:31→22:1 分节修正，及 3 处文本替换）
  → 校验：
      ① 卷数 = 66，章数 = 1189
      ② 每卷章数对照内置标准表
      ③ 节号从 1 连续，无空文本，无重复主键，无重复标点
      ④ 经典疑难节存在性：太18:11、太17:21、可16:20、徒8:37、约壹5:7、启22:21
      ⑤ 修正规则必须命中（源文件变动时构建失败而非静默跳过）
  → 逐字注音（tools/pinyin_annotate.py，pypinyin TONE + 专名/多音字人工覆盖）
       每个字符一个 token（空格分隔），标点为空白 token；校验 token 数 == 字符数
  → 写入 bible.db（PRAGMA journal_mode=DELETE，schema 见 requirements.md §8）
      verses 增加 pinyin 列；meta：source_repo, source_file, source_sha256, edition, license,
      counts, pinyin_engine, pinyin_bytes, built_at, schema_version=3
      VACUUM
  → 输出构建报告（卷/章/节/注/拼音计数、标题用字差异、修正项、体积）
```

当前构建结果：66 卷 / 1189 章 / 31,100 节 / 974 条注 / 923,452 个汉字全部注音，数据库约 8.8 MB。

### 3.2 运行期：首启初始化

1. `EntryAbility.onCreate` 调用 `ensureDatabase(context)` 预热；`onWindowStageCreate` 立即 `loadContent`。入口页等待同一初始化 Promise（模块级单例，去重），就绪后渲染，失败展示重试页。
2. RDB 默认路径为 `context.databaseDir + '/rdb/' + name`，因此目标文件是 `databaseDir/rdb/bible.db`；校验 `meta.schema_version` 与 `verses` 总数（31,100）：
   - 存在且通过 → 直接 `relationalStore.getRdbStore` 打开，进程内复用实例。
   - 不存在/校验失败 → **先导出旧库的 bookmark_groups/bookmarks/progress**（旧库无 `group_id` 列时回退读取并置 0），清理旧库及 `-wal`/`-shm`/`.tmp`，用 `resourceManager.getRawFileContentSync('bible.db')` 读入，写临时文件后 `fs.renameSync` 原子替换，再打开并复核，回填分组、书签（含归类）与进度；仍失败则删库抛错。schema v1→v2（新增拼音列）、v2→v3（新增 `bookmark_groups` 表与 `bookmarks.group_id DEFAULT 0`，未分组以 0 表示）均走此升级路径。
3. 打开后只读访问经文表，书签/进度表可写。
4. 失败处理：入口页展示"数据初始化失败 + 重试"，重试会重置初始化 Promise；不静默崩溃。

### 3.3 阅读性能策略

- 每次只查当前章的节（`WHERE book_id=? AND chapter=? ORDER BY verse`），单章数据量小，无需分页。
- 相邻章节内容在翻章动画前预取，缓存 3 章（上一章/当前/下一章）。
- 全文搜索用 `LIKE '%kw%'`（P1）；31k 节规模下可接受，若卡顿再评估 FTS 方案。

## 4. 关键实现要点

### 4.1 翻章手势

采用"三页窗口"的 `Swiper`：

- `Swiper` 中固定 3 个页（前/当前/后），`index=1`；
- 滑动手势结束后切到目标章，动画完成再无动画重置回 `index=1`，实现无限翻章；
- 跨卷边界时预取逻辑切换为相邻卷的首/末章，全书边界不循环并轻提示；
- 若真机上横向 Swiper 与正文纵向滚动冲突不可接受，备选方案：`List` 横向 + 自定义手势，工作量 +1 人日。

### 4.2 字号与主题

- 设置项用 `AppStorage` + `@StorageLink` 双向绑定，`SettingsStore` 在变更时写 preferences；
- 字号用 vp 数值，禁止写死行高；行距用倍数换算；
- 主题通过资源限定目录 `base` / `dark` 的 `color.json` 实现，米黄主题用运行时动态色覆盖；
- 深色模式需在 `Index.ets` 监听 `ConfigurationConstant.ColorMode`。

### 4.3 进度写入

- 阅读页监听 `List.onScrollIndex`，取首个可见节的节号；1s 防抖写入 preferences（`progress.lastBookId/Chapter/Verse`）与 `progress` 表（分卷最后阅读章，供章号网格标记）；
- 切章、组件销毁（退出阅读页）、应用切后台时强制 flush：`EntryAbility.onBackground` 通过 AppStorage `progress.flushRequest` 通知阅读页；
- 冷启动读取 preferences 恢复卷/章/节，首页展示上次位置；点击「继续阅读」后当前章加载完成再 `scrollToIndex`，定位误差 ≤ 1 节；
- 多个阅读实例（首页、目录、书签、搜索跳转的阅读页）通过 AppStorage `reader.position` 同步位置，避免各入口显示不一致。

### 4.4 平板适配

- 用 `GridRow` 断点 sm/md/lg 控制布局；
- 正文容器 `constraintSize({ maxWidth: 720 })` 且 `alignSelf(ItemAlign.Center)`；
- `Navigation` 固定 `NavigationMode.Stack`：Auto 会在 md/lg 分栏，把阅读页挤进 240vp navBar。侧栏改为**阅读页内部自适应分栏**：窗口宽 ≥840vp 时左侧渲染 288vp 目录侧栏（书卷切换 + 章节列表），右侧正文保持 720vp 限宽；手机与 md 仍为全屏阅读、目录走页面推入。

### 4.5 拼音注音

- **数据**：构建期用 pypinyin（TONE 声调符号）按短语词典生成逐字音节；非汉字字符为空 token，严格保证 `tokens.length == text.length`，阅读页可直接按字对齐。专名/多音字用 `CHAR_FORCE`（耶→yē、血→xuè）与 `WORD_OVERRIDES`（吗哪 mǎ nǎ、阿们 ā mén、拿撒勒 ná sā lè 等）纠正；`tools/verify_pinyin.py` 校验全库对齐与覆盖。
- **展示（何时展示）**：默认关闭；入口两处 —— 设置页「拼音注音」开关与阅读页 Aa 半模态内的「拼音注音」开关（持久化 `settings.pinyin`），即时生效、重启保持。开启后居中页经文由 `components/RubyText` 以 `StyledString` + `CustomSpan` 逐字自绘（上拼音、下汉字）：每字占 1em 固定字格，拼音 0.42em（不低于 7vp）且在所属字格上方居中，超过 1.05 字格时按比例微缩，避免相邻长音节相碰；标点不注音并并入前一字所在 Span，折行时标点不会落到行首，拼音也始终只对齐首字。正文单字缺字形时（扩展 B 区生僻字）用 `textToGlyphsWithFallback`（API 26+）取系统回退字体绘制。折行与行高交给 Text 段落排版（系统可在 CustomSpan 之间折行，无需零宽占位）。组件自行订阅字号/行距/主题（`@StorageLink` + `@Watch`），改动实时重绘；注音 Text 从无障碍树隐藏（`accessibilityLevel('no')`），整节语义由 ListItem 的 `accessibilityText` 提供。
- **性能与范围**：仅对 Swiper 居中页启用 ruby（前后预取页保持纯文本），单章每节一个 Text（内部百余 CustomSpan），字形 TextBlob 与画刷按字号/颜色缓存复用；长按经文菜单（复制/书签）在两种模式下均可用；切到其他页面/关闭开关立即回退纯文本。
- **已知限制**：多音字与生僻专名以短语词典+人工覆写为主，个别语境仍可能偏差；自绘文字不参与系统文本选择（整节复制由长按菜单提供）；API < 26 设备缺少系统字体回退接口，扩展 B 区生僻字（全库约 16 处）可能缺字；拼音列使 DB 增加约 4.8 MB（release HAP 约 8.8 MB，仍远低于 20 MB 上限）。

### 4.6 界面框架（主流化 → 商业级质感）

- **设计基座**：`common/Theme.ets` 的 `Palette` 统一 background/surface/text/secondaryText/tertiaryText/divider/accent/onAccent/highlight/pressed/cardShadow；浅色为暖纸 #F6F4EF + 白卡，米黄 #F2E7CF + #FBF4E3，深色 #141517 + #1D1F23；卡片统一柔光投影（深色为透明阴影靠描边），按压态 `pressed` 用于列表行；禁止页面自造灰色块。页面左右留白统一取 `Theme.PAGE_PADDING`（16vp），卡片内部统一取 `Theme.CARD_PADDING`（16vp）；标题、卡片、列表、侧栏与面板共用同一左右基线，不在页面内另加 4/8vp 缩进。
- **阅读页**：顶栏 = 返回（可返回时）+ 书名小字 /「第 N 章」大字 + 搜索图标，surface 底 + 发丝线；底部工具栏 5 项图标+文字（上一章/目录/书签/设置/下一章），图标降噪为 secondaryText、标签 tertiaryText；按压态由 `@State toolbarPressed` 显式管理（onTouch Down 设置、Up/Cancel 与各 onClick/aboutToDisappear 清除），避免 stateStyles pressed 在弹层或跳转后残留；工具栏顶部 2vp 卷内进度细线（accent，按 当前章/总章数）；正文区右下角悬浮「↑ 置顶」按钮（`scrollTopBtn`，71×40vp，surface + 发丝描边 + 柔光，accent 图标文字，显式按压态）：仅当工具栏可见且本章已向下滚动（center List 首个可见节 index > 0）时显示，点击 `scrollToIndex(0, true)` 平滑回顶并自动隐藏，切章复位；经文左右 22vp 留白、节号小字；轻点正文隐藏/显示工具栏：以 `onTouch` 记录按下位置与时间，抬起时位移 <12vp 且 <320ms 才切换，滑动翻章不误触。
- **长按菜单**：经文不启用 `copyOption`，改用 `bindContextMenu(..., ResponseType.LongPress)` 绑定「复制经文 / 添加书签」：快速轻点不弹菜单（仅显隐工具栏），持续长按才弹出。`copyOption` 会唤起系统选词浮层并抢占长按，导致应用菜单无法出现、书签入口失效；取舍为整节复制，换取书签可用与三主题一致。
- **阅读设置半模态**：底部 `bindSheet`（拖动条，344vp）内提供字号 A−/滑块/A+、行距 1.2/1.5/1.8、主题圆形色卡（白/米黄/深色/跟随系统）、拼音开关与「更多设置」入口；修改即时生效并持久化，主题切换同步系统 ColorMode。
- **目录/章网格**：目录页顶部搜索卡（surface + 柔光）+「旧约 / 新约」分段快速定位（`Scroller.scrollToIndex` 跳组，`onScrollIndex` 同步选中态）+ 书卷目录列表/栅格双视图（NavDestination 标题栏 `menus` 切换；栅格 `GridRow` sm3/md4/lg5 列，书卷卡片白底发丝描边，选择持久化到 `books.grid`）+ 列表「拼音排序」分段（`books.pinyin` 持久化；读取 `BookPinyin.ets` 无调全拼，按全拼排序后合并为首字母 `BookSection`，`ForEach` 生成 A–Z `ListItemGroup`，点旧约/新约即清空拼音态并回到两段分组）+ 右侧字母索引（仅渲染实际首字母，点击 `scrollToIndex` 到对应分组，当前字母 accent 高亮；拼音列表行右侧预留 46vp 索引轨道避免遮挡）+ `List.sticky` 吸顶分组 + 书卷行按压态 + 内嵌发丝分隔线；章网格白卡描边（sm6/md8/lg10、44vp、圆角 12），在读 accent 底 + 柔光投影；`Scroll` 默认 `Alignment.Center` 会把不足一屏的网格垂直居中，统一改为 `Alignment.TopStart`，章号与节号网格均从标题下方顶部排布；章页顶部信息卡显示「上次读到第 N 章 · 第 M 节」与总章数，并内嵌「章节后选择小节」开关（默认开启）：开启时点章号，同一页切换为与章号同款的节号网格（复用 `ChapterGrid` 的断点与白卡样式；标题卡提供「章节目录」返回与共 N 节，上次读到的节在对应章内高亮），选节即带 verse 跳转，系统返回键先回到章节目录；关闭时点章号直接进入该章。旧「按节定位」底部面板与阅读页侧栏入口已移除；目录页不再重复放置继续阅读卡（统一由首页承担）。
- **顶栏标题跳转**：阅读页标题分为书名与章号两个点击区（带 chevron 提示；书名 15vp Medium、`titleBookBtn` 点击区 30vp），书名直达书卷目录（Books），章号直达当前书卷的章节目录（Chapters，携带 bookId），手机与平板行为一致。
- **翻章方向锁**：`ReaderView` 在 `Swiper` 上绑定 `onTouch` 记录起点与轴向：`Move` 时若 `|dy| ≥ 8vp` 且 `|dy| > |dx|` 则置 `swipeLocked=true` 并通过 `.disableSwipe(true)` 锁定本次手势（抬手后延迟 50ms 复位，新手势按下立即清除）；同时用 `onGestureJudgeBegin` 读取首个触点相对起点的 `|dx| / |dy|`，`|dx| < 1.5 * |dy|` 时返回 `GestureJudgeResult.REJECT` 拒绝内置横滑，正常横滑保持原生 Swiper 跟手动画；`onSwipeChange` 与页面销毁时清理锁与定时器。
- **合节占位节（并于上节）**：`model/Verse.ets` 提供 `isMergedPlaceholder` / `visibleVerses` / `resolveVerseNumber`；阅读页 List 仅渲染过滤后的可读节，跳转锚点与朗读滚动使用可读列表下标，`pendingVerse`/`jumpVerse` 先回退到上一可读节并高亮；`BibleRepository.search` 增加 `v.text <> '并于上节'`；`ChaptersPage` 选节网格保留标准节号并把点选占位节解析到上一节；朗读队列由 `centerVerses()`/`onChapterReady` 统一过滤占位节，播放条按可读节序显示；数据与 31,100 节标准编号不变。
- **按节跳转停靠**：Swiper 子页以 `pageGeneration` 为 key，相邻章预取完成会重建列表并复位滚动；为此在跳转后保留 1.5s 的 `jumpVerse` 锚点，在 0/120/300ms 重试 `scrollToIndex`，并在后续 `updateSlotVerses` 中再次重试，确保书签/搜索/阅读位置按节跳转真正停在目标节（GIF 证据见验收记录）。
- **书签/搜索/设置**：书签统一由 `BookmarkCard` 渲染（首页 compact 2 行 / 书签页 3 行 + 删除）；查询同时取完整经文，预览仍限 30 字，仅当预览被截断时显示「展开」，展开后切换为全文并移除行数上限、按内容自然撑高卡片，「收起」恢复预览；条数 + 相对日期（刚刚/N 分钟前/今天/昨天/M月D日/跨年日期）；**时间排序**：条数行新增 `bookmarkSortBtn`（chevron_up/down +「最新添加/最早添加」），`bookmarks.sort` 持久化（desc/asc，默认 desc），页面内按 `createdAt` 排序并回退 `id`，筛选列表与分组内均生效，切换时通过 key 纳入排序态刷新列表，首页最近书签保持最新 5 条不变；**书签页布局**：条数行只保留「条数 + 排序 + 新建分组」，筛选 chip 独占一行横向滚动（不再与固定按钮抢宽），选中自定义分组时在筛选条下单独展示「当前分组：名称 + 重命名/删除」操作行；`BookmarkCard` 改用分区点击：取消整卡 `onClick`，仅引用/日期区与经文正文点击打开书签，按钮周边空白不再误触跳转；分组标签与展开/收起按钮高 38vp（约 67×38 / 71×38vp）并带按压态，删除按钮 36×36vp；**书签分组**：schema v3 新增 `bookmark_groups(id, name UNIQUE, created_at)` 与 `bookmarks.group_id`（0=未分组），`BookmarkRepository` 提供分组增删改与书签归类；书签页筛选 chip 行（`bookmarkFilterAll`/`bookmarkGroupChip-<id>`/`bookmarkFilterUngrouped`/`bookmarkNewGroupBtn`）+ 有分组时按组渲染 `ListItemGroup` 吸顶分组头，卡片分组标签（`bookmarkGroup-<id>`）点击打开「移动到分组」半模态（52vp 行高、14vp 圆角、新建分组为独立强调行，可在选择器内新建分组并归入）；新建/重命名使用 190vp 底部半模态：顶部一行「取消 / 标题 / 保存」+ 全宽输入框（键盘弹出时取消/创建按钮保持可见），名称去空格非空且不重名；选中分组时独立操作行提供重命名/删除（删除确认后组内书签回流未分组）；ForEach key 纳入 `dataVersion` 与分组信息，保证归类/重命名后卡片标签、筛选条数与首页标签即时刷新；搜索框阴影卡 + 最近搜索（preferences 键值对最多 8 条，去重置顶、可清空；提交/跳转时记录）+ 结果与引用阴影卡；设置按「阅读/外观/关于」分组，标题在卡外，chip 选中 accent、未选中 surface + 发丝描边。
- **大屏分栏**：阅读页根容器监听 `onAreaChange`，宽 ≥840vp 时以 `Row` 渲染 288vp 侧栏 + 正文；侧栏头部可切换书卷（半模态书卷列表，选中后打开该书上次阅读章），章节列表标「在读」（圆角选中底）并自动滚动居中；工具栏「目录」在大屏开合侧栏，手机仍推入目录页；底栏 5 图标在宽屏收敛到 720vp 列内居中，避免铺满宽屏。
- **可测性**：关键控件补 `id`（searchBtn/settingsBtn/prevChapter/…、pinyinToggle/immersiveToggle、fontPlus/fontMinus、sideBookRow），冒烟脚本按 id 定位；工具栏显隐单独两条断言（当前共 113 项，含朗读专项）；新增 titleBookBtn/titleChapterBtn/verseSelectToggle/chapterStepBack/scrollTopBtn、testamentOtBtn/testamentNtBtn 供标题跳转、小节开关、返回章目录与新旧约快速定位断言；新增 homeResumeCard/homeSearchEntry/homeCatalogBtn/homeBookmarksAll 供首页入口、继续阅读刷新、搜索与返回路径断言；新增 bookmarkSortBtn 供书签时间排序切换断言；新增 bookViewToggle/bookTile-<id>/booksPinyinSortBtn/pinyinLetter-<letter> 供书卷列表/栅格切换、拼音排序与字母定位断言；搜索页断言兼容「最近搜索」空查询态。

## 5. 阶段任务拆解

### M1 数据与阅读核心（约 6–7 人日）

| 任务 | DoD | 估算 |
|---|---|---|
| 数据源选型与对比报告（2–3 个候选：完整性、错字抽检、许可） | 选定源 + 记录版本 | 1d |
| `build_bible_db.py` 与校验 | 生成 db，校验全绿，抽检通过 | 1.5d |
| 首启初始化 `Database.ets` | 首次安装/覆盖升级/失败重试三路径验证 | 0.5d |
| Navigation 骨架 + 路由 | 6 个页面可互相跳转，返回栈正确 | 0.5d |
| 书卷列表 + 章号网格 | 66 卷/1189 章可达，位置标记 | 1.5d |
| 阅读页（含长按复制、标题栏） | 抽检 10 章逐字一致 | 1.5d |
| 三页窗口翻章 + 跨卷边界 | 边界用例与快速连滑 20 次通过 | 1d |

### M2 体验闭环（约 5 人日）

| 任务 | DoD | 估算 |
|---|---|---|
| 阅读设置页 + 持久化 | 字号/行距/主题重启保持 | 1.5d |
| 深色模式 + 米黄主题 | 四主题组合无对比度问题 | 1d |
| 进度记忆（含节定位、节流写入、后台 flush） | 首页继续阅读直达且误差 ≤ 1 节 | 1d |
| 书签（增删、列表、跳转高亮） | 重启保留，幂等 | 1d |
| 平板/横屏断点布局 | 四种形态真机通过 | 0.5d |
| 拼音注音（新增） | 全库逐字注音、开关持久化、升级保留书签、主机校验 0 错位 | 1d |

### M3 打磨与发布准备（约 4 人日 + 外部等待）

| 任务 | DoD | 估算 |
|---|---|---|
| 全文搜索（P1，可裁剪） | 关键词命中、跳转、空态 | 2d |
| 无障碍与性能（冷启动、包体积、内存） | 达到 NFR 指标 | 1d |
| 回归与真机测试 | 端到端验收清单全过 | 1d |
| 合规确认与上架材料（包名、图标、隐私声明） | 应用市场资料提交 | 外部依赖 |

**合计约 15–18 人日**，不含数据源寻源沟通与合规审批等待。

### 5.1 交付状态（2026-11-30）

| 里程碑 | 状态 | 说明 |
|---|---|---|
| M1 数据与阅读核心 | 已完成 | 数据源锁定与建库、首启/升级/失败重试、Navigation、书卷/章网格、阅读页、三页翻章与边界提示全部落地；smoke 回归 + 10 章逐字校验通过 |
| M2 体验闭环 | 已完成 | 设置持久化（字号/行距/主题/沉浸/拼音）、三主题 + 系统深浅色联动（含系统栏与原生标题栏随主题变色）、进度记忆、书签、拼音逐字注音（schema v2，升级保留书签与进度）、断点适配（720vp 限宽 + GridRow sm/md/lg；≥840vp 阅读页目录侧栏 + 正文分栏） |
| M3 打磨与发布准备 | 代码范围已完成 | 全文搜索 + 引用跳转、无障碍语义、沉浸模式、拼音注音、界面主流化与高端化（暖纸色板/柔光卡片/按压态、首页继续阅读卡、章页内节号两级网格（替代旧按节定位）、顶栏标题分段跳转、章节目录小节选择开关、书卷页新旧约快速定位、最近搜索、书签相对日期与自定义分组、设置分组、图标栏/轻点显隐/Aa 半模态）、按节跳转停靠锚点、平板 2880×1920 横屏与 1920×2880 竖屏实测（侧栏分栏/底栏 720 居中/章页内节号网格 720 居中）、冷启动 90–113ms、HAP 8.8MB（含拼音库 8.8MB）；剩余为外部依赖（上架资质、正式签名、平板真机四形态截图、TalkBack 真机走查） |
| M4 朗读（增量，2026-12-02） | 已完成（模拟器验收） | 系统离线 TTS（聆小珊女声）、顶栏入口 + 迷你播放条、逐节连播与当前节高亮滚动、章末自动续章、暂停/继续（同节重读）、上一节/下一节、长按「从此节朗读」、设置「连续朗读下一章」持久化、朗读期间常亮；回调乱序守卫、会话失效与多阅读页宿主栈；冒烟增至 113 项（debug/release 全过，2 项 SKIP 需真机）；范围与取舍见 [reading-feature-plan.md](./reading-feature-plan.md)，证据见 [acceptance.md](./acceptance.md) #26 |

M4 为 2026-12-02 追加的 v1.1 增量，不在上表 15–18 人日 MVP 合计内。回归命令与证据见 [acceptance.md](./acceptance.md)；数据对比见 [data-source-comparison.md](./data-source-comparison.md)。

## 6. 风险与预案

| 风险 | 影响 | 预案 |
|---|---|---|
| 候选数据源质量不达标 | 阻塞 M1 | 优先选有校对记录的开源数据集；必要时多源逐节交叉比对，只采用一致部分并标记差异 |
| Swiper 与纵向滚动手势冲突 | 阅读体验 | 备选横向 List + 手势方案（+1d） |
| rawfile 复制首次失败 | 无法启动阅读 | 临时文件 + rename 原子替换；失败页重试；保留 JSON 兜底导入方案 |
| 平板适配拖慢 M2 | 交付延期 | 先保证手机；侧栏于界面升级阶段以阅读页内分栏落地 |
| 宗教信息服务资质未通过 | 无法大陆上架 | 提前确认；预案为侧载/企业分发/境外渠道 |
| 字体授权问题 | 无法内置宋体 | MVP 仅系统字体，需求已排除 |

## 7. 下一步建议

从 M1 的第一项开始：筛选并比对 2–3 个和合本开源数据源，产出数据质量对比（卷/章/节计数、抽检错字、许可条款），据此锁定唯一数据源，再编写 `tools/build_bible_db.py`。
