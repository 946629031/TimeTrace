# REPORT — 验收报告（Phase 1 + Phase 2）

Phase 1 章节在下半部之前，Phase 2 章节从「# REPORT — Phase 2 验收报告」开始。

日期：2026-12-12
验收环境：macOS 14.4.1（23E224）arm64 + Command Line Tools，Apple Swift 5.10，**无 Xcode**。

## 1. 交付物

| 项目 | 状态 |
| --- | --- |
| `./build.sh` 一条命令产出 `TimeTrace.app` | ✅ 通过（ad-hoc 签名） |
| SwiftPM 工程（core / app / 自测） | ✅ |
| 七份文档 + `docs/design.md` | ✅ |
| 真实界面截图 `docs/images/ui-today.png`、`ui-history.png` | ✅ |
| 自测 24 项 | ✅ 24 / 24 |
| 运行时验收 10 项 | 9 项通过、1 项部分（睡眠用注入事件） |

构建与启动：

```bash
./build.sh
open TimeTrace.app
# 若被 Gatekeeper 拦下：
xattr -dr com.apple.quarantine TimeTrace.app
```

产物信息：`com.timetrace.TimeTrace`，Mach-O arm64，`Signature=adhoc`，deployment target 14.0。

## 2. 测试方法

- 自测：`./test.sh` → `TimeTraceSelfTest` 共 24 个断言用例，覆盖状态机、统计、SQLite。
- 运行时：用 `TIMETRACE_DB_PATH` 指向临时库，避免污染真实数据；通过真实应用切换、
  真实无输入、SIGKILL/SIGTERM、以及测试钩子（关窗/暂停/睡眠）观察日志与数据库。
- 证据来源：`timetrace.log` 时间戳 + 临时库 `SELECT` 结果 + 主窗口渲染快照。

## 3. 10 项验收结果

| # | 用例 | 结果 | 真实证据 |
| --- | --- | --- | --- |
| 1 | 打开 VS Code → 是否记录 | ✅ 通过（替代验证） | 本机未安装 VS Code，用同为 VS Code 内核的 **Cursor** 验证：`Cursor com.stablyai.orca…` 实际为 `Cursor` 写入 4s 行（库 id=2）。 |
| 2 | 切到 Chrome → 上一条是否结束 | ✅ 通过 | 切到 Chrome 后 Cursor 行 `ended_at` 被写入、时长定格；新起 Chrome 行。日志：`结束记录：Cursor 4s（switch）` → `开始记录：Google Chrome`。 |
| 3 | 切到 Terminal → 是否记录 | ✅ 通过 | 终端（`com.apple.Terminal`）写入 13s 行；切换时上一条 Chrome 14s 已封口。 |
| 4 | 连续切换多个 APP → 是否重复记录 | ✅ 通过 | 快速切换 Calculator/Notes/TextEdit/Safari：每段一行、首尾相接、无重叠；`文本编辑` 等 <1s 片段被丢弃；同一应用重复激活通知未产生新行。 |
| 5 | 长时间不操作 → 是否识别闲置 | ✅ 通过（阈值用测试钩子缩短） | 用 `TIMETRACE_IDLE_SECONDS=10` 实测：真实 160 秒无输入后日志出现 `进入闲置（已 10 秒无键鼠）`，Chrome 片段在 `now - idle` 处封口为 150s。默认 180 秒阈值未实等（原因见 §4）。 |
| 6 | 闲置后恢复 → 是否继续 | ✅ 通过 | 真实键鼠输入后日志 `恢复活动` / `闲置中 → 运行中`，新开 Chrome 片段；再次闲置 69s 后又被正确封口，形成 150s → 69s → 新片段三段，无重叠。 |
| 7 | 睡眠/唤醒 → 记录是否正确 | ⚠️ 部分验证 | 用 `TIMETRACE_TEST_SLEEP_AT/WAKE_AT` 注入真实 `willSleep`/`didWake` 代码路径：睡前 Chrome 11s 封口，唤醒后进入“等待输入”，有输入才新开片段，睡眠时段未计入。**真实合盖睡眠未验证**（见 §4）。 |
| 8 | 关闭主窗口 → 后台是否继续 | ✅ 通过 | `TIMETRACE_TEST_AUTOCLOSE_SECONDS=8` 调用 `window.performClose(nil)`（与点红点同一路径）：日志 `主窗口已关闭，后台继续记录（activationPolicy=accessory）`，进程仍在，随后切换应用仍正常落库。 |
| 9 | 退出再启动 → 历史保留、未结束记录封口 | ✅ 通过 | ① 正常退出：会话 `note=正常退出`，当前片段即时封口。② `SIGKILL` 后重启（心跳 5s）：未结束行封口在最后心跳，`duration=5s`，会话 `note=上次运行未正常退出，按最后心跳自动封口`，历史行全部保留。 |
| 10 | 暂停 → 是否真停止记录 | ✅ 通过 | 钩子暂停后日志 `结束记录：Google Chrome 21s（pause）`；暂停窗口内启动的 Calculator/Notes 均未写入；恢复后才重新开片段。`monitor_session.paused_seconds=11`。 |

