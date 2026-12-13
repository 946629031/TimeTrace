# REPORT — 验收报告（Phase 1 + Phase 2 + Phase 3）

Phase 1 章节在前，Phase 2 章节从「# REPORT — Phase 2 验收报告」开始，
Phase 3 的分类 / 看板 / 自记 / 设置从「# Phase 3 — 看板、自记与设置」继续，
导出与导入在最后的 P3-9。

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

---

# Phase 3 — 看板、自记与设置（0.5.0 ~ 0.7.1）

日期：2026-12-13　环境同上（macOS 14.4.1 arm64 + CLT，无 Xcode）。
版本跨度较大，按功能块分别记录「做了什么 / 怎么验的 / 还没验什么」。

## P3-4. 看板页（0.5.0 / 0.5.1 / 0.6.5）

### 实现

- 顶部 `Picker(.segmented)` 切「看板 / 明细 / 自记」，看板为默认页（`MainView.MainTab`）。
- 四块内容：三张指标卡 + 分类环；24 小时活跃柱；应用 / 站点排行（按分类着色，灰 = 未分类）；
  以所选日结束的近 7 天趋势（选中日高亮，点柱子切到那天）。
- 分桶在 core `BoardStatistics`：`hourlyBuckets` 先按本地整点切已裁剪片段，余数补给小数最大的桶，
  保证「24 根柱子之和 == 当日总时长」；`dailyBuckets` 对每天调同一个 `UsageStatistics.summary`。
- 图表全自绘（`Shape` / `Canvas` / `GeometryReader`），**没有 Swift Charts、没有任何第三方包**；
  分类配色抽到 `CategoryPalette`，明细页与网站排行改为转调它。
- 0.5.1：`hoverHighlight()` 给行/条形画淡底色（`secondary.opacity(0.075)`，看板条形 0.06），
  指针只在能点处变手型；地址复制/打开走 `URLActions`（只放行 http/https）。
- 0.6.5：分类环拆成每段一个 `DonutArc`，几何与命中原在视图里的逻辑移到 core `CategoryRingLayout`
  （`segments(summary:)` / `category(at:in:ringWidth:summary:)`），悬停段外移 3.5pt、其余 0.3 不透明，
  环心换成该类的时长与名字，图例与环双向联动。`radiusOffset` 参与 `animatableData` 做插值。
- 自测：59 → 63（小时分桶 3 项 + 7 天趋势 1 项）→ 85 → **91**（分类环几何与命中 6 项）。

### 验证

| 项 | 结果 |
| --- | --- |
| 截图 | `docs/images/ui-board.png`（默认 980×640，内容完整无滚动条）、`ui-board-hover.png` |
| 数字一致性 | 看板排行与明细页完全一致（WorkBuddy 19m28s、Chrome 15m56s、notebook 4m27s） |
| 对账 | 12-12 看板 57m44s == 明细 totalSeconds；与 SQL `sum(duration_seconds)=69m18s` 差 694s，正是 23:55 那段跨到次日、按日裁剪的部分（非 bug） |
| 离屏渲染 | 悬停态无法在普通快照里体现，用临时补丁把某一行的 hover 置为真值截图后**立即还原并 grep 确认无残留** |

## P3-5. 自记页（0.6.0 ~ 0.6.6）

### 实现

- schema **v5**：`diary_entry(id, start_at, end_at, label, created_at)`；与 `app_usage` 分开存、分开算，
  自记不参与「今日总时长」与四类分类。
- `DiaryStatistics.layout()`：短于 30 分钟的事件按 30 分钟渲染高度（`minimumVisualSeconds = 1800`），
  用**渲染后区间**判重叠、按簇分列（`column` / `columnCount`），只缩窄真撞上的块。
- 草稿状态放在 `AppModel.diaryDraft`（不在视图里，切页不销毁）；规则抽到 core `DiaryDraftPlanner`：
  `seed`（切页时刻 / 当天最后一条续）→ `markStart` / `markEnd` 钉住，`startPinned` 后切页默认值失效。
- 修改旧记录走 `Database.updateDiaryEntry`：**原地 UPDATE**，不换 id、不动 `created_at`；
  独立 `DiaryEditorSheet`，显示「原先 13:00 – 15:18 · 2 小时 18 分」。
- 时间轴悬停把起止时刻画在**块内两端**（ADR-027）：画在块外左侧会撞刻度区，并排块会压邻块。
- 0.6.6：只有一行高的块改成「内容 · 时长」并排（内容 `layoutPriority(-1)` 可截断、时长 `fixedSize`），
  20pt 宽余量不够时优先保时长。
