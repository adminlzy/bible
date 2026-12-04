# 圣经朗读 — 技术可行性预研结论（阶段 1）

| 字段 | 内容 |
|---|---|
| 版本 | v1.0 |
| 日期 | 2026-12-02 |
| 结论 | 系统离线 TTS 在本仓库模拟器上**可用**，v1 前台朗读闭环可行；后台/锁屏播放仍为 P1，需连续任务与真机验证 |
| 配套 | [reading-feature-plan.md](./reading-feature-plan.md)（PRD） |
| 证据 | `/tmp/tts_probe_20261202_2214.log`（基础）、`/tmp/tts_probe_seq_20261202_2215.log`（连续/停止）、`/tmp/tts_probe_callbacks_20261202_2216.log`（常驻 listener）、`/tmp/tts_probe_isolated_20261202_2217.log`（单句隔离 + person 21） |

---

## 1. 测试环境

| 项 | 值 |
|---|---|
| 设备 | `127.0.0.1:5555`，`const.product.model = emulator`，`deviceType = phone` |
| 系统 | OpenHarmony 7.0.0.120(Beta1)，`const.ohos.apiversion = 26` |
| 应用 | `com.example.bible`，targetSdk 26.0.1，compatibleSdk 6.1.1(24) |
| TTS 服务 | `com.huawei.hmsapp.hiai.tts` 70.16.9.201（模拟器内已内置） |
| 探针方式 | 临时 `entryability/TtsProbe.ets` 由 `EntryAbility.onCreate` 延时 2s 调用，tag `TtsProbe`，构建→安装→启动→`hilog -x | grep TtsProbe` 抓取；探针源码已完整还原（`git status --short` 为空） |

## 2. 实测结果

### 2.1 引擎与音色

| 调用 | 结果 |
|---|---|
| `createEngine({language:'zh-CN', person:13, online:1})` | **成功**，耗时 200–963 ms（首启偏慢，需 starting 态） |
| `listVoices({requestId, online:1})` | **3 个音色**（见下表） |
| `createEngine({..., person:21})` | **失败** `code=1002300005`，message 为 `HyVoiceSynthesizer error: Error: Invalid relative path...`（服务侧日志 `status code is: 50008`），原因是 21 号男声为 `GA`（未下载），而 13 号为 `INSTALLED` |
| `extraParams:{'isBackStage':true}` | createEngine **成功**且 speak 正常；API 层接受该参数（真机后台出声另行验证） |

| language | person | gender | status | 说明 |
|---|---|---|---|---|
| zh_CN | 13 | Female | **INSTALLED** | 中文 聆小珊女声（v1 唯一可用女声） |
| zh_CN | 21 | Male | GA | 中文 凌飞哲男声，需 `downloadVoice` 才可用 |
| en_US | 8 | Female | GA | English US，v1 不用 |

**结论**：v1 固定 `person: 13`、`online: 1`（离线）；不提供音色选择（21 号需下载，引入联网与授权成本）。

### 2.2 播报与回调

样例：`耶和华是我的牧者，我必不至缺乏。`（16 字）

| 观测 | 结果 |
|---|---|
| `speak()` 抛异常 | 未出现（文本长度远小于 10000 字符上限） |
| `onStart` | 已触发，发出后 8–92 ms |
| `onComplete` | 已触发；模拟器上首句约 120 ms，后续短句 84 ms–2.0 s，80 字长句约 2.0 s |
| `onStop` | `stop()` 后 49–65 ms 回调 `onStop` |
| `isBusy()` | `createEngine` 后与 `speak()` 调用后**立即读仍为 false**，`onStart` 后才为 true；不可作为状态依据 |
| 同一引擎 stop 后继续 speak | **成功**（`v3-resume` 正常 start+complete）→「暂停 = stop，继续 = 从当前节重读」方案成立 |
| `shutdown()` 后再 `stop()/speak()` | `code=1002300007 msg=service not initialized`（探针超时定时器在 shutdown 后触发所致，属于探针自身瑕疵，不是产品缺陷；实现时必须「先 stop、后 shutdown，且 shutdown 后不再回调引擎」） |

**模拟器不具备真实播报时长**：16 字经文 120 ms 即 complete，明显不是实时播放，说明模拟器音频链路不产生真实时长的出声（TTS 服务报告 `device_model: emulator`、`firstSoundDelay≈0.016`）。因此：

- 模拟器上**只能验收状态机与 UI**，不能验收语速、停顿、音质、逐节听感；
- 自动化断言不得依赖「一句读多久」，也不得用固定 sleep 推断读到第几节。

### 2.3 回调异常（重要，直接影响实现规范）

在模拟器上多次观测到回调 `requestId` 与真实请求不一致、重复投递、迟到投递：

```
SEND s2 (inflight=s2)
CB_COMPLETE id=s1 inflight=s2 dt=1933   ← 迟到且 id 是上一句
CB_START   id=s2 inflight=s2 dt=1933
CB_COMPLETE id=s2 inflight=s2 dt=2017   ← 本句完成，但仅 84ms
SEND s3
CB_COMPLETE id=s2 inflight=s3 dt=2032   ← 本句完成前又收到上一句的完成
```

