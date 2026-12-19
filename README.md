# 圣经阅读（HarmonyOS）

纯本地、离线的和合本圣经阅读器，面向手机与平板。Stage 模型 / ArkTS / ArkUI，默认 API 24 兼容。

## 功能

- 66 卷 · 1189 章 · 31,100 节经典和合本（简体），首启从 rawfile 建库（SQLite/RDB）
- 首页：每次启动优先进入首页，展示上次阅读位置（卷/章/节）、「搜索经文」与「圣经目录」入口、最近书签列表（相对日期 + 预览，可进入全部）；点击继续阅读直达上次位置，阅读返回后自动刷新
- 阅读页：三页窗口横滑翻章、跨卷边界提示；主流化顶栏/底部图标工具栏，轻点正文隐藏或显示工具栏，Aa 半模态快速调字号/行距/主题/拼音；工具栏上方细进度线显示卷内阅读进度；顶栏书名与章号均可点，分别直达书卷目录与当前书卷的章节目录
- 平板/大屏：≥840vp 目录侧栏与正文分栏（书卷切换、章节列表、在读标记，可收起）；侧栏为纯章节目录（选章直达），旧按节定位入口已移除；已在 2880×1920 平板模拟器横屏与竖屏实测分栏不拥挤
- 长按经文弹出「复制经文 / 添加书签」菜单（整节复制；避免与系统选词菜单抢占长按）；目录页顶部搜索入口与吸顶分组，章号网格标记上次读到
- 目录：旧约/新约分组、书卷缩写、书卷页「旧约 / 新约」分段快速定位（滚动时自动同步选中）、书卷目录列表/栅格双视图（标题栏一键切换并记忆；栅格 3/4/5 列自适应）、列表模式「拼音排序」分段（按全拼排序并按首字母 A–Z 分组，记忆选择；右侧字母索引一键定位，当前字母高亮）、章号网格（断点自适应 6/8/10 列，白卡描边 + 在读柔光）；章节目录顶部「章节后选择小节」开关默认开启：开启时点章号在同一页切换为与章号同款的节号网格（可返回章节目录），选节直达并高亮；关闭时点章号直接进入该章
- 进度记忆：卷/章/节，节流写入 + 退后台 flush，启动首页展示并可从「继续阅读」直达
- 书签：添加/取消、列表预览与相对日期（刚刚/分钟前/今天/昨天/日期）、按添加时间排序（默认最新在前，可切换最早在前并重启保持）、点击跳转并高亮；预览超过 30 字时卡片可「展开」完整经文（按全文高度自适应，可收起）；支持自定义分组（新建/重命名/删除分组，点击卡片分组标签移动归类或在选择器内新建分组并归入，书签页「全部 / 各分组 / 未分组」筛选与粘性分组展示，首页卡片显示所属分组标签）
- 搜索：最近搜索 chip（本地最多 8 条，可清空）、结果与引用卡片化
- 阅读设置：字号 12–32、行距 1.2/1.5/1.8、主题 白/米黄/深色/跟随系统、沉浸阅读（隐藏状态栏），全部持久化
- 主题联动系统 ColorMode：状态栏图标与原生标题栏随应用主题变色
- 界面沉浸：根导航背景用 `expandSafeArea` 延伸至状态栏与底部导航区（只扩展绘制、不改布局），浅色/米黄/深色下均无底部白边
- 拼音注音：全库逐字注音（上拼音下汉字），CustomSpan 按 1em 字格自绘、标点不错位、长音节自动微缩，字号/主题切换实时重绘；设置页与阅读页均可开关，持久化
- 全文搜索 + 经文引用直达（如 `约3:16`、`诗篇 23`），LIKE 通配符已转义；与上一节合排的「并于上节」占位节（69 处）不显示正文、不参与搜索与朗读，引用/选节/书签跳转回退到上一节
- 朗读：阅读页顶栏离线 TTS 入口；逐节连播、当前节高亮并自动滚动，章末可自动续下一章；迷你播放条支持暂停/继续（从当前节重读）、上一节/下一节、关闭；长按经文「从此节朗读」；设置页「朗读」分组（连续朗读下一章、音色/语速说明）；朗读期间屏幕常亮
- 无障碍：关键控件语义标签、经文整行读屏、章号与书签/搜索结果的语义描述
- 关于与署名：应用名 / 版本 / 经文版本 / 数据来源 / 许可 / 规模 / 隐私