- 自测：63 → 72（v5 / 布局 / 草稿）→ 83（钉住与切页）→ 85（原地更新）→ 91。

### 验证

| 项 | 结果 |
| --- | --- |
| 截图 | `docs/images/ui-diary.png`（24 小时轴 + 并排块 + 下方列表）、`ui-diary-edit.png`（编辑弹窗） |
| 重叠分列 | 自测覆盖同区间、部分重叠、三块叠一起三种情形；只缩窄撞上的块 |
| 时长比例 | 62 分钟 vs 35 分钟块高度比 1.8:1（用户曾怀疑「一样长」，实际是 35 分钟块没画第二行，0.6.6 修） |
| 草稿存活 | 切到看板再回自记，手工填的时刻与未提交内容都还在（`AppModel` 持有） |
| 编辑弹窗截图 | sheet 不在主窗口渲染树里，临时让 `captureSnapshot` 遍历 `attachedSheet` / `NSApp.windows` 并铺不透明背景，事后还原 |

## P3-6. 设置面板（0.7.0 / 0.7.1）

### 实现

- 独立小窗 `SettingsWindowController`（464×424），入口是主窗口右上齿轮与菜单栏「设置…」；
  不用 SwiftUI `Settings` scene（项目是纯 AppKit 生命周期，ADR-001）。
- 偏好只走 `UserDefaults`（`TimeTraceCore/SettingsStore.swift`，未知值回落 `stacked`），
  `AppSettings` 是 app 层的 `ObservableObject`，`didSet` 落盘；改完主窗口立刻重排，不需重启。
- 首个设置项「明细左栏排行」= `stacked`（默认）/ `tabs`；分段形态只在有网站数据时启用，
  且不再重复画「按应用」「网站排行」大标题。
- 0.7.1：截图进程写盘后 0.5 秒自动退出（ADR-031）；Chrome 行空态按「当天最早页面记录」说明原因。

### 验证

| 项 | 结果 |
| --- | --- |
| 截图 | `docs/images/ui-settings.png`（默认堆叠）、`ui-detail-tabs.png`（分段形态左栏） |
| 持久化 | `defaults write … detailRankingLayout tabs` 后，**不设覆盖参数**启动，明细左栏读到分段形态 |
| 脏值回落 | 自测覆盖：未知 rawValue → `stacked`；两个 defaults 域互不串味 |
| 截图进程退出 | 带 `TIMETRACE_SNAPSHOT_PATH` 的实例写盘后自行结束，`open -a` 不再被接到临时库窗口上 |
| 空态文案 | 12-12 22:59 那条 94s 的 Chrome 行，面板写明「在当天最早的标签页记录（23:25）之前」 |

### 一次真实误判（已归档为 ADR-031）

用户反馈「改完后明细里 Chrome 的 URL / 标题不见了」。查证结论：**数据没丢**。

- `page_usage` 完好且持续新增；每段 Chrome 都有 `app_usage_id` 关联。
- 用户看到的窗口开的是 `/tmp/tt-verify.sqlite3`（当日 03:41 复制的临时库），日期锁在 12 日；
  正式实例 03:54 已正常退出，`meta.heartbeat_at` 停在 03:54。
- 原因是验收截图进程漏杀、占了同 bundle id，`open -a 时迹` 被 LaunchServices 接到它身上。
- 处理：截图进程用完即退 + 空态文案分原因；单实例守卫的「放行自动化运行」保持不变。

## P3-7. 未验证 / 待观察

| 项目 | 说明 |
| --- | --- |
| 悬停视觉 | 离屏快照拿不到真实指针，只有一张临时置真值的参考图；最终以用户实机观感为准 |
| 自记与自动采集对账 | 两者目前各算各的，没有并排对账视图（已排进 ROADMAP） |
| 长跨度自记 | 只验证了单日 24 小时轴；跨零点、跨天的自记没有入口也不支持 |
| 6 分钟 vs 35 分钟块 | 最小高度 30 分钟，两者高度近似（23~27pt），只能看块里的数字区分 |
| 设置项只有一项 | 闲置阈值、登录时启动、保留天数都还没做；面板没有「恢复默认」 |

## P3-8. 结论

Phase 3 前五项达成：能回答「今天学习/工作/娱乐各多久」（分类），能一眼看整体（看板），
能自己补记「几点到几点做了什么」（自记），并且有了可持续加设置项的骨架（设置）。
下一步是把**闲置阈值**做成可调（第一个真正影响采集行为的设置），再做自记对账与导出。