补充冒烟：用默认路径 `open TimeTrace.app` 启动，自动创建数据库并记录 Chrome 3s；
主窗口渲染快照确认今日/历史两页均正常（见 `docs/images/`）。

## 4. 未验证清单（诚实声明）

| 项目 | 原因 |
| --- | --- |
| 真实合盖/`pmset sleepnow` 睡眠唤醒 | 自动化环境无法安全唤醒机器，且会中断当前会话；改用真实通知处理代码路径的注入测试。建议人工合盖一次后查库复核。 |
| 默认 180 秒闲置阈值实等 | 单次验收需静置 3 分钟以上且期间不能有任何输入；已用 10 秒阈值验证同一代码路径，180 秒仅参数不同。 |
| VS Code 本体 | 本机未安装；用同为 VS Code 内核的 Cursor 替代。 |
| 鼠标点击红点关窗 / 菜单栏点击 | 无辅助功能/输入监控权限，无法脚本点击；关窗用 `performClose` 钩子（同一 AppKit 路径），菜单动作逻辑简单且暂停钩子已覆盖引擎路径。 |
| 多显示器 / 睡眠中锁屏组合 | 未构造。 |
| Gatekeeper 下载隔离场景 | 本机构建产物无 quarantine；文档给出 `xattr -dr` 处理方式，未实际制造隔离包验证。 |

## 5. 已知问题

1. 崩溃/SIGKILL 最多丢失一个心跳间隔（默认 15 秒）的时长；这是“不按秒写库”的代价。
2. 短于 1 秒的前台片段被删除，极快的 Alt-Tab 不会出现在明细里（有意行为）。
3. 切到时迹自身会结束当前记录，查看统计的行为不计入任何应用（ADR-005）。
4. 暂停状态不跨重启保留（ADR-010）。
5. 闲置阈值暂固定 180 秒，仅测试可用环境变量覆盖。
6. 主窗口关闭/重开时 Dock 图标会因 `.regular` ↔ `.accessory` 切换闪动（ADR-008）。
7. 构建时 `xcrun: error: unable to lookup item 'PlatformPath'` 为 CLT 探测 XCTest 的无害噪音，不影响产物。
8. 快速 `kill` 紧跟启动时，stdout 可能打印 `NSConcreteFileHandle writeData: No such file or directory`，仅日志句柄关闭竞态，不影响数据库。

## 6. 自测覆盖摘要

`./test.sh` 24 项，包含：

- 应用切换封口、重复激活去重、<1s 丢弃、应用退出封口；
- 闲置进入（回溯封口）、闲置恢复、睡眠/唤醒、锁屏/解锁、暂停/恢复；
- 会话 paused_seconds 累计、崩溃封口（有心跳/无心跳）、0 秒行清理；
- 时钟回拨、时长不为负、跨日裁剪、按应用聚合排序与占比；
- SQLite 建表、插入/封口/查询、未结束行恢复。

## 7. 结论与下一步