服务侧 `hilog` 另有一条 `PcmSoundPlayer: stop error {code:6800301}, requestId: undefined`，说明底层播放器与回调通道存在乱序/空 requestId 的情况。

**对实现的强制约束（写入 PRD 6.2）**：

1. 全应用只注册**一个常驻 listener**，不要每句 `setListener`。
2. 每句使用唯一 `requestId`（如 `bible-<session>-<seq>`），回调 `id !== 当前 requestId` 一律丢弃。
3. 必须**先收到当前句的 `onStart` 才接受其 `onComplete`**，否则视为迟到/重复回调丢弃（可消除上例 s2 的重复推进）。
4. `onComplete`/`onStop` 处理后置空 requestId 并加 ~200 ms 去抖，避免一次完成触发两次「下一节」。
5. `isBusy()` 只用于日志排查，不作为状态源。
6. 引擎 `shutdown()` 后不再调用 stop/speak；停止顺序固定为 `stop() → 约 100 ms → shutdown()`。

## 3. 后台 / 锁屏播放（P1）评估

| 项 | 结论 |
|---|---|
| `extraParams.isBackStage: true` | **可用**（createEngine 成功、speak 正常执行）。该参数只是允许后台出声，**不授予**后台运行权 |
| 连续任务 | 需 `ohos.permission.KEEP_BACKGROUND_RUNNING`（`backgroundTaskManager.startBackgroundRunning` 标注该权限）+ `module.json5` 的 `backgroundModes: ['audioPlayback']`；SDK 中 `KEEP_BACKGROUND_RUNNING` 存在 |
| 额外代价 | 需要常驻通知/卡片、生命周期改写（朗读不再归属 ReaderView，需提升到 Ability 级单例）、切后台不 flush 即停、功耗与上架审核（音频类后台任务需说明）、真机锁屏策略验证 |
| 模拟器验证能力 | 无法在模拟器上验证「后台真实出声」，只能验证 API 不报错 |
| 结论 | **单列 P1，不阻塞 v1**。v1 明确「退后台即停（或系统静音）、回前台可继续」，避免半成品后台行为 |

## 4. 其他 API 可用性

| API | 结论 |
|---|---|
| `window.Window.setWindowKeepScreenOn(boolean)` | SDK 中存在（`@ohos.window.d.ts`），compatibleSdk 24 可用，用于朗读期间常亮 |
| `SpeakParams` 字段 | 仅 `requestId`、`extraParams`（`extraParams` 文档只列 style/locate/name/isBackStage），**没有 speed/rate/pitch/volume** → v1 不提供语速调节，此结论有 SDK 声明依据 |
| `pause()/resume()` | `@since 26.0.1`，高于 compatibleSdk 6.1.1(24) → **禁止使用**（PM 要求一致，本次实测亦未使用） |
| `downloadVoice` | 存在，但需联网下载音色包，v1 不引入 |

## 5. 对 PRD 的影响

1. 入口、播放条、逐节/跨章、暂停语义（stop + 重读）全部可落地，无技术阻碍。
2. 增加 `starting` 态：createEngine 首启可达 ~1 s，按钮点击后必须立刻出播放条并显示「准备朗读…」，不能静默等待。
3. 错误码展示需要落地：`1002300002`（语言不支持）、`1002300003`（音色不支持）、`1002300005`（引擎创建失败）、`1002300007`（服务未初始化/已关闭）、`1002300001`（文本长度异常）。
4. 回调乱序/重复是**实现级硬约束**，必须写进开发任务书，验收要覆盖「不跳节、不重复推进」。
5. 自动化验收降级：模拟器 TTS 可用，但**不得断言音频时长**；断言 UI 状态、id、计数变化、无崩溃。若某台模拟器 `createEngine` 失败，按 PRD 第 8.3「模拟器无 TTS 时如何验收」执行。
6. 音质、真实语速、锁屏/后台出声列入「待真机验证」。

## 6. 遗留与风险

| # | 风险 | 影响 | 建议 |
|---|---|---|---|
| 1 | 模拟器 complete 过快（120 ms/句），自动跨章会在数秒内读完一章 | 自动化易误判「卡住/跳过」 | 断言只看「第 x/y 节」结构变化，不比对具体 x；用 6 节的诗篇 23 做短链测试 |
| 2 | 回调迟到/重复（已实测） | 跳节、重复播报 | PRD 6.2 守卫规则 + 单测式日志校验 |
| 3 | 真机音质、停顿、专名读音（耶和华、阿们） | 体验 | 真机走查，必要时用播放策略文本（`〔〕` 已不在正文）微调标点 |
| 4 | 后台能力需权限+连续任务+审核 | P1 工期 | 单独立项，不在 v1 混做 |
| 5 | 引擎实例上限 3 个（全设备） | 多入口并存 | 全应用单例引擎，离开阅读页 shutdown |

> 说明：交付物要求「探针结束后不重新构建」，因此当前模拟器上安装的 HAP 仍含探针（启动 2 s 后打印 `TtsProbe` 日志，不影响功能）；阶段 3/4 首次构建安装即覆盖。