## 目录

```
bible/                  HarmonyOS 工程（DevEco Studio 打开此目录）
  entry/src/main/ets/   源码：pages/ components/ data/ common/ model/ entryability/
  entry/src/main/resources/rawfile/bible.db   预置数据库
  tools/                建库、校验与模拟器冒烟脚本
docs/                   需求、实施计划、数据源对比、验收记录
```

## 构建

使用 DevEco Studio 自带 hvigor 与 JBR（不要用 IDE MCP 的构建，它指向旧副本）：

```bash
cd bible
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/contents/sdk
export JAVA_HOME=/Applications/DevEco-Studio.app/contents/jbr/Contents/Home
export PATH=$JAVA_HOME/bin:/Applications/DevEco-Studio.app/contents/tools/node/bin:/Applications/DevEco-Studio.app/contents/tools/hvigor/bin:$PATH
hvigorw assembleHap -p buildMode=debug --no-daemon
hvigorw assembleHap -p buildMode=release --no-daemon
```

产物：`bible/entry/build/default/outputs/default/entry-default-unsigned.hap`（未配签名，可安装到模拟器）。

## 测试

```bash
# 数据一致性：源 USFX 与 DB 抽检 10 章逐字比对
python3 bible/tools/verify_chapters.py --source chi-cuv-simp.usfx.xml \
  --db bible/entry/src/main/resources/rawfile/bible.db

# 拼音数据校验：全库 31,100 节逐字对齐、汉字全覆盖、专名抽检
python3 bible/tools/verify_pinyin.py --db bible/entry/src/main/resources/rawfile/bible.db

# 模拟器端到端冒烟（安装/首页/阅读/目录/翻章/书签/搜索/引用跳转/设置/拼音/沉浸/工具栏显隐/标题跳转/小节开关/长按菜单/朗读播放条），113 项断言
# 多设备同时在线时用 HDC_TARGET=127.0.0.1:5555 指定目标
python3 bible/tools/runtime_smoke.py \
  --hap bible/entry/build/default/outputs/default/entry-default-unsigned.hap
```

## 数据来源与许可

- 经文：seven1m/open-bibles `chi-cuv-simp.usfx.xml`（经典和合本简体，Public Domain）
  - SHA-256 `bea9f6e4fd35b70a67e3978ce8b9dc0ad853078e67472653cf1b34f357ae3abf`
  - 建库脚本含 4 处源缺陷修正（见 `bible/tools/corrections.json`）与标点/空节校验
- 拼音：构建期由 pypinyin（`pip install pypinyin`）逐字生成并人工纠正专名/多音字，存于 `verses.pinyin`
- 对比报告：[docs/data-source-comparison.md](docs/data-source-comparison.md)

## 文档

- [需求分析](docs/requirements.md)
- [实施计划](docs/implementation-plan.md)
- [朗读功能 PRD](docs/reading-feature-plan.md)
- [朗读技术预研](docs/reading-feature-feasibility.md)
- [验收记录](docs/acceptance.md)

## 已知限制

- ≥840vp（平板横屏/大屏）阅读页提供目录侧栏 + 正文分栏；手机与中等宽度为全屏阅读
- 拼音为辅助注音：多音字与生僻专名已做人工覆盖，个别语境仍可能偏差
- 长按为整节复制并弹出应用菜单，不提供系统级局部选词（避免选词浮层抢占长按菜单）
- 平板横/竖屏已在平板模拟器实测；分屏/折叠等其余形态与 TalkBack 真机走查待发布前完成
- 朗读使用系统离线 TTS（聆小珊女声），语速固定、暂不提供音色/语速切换：当前 SDK 的 `SpeakParams` 无 rate 参数，男声需联网下载
- 后台/锁屏连续朗读为 P1 未实现（连续任务与权限未接入）；v1 以阅读页前台朗读为准，退后台不保证持续出声
- 朗读音质、停顿与专名读音需真机走查；屏幕常亮 ≥60 s、错误注入降级路径同理待真机验证
- 未配置正式签名与上架资质（外部依赖）