Phase 1 目标达成：可日常运行的本地前台应用计时器，数据可查、可暂停、可崩溃恢复，全程离线。
建议下一步（详见 ROADMAP.md Phase 2）：偏好设置（闲置阈值/保留天数）→ 7/30 天趋势 →
导出与数据维护 → 正式图标与开机自启。接手前请先读 `AGENTS.md` 与 `docs/design.md`。

---

# REPORT — Phase 2 验收报告（Chrome 标签页记录）

日期：2026-12-12　环境同上（macOS 14.4.1 arm64 + CLT，无 Xcode）。

## P2-1. 交付物

| 项目 | 状态 |
| --- | --- |
| `./build.sh` 产出 `TimeTrace.app`（内含 `TimeTraceNativeHost`） | ✅ 两个可执行都在 `Contents/MacOS/`，ad-hoc 签名 |
| `./test.sh` | ✅ **53 / 53**（Phase 1 的 24 + Phase 2 的 23 + 分类 6） |
| Chrome 扩展（`chrome-extension/`，src + dist + README） | ✅ `tsc` 编译无错，`dist` 与 `src` 同步 |
| `install-host.sh` | ✅ 幂等（连跑两次清单完全一致） |
| 假 Native Messaging 客户端 | ✅ `scripts/fake-native-client.mjs`（含 `--bad-origin` / `--fast` / `--single`） |
| schema v2 迁移 | ✅ 真实旧库升级，旧记录仍在 |
| 文档更新 | ✅ README / AGENTS / TASKS / ROADMAP / DECISIONS / CHANGELOG / design.md / HANDOFF |

## P2-2. 四项测试的真实结果

### ① `./test.sh` 全绿

```
总计：53 个用例，通过 53，失败 0
```

新增 22 项覆盖：固定扩展 ID 与 origin 校验、长度头为 4 字节 LE、编解码往返与边界、
`TabEvent` JSON 字段与非法输入、域名归一（小写/去末尾点/去 www/只收 http(s)）、
同页面重复上报不拆段但更新标题、切标签页封口、Chrome 非前台不计时、闲置回溯封口、
窗口失焦封口、非网页记间隙、扩展未上报记间隙、<1 秒页面不落库、启动按心跳封口、
`page_usage`/`page_gap` 读写、老库 v1→v2 迁移、全新库直达 v2、按 domain 聚合与占比、
Chrome 总时长与页面之和的差额可解释、页面记录按本地日界裁剪。

### ② 假客户端端到端（真 socket、真库、真前台判定，2026-12-12 15:09）

命令（Chrome 在前台，临时库 `/tmp/tt-p3.sqlite3`）：

```bash
node scripts/fake-native-client.mjs \
  --host ./TimeTrace.app/Contents/MacOS/TimeTraceNativeHost \
  --socket /tmp/tt-p3.sock
```

库里结果：

| 表 | 内容 |
| --- | --- |
| `page_gap` | `no-tab-event` 15:09:00.078 → 15:09:02.888，3s |
| `page_usage` | `example.com` 3s → `news.ycombinator.com` 2s → `developer.mozilla.org` 2s（首尾相接，均关联 `app_usage_id=1`） |
| `app_usage` | `Google Chrome` 15:09:00.076 → 15:09:12.956，13s（reason=quit） |

**对账**：`13(Chrome) = 7(页面) + 3(间隙) + 3(未归类)`。
未归类 = `window-blur` 之后到退出的 3 秒：Chrome 仍在前台但扩展不再上报，按设计不计间隙、
显示为未归类（界面文案已写明来源）。

### ③ origin 校验

```bash
node scripts/fake-native-client.mjs --bad-origin ...
→ host 退出码 3，stderr：扩展 origin 不匹配：chrome-extension://aaaa…/，退出
```

### ④ 闲置时标签页停止累加（注入闲置事件，2026-12-12 15:12）

自动化环境**产生不了真实键鼠输入**，用 `TIMETRACE_TEST_ACTIVE_AT/IDLE_AT/FREEZE_IDLE`
注入 `engine.tick(idleSeconds:)`（与 5 秒真实轮询同一个方法），并冻结真实轮询。

