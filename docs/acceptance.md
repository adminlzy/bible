# 验收记录（运行时 + 静态）

> 更新：2026-12-15。设备：DevEco 模拟器（API 26，`hdc` 连接 127.0.0.1:5555），安装未签名 HAP 可行。
> 回归工具：[tools/runtime_smoke.py](../bible/tools/runtime_smoke.py)（安装/启动/逐页断言/截图）。
> 构建：DevEco 自带 hvigor + JBR，`assembleHap`（debug/release）。

## 1. 功能验收矩阵

| 需求 | 说明 | 实现 | 编译 | 运行时证据 | 状态 |
|---|---|---|---|---|---|
| FR-0 | 启动首页（继续阅读/搜索/目录/书签列表） | ✅ | ✅ | 安装启动先见首页：标题、继续阅读卡、搜索入口、圣经目录卡和书签区（`66_padding_home.jpeg`）；首页目录按钮进入书卷目录（旧约 39 卷）并可返回；首页搜索入口直接进入搜索页并可返回；阅读后返回首页「继续阅读」更新为「创世记 第 3 章」并一键回到该章；新增创世记 2:2 书签后首页显示引用、相对日期「刚刚」与预览，「全部」进入书签页（`62_home_bookmarks.jpeg`）；深色主题同布局（`63_home_dark.jpeg`）；smoke 77 项含启动首页、首页搜索、首页目录、返回刷新、继续阅读 | 通过 |
| FR-1 | 66 卷/1189 章可达、分组与缩写 | ✅ | ✅ | 目录页旧约 39 卷、创世记 50 章网格、点击进章；阅读页顶栏书名字号 15、点击区 30vp（`78_reader_title.jpeg`），书名→书卷目录、章号→当前书卷章节目录均实测；章页「章节后选择小节」开关默认开启，点章号同页切换为该章节号网格并直达目标节（创 5:3 落地高亮），返回键先回到章节目录；关闭后点章号直接进入该章（截图 48~53，smoke 77 项）；书卷页提供「旧约 / 新约」分段快速定位，点按滚动到对应分组且滚动时选中态同步（截图 54~56）；标题栏「列表/栅格」切换即时生效并重启保持，手机 3 列、平板 5 列自适应（`73_books_grid.jpeg`、`74_books_grid_tablet.jpeg`）；列表「拼音排序」按无调全拼排序并按首字母 A–Z 分组，A 组阿摩司书、C 组出埃及记/传道书/创世记顺序正确，点旧约/新约恢复正典分组，手机与平板均实测且重启保持（`75_books_pinyin.jpeg`、`76_books_pinyin_tablet.jpeg`）；右侧字母索引仅列出实际首字母，点 S 直达「S · 7 卷」（撒迦利亚书…使徒行传）、点 Q 直达「Q · 1 卷」（启示录），当前字母 accent 高亮且不遮挡章数箭头（`77_books_pinyin_index.jpeg`） | 通过 |
| FR-1b | 目录按节选择 | ✅ | ✅ | 旧「按节定位」底部面板与阅读页侧栏入口已移除，统一为章页内两级网格：开关开启（默认）时点章号，同一页切换为与章号同款的节号网格（标题卡含「章节目录」返回与共 N 节），上次读到的节在对应章内高亮；选节直达并置顶高亮（实测创 5:3），返回键先回章节目录；关闭开关点章直接进入。冒烟含默认开启、点章选节、旧入口不存在、关闭直进；平板横屏同布局不拥挤（截图 48~53） | 通过 |
| FR-2 | 单章渲染、节号、标题常驻、长按复制 | ✅ | ✅ | 创世记 1/4 渲染；标题固定；长按经文弹出应用菜单「复制经文 / 添加书签」（整节复制，轻点不弹菜单、仅显隐工具栏，长按不再唤起系统选词）；抽检 10 章 273 节与源 USFX 逐字一致（0 差异，[verify_chapters.py](../bible/tools/verify_chapters.py)） | 通过（剪贴板内容未读取校验） |
| FR-2（合节） | 「并于上节」占位节处理 | ✅ | ✅ | 源数据 69 处「并于上节」为与上节合排的占位节：阅读页隐藏占位行（民数记 1 只显示 1-20、22、24…）；搜索排除占位节（搜「并于上节」无结果，搜「上节」仅命中彼得后书 1:6）；引用「民1:21」与章节目录选节 21 均回退到民数记 1:20 并高亮；朗读队列过滤占位节（民数记 1 可读 41 节，20/41 → 下一节 21/41 跳过 21 节）；数据与 31,100 节标准编号不变；截图 `bible/shots/placeholder/01~06`；113 项冒烟回归 debug 113 PASS / 0 FAIL / 2 SKIP | 通过 |
| FR-3 | 横滑翻章、跨卷、边界提示 | ✅ | ✅ | 创 3→4 滑动成功；启示录 22 后继续滑动停留本章并弹出「已经是全书最后一章」；回滑进入启示录 21；跨卷逻辑经数据库模拟（玛 4→太 1） | 通过 |
| FR-4 | 字号/行距/主题持久化 | ✅ | ✅ | 字号 27、行距 1.8、米黄主题重启后保持；实际应用字号与行距；白/米黄/深色三套配色真机切换生效（阅读页与设置页截图）；应用主题联动系统 ColorMode，状态栏图标与原生标题栏随主题变色（深色白字、浅色黑字、米黄同色，截图 /tmp/dark2、light2、sepia2） | 通过 |
| FR-4b | 拼音注音 | ✅ | ✅ | 全库 31,100 节逐字注音（923,452 个汉字全覆盖，主机 `verify_pinyin.py` 0 错位）；设置页与阅读页 Aa 半模态开关即时生效、重启保持；ruby 改为 `RubyText` 的 `StyledString`+`CustomSpan` 逐字自绘：每字 1em 字格、拼音 0.42em 居中且长音节自动微缩，标点并入前字后拼音不再被带偏（旧 Flex 实现标点错位与代理对索引错位已修复，放大图 `bible/shots/high-end/59_reader_pinyin_alignment.jpeg`）；扩展 B 区生僻字（如耶 50:32 的𤏲）用系统字体回退正常显示（`60_reader_pinyin_rare_fallback.jpeg`）；字号/主题切换实时重绘（浅色 `57_reader_pinyin_grid.jpeg`、深色 `58_reader_pinyin_dark.jpeg`）；长按菜单/书签在注音模式可用；smoke 77 项含注音开/关/重启 | 通过（多音字/专名以词典+人工纠正，个别语境仍可能偏差） |
| FR-5 | 进度记忆（卷/章/节） | ✅ | ✅ | 强杀重启先回首页，继续阅读显示创世记 2 第 1 节，点击进入该章；`database ready (existing)`；smoke 覆盖阅读后返回首页刷新为创世记 3 | 通过 |
| FR-6（分组） | 书签自定义分组 | ✅ | ✅ | 新建/重命名/删除分组，重名与空名校验；卡片分组标签「未分组」、「应许」等点击打开「移动到分组」半模态，可在其中新建分组并归入；书签页「全部 / 各分组 / 未分组」筛选 chip 显示条数，选「全部」时按分组展示吸顶分组头；首页最近书签卡片显示分组标签；删除分组后组内书签回流「未分组」且其余分组不受影响；重启后分组与归类保留；方案与细节见验收记录 27，截图 `bible/shots/groups/01~08` | 通过 |
| FR-6 | 书签增删/列表/跳转高亮 | ✅ | ✅ | 添加创 4:2、列表预览、相对日期（刚刚/N 分钟前/今天/昨天/日期）、跳转定位并黄色高亮；预览超过 30 字时首页与书签页卡片显示「展开」，展开后显示完整经文并按全文高度自适应（申命记 34:9 卡片高度 404→478px，「收起」恢复预览；≤30 字的出埃及记 2:8 不显示展开，`64_bookmark_expand_home.jpeg`、`65_bookmark_expand_page.jpeg`）；保留书签数据的 65 项冒烟 debug/release 均全过；**时间排序**：书签页条数行新增排序切换（`bookmarkSortBtn`），默认「最新添加」时创 1:2 在创 1:1 前，点击切为「最早添加」后顺序反转，强杀重启仍保持最早在前，恢复默认后清理测试数据；截图 `bible/shots/high-end/82_bookmarks_sort_latest.jpeg`、`83_bookmarks_sort_earliest.jpeg` | 通过 |
| FR-7 | 平板/横屏断点 | ✅ | ✅ | 正文/目录/列表/设置/搜索全部 720vp 限宽居中；章号网格 GridRow sm6/md8/lg10；**≥840vp 阅读页分栏**：288vp 目录侧栏（书卷切换 + 章列表 +「在读」标记 + 收起，旧按节入口已移除）+ 右侧正文，正文 720vp 限宽；工具栏「目录」在大屏开合侧栏、手机仍推全屏目录，底栏 5 图标收敛在 720 列内居中；阈值临时降为 300vp 强制宽屏实测通过；**平板模拟器横屏 2880×1920（1440×960vp）**与**竖屏 1920×2880（960×1440vp）**：侧栏约占 30%、正文约 640~720vp，不拥挤；章页内节号网格与章号网格同款断点与白卡样式、内容 720 居中，平板横屏实测不拥挤（截图 40~46、52~53）；首页同为 720 居中卡片布局；书卷目录栅格 sm3/md4/lg5 列，平板 720 居中 5 列实测不拥挤；smoke 77 项全过 | 通过（分屏/折叠等其余形态待真机） |
| FR-8 | 全文搜索 | ✅ | ✅ | 输入「神爱世人」命中约翰福音 3:16，片段与高亮；点击跳转；主机侧边界：`%`/`_`/`\` 均转义为 0 条，神爱世人=1 条，约≥500 条（LIMIT 生效） | 通过 |
| FR-9 | 经文引用跳转 | ✅ | ✅ | 输入「约3:16」出现「跳转 约翰福音 3:16」，点击进入约翰福音 3 | 通过 |
| FR-10（增量） | 朗读（离线 TTS） | ✅ | ✅ | 顶栏 `listenBtn` 40×40（实测 140×140px@3.5x）；播放条「第 x/y 节」逐节推进且非递减、单条不叠加；暂停 2 s 节号不动、继续回同节；上一节/下一节、关闭；章末 autoNext 跨章（诗 117→118 第 1/29 节持续播放）；关 autoNext 章末停并提示「本章已读完」；手动「下一章」/横滑/返回首页停播且切章；搜索、书签往返保持状态；长按三项菜单与「从此节朗读」；设置开关双向持久化；多阅读页宿主归属与自动跨章修复后复测通过。完整 113 项冒烟 debug/release 全过（2 项 SKIP：错误注入/常亮需真机），截图 `bible/shots/reading/01~09` | 通过（模拟器；真机听感/后台待验） |
| NFR-离线 | 全程离线 | ✅ | ✅ | 无网络权限申请；所有数据本地 | 通过（代码审阅） |
| NFR-体积 | ≤ 20 MB | ✅ | ✅ | HAP 8.8 MB（含 8.8 MB 数据库，release 构建；拼音列 +4.8 MB） | 通过 |
| NFR-隐私 | 无权限采集 | ✅ | ✅ | module.json5 无 requestPermissions | 通过 |
| NFR-性能 | 冷启动 ≤1.5s、切章 ≤100ms | ✅ | ✅ | 3 次冷启动 `Ability onCreate → Succeeded in loading the content` 为 90–113 ms（模拟器，库已就绪），首页先于阅读页展示；单章查询主机侧 2000 次均值 0.017 ms（渲染为耗时主项，滑动切章无白屏） | 通过（端到端切章耗时为目测/冒烟观察） |
| 无障碍 | 关键控件语义标签 | ✅ | ✅ | 阅读页返回/搜索/工具栏 5 项、经文整行语义、章号格「第 N 章/当前章」、书卷/书签/搜索结果/引用卡/设置控件均加 accessibilityText/Group；字号/行距/主题/沉浸开关有读屏文案 | 通过（读屏真机复核待发布前） |
| 沉浸模式 (P1) | 隐藏状态栏；界面背景无白边 | ✅ | ✅ | 设置「沉浸阅读」开关：开启后状态栏隐藏、重启保持、关闭恢复；界面级沉浸由根 `Navigation` 背景 `expandSafeArea`（TOP/BOTTOM，仅绘制延伸不改布局）铺满状态栏与底部导航区，浅色/米黄/深色随主题切换，窗口白底（start_window_background）不再从底部透出；smoke 通过 | 通过 |
| 合规署名 | 关于页标注来源/版本/许可 | ✅ | ✅ | 设置页「关于」7 项信息 | 通过 |
| UI 主流化 | 布局/交互对齐主流阅读软件 | ✅ | ✅ | **设计基座**：暖纸背景（#F6F4EF/#F2E7CF/#141517）、surface 卡片 + 柔光投影、按压态、13px 留白分级、页面左右留白统一 16vp（`Theme.PAGE_PADDING`）与卡内 16vp（`Theme.CARD_PADDING`）；**阅读页**：图标顶栏（书名 15、点击区 30vp）、底栏图标降噪 + 卷内进度细线、轻点显隐（位移<12vp 且 <320ms，滑动不误触）、Aa 半模态（字号/行距/主题圆形色卡/拼音/更多设置）；**目录**：搜索卡 + 旧约/新约分段快速定位（滚动同步）+ 标题栏列表/栅格双视图 + 列表拼音 A–Z 排序与右侧字母索引（点击定位、当前字母高亮）+ 吸顶分组 + 按压态书卷行（继续阅读卡已移除，统一由首页承担）；**章号**：白卡描边 6/8/10 列、顶部对齐、在读 accent 柔光，「上次读到」信息卡 +「章节后选择小节」开关 + 同页节号网格（与章号同款，可返回章节目录）；**搜索**：最近搜索 chip（最多 8 条/清空）；**书签**：阴影卡 + 相对日期 + 条数，超 30 字可展开完整经文/收起；**设置**：阅读/外观/关于分组卡；**首页**：暖纸标题区 + 继续阅读英雄卡 + 搜索入口 + 圣经目录卡 + 书签列表（引用/相对日期/预览/条数/全部）。浅/深/米黄截图见 `bible/shots/high-end/`（66_padding_home、71_padding_bookmarks、67_padding_books、68_padding_chapters、69_padding_search、70_padding_settings、72_padding_sheet、73_books_grid、74_books_grid_tablet、75_books_pinyin、76_books_pinyin_tablet、77_books_pinyin_index、78_reader_title、79_reader_longpress、62_home_bookmarks、63_home_dark、02_books、25_bookmarks_dated、26_search_recent_v2、08_settings、18_reader_dark、19_books_dark、21_reader_sepia）；smoke 77 项含工具栏显隐 | 通过（长按才弹应用整节菜单，轻点不弹；不支持系统局部选词） |

## 2. 关键路径记录

1. **首启**：卸载→安装→启动，日志 `BibleDatabase: database ready (copied from rawfile)`；先显示首页（开始阅读卡 + 目录 + 空书签），点击「开始阅读」进入创世记 1 正常渲染。
2. **覆盖升级**：`install -r` 后启动，日志 `database ready (existing)`，首页保留继续阅读位置与书签。
3. **导航**：首页「圣经目录」或阅读页「目录」→ 旧约 39 卷 → 创世记（50 章）→ 第 3 章 → 左滑第 4 章 → 返回可用。
4. **进度**：强杀进程重启，首页「继续阅读」回到上次章节，点击进入。
5. **书签**：长按经文 → 应用菜单「复制经文/添加书签」→ 列表显示「创世记 4:2」、相对日期与 30 字预览 → 点击跳转并高亮。
6. **设置**：字号滑杆 17→27、行距 1.5→1.8 即时生效；主题选米黄；强杀重启三项均保持。
7. **搜索**：阅读页「搜索」→ 输入「神爱世人」→ 命中约翰福音 3:16（高亮片段）→ 点击进入约翰福音 3。
8. **引用跳转**：输入「约3:16」→ 出现「跳转 约翰福音 3:16」→ 点击直达该章。
9. **沉浸**：设置开关开启后状态栏隐藏；强杀重启保持隐藏；关闭后恢复。smoke 断言 Toggle 状态与截图双重验证。
10. **美化**：应用主题切换系统 ColorMode，深色下状态栏/标题栏白字、浅色黑字、米黄同色；各页统一 720vp 限宽与卡片化分区。
11. **独立复核**：独立审计子智能体以只读方式重跑 —— debug/release `assembleHap` 均 BUILD SUCCESSFUL（release 日志 `/tmp/audit_build_release.log`）；其独立冒烟 25/25 PASS（日志 `/tmp/audit_smoke.log`，当时尚未含注音用例）；主机侧 `verify_chapters.py` 10 章 273 节 0 差异、4 处源修正核验通过、单章查询 0.017ms。
12. **拼音**：schema v1→v2 升级实测走 `existing database invalid, rebuilding → copied from rawfile`；全新安装 `copied from rawfile`；开启注音后滚动/翻章无异常，重启保持，关闭立即回退纯文本。**字格排版重做**（旧 Flex 逐字 Column 在「标点并入前字」时拼音居中到多字组上、长音节撑开字距）：改为单个 Text + 逐字 CustomSpan 自绘，系统折行正常、标点不再造成拼音偏移、相邻长音节自动微缩不碰撞；默认字号下放大核对（`59_reader_pinyin_alignment.jpeg`），字号 20/21 与深色主题切换即时重绘（`57`/`58`）；正文单字缺字形时走 `textToGlyphsWithFallback` 系统回退（民 15:38 的䍁、耶 50:32 的𤏲均正常，`60_reader_pinyin_rare_fallback.jpeg`）；注音 Text 已从无障碍树隐藏，整节语义仍由 ListItem 提供。最终 release 包复跑 47 项 smoke 全过（日志 `/tmp/ruby_smoke4.log`）。
13. **高端化（去 demo 感）**：重做暖纸三套色板 + 卡片柔光 + 按压态；阅读页图标降噪与卷内进度细线；目录「继续阅读」英雄卡（后续随首页化改造移除）、章号白卡密排、搜索最近词、书签相对日期、设置分组卡。调试/发布均 BUILD SUCCESSFUL；模拟器逐屏截图 `bible/shots/high-end/`（浅色/深色/米黄、Aa 半模态、长按菜单、书签日期、最近搜索）；长按经文实测弹出「复制经文/添加书签」并成功写入书签（「共 1 条书签」+「刚刚」）；47 项 smoke 全过（搜索页断言兼容“最近搜索”态）。
14. **章页内节号网格（替代旧按节定位）**：旧底部「按节定位」面板与阅读页侧栏「按节定位」入口已移除，统一为章页内两级网格。开关开启时点章 5 → 同页切换为 32 个节号（与章号同款白卡 6 列），返回键先回到章节目录；选第 3 节 → 阅读页创世记 5:3 置顶并黄色高亮（`bible/shots/high-end/49_verse_picker_from_chapter.jpeg`、`50_verse_jump_highlight.jpeg`）；切换关闭后点第 2 章直接进入（`51_chapters_switch_off.jpeg`）。平板横屏同页网格 720 居中、10 列，不拥挤（`52_tablet_chapters_switch.jpeg`、`53_tablet_verse_picker.jpeg`）。书签 1:5 跳转仍停在目标节（`31_bookmark_jump_check.jpeg`）。

15. **标题跳转与小节开关**：阅读页顶栏书名（创世记 ›）点击进入书卷目录，章号（第 N 章 ›）点击进入当前书卷章节目录，手机与平板横屏均实测；章节目录顶部「章节后选择小节」开关默认开启——开启时点章号同页显示该章节号网格，选节后阅读页目标节置顶高亮；关闭后点章号直接进入该章。调试/发布均 BUILD SUCCESSFUL；模拟器冒烟 47 项全过（含默认开启、点章选节、旧按节入口已移除、关闭直进），截图 `48_chapters_switch_on.jpeg`~`53_tablet_verse_picker.jpeg`。


16. **书卷页新旧约快速定位**：目录页搜索卡下方新增「旧约 · 39 卷 / 新约 · 27 卷」分段按钮，点按即滚动到对应分组顶部；滚动列表跨过分组边界时选中态自动切换（滚到新约时「新约」高亮、粘性分组头同步）。手机实测创世记→新约跳转显示马太福音、再回旧约显示创世记；平板 720 居中布局同款（`54_books_testament_tabs.jpeg`、`55_books_testament_jump.jpeg`、`56_tablet_books_tabs.jpeg`）。当时冒烟新增 2 项断言，共 47 项全过。

17. **启动首页**：根导航由「直接续读」改为首页 HomePage，每次启动先展示继续阅读卡、搜索入口、圣经目录卡与最近书签；阅读页销毁时写 `home.refresh`、书签变更写 `bookmarks.changed`，首页静默刷新。实测启动首页 → 搜索入口进入搜索页并返回 → 目录按钮进入书卷目录并返回 → 继续阅读进创世记；阅读到创世记 3 后返回首页显示「创世记 第 3 章 / 读至第 1 节」并一键回到该章；长按创世记 2:2 添加书签后首页显示「创世记 2:2 / 刚刚 / 预览」与「全部」入口；深色主题正常（`66_padding_home.jpeg`、`62_home_bookmarks.jpeg`、`63_home_dark.jpeg`）。调试/发布均 BUILD SUCCESSFUL；冒烟增至 60 项全过（debug `/tmp/bible_search_smoke.log`、release `/tmp/bible_search_smoke_release.log`）。

18. **目录页移除继续阅读卡**：首页已承担继续阅读，目录页删除重复英雄卡及对应的进度读取与 `onShown` 刷新；现目录为搜索卡 + 新旧约分段 + 吸顶书卷列表，主截图 `02_books.jpeg` 已更新。debug/release 均 BUILD SUCCESSFUL；目录页回归包含在 60 项冒烟中全过（`/tmp/bible_search_smoke.log`、`/tmp/bible_search_smoke_release.log`）。

19. **书签卡片展开全文**：书签查询增加完整经文列，预览仍限 30 字；统一 `BookmarkCard` 供首页（compact）与书签页使用，仅当预览被截断时显示「展开」，展开后移除行数上限、按全文高度自适应，并可「收起」。实测申命记 34:9：收起态预览以「…以…」截断，展开后完整显示至「照着耶和华吩咐摩西的行了。」，卡片由 404px 增高到 478px，收起后恢复截断预览；≤30 字的出埃及记 2:8 不出现展开入口。首页与书签页截图 `64_bookmark_expand_home.jpeg`、`65_bookmark_expand_page.jpeg`；收起态首页主图 `62_home_bookmarks.jpeg` 已更新。debug/release 均 BUILD SUCCESSFUL；保留书签数据的 60 项冒烟全过（`/tmp/bible_expand_smoke.log`、`/tmp/bible_expand_smoke_release.log`）。

20. **左右留白统一**：新增 `Theme.PAGE_PADDING`/`Theme.CARD_PADDING = 16` 并替换各页硬编码；移除首页标题与设置分组标题额外 4vp 缩进；章节目录信息卡/选节卡补 16vp 页面外边距（原先贴边、与章号网格错位）；搜索、目录、书签、设置卡内 14/18/20vp 统一为 16vp；阅读器侧栏章节行、书卷选择与 Aa 面板由 20vp 对齐到 16vp。实测首页标题与继续阅读/搜索/目录三卡左边缘均为 56px（16vp@3.5x），章节信息卡边缘与章号格边缘对齐；各页统一截图 `66_padding_home.jpeg`~`72_padding_sheet.jpeg`。debug/release 均 BUILD SUCCESSFUL；60 项冒烟 debug/release 全过（`/tmp/bible_padding_smoke.log`、`/tmp/bible_padding_smoke_release.log`）。

21. **书卷目录栅格视图**：NavDestination 标题栏新增列表/栅格切换按钮（`bookViewToggle`），列表保持原有书卷行，栅格使用 `GridRow` sm3/md4/lg5 列书卷卡片（书名、缩写、章数，白底发丝描边、按压态），切换选择写入 `books.grid` 并重启保持；分组吸顶、旧约/新约分段跳转与点击进入章节在两种视图下均可用。手机实测 3 列、平板模拟器 5 列（720 居中），切换网格可进入创世记、返回后仍保持栅格，强杀重启后保留；`73_books_grid.jpeg`、`74_books_grid_tablet.jpeg`。debug/release 均 BUILD SUCCESSFUL；冒烟增至 65 项全过（`/tmp/bible_grid_smoke.log`、`/tmp/bible_grid_smoke_release.log`）。

22. **列表拼音排序**：新增 `BookPinyin.ets`（66 卷无调全拼，按书卷 id 索引）；列表模式分段在旧约/新约之外增加「拼音排序」（`booksPinyinSortBtn`），按全拼排序并合并为首字母 A–Z 的 `ListItemGroup`（粘性分组头），选择写入 `books.pinyin` 并重启保持；点旧约/新约立即清空拼音态并回到两段分组。实测手机：A 组阿摩司书、B 组彼得后/前书、C 组出埃及记/传道书/创世记，进入阿摩司书后返回仍保持拼音视图；重启与回到旧约均正确。平板 720 居中三段分段与 A–Z 列表正常（`75_books_pinyin.jpeg`、`76_books_pinyin_tablet.jpeg`）。debug/release 均 BUILD SUCCESSFUL；冒烟增至 71 项全过（`/tmp/bible_pinyin_smoke.log`、`/tmp/bible_pinyin_smoke_release.log`）。

23. **字母快速定位**：拼音视图右侧新增字母索引条（`pinyinLetter-<letter>`），仅渲染实际存在的首字母（A/B/C/D/E/F/G/H/J/L/M/N/Q/S/T/X/Y/Z）；点击 `scrollToIndex` 到对应 `ListItemGroup`，当前字母 accent 高亮（重启后默认高亮 A）；拼音列表行右侧预留 46vp 索引轨道，章数与箭头不被遮挡。实测点 S 定位到「S · 7 卷」（撒迦利亚书～使徒行传），点 Q 定位到「Q · 1 卷」（启示录）；手机与平板 720 布局均正常（`77_books_pinyin_index.jpeg`、`75_books_pinyin.jpeg`、`76_books_pinyin_tablet.jpeg`）。debug/release 均 BUILD SUCCESSFUL；冒烟增至 73 项全过（`/tmp/bible_letter_smoke.log`、`/tmp/bible_letter_smoke_release.log`）。

24. **阅读页书名易点按**：顶栏书卷标题字号 12→15 并改为 Medium + secondaryText，chevron 10→12；`titleBookBtn` 点击区由约 12vp 高提升至 30vp（实测 105px@3.5x），点按书卷名进入书卷目录、点章号进入当前书卷章节目录均实测通过，章号入口布局不受影响（`78_reader_title.jpeg`）。debug/release 均 BUILD SUCCESSFUL；冒烟 73 项全过（`/tmp/bible_title_smoke.log`、`/tmp/bible_title_smoke_release.log`）。

25. **经文菜单改为长按触发**：正文与拼音视图原先的 `bindMenu`（点击即弹）统一替换为 `bindContextMenu(..., ResponseType.LongPress)`；快速轻点不再弹出「复制经文 / 添加书签」，仅显隐工具栏，按住约 0.5s 以上才在按点弹出菜单，返回键可关闭。实测轻点无菜单、长按菜单出现且两项齐全（`79_reader_longpress.jpeg`）；冒烟新增 4 条断言（轻点无菜单、轻点仍切工具栏、长按弹菜单、返回关闭）至 77 项全过；debug/release 均 BUILD SUCCESSFUL（`/tmp/bible_longpress_smoke.log`、`/tmp/bible_longpress_smoke_release.log`）。


26. **朗读（离线 TTS，增量）**：新增 `TtsService`（系统离线 `textToSpeech` 单例、串行建引擎、常驻 listener）与 `TtsPlayer`（会话/节/高亮状态机、requestId+onStart 守卫、type=1 才推进、200 ms 去抖、8 s 启动看门狗、会话失效丢弃迟到回调），阅读页顶栏新增 `listenBtn`、正文与工具栏之间新增 `PlaybackBar`（暂停/继续、上一节、下一节、关闭、状态/错误文案）；逐节连播，章末按 `settings.tts.autoNext`（默认开）自动续章，支持预载槽立即续播与 5 s 加载超时；暂停=stop 并保留当前节，继续=同节重读（不使用 API 26 的 pause/resume）；手动切章、横滑、切书卷、返回首页即停；进搜索/书签页保持；长按菜单新增「从此节朗读」；朗读期间仅 starting/playing 常亮；多 ReaderView 采用宿主栈，隐藏页不得误停、返回后可重新接管。模拟器实测：TTS 引擎可用（13 号女聆小珊，21 号需联网下载不可用），但回调存在迟到/重复/串号，已按守卫处理；真实语速约 4–13 s/节，自动化只断言状态结构不断言时长。冒烟增至 **113 项**，debug 与 release 均 **113 PASS / 0 FAIL / 2 SKIP**（错误注入与屏幕常亮 ≥60 s 需真机）；截图 `shots/reading/01_reader_listen`~`09_smoke_settings`（含 07 显示诗 118「第 1/29 节」持续播放）。debug HAP 10.2 MB、release 9.7 MB（最终日志 `/tmp/tts_smoke_final_debug.log`、`/tmp/tts_smoke_final_release.log`，截图 `bible/shots/reading/05~09` 由最终 release 冒烟覆盖）；只读审计（clean debug/release 构建 + 双跑 112 项）无阻塞项，随后按审计意见修复横滑窗口/引擎 onStop 死态/空 requestId 并复跑最终 113 项。局限：语速固定、无音色切换、后台/锁屏 P1、真机听感与专名读音待验。

27. **书签自定义分组**：schema 升级 v3：新增 `bookmark_groups(id, name UNIQUE, created_at)`，`bookmarks` 增加 `group_id INTEGER NOT NULL DEFAULT 0`（0 表示未分组）；`Database.ets` 升级重建前导出分组/书签（旧库无 `group_id` 列时回退读取并置 0）/进度并在新库回填，`Constants.DB_SCHEMA_VERSION=3`，`tools/build_bible_db.py` 与预置 `rawfile/bible.db` 同步更新（`verify_pinyin.py` 校验通过）。书签页：顶部条数行 + 横向筛选 chip（全部/各分组/未分组，含条数；「＋ 新建分组」），选「全部」且存在分组时以 `ListItemGroup` + `sticky` 按分组展示（未分组置末），选中分组时提供「重命名分组 / 删除分组」；`BookmarkCard` 增加分组标签（首页只读展示，书签页可点击打开「移动到分组」半模态，内含未分组、各分组与「新建分组」并自动归入）；新建/重命名输入框与取消/创建按钮同行，规避键盘遮挡；名称 12 字上限、去空格非空、组内唯一校验；删除分组确认框提示组内书签回流「未分组」；`createGroup` 通过唯一名称回查 id（避免 `last_insert_rowid()` 在 RDB 连接间不可靠）；列表/筛选条/卡片 key 纳入 `dataVersion` 与分组信息，保证归类、重命名、删除后即时刷新。模拟器实测：空名/重名被拦截且弹层保留；从选择器新建「祷告」自动归入当前书签；两条书签分入「应许」「祷告」后筛选条数与分组头正确、空分组显示「未分组里还没有书签」；重命名后 chip/卡片标签/分组头同步；重启后首页标签与分组视图保留；删除分组后书签回到「未分组」另一分组不变；升级保留既有进度与书签。debug/release 均 BUILD SUCCESSFUL（HAP 10.3 MB / 9.7 MB）；完整 113 项冒烟回归 debug **113 PASS / 0 FAIL / 2 SKIP**（`/tmp/bible_group_smoke.log`）；截图 `bible/shots/groups/01_new_group_from_picker.jpeg`~`08_move_picker.jpeg`。


28. **「并于上节」占位节处理**：数据源 USFX 把经典和合本中与上一节合排的 69 个节位写作占位文本「并于上节」。保留 31,100 节标准编号与数据库原文不变，在 `model/Verse.ets` 新增 `isMergedPlaceholder` / `visibleVerses` / `resolveVerseNumber`：阅读页 List 仅渲染可读节，跳转锚点、滚动定位与朗读滚动统一使用可读列表下标；`pendingVerse`/`jumpVerse`（引用、选节、书签、阅读进度）遇到占位节先回退到上一可读节并高亮；`BibleRepository.search` 增加 `v.text <> '并于上节'`；`ChaptersPage` 节号网格保留标准节号，点选占位节时解析到上一节；朗读队列由 `centerVerses()` / `updateSlotVerses` 统一过滤占位节，播放条 `snapshot.verse` 改为可读节序（1..可读总数），避免出现「节号 > 总数」。模拟器实测：民数记 1 阅读从 20 直接到 22（无 21/23/25…），引用「民1:21」与选节 21 均落在 20；搜索「并于上节」空、搜「上节」命中彼得后书 1:6；朗读总数 41、下一节由 20/41 到 21/41（跳过原 21 节）。debug/release 均 BUILD SUCCESSFUL（HAP 10.3 MB / 9.7 MB）；完整 113 项冒烟回归 debug **113 PASS / 0 FAIL / 2 SKIP**（`/tmp/bible_placeholder_smoke2.log`）；截图 `bible/shots/placeholder/01_reader_hidden.jpeg`~`06_tts_skip.jpeg`。


29. **阅读页翻章方向锁**：`ChapterSwiper` 增加手势方向判定——`onTouch` 在竖向位移 ≥8vp 且大于横向时锁定本次手势（`disableSwipe(true)`，抬手延迟 50ms 复位，按下立即清除）；`onGestureJudgeBegin` 在横向位移不足纵向 1.5 倍时拒绝 Swiper 内置横滑，保留正常横滑原生跟手动画。模拟器实测：创世记 1 竖滑（600,1700→700,900，横向漂移 100px）不翻章且正文从第 1 节滚到第 6 节；更斜竖滑（600,1750→780,950）、快速短竖滑均停在原章；带纵向偏差的横滑仍可左右翻章；竖滑后立即横滑无残留锁；轻点显隐工具栏不受影响。debug/release 均 BUILD SUCCESSFUL（HAP 10.3 MB / 9.7 MB）；完整 113 项冒烟回归 debug **113 PASS / 0 FAIL / 2 SKIP**（`/tmp/bible_swipelock_smoke.log`）。

30. **书签页布局优化（含子界面）**：顶部条数行拆为「条数 + 排序 + 新建分组」，筛选 chip 独占一行横向滚动；选中分组时新增独立操作行（当前分组名 + 重命名/删除），不再与排序/条数挤在同一行。子界面：新建/重命名分组半模态改为「取消 / 标题 / 创建」顶栏 + 全宽输入框（190vp），修复键盘弹出后按钮被遮挡（键盘弹出时取消/创建/输入框均在可视区）；「移动到分组」半模态行高 52vp、圆角 14vp、按压态，新建分组独立 accentSoft 强调行；书签卡片删除点击区 28vp、分组标签 28vp、展开 30vp 且带按压态。模拟器实测：新建「测试」分组（输入→创建）、切到该分组后经独立操作行删除并确认、卡片移动分组（祷告→灵修）写库正确、重命名半模态打开/取消正常；截图 `bible/shots/high-end/84_bookmarks_layout_all.jpeg`~`88_bookmarks_layout_keyboard.jpeg`。书签卡片按钮放大与防误触：分组标签 67×38vp、展开/收起 71×38vp、删除 36×36vp，取消整卡点击，仅引用/日期与经文正文区域打开书签；实测点击按钮右侧空白（分组行/展开行）不跳转，展开/收起与打开分组选择器不触发跳转，点经文正文正常进入阅读页（截图 `89_bookmark_card_actions.jpeg`）。debug/release 均 BUILD SUCCESSFUL。

31. **阅读页底栏按压态残留修复**：底栏 5 项原用 `stateStyles.pressed` 背景色，打开阅读设置半模态后「设置」按钮底色残留（截图复现）。改为 `@State toolbarPressed` 显式跟踪按压项：`onTouch` Down 设置、Up/Cancel 清除，各按钮 onClick 先清空再执行动作，`aboutToDisappear` 兜底清空。模拟器实测：设置面板开关、目录进出、书签进出、下一章/上一章切换后，对 5 个按钮按钮区采样均为 toolbar 底色 `#FFFFFF`（无 `#F2F0EA` 残留）；截图 `90_reader_toolbar_no_stale.jpeg`。debug/release 均 BUILD SUCCESSFUL。