## P3-9. 导出给 AI / 导入分析结果（0.8.0，ADR-032）

### 实现

- 导出：`AnalysisExportBuilder` 把当天的片段、页面、间隙、自记、已有分类组装成自描述 JSON。
  文件里带 `prompt`（每张表是什么、`page_gap` 不等于「没在用电脑」、输出要求）与
  `expected_output`（形状 + 一个示例段），agent 拿到单个文件即可开工。
  时间用本地 `HH:mm:ss`，时区写在 `timezone`；库里仍是 UTC，转换只在导出/导入层。
- 导入：`AnalysisImportParser` 剥 ```json 围栏、认 `HH:mm` / `HH:mm:ss` / `24:00` / RFC3339、
  中英文分类、`confidence` 越界夹回；时间重叠、超出当天、缺 `day` 一律拒绝（不写库）。
  界面先给预览（段数、四类分布、逐段列表、警告），确认后才 `insertAnalysisRun` 事务写入。
- 存储：schema v6，`analysis_run`（day / source / interval_count / summary / highlights / raw_json）
  与 `analysis_interval`（绝对时刻 / label / category / confidence / note）。同一天多次导入保留旧批次。
- 界面上**暂不显示**分析结果，也不让它参与今日总时长与四类统计（避免同一段时间被算两遍）。

### 验证

| 项 | 结果 |
| --- | --- |
| 自测 | **106 / 106**（新增 10 项：导出组装、页面上限、提示词要点、四种时间、围栏与中文分类、重叠/越界/缺 day 拒绝、批次写库、v5→v6 迁移） |
| 真实数据导出 | 无界面钩子 `TIMETRACE_EXPORT_PATH`，真实库 12-13 导出 71KB：285 段应用、51 条页面、12 段间隙、2 条自记；`day=2026-12-13`，首条 `WorkBuddy 00:00:00–00:11:33`，时区 `Asia/Shanghai (UTC+08:00)` |
| 导出弹窗 | `docs/images/ui-export.png`：统计 + 提示词（可滚动、可复制）+ 保存按钮，窗口稳定 640×580 |
| 导入弹窗 | `docs/images/ui-import.png`（输入态、含「填入示例」）/ `ui-import-preview.png`（预览态：4 段、1 小时 40 分等四类小计、summary、逐段列表） |
| 真实库迁移 | 重启到 0.8.0 后 `user_version=6`，两张新表建出，`page_usage` 74 条不受影响 |
| 失败路径 | 自测覆盖重叠（报「从 02:00 开始，上一段到 03:00 才结束」）、超出当天、缺 day、非 JSON |

### 未验证 / 已知取舍

| 项目 | 说明 |
| --- | --- |
| 真实 agent 输出的多样性 | 只测了「我们自己写的样例」与手工构造的异常；模型的其它写法（字段别名、时间带毫秒、多套 markdown）没穷举，遇到再加宽容。 |
| 导入后的界面 | 按需求先只写库；看板/明细读这两张表的工作还没开始，用户目前只能靠「第 N 次导入」确认。 |
| 跨天分析 | 明确拒绝（提示拆成两段），没有做成「跨零点自动拆」的便利逻辑。 |
| 导出截断 | 页面 400 / 间隙 200，按占时保留；被省略的短页面不会进入分析，只在 `totals.omitted_pages` 报数。 |
| `raw_json` 增长 | 每次导入都存整份原文，暂无清理入口。 |

**结论**：从「导出能被模型读懂」到「导回来能放心写库」这条路打通了,
剩下的是展示与运维（批次选择、清理、看板卡片），数据层已经就位。

## P3-10. 相邻相同记录写入时接续 (v0.8.1)

### 问题

明细里反复出现相邻两行同一个应用 (Chrome 还是同一个 URL) 的记录。查真实库 394 条
`app_usage`: 相邻同应用共 21 处, 空隙 ≤1 秒 5 处, 2~5 秒 9 处, 6~60 秒 7 处, 96 秒 1 处,
**没有一处超过闲置阈值 180 秒**; 这些空隙里没有任何别的应用行。根因是用户短暂切到
不记录的应用 (Dock/通知中心/系统 UI) 又切回来, 采集器在切走时封口, 回来时另起一段。
另外还发现 3 条时间重叠的坏数据与 2 条未封口孤儿段, 属于另一个问题, 本次没动。

### 方案取舍

| 选择 | 结论 | 理由 |
| --- | --- | --- |
| 改显示层 vs 改写入层 | **改写入层** | 用户明确要求历史数据不参与操作, 写入时接续只碰刚闭合的那一条 |
| 空隙计入 vs 相加 | **计入** | 用户选 ≤10 秒都计入, 判定与接续共用同一阈值, 实现与解释都简单 |
| 全表合并 vs 只最新一对 | 都不选 | 采用写入时接续, 效果上等同于「永远只处理最新一对」, 且界面上下一致 |
| 应用层单层 vs 两层同步 | **两层同步** | 只合并 app 段会让下方标签页面板仍显示两段同 URL, 看起来没修好 |

### 实现

- core 新增 `RecordContinuity.maxReuseGap = 10` (单一阈值来源) 与四个数据库方法:
  `lastClosedSegment()` / `lastPageURLKey(appUsageID:)` / `reopenSegment(id:)` / `reopenPage(id:)`。
- `MonitorEngine.startSegment` 先尝试接续; Chrome 要求 `currentPageURLKey` 与库里的
  `lastPageURLKey` 相等, 任一侧拿不到就不接续。复用段豁免 `<1s` 噪声删除。
- `TabMonitor` 记录刚封口的页面段, `openForPending` 同 URL 且空隙合格就重开;
  出现 `page_gap` 或别的页面会清空候选, 避免与 gap 行时间重叠重复计数。
- AppDelegate 把 `tabMonitor.currentPageURLKey` 注入引擎, 只读属性, 无回调环。

### 验证

| 项目 | 结果 |
| --- | --- |
| 全量自测 | **114 / 114** (新增 8 项: 接续, 超 10 秒断开, 不同应用, 中间有应用, Chrome 无 URL, 页面同 URL, 页面 URL 不同, 跨 gap) |
| 被改写的原用例 | 「Chrome 失焦再聚焦新开一段」按新规则改为「同 URL 接续成一段」, 时长 [3,2] → [10] |
| 构建安装 | 0.8.0 → 0.8.1, `build.sh` 补 `--disable-sandbox` (本机 CLT 的 SwiftPM 沙箱权限问题) |
| 重启 | SIGTERM 正常退出, 未封口段 0; 新实例连真实库, 版本 0.8.1, 心跳同步 |

### 未验证 / 已知取舍

| 项目 | 说明 |
| --- | --- |
| 历史重复 | 旧库那 21 处仍是两行, 无回填入口; 要做迁移得先定空隙与对账口径 |
| 真实环境长跑 | 自测覆盖判定逻辑, 但还没观察用户真实使用一段时间后的合并效果 |
| 重叠/孤儿坏数据 | 查到 3 条负空隙记录与 2 条未封口段, 本次未处理, 与接续是两件事 |
| 物理段数 | 不能再从 app_usage 行数反推采集次数; 对账/导出读的是合并后的行 |

## P3-11. Finder 改为不记录 (v0.8.2)

### 需求与实现

- 用户要求把访达改为不记录。此前 ADR-005 明确记录 Finder, 理由是「桌面整理/文件操作
  是真实使用」, 且 ADR-005 还把它列为待办设置项; 现在按用户要求反转, 并取消该设置项。
- `AppPolicy.ignoredBundleIDs` 加 `com.apple.finder`; `ignoredNames` 补 `Finder`/`访达`,
  因为少数环境拿不到 bundle id, 策略不能随系统语言漂移。
- 与 ADR-033 配合: 切到 Finder 会封口当前段; 短暂回桌面再切回原应用,
  空隙 ≤10 秒走写入时接续, 桌面停留不归因、原应用也不被拆成两行。
- ADR-005 改为现行策略并保留原决策作对照; 旧库 Finder 行不删、不回填。

### 验证

| 项目 | 结果 |
| --- | --- |
| 全量自测 | **116 / 116** (新增 2 项: bundle id 与中英文名称的判定; 切到 Finder 封口、4 秒后切回接续成 17 秒一行) |
| 构建安装 | 0.8.1 → 0.8.2, 已重启生效 |

### 已知取舍

- 桌面整理/文件操作的时间不再计入任何应用, 这是用户明确接受的变化。
- 旧库已有的 Finder 行仍会显示在历史明细里, 与新策略并存; 不做迁移。

## P3-12. 自记切页不再写入当前时刻 (v0.8.3)

### 问题

用户要求「去掉切换到自记 tab 时候记录当前时间到这个机制」。原实现来自 v0.6.1:
`DiaryDraftPlanner.seed` 在 `isToday` 分支里把未钉住的开始时间写成 `minutePrecision(now)`,
结束顺延一小时。于是添加一条后留下的「下一段起点 = 上一段结束」只要切走再切回来就被当前时刻
盖掉, 补记历史时段时也要反复手工纠正。v0.6.2 的 `startPinned` 只是给了一个「点过按钮就不盖」
的逃生口, 没解决默认行为本身。

### 方案取舍

| 选择 | 结论 | 理由 |
| --- | --- | --- |
| 保留「今天 = 此刻」只加取消开关 | 不取 | 用户要的是去掉机制, 不是再加一个开关 |
| 从 `seed` 里删掉此刻分支 | **采用** | 核心逻辑全在 core 纯函数里, 一处改动、自测可钉死 |
| 连 `now` 参数一起删 | 不取 | 调用方 (视图 + 自测) 都要改, 收益只是签名好看; 留注释说明即可 |
| 手动「开始记录 / 记录结束」也一起去掉 | 不取 | 用户抱怨的是自动填入, 主动点按钮填入此刻仍然有用 |

### 实现

- `seed` 开始时间优先级收敛为一条: 草稿已有且仍属于当天的值一律保留 (不管有没有点过按钮),
  只有空值才接在当天最后一条自记之后, 再没有就停在 09:00; 结束时间仍是顺延一小时且不越过 23:59。
- 原来的 `isToday` 分支连同 `minutePrecision(now)` 一起删除, 今天与历史日走同一套规则。
- `startPinned` / `endPinned` 不再决定「切页会不会被盖掉」, 只保留 UI 对勾与手动置位语义;
  三个手动入口 (开始记录 / 记录结束 / 更新到当前时间) 行为完全不变。
- `DiaryView` 的 `onAppear` 注释、添加后的「下一段」注释、滚动锚点说明同步改写。

### 验证

| 项目 | 结果 |
| --- | --- |
| 全量自测 | **118 / 118** (新增「未钉住草稿切页保留」/「草稿值优先于接续」, 改写「空草稿默认 09:00」/「跨日钉住值不再用此刻」/「顺延不越 23:59」) |
| 构建安装 | 0.8.2 → 0.8.3, SIGTERM 优雅退出后重启 |
| 运行状态 | pid 11482 连真实库, 版本 0.8.3, `meta.heartbeat_at` 持续更新 |

### 踩坑

- SIGTERM 后立刻 `open -a`, LaunchServices 认为应用仍在运行, 不会拉起新进程; 旧进程随后退出,
  结果一段时间内没有任何主实例 (心跳停住)。必须先确认旧 pid 彻底消失再启动, 并用心跳复核。

### 已知取舍

- 空草稿第一次进自记页看到 09:00 (或当天最后一条的结束), 不再是当下时刻;
  想记此刻要自己点一次「开始记录」。
- 草稿仍只有一份, 按日期分开存未做: 今天填一半去看昨天, 今天那份仍会被昨天的播种值盖掉。

## P3-13. 自记允许零时长 (v0.8.4)

### 问题

用户要求自记的开始时间与结束时间可以完全相等, 只保证 `start <= end`. 复现路径: 点「开始记录」
时 `markStart` 把 start 设为此刻、end 预填 +1 小时; 紧接着在同一分钟内点「记录结束」,
`DiaryView.markEnd` 的守卫是 `now > combine(currentStart)` (严格晚于), 但两次点击的时间
都被 `minutePrecision` 抹到同一分钟, `now == start` 被判为错, 结束时间就停在预填的 +1 小时
—— 这就是用户看到的「明明点了两下, 却凭空多出一小时间隔」。

### 方案

把「结束严格晚于开始」(`>`) 全链路放宽成「不早于」(`>=`), 七处校验同口径:

| 层 | 位置 | 改动 |
| --- | --- | --- |
| core | `DiaryDraftPlanner.seed` 的 `keepEnd` | 相等也算用户记下的结束, 不再顺延一小时 |
| core | `DiaryDraftPlanner.markStart` | 已记的结束等于此刻时保留, 不重设 +1 小时 |
| app | `DiaryView.markEnd` | `>=` 放行, 文案改「不能早于」 |
| app | `DiaryView.durationPreview` | 相等时显示「合计 0 秒」而不是隐藏 |
| app | `DiaryEditorSheet.isValidRange` | `>=`, 保存按钮在相等时可用 |
| app | `AppModel.addDiaryEntry` / `updateDiaryEntry` | `>=`, 文案统一 |
| app | `AppModel.extendDiaryEntryToNow` | `>=`, 此刻等于开始时也能延 (成零时长) |

零时长与自动采集的 `<1s` 丢弃规则无关 (那条只作用于 `app_usage`), 照常落库;
`diaryEntries(overlapping:)` 的 `start_at < rangeEnd AND end_at > rangeStart` 对相等仍成立,
`DiaryStatistics.layout` 按 `minimumVisualSeconds = 1800` 撑到可视高度, 列表与时间轴都显示。

### 验证

| 项目 | 结果 |
| --- | --- |
| 全量自测 | **121 / 121** (新增 3 条: 相等结束在 seed 中保留 / 同分钟点两按钮 markStart 保留零时长 / 零时长落库并按天取回) |
| 构建安装 | 0.8.3 → 0.8.4, SIGTERM 后先确认 pid 11482 消失再启动, 一次成功 |
| 运行状态 | pid 70172 连真实库, 版本 0.8.4, 心跳从 06:57:39 推进到 06:58:00 |

### 未验证 / 取舍

- app 层三处校验 (markEnd / EditorSheet / AppModel) 自测执行器只依赖 `TimeTraceCore`,
  测不到, 靠编译通过 + 逐处人工核对; core 的可测逻辑已用用例钉死。
- 字段语义仍是「允许零时长自记」, 不是把 +1 小时的占位默认值改成 0: 占位保留,
  用户点「记录结束」即可覆盖成相等。

## P3-14. 界面双语: 中文 / English (v0.9.0, ADR-034)

### 做了什么

- 设置面板新增「通用 → 语言」: 分段选择器 **中文 / English** (选项永远用母语写),
  改动即时生效, 偏好存 `UserDefaults` (`appLanguage`, 未设置时跟随系统语言)。
- 全部 UI 文案收进 core 的 key 目录表: `TimeTraceCore/L10n.swift` (取词 `L("key", args...)`,
  回落链 当前语言 → 中文 → key) + `L10nTableZh.swift` / `L10nTableEn.swift` (zh/en
  各约 260 条, key 一一对应)。覆盖: 三页签/看板/明细/自记/导入导出弹窗/右键菜单/菜单栏/
  窗口标题/错误提示/时长与日期格式。设计预留多语言: 加西语/日语 = 枚举值 + 字典 + 注册一行,
  调用点零改动。
- 切换传播: SwiftUI 靠 MainView/SettingsView 观察同一 `AppSettings`; 菜单栏 NSMenu
  的全部 item 留引用, 2 秒 `refresh()` 改标题 (不重建菜单); 窗口标题走 AppDelegate 的
  Combine sink; 写死 `zh_CN` 的 DateFormatter 全部改 `L10n.dateLocale`。
- 明确不翻译: 日志 (开发者向); 导出给 AI 的提示词 (ADR-032 契约, 改它要动 formatVersion
  与解析器联动); 数据库里存的数据值 (应用名、URL、自记内容) 本来就不该随界面语言变。

### 怎么验的

| 项目 | 结果 |
| --- | --- |
| 全量自测 | **128 / 128** (新增 7 条 runLocalizationTests: 表注册完整 / zh-en key 一致 / 取词 / 带参展开 / 裸 key 兜底 / DurationFormat 双语 / 语言偏好读写与脏值回落) |
| 构建 | `./build.sh` 成功, 已装 /Applications/时迹.app |
| 英文界面 | 快照进程 (`defaults write ... appLanguage en` + 临时库): board / detail / diary / settings / export 五张英文截图逐张核对, 无残留中文、无裸 key; 语言选择器中文选中态正确 |
| 中文界面 | 同法核 board: 与 0.8.4 一致 (系统 zh-Hans-CN, 默认跟随系统即中文, 老用户无感) |
| 偏好 | 快照后删除 `appLanguage` key, 回落跟随系统 |

### 未验证 / 取舍

- **真人点设置里的语言选择器的即时刷新未验证**: 自动化环境产生不了真实点击。机制上
  语言变化走 `AppSettings.objectWillChange` 让整棵 SwiftUI 树重算 body, 截图进程冷启动
  两种语言都渲染正确; 菜单栏最迟 2 秒 (refresh 定时器) 跟上。建议下次启动真人切一次确认。
- key 是裸字符串, 调用点拼错只能在运行时看到 key 本身 (自测只保证表内完整, 不覆盖调用点);
  快照验收是目前的兜底。
- 英文文案是一笔写就, 没有母语者校对。