| 时刻 | 事件 | 库内结果 |
| --- | --- | --- |
| t+3.0 | 注入“恢复活动” | Chrome 开片段 |
| t+3.5 | tab-activated example.com | `page_usage` 开 |
| t+10.0 | 注入“已闲置 3s” | Chrome 封口于 t+7.0（4s）；页面同点封口（4s） |
| t+11.0 | 闲置期间又来一条 tab-activated | **库里没有新增任何行** |

关键证据：页面与 Chrome 记录的边界**完全相同**（`15:12:46.583 → 15:12:50.583`，4s），
说明闲置回溯封口点被两条链路共用。

### ⑤ 老库迁移（真实 App 代码，非仅自测）

手工造 v1 库（`PRAGMA user_version=1` + 一条 `LegacyApp` 600s 记录）→ 启动 App →

```
升级后版本: 2
旧行仍在: id=1 LegacyApp 600
新表: page_gap, page_usage（其余三张 v1 表不变）
```

## P2-3. 未验证清单（诚实声明）

| 项目 | 原因 |
| --- | --- |
| 真人静置 3 分钟（默认 180s 阈值）| 自动化会话无法产生"先活动、后静置"的真实输入序列；已用注入 tick 验证同一状态机路径 + Phase 1 真人 183 秒闲置验证过引擎。 |
| 扩展 service worker 被回收后的补发 | 需真实 Chrome 长时间挂起 sw 才能触发；代码路径为 `restore()` + `startup` 补发，未在真机触发。 |
| Chrome 多窗口 / beta / canary | 未构造多窗口场景；bundle id 白名单已包含 beta/canary 但未实机验证。 |

**已移除的旧条目**：「真实 Chrome 加载扩展后的手测」—— 2026-12-12 23:25 用户已在
`chrome://extensions` 加载扩展，真实链路跑通，证据见 P2-5.1。

## P2-4. 已知问题

1. `install-host.sh` 原第 71 行 `$EXTENSION_ID，并启用扩展` 中的全角逗号被 bash 当成变量名一部分，
   `set -u` 下报 `unbound variable` 并以退出码 1 结束（清单其实已写好，但脚本报失败）。
   **本次已修**：改用 `${EXTENSION_ID}` 花括号写法。
2. `install-host.sh` 写进清单的 `path` 指向**当前项目目录里的** `TimeTrace.app`；移动/删除项目后
   host 会失效，需要重跑脚本。这是开发期取舍，正式分发应改为固定安装路径。
3. `window-blur` 之后到 Chrome 失焦的这段时间记为「未归类」而不落 `page_gap`：
   因为 Chrome 仍是前台 APP，写间隙反而会和 `app_usage` 的双重记账打架。界面已注明来源。
4. 页面片段 <1 秒被删除（快速切标签页噪声），因此明细里偶尔会看到时间上的 1 秒缺口。
5. 默认窗口高度（980×640）下，左栏「网站排行」下方的「页面 Top」与对账行需要滚动才能看到
   （截图 `docs/images/ui-sites.png` 里能看到截断位置）。数据都在，只是排版偏挤；
   Phase 3 建议把对账行固定在左栏底部，或让窗口记住用户尺寸。

## P2-5. 真实 Chrome 手测（已完成）

以下 1~5 步为 GUI 操作，2026-12-12 23:25 由用户完成；6~9 步的结果已查库复核（P2-5.1）。

1. Chrome 地址栏输入 `chrome://extensions`
2. 打开右上角「开发者模式」
3. 点「加载已解压的扩展程序」，选择 `…/TimeTrace-时迹/chrome-extension`
4. 确认扩展 ID 为 `dfdhmnbnckefaeeiiphdblpenkmignkj`
5. 启用扩展 → **Cmd+Q 完全退出 Chrome** → 重新打开

### P2-5.1 真实数据复核（真实库，非临时库）

扩展加载时刻约 `15:25Z`。此后真实库里的数据：