32. **阅读页「置顶」按钮**：正文区右下角新增悬浮按钮 `scrollTopBtn`（chevron_up +「置顶」，71×40vp，surface/描边/柔光，显式按压态 `scrollTopPressed`）；仅当工具栏可见且当前章向下滚动（center List 首可见节 index > 0）时显示，点击平滑滚回第 1 节并自动隐藏，切章时复位。模拟器实测：创世记 2 章首不显示，下滑后按钮出现且位于工具栏上方，点击后回到「1 天地万物都造齐了。」并隐藏；切到创世记 3 章首无按钮，下滑后出现，轻点正文隐藏工具栏时按钮同步隐藏、恢复工具栏后重新出现，点击回顶后仍停留阅读页；截图 `91_reader_scroll_top.jpeg`。debug/release 均 BUILD SUCCESSFUL。

## 3. 待办与缺口

- 平板横屏与竖屏已在平板模拟器实测；分屏/折叠等其余形态与 TalkBack 仍需真机走查。
- 边界滑动 Toast、剪贴板内容、切章精确耗时需补测（主机侧数据一致性已覆盖）。
- 读屏（TalkBack）真机走查待发布前完成。
- 拼音多音字/生僻专名持续校订（当前以短语词典 + 人工覆盖表为主）。
- 朗读需真机复核：音质/停顿/专名读音、屏幕常亮 ≥60 s、错误注入与 8.3 降级路径；后台/锁屏连续播放为 P1；朗读中改字号/主题（A15）、连读 3 章（A20）、10 次开始/暂停/继续/关闭循环（A19）、跨卷边界与关闭 autoNext 的手动章末分支待补测。
- 大陆上架资质与正式包名/签名属于外部依赖，不在本轮代码范围。

## 4. 复现命令

```bash
# 构建（仓库根 bible/）
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/contents/sdk
export JAVA_HOME=/Applications/DevEco-Studio.app/contents/jbr/Contents/Home
export PATH=$JAVA_HOME/bin:/Applications/DevEco-Studio.app/contents/tools/node/bin:/Applications/DevEco-Studio.app/contents/tools/hvigor/bin:$PATH
hvigorw assembleHap -p buildMode=debug --no-daemon
hvigorw assembleHap -p buildMode=release --no-daemon

# 拼音数据校验（全库对齐/覆盖/专名抽检）
python3 tools/verify_pinyin.py --db entry/src/main/resources/rawfile/bible.db

# 运行时冒烟（需模拟器在线；113 项断言，含首页、目录栅格/拼音排序/字母定位、拼音注音、长按菜单、沉浸开关与朗读播放条/暂停/跨章）
python3 tools/runtime_smoke.py --hap entry/build/default/outputs/default/entry-default-unsigned.hap
```