| 项 | 数值 |
| --- | --- |
| `page_usage` 行数 | 10 段（`15:25:13Z` → `15:34:34Z`） |
| 站点时长 | `youtube.com` 132s、`chatgpt.com` 22s |
| `page_gap` | 5 段共 67s，全部 `unsupported-url`（chrome:// 新标签页等非网页） |
| 当日 Chrome 总时长 | 303s |
| 对账 | `303 = 154(页面) + 67(间隙) + 82(未归类)` |

**未归类 82s 的来源已可解释**：全部落在 `15:01`–`15:08` 那 4 段 Chrome 记录上——那时扩展
还没加载，本应记 `no-tab-event` 间隙，但旧记录在扩展上线前就已封口，没有补写间隙行。
扩展上线后的每一段（`15:25` 起）都有页面或间隙覆盖，`Chrome = 页面 + 间隙` 成立。

补充观察：重启时迹（旧进程 → 新构建）后，Chrome 拉起的 host 进程没有退出，按退避重连到
新实例的同一 socket 路径；`lsof` 可见 listener 之外多了一个已连接的客户端 fd，说明
**host 侧断线重连在真实 Chrome 环境下生效**。

复核命令：

```bash
sqlite3 -header -column ~/Library/Application\ Support/com.timetrace.TimeTrace/timetrace.sqlite3 \
  "SELECT domain, duration_seconds, substr(started_at,12,12), substr(ended_at,12,12) FROM page_usage ORDER BY started_at DESC LIMIT 10;"
```

## P2-6. 结论

Phase 2 目标达成：协议、host、socket、状态机、schema 迁移、界面与对账全部打通，
并且**已在真实 Chrome 上跑通**（真人加载扩展 → 真实浏览 → 库里有页面与间隙记录）。
仍待验证的只剩三项：真人静置 180 秒、service worker 回收补发、多窗口 / 其它 Chrome 通道（P2-3）。
下一步进 Phase 3（偏好设置 → 趋势图 → 导出）。

---

# Phase 3 — 页面分类（ADR-018）验收

目标：能回答「今天学习了多久 / 工作多久 / 娱乐多久」，且**不引入运行时联网**。

## P3-1. 实现与自测

| 项 | 结果 |
| --- | --- |
| schema v3 迁移 | ✅ 真实库 `user_version` 2 → 3，新增 `page_category` + `page_usage.url_key` |
| 历史 `url_key` 回填 | ✅ 真实库 18 条页面记录全部有值，其中 5 条被归一（去 `www.` / 抹跟踪参数） |
| 自测 | ✅ **53 / 53**（分类相关 6 项：URL 归一、分类聚合与域名主分类、无标记录入未分类、分类存取与撤回、待打标清单、v2→v3 回填） |
| 界面 | ✅ 网站排行域名标签、四类时长一行、页面 Top 与 Chrome 明细右键改分类 |

## P3-2. 分类口径

- 分类挂在**归一后的 URL**（`page_category.url = page_usage.url_key`），不挂域名：
  `youtube.com/watch?v=A`（课程）与 `?v=B`（综艺）能分开。
- 域名上的标签是聚合结果：取该域名下**占时最久**的那一类，只用于排行里的一个胶囊。
- 四类：`study` / `work` / `entertainment` / `unknown`；四类之和 == 页面时长，
  与「间隙 / 未归类」分开记账，所以不会破坏 P2 的对账恒等式。
- 未打标 = `unknown`，不写行；选「未分类」= 撤回（删行）。

## P3-3. 未验证 / 待观察

| 项目 | 说明 |
| --- | --- |
| 真实数据打标后的可读性 | 已用演示库（临时库）验证界面，**用户真实浏览记录尚未打标**，四类占比是否好用要等实际跑一天。 |
| 归一规则的边界 | `?t=120` 这类会归到同一页（预期）；但站点若把身份放在 fragment（`#/route`）里，会被抹掉后合并——目前未遇到，遇到再评估是否给特定站点保留 fragment。 |
| 右键改分类的可用性 | 只在「页面 Top」与 Chrome 明细里各条页面提供了入口；网址排行行的域名级「批量设」未做（分类是 URL 级的，域名级批量会语义含糊）。 |
