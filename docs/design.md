# 时迹 TimeTrace — 设计文档

本文描述实际实现, 不是设想. 对应代码: `Sources/TimeTraceCore`(逻辑) 与 `Sources/TimeTrace`(AppKit/SwiftUI 外壳).
Phase 1 是前台应用计时, Phase 2 加入 Chrome 标签页级记录(见 §3.4 与 §4.6),
Phase 3 加入页面/应用分类、看板页、自记页、设置面板, 以及「导出给 AI / 导回分析结果」
(见 §5.3 / §5.4 / §5.5).

## 1. 总体结构

Phase 1 的数据通路:

```
┌─────────────────────────────────────────────────────────────┐
│                        TimeTrace.app                        │
│                                                             │
│  NSWorkspace 通知 ─┐                                        │
│  分布式锁屏通知   ─┼─▶ WorkspaceMonitor ──▶ MonitorEngine ──┼─▶ TimeTraceDatabase
│  5s 闲置 Timer    ─┘        (事件翻译)        (状态机)      │      (SQLite/WAL)
│                                                  │          │
│                                          AppModel(2s 快照)│
│                                            │        │       │
│                                      SwiftUI 主窗口  菜单栏  │
└─────────────────────────────────────────────────────────────┘
```

Phase 2 在此基础上加一条**标签页**通路, 判定完全复用上面的引擎, 不另写一套前台/闲置逻辑:

```
Chrome 扩展 (MV3, TS)
   │ chrome.runtime.connectNative / postMessage
   ▼
TimeTraceNativeHost          Chrome 拉起的 stdio 子进程
   │ 校验 argv[1] origin → 读 4 字节 LE 长度 + JSON → 转成一行 JSON
   ▼
Unix domain socket  ~/Library/Application Support/com.timetrace.TimeTrace/timetrace-tabs.sock
   │ TabEventServer (accept → 逐行解码 → 切主线程)
   ▼
TabMonitor  ──读──▶ MonitorEngine.isRecordingChrome   (前台是 Chrome && 未闲置 && 未暂停 && 未睡眠)
   │                 MonitorEngine.currentSegmentID   (page_usage.app_usage_id)
   │                 MonitorEngine.chromeSegmentEnd   (闲置回溯封口点)
   ▼
TimeTraceDatabase  page_usage / page_gap
   │
   ▼
AppModel.pageSummary ──▶ MainView 网站排行 + Chrome 明细展开
```

| 模块 | 职责 | 依赖 |
| --- | --- | --- |
| `MonitorEngine` | 前台/闲置/睡眠/暂停状态机, 决定何时开/封片段 | 数据库、时钟、日志 |
| `WorkspaceMonitor` | 订阅 NSWorkspace、锁屏、会话通知; 5 秒轮询闲置秒数 | AppKit、CoreGraphics |
| `TimeTraceDatabase` | 单连接 + 串行队列, schema v1~v5 迁移、读写/封口查询 | libsqlite3 |
| `UsageStatistics` | 按本地日裁剪、聚合、排序、占比 | Foundation |
| `PageStatistics` | 页面/间隙裁剪、按 domain 聚合、与 Chrome 总时长对账 | Foundation |
| `CategoryStatistics` | 全天四类合成(未分类减法兜底), 页面/应用两层不重叠 | Foundation |
| `BoardStatistics` | 按小时/按天分桶并配平, 柱之和 == 当日总时长 | Foundation |
| `DiaryStatistics` | 自记布局: 最小高度、按渲染区间分列 | Foundation |
| `DiaryDraft` / `DiaryDraftPlanner` | 自记草稿与「切页默认 / 开始记录钉住」规则 | Foundation |
| `CategoryRingLayout` | 分类环扇区几何与命中(缝内归最近段) | Foundation |
| `AnalysisExportBuilder` | 组装导出包(自带 prompt 与期望格式), 页面/间隙按上限截断 | Foundation |
| `AnalysisImportParser` | 解析并校验 agent 输出(剥围栏、四种时间写法、重叠/越界拒绝) | Foundation |
| `TabMonitor` | 标签页状态机; 消费 `TabEvent`; 写 `page_usage`/`page_gap` | 数据库、引擎回调 |
| `TabEventServer` | 本机 Unix socket 服务端, 逐行收 `TabEvent` | Darwin |
| `NativeMessaging` | Chrome 长度前缀帧的编解码与长度上限 | Foundation |
| `ChromeIntegration` | 扩展 ID / host 名 / socket 路径 / Chrome bundle 判定 | Foundation |
| `DomainNormalizer` | host 归一(小写、去末尾点、去 `www.`)、只收 http/https | Foundation |
| `AppModel` | UI 快照(2 秒)、暂停/翻页、自记草稿与记录操作 | 引擎、数据库、Combine |
| `SettingsStore` | 偏好读写(UserDefaults), 未知值回落默认 | Foundation |
| `L10n` / `AppLanguage` | 双语取词 `L("key", args...)`(回落 当前语言→中文→key)、语言枚举与日期 locale (ADR-034) | Foundation |
| `MainView` | 三页(看板/明细/自记)与顶部切换、明细与网站排行 | SwiftUI + TimeTraceCore |
| `BoardView` | 看板: 指标卡、分类环、24 小时柱、排行、7 天趋势 | SwiftUI + TimeTraceCore |
| `DiaryView` / `DiaryEditorSheet` | 自记表单、24 小时轴、列表与编辑弹窗 | SwiftUI + TimeTraceCore |
| `HoverSupport` / `URLButtons` | 悬停底色与指针; 地址复制/打开 | SwiftUI + AppKit |
| `SettingsView` / `AppSettings` | 设置面板与偏好的可观察包装 | SwiftUI + Combine |
| `MenuBarController` | 菜单栏常驻入口 | AppKit |
| `MainWindowController` | 主窗口生命周期与激活策略 | AppKit + SwiftUI |
| `SettingsWindowController` | 设置小窗与激活策略 | AppKit + SwiftUI |
| `AppDelegate` | 组装、测试钩子、退出清理 | AppKit |
| `TimeTraceNativeHost` | 独立可执行: origin 校验 + 帧解析 + 转发到 socket | Darwin、TimeTraceCore |


## 2. 线程与并发

- `MonitorEngine`、`AppModel`、窗口/菜单栏均在 **主线程**；通知队列为 `.main`，Timer 加在主 RunLoop。
- `TimeTraceDatabase` 内部是串行 `DispatchQueue`；UI 的同步查询很小（单日几十行），不会卡顿。
- 数据库启用 WAL + `synchronous=NORMAL`：崩溃不损坏库，最坏丢失最后一笔未 checkpoint 的事务；恢复时由心跳封口兜底。
- 引擎不是线程安全的，不允许从后台线程调用；如需后台化，先加串行队列。
- `TabEventServer` 的 `accept`/`read` 在后台队列, 解码后再 `DispatchQueue.main.async`
  交给 `TabMonitor`; 因此 `TabMonitor` 与 `MonitorEngine` 同为**主线程**对象, 不共享状态。

## 3. 两个状态机

### 3.1 前台应用状态机（谁在被记录）

状态只有两种“记录态”：

- **有当前片段**：`openSegment = (db_id, app, startedAt, monoStart)`；
- **无片段**：不记录。

事件与动作：

| 事件 | 动作 |
| --- | --- |
| 启动 `bootstrap` | 取当前前台应用；可记录则开片段 |
| 激活通知（应用 A） | 若当前片段就是 A → 忽略（去重）；否则封口旧片段、开 A |
| 激活通知（自身/系统 UI） | 封口当前片段，清空待记录应用（时迹自身不计入） |
| 应用退出 | 若退出的是当前应用 → 立即封口 |
| 暂停 / 睡眠 / 锁屏 | 封口当前片段 |
| 恢复 / 唤醒 / 解锁 | 不立即记录，等下一次闲置轮询确认有输入后再开片段 |

“待记录应用”`pendingApp` 始终跟随最新前台应用，即使当前不可记录；恢复时用它开新片段。

### 3.2 闲置状态机

- 每 5 秒调用 `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: ~0)`。
  `~0` 表示任意事件类型；**无需辅助功能权限**，读不到按键内容。
- 阈值默认 180 秒；`idleSeconds >= threshold` 即进入闲置。
- 进入闲置：把当前片段在 `now - idleSeconds` 处封口，时长 = 单调经过时间 − 已闲置时间（钳制 ≥ 0）。
- 退出闲置：若允许记录，则用 `pendingApp` 开新片段。

### 3.3 组合关系

闲置与前台应用互相独立，组合出的四种情况：

| 前台应用 | 闲置状态 | 结果 |
| --- | --- | --- |
| 有可记录应用 | 活动 | **记录**（正常路径） |
| 有可记录应用 | 闲置 | 不记录，只更新 `pendingApp` |
| 无可记录应用（自身/系统 UI/无） | 活动 | 不记录，且封口旧片段 |
| 无可记录应用 | 闲置 | 不记录 |

在此之上还有三个**覆盖状态**，优先级从高到低：

```
暂停（用户） > 睡眠 > 锁屏 > 闲置 > 运行
```

只要处于暂停/睡眠/锁屏，无论闲置与否都不记录；状态机保证封口只发生一次（`openSegment` 置 nil）。

### 3.4 标签页状态机（Phase 2）

`TabMonitor` 只有"当前开着一条页面片段"或"当前开着一条间隙"两种状态, 二者互斥:

```
openPage = (db_id, tab, page, startedAt)   ← 正在累加某个 http/https 页面
openGap  = (db_id, reason, startedAt)      ← 在 Chrome 里但没算到具体页面
```

| 事件 | 动作 |
| --- | --- |
| `tab-activated` / `tab-updated` / `startup` | 页面或 URL 变化 → 用事件 `ts` 封口旧片段 → 若"Chrome 可记录"则开新片 |
| 同 tab + 同 URL 重复上报 | 只 `UPDATE title`, 不拆片段 |
| `window-blur` | 封口当前页面; 期间即使 Chrome 仍在前台也不开间隙(算未归类) |
| `window-focus` | 恢复; 有新事件才开片段 |
| 引擎上下文变化(`onContextChange`) | 按引擎状态封口(闲置/失焦/暂停/睡眠)或开片段 |
| 启动 `sealOrphanedSegments` | 按心跳封口上次崩溃留下的未结束页面与间隙 |
| 正常退出 `shutdown` | 按 now 封口 |

"Chrome 可记录"= `MonitorEngine.isRecordingChrome`(运行中 && 状态 running && 前台是 Chrome).
`windowFocused` 另有一层: Chrome 有多个窗口时, 失焦的那个窗口不算.

关键的**时间对齐**规则:

- 切标签页: 用事件 `ts` 作为边界, 上一条 `ended_at` = 下一条 `started_at`;
- 引擎变化(闲置/失焦/暂停/睡眠): 用引擎时间, 闲置时用 `now - idleSeconds` 这个回溯点;
- `TabMonitor.chromeSegmentEnd` 把引擎刚封口的 Chrome 片段结束时间取回来,
  保证 **页面片段的结束点与 `app_usage` 完全一致**(实测同一条记录同为 4s).


## 4. 关键时序

### 4.1 应用切换

```
用户点 Chrome
  └─ didActivateApplication(Chrome)
       ├─ 与当前相同？→ 忽略（去重）
       ├─ 封口 Safari：ended_at=now, duration=单调耗时（<1s 则删行）
       └─ 插入 Chrome 开片段：started_at=now, ended_at=NULL, duration=0
```

### 4.2 闲置进入 / 恢复

```
t=0    Safari 开始
t=230  轮询发现 idle=200s（阈值 180）
       ├─ 以 t=30 封口 Safari，duration=30s
       └─ 状态 → 闲置中
t=240  用户回来，轮询 idle=1s
       ├─ 状态 → 运行中
       └─ 用 pendingApp 开新片段
```

### 4.3 睡眠 / 唤醒

```
willSleep → 封口当前片段（时长止于睡眠前一瞬）→ 睡眠中
（睡眠期间没有任何写入）
didWake   → 状态置为闲置，等待真实输入
下一次轮询 idle < 阈值 → 用 pendingApp 开片段
```

真实合盖时 `didWake` 后系统可能已把闲置秒数清零；无论哪种情况，都不会把睡眠时间算进时长。

### 4.4 崩溃 / 强杀恢复

```
运行中每 15s：UPDATE meta SET heartbeat_at=now（只写一行）
运行中每次状态变化：立即写一次心跳

下次启动 bootstrap：
  1. 读 heartbeat_at（没有则退化为各行的 started_at）
  2. 对每条 ended_at IS NULL 的记录：ended_at = min(heartbeat, now)，时长按墙钟差
  3. 时长 <1s 的删行
  4. 未结束的 monitor_session 统一封口，note="上次运行未正常退出，按最后心跳自动封口"
  5. 清理 active_segment_id，开新会话
```

代价：崩溃最多丢失一个心跳间隔（默认 15 秒）。这是“不做按秒写库”与“尽量少丢数据”的折中。

### 4.5 暂停 / 恢复

```
setPaused(true)  → 封口当前片段 → 状态：已暂停；记录 pauseStartedAt
setPaused(false) → 累计 pausedSeconds → 若不在闲置/睡眠，则用 pendingApp 开片段
```

`monitor_session.paused_seconds` 在会话结束时写入，可用于 Phase 2 的“实际监控时长”统计。

### 4.6 标签页切换与对账（Phase 2）

实测时序(临时库 + 假 Native Messaging 客户端, 见 REPORT §2):

```
t  App 启动, 前台=Chrome, 扩展还没上报
   └─ page_gap 开: no-tab-event

t+2.8  收到 tab-activated example.com（事件 ts）
   ├─ gap 封口: 3s
   └─ page_usage 开: example.com
t+5.8  tab-activated news.ycombinator.com
   ├─ example.com 封口: 3s
   └─ news.ycombinator.com 开
t+7.8  tab-activated developer.mozilla.org
   ├─ news.ycombinator.com 封口: 2s
   └─ developer.mozilla.org 开
t+9.8  window-blur
   └─ developer.mozilla.org 封口: 2s（之后不再累加）
t+12.9 App 退出, Chrome 的 app_usage 封口: 13s
```

对账: `13 = 7(页面) + 3(间隙) + 3(未归类)`, 未归类是失焦后到退出这段.

进入闲置时的行为(注入闲置事件实测):

```
t+0.0  活动态, Chrome 开片段, 页面开
t+4.0  闲置: engine.tick(idleSeconds: 3)
       ├─ engine 在 (now-3) 处封口 Chrome 片段 → 4s
       └─ TabMonitor 用同一时间封口页面 → 4s（两条记录 ended_at 完全相同）
t+5.0  闲置期间又来一条 tab-activated
       └─ isRecordingChrome == false → 不写任何行（实测库里没有新增）
```


## 5. 数据库

文件：`~/Library/Application Support/com.timetrace.TimeTrace/timetrace.sqlite3`（WAL 模式）

```sql
CREATE TABLE app_usage (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_name TEXT NOT NULL,
  bundle_id TEXT,
  started_at TEXT NOT NULL,      -- ISO8601 UTC，带毫秒，固定宽度
  ended_at TEXT,                 -- NULL = 进行中
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE INDEX idx_app_usage_started_at ON app_usage(started_at);

CREATE TABLE monitor_session (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  started_at TEXT NOT NULL,
  ended_at TEXT,
  paused_seconds INTEGER NOT NULL DEFAULT 0,
  note TEXT
);

CREATE TABLE meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
```

`meta` 的 key：

| key | 含义 |
| --- | --- |
| `heartbeat_at` | 最后心跳（ISO8601 UTC），崩溃封口依据 |
| `active_segment_id` | 当前进行中片段 id，便于排错，空串表示无 |
| `last_sleep_at` | 最近一次睡眠时间，排错用 |

时间格式固定为 `yyyy-MM-dd'T'HH:mm:ss.SSS'Z'`（UTC），因此字符串比较等价于时间比较；
跨日查询仍用 `DateInterval` + 本地日历换算，**不做字符串截断**。

### 5.1 schema v2（Phase 2）

```
PRAGMA user_version = 2
```

```sql
CREATE TABLE page_usage (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_usage_id INTEGER REFERENCES app_usage(id),   -- 对应哪条 Chrome 片段
  url TEXT NOT NULL,
  title TEXT,
  domain TEXT NOT NULL,                            -- 去 www、小写, 排行维度
  host TEXT,                                       -- 完整主机名, 排查用
  started_at TEXT NOT NULL,
  ended_at TEXT,
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE INDEX idx_page_usage_started ON page_usage(started_at);
CREATE INDEX idx_page_usage_domain ON page_usage(domain);

CREATE TABLE page_gap (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_usage_id INTEGER REFERENCES app_usage(id),
  started_at TEXT NOT NULL,
  ended_at TEXT,
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  reason TEXT NOT NULL,          -- no-tab-event / unsupported-url / missing-data
  created_at TEXT NOT NULL
);
CREATE INDEX idx_page_gap_started ON page_gap(started_at);
```

迁移策略: `user_version < 1` 建 v1 表; `< 2` 再建 v2 表; 全程 `CREATE TABLE IF NOT EXISTS`,
**不动旧表、不删旧数据**。全新库一次到位到 v2, 重复打开不会重复迁移。

对账恒等式(界面直接显示):

```
Chrome 总时长(app_usage) = 页面时长(page_usage) + 间隙时长(page_gap) + 未归类
```

未归类的来源: 标签页切换瞬间、<1s 噪声过滤、窗口失焦后事件停止。占比分母用 Chrome 总时长,
因此"网站占比 + 未归类占比 = 100%"。

### 5.2 schema v3（Phase 3：页面分类）

```
PRAGMA user_version = 3
```

```sql
ALTER TABLE page_usage ADD COLUMN url_key TEXT;   -- 归一后的 URL, 分类查表的 key
CREATE INDEX idx_page_usage_url_key ON page_usage(url_key);

CREATE TABLE page_category (
  url TEXT PRIMARY KEY,        -- 就是 page_usage.url_key
  category TEXT NOT NULL,      -- study | work | entertainment | unknown
  source TEXT NOT NULL,        -- agent(离线打标) | user(界面手改, 优先)
  updated_at TEXT NOT NULL
);
```

迁移: 加列 + 建表, 启动时把 `url_key IS NULL` 的行按 `PageURLKey.normalize` 回填(幂等)。
原始 `url` / `title` / 时长一字不改。

```mermaid
flowchart LR
    A["扩展上报 url + title"] --> B["page_usage 写入<br/>url_key = normalize(url)"]
    C["人 / coding agent<br/>离线打标"] -->|写 page_category| D[(page_category)]
    B --> E["PageStatistics<br/>按 url_key 查分类"]
    D --> E
    E --> F["网站排行: 域名标签(占时最久)<br/>四类时长: 学习/工作/娱乐/未分类"]
    G["界面右键改分类<br/>source=user"] -->|写 page_category| D
```

分类是**视图层标签**: `page_category` 改了, 历史数据立刻跟着变, 不需要重写 `page_usage`。
运行时**不联网**, 打标契约见 `docs/classify.md`。

### 5.3 schema v4（Phase 3：应用分类）

```
PRAGMA user_version = 4
```

```sql
CREATE TABLE app_category (
  app_key TEXT PRIMARY KEY,      -- bundle id, 或 name:<小写应用名>(无 bundle id 时)
  category TEXT NOT NULL,        -- study | work | entertainment | unknown
  source TEXT NOT NULL,          -- user(界面手改, 当前只有这一种)
  updated_at TEXT NOT NULL
);
```

分层规则: **Chrome 只吃页面分类**, 其它应用按 `app_category`; 两层时间不重叠。
`CategoryStatistics.summary` 合成全天四类, **未分类用减法兜底**(总时长 − 学习 − 工作 − 娱乐),
所以「四类之和 == 总时长」恒成立。页面分类之和超过 Chrome 时长时按比例压回, 不重复计时。

### 5.4 schema v5（Phase 3：自记）

```
PRAGMA user_version = 5
```

```sql
CREATE TABLE diary_entry (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  start_at TEXT NOT NULL,        -- 绝对时刻, ISO8601 UTC
  end_at TEXT NOT NULL,
  label TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE INDEX idx_diary_entry_start ON diary_entry(start_at);
```

自记是**人写的事实**, 与自动采集完全分开: 不参与 `app_usage` 汇总, 也不进四类分类。
时间轴布局在 core `DiaryStatistics.layout()`: 短事件按 `minimumVisualSeconds = 1800` 撑高,
再用**渲染后区间**判重叠并按簇分列 (`column` / `columnCount`), 只缩窄真撞上的块。
草稿(`DiaryDraft`) 存在 `AppModel` 里而不是视图里, 切页不丢; 切页时 `seed` 只补空值,
**不往开始时间写当前时刻**, 草稿里已有的一律保留; 「开始记录 / 记录结束」把点击那一刻钉住
(`startPinned` / `endPinned`), 这两个标记现在只用于 UI 对勾和手动置位, 不再左右切页行为.
开始与结束**允许相等**(零时长), 全链路只校验 `start <= end`: `seed` / `markStart` 遇到相等的
结束会原样保留而不是顺延一小时, `markEnd`、编辑弹窗、`AppModel` 的写库校验同口径.
这样同分钟内点「开始记录」再点「记录结束」得到的是零时长, 不会残留 +1 小时的预填值.
零时长照常落库并按天取回 (`DiaryStatistics.layout` 会按 `minimumVisualSeconds` 撑到可视高度).

```mermaid
flowchart LR
    A["切换到自记页"] --> B["DiaryDraftPlanner.seed<br/>空值才播种: 接续上一条 / 09:00"]
    C["点「开始记录」"] --> D["startPinned = true<br/>此刻写进开始时间"]
    B --> E["表单绑定 AppModel.diaryDraft"]
    D --> E
    E --> F["添加 → diary_entry 插入"]
    G["右键「修改起止时间…」"] --> H["DiaryEditorSheet<br/>原地 UPDATE, id/created_at 不变"]
    F --> I["DiaryStatistics.layout()<br/>24 小时轴 + 列表"]
    H --> I
```

### 5.5 schema v6（Phase 3：导入 AI 分析结果）

```
PRAGMA user_version = 6
```

```sql
CREATE TABLE analysis_run (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  day TEXT NOT NULL,              -- 本地日期 yyyy-MM-dd
  imported_at TEXT NOT NULL,
  source TEXT NOT NULL,           -- 文件名, 或「粘贴」/「示例」
  interval_count INTEGER NOT NULL,
  summary TEXT NOT NULL DEFAULT '',
  highlights TEXT,                -- JSON 数组字符串, 可空
  raw_json TEXT NOT NULL          -- 整份原始输出, 便于回溯
);
CREATE INDEX idx_analysis_run_day ON analysis_run(day);

CREATE TABLE analysis_interval (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  run_id INTEGER NOT NULL,        -- 不建外键: 删批次时由代码负责
  start_at TEXT NOT NULL,
  end_at TEXT NOT NULL,
  label TEXT NOT NULL,
  category TEXT NOT NULL,         -- study | work | entertainment | unknown
  confidence REAL,                -- 0~1, 可空
  note TEXT
);
CREATE INDEX idx_analysis_interval_run ON analysis_interval(run_id);
```

导入结果**不参与**任何统计(今日总时长 / 四类分类), 也不进看板与明细:
它是模型对已有数据的解释, 混进统计会让同一段时间被算两遍(ADR-032)。

```mermaid
flowchart LR
    A["某天的记录"] --> B["AnalysisExportBuilder<br/>prompt + expected_output + data"]
    B --> C[("本地 .json 文件")]
    C --> D["交给 agent 分析"]
    D --> E["返回 JSON"]
    E --> F["AnalysisImportParser<br/>剥围栏 / 时间 / 分类 / 重叠校验"]
    F -->|有错| G["不写库, 指出第几段"]
    F -->|通过| H["预览: 段数 / 四类 / 逐段列表"]
    H -->|用户确认| I[("analysis_run + analysis_interval")]
```

## 6. 时长与时钟

- 片段开始：墙钟 `Date` + 单调 `DispatchTime.uptimeNanoseconds`。
- 结束时长：
  - 优先 `单调差`；
  - 若墙钟差为负（系统时间回拨）→ 用单调差；
  - 若单调差比墙钟差大 2 秒以上（单调时钟包含睡眠）→ 用墙钟差；
  - 最终钳制 `max(0, …)`，**任何情况下不会出现负数时长**。
- 展示与跨日裁剪用墙钟 `Date`，与存储的 UTC 字符串一致。
- 睡眠前一定封口，因此不会产生跨睡眠的超长片段。

## 7. 去重与噪声过滤

1. **身份键**：优先 `bundle:<BundleID>`，缺失时 `name:<localizedName>`。
2. 若激活的应用与当前开片段的应用键相同 → 直接忽略，不产生新行。
3. 关闭片段时若有效时长 <1 秒 → 删除该行（快速 Alt-Tab 噪声），不写 0 秒记录。
4. 闲置后恢复、暂停后恢复会开启**新**片段，即使应用没变——这是语义正确的拆分，不是重复。
   空隙远大于接续阈值 (§7.1), 不会被合并。
5. **写入时接续** (v0.8.1): 相邻两行、同一个应用 (Chrome 还要求同一个 URL) 的重复,
   根因是短暂切到不记录的应用 (Dock/控制中心/通知中心) 又切回来。这类空隙只有几秒,
   中间没有任何别的应用行。处理办法是在写入新段时接续上一条, 而不是事后改历史: 见 §7.1。

### 7.1 段接续 (写入时合并, v0.8.1)

只作用于**新写入的段**; 已经落库的历史行一条不改, 也不提供回填入口。判定流程:

```mermaid
flowchart TD
    A[要开新段] --> B{最近一条已闭合段?}
    B -- 没有 --> N[插入新行]
    B -- 有 --> C{同一个应用?}
    C -- 否 --> N
    C -- 是 --> D{空隙在 0~10 秒?}
    D -- 否 --> N
    D -- 是 --> E{是 Chrome?}
    E -- 否 --> Y[重开上一条, 沿用原 id 与 started_at]
    E -- 是 --> F{当前 URL key == 上一条 URL key?}
    F -- 否 / 任一侧拿不到 --> N
    F -- 是 --> Y
```

- **应用层**: `MonitorEngine.startSegment` 先调 `tryReuseLastSegment(...)`, 用 `AppIdentity.key`
  判同一个应用; Chrome 额外要求 `currentPageURLKey` 等于库里 `lastPageURLKey(appUsageID:)`。
  任一侧拿不到 URL 就不接续, 宁可多一行也不错合并。
- **页面层**: `TabMonitor` 记住刚封口的页面段, `openForPending` 时 URL 归一值相同且空隙合格
  就 `reopenPage`。中间出现 `page_gap` 或别的页面会清空记忆, 避免跨过有记录的时间段重复计数。
- **时长**: 复用后单调时钟基线回溯到上一条的 `started_at`, 所以最终时长 = 现在 - 原起点,
  **空隙计入**。这是明确选择: ≤10 秒的空档当作同一段活动的一部分, 不单独记为空闲。
- **保护**: 接续来的段关闭时不再受 `<1s` 噪声删除规则约束, 否则会连带丢掉历史那段真实记录。
- **阈值**: `RecordContinuity.maxReuseGap = 10` 在 core 里单一来源, 两个状态机共用。
- **代价**: 物理写入次数不再能从 app_usage 行数反推。对账与导出读到的是合并后的行,
  与用户看到的明细一致, 这是有意的取舍。

## 8. 记录范围策略

- 记录: 除黑名单外的所有前台应用。
- 不记录: 时迹自身、Finder/桌面 (2026-12-13 起, 用户要求)、Dock、控制中心、通知中心、
  登录窗口、屏保引擎等系统 UI。
- 理由: 这些进程的前台时间不代表「使用某个应用」, 且会造成统计自我污染。Finder 曾按
  「桌面操作是真实使用」记录, 现已改为不记录; 桌面停留不归因到任何应用。
- 实现: `AppPolicy.ignoredBundleIDs` 黑名单 + `ignoredNames` 名称回退 (Finder/访达都要挡)。
  短暂切到 Finder 再切回原应用, 空隙 ≤10 秒由写入时接续吸收 (§7.1)。
- 详见 `DECISIONS.md` ADR-005。

## 9. 隐私

Phase 1 只读取: 前台应用身份、系统键鼠闲置秒数。

Phase 2 新增(仅限 Chrome 活动标签页, 由用户自己安装的扩展上报):

- 读取: 标签页 URL、页面标题、域名、切换时间。
- 仍不读取: 页面正文/表单内容、剪贴板、屏幕内容、其它应用的窗口标题、按键内容。
- 存储: 只存 URL、标题、域名、开始/结束时间、时长; 不存页面快照或正文。

不申请: 辅助功能、输入监控、录屏权限。不联网: 工程中无网络请求代码, 扩展权限只有
`tabs`/`nativeMessaging`/`storage`, 没有 `history`/`cookies`/`webRequest`。

Chrome 与 App 之间只走本机 Unix domain socket(文件权限 0600), 不监听端口(ADR-012)。


## 10. 错误处理与日志

- 数据库打开失败：弹窗提示并退出，不静默降级。
- 单条写失败：记 `ERROR` 日志，继续运行，不崩溃。
- 标签页链路失败**一律降级为"继续记应用时长"**：socket 起不来只记 ERROR 日志;
  单条事件解码失败跳过; host 连不上 App 时丢弃并限频打 stderr, 不影响 Chrome。
- 日志：`timetrace.log`，超过 2MB 自动截断；同时写 stderr。
- 退出路径：
  - 菜单退出 / SIGTERM / SIGINT → `applicationWillTerminate` → 封口、结束会话、checkpoint。
  - SIGKILL → 下次启动心跳封口。

## 11. 文件职责

| 文件 | 内容 |
| --- | --- |
| `Sources/TimeTraceCore/Support.swift` | AppIdentity、记录策略、状态枚举、时钟、时间格式、日志 |
| `Sources/TimeTraceCore/SettingsStore.swift` | 偏好枚举与 UserDefaults 读写(ADR-030) |
| `Sources/TimeTraceCore/L10n.swift` / `L10nTableZh.swift` / `L10nTableEn.swift` | 双语字典与取词(ADR-034), 加新语言 = 枚举值 + 字典 + 注册一行 |
| `Sources/TimeTraceCore/Database.swift` | SQLite 封装、schema v1~v6 迁移、读写/封口查询(含自记原地更新与段接续的重开) |
| `Sources/TimeTraceCore/Statistics.swift` | 日界裁剪、按应用聚合、明细行 |
| `Sources/TimeTraceCore/BoardStatistics.swift` | 24 小时/按天分桶并配平 |
| `Sources/TimeTraceCore/CategoryStatistics.swift` | 全天四类合成(减法兜底) |
| `Sources/TimeTraceCore/PageCategory.swift` / `AppCategory.swift` | 分类枚举、打标清单与读写 |
| `Sources/TimeTraceCore/CategoryRing.swift` | 分类环扇区几何与命中 |
| `Sources/TimeTraceCore/DiaryStatistics.swift` | 自记布局(最小高度、重叠分列) |
| `Sources/TimeTraceCore/DiaryDraft.swift` | 自记草稿与默认/钉住规则 |
| `Sources/TimeTraceCore/AnalysisExport.swift` | 导出包结构、提示词、JSON 编码与页面上限 |
| `Sources/TimeTraceCore/AnalysisImport.swift` | 分析结果解析、校验与预览模型 |
| `Sources/TimeTraceCore/MonitorEngine.swift` | 两个状态机与片段生命周期 |
| `Sources/TimeTraceCore/TabEvent.swift` | 标签页事件结构与校验、页面判定、间隙原因 |
| `Sources/TimeTraceCore/TabMonitor.swift` | 标签页状态机、与引擎状态对齐、崩溃封口 |
| `Sources/TimeTraceCore/PageUsage.swift` | 页面记录模型、按 domain 聚合、对账 |
| `Sources/TimeTraceCore/NativeMessaging.swift` | Chrome 长度前缀帧编解码与上限 |
| `Sources/TimeTraceCore/ChromeIntegration.swift` | 扩展 ID/host 名/socket 路径、域名归一 |
| `Sources/TimeTraceNativeHost/main.swift` | origin 校验、帧解析、转发到 socket |
| `Sources/TimeTrace/TabEventServer.swift` | 本机 socket 服务端, 逐行收事件切主线程 |
| `Sources/TimeTrace/WorkspaceMonitor.swift` | 系统通知与闲置轮询 |
| `Sources/TimeTrace/AppModel.swift` | UI 快照(应用汇总 + 页面汇总 + 自记草稿)与操作 |
| `Sources/TimeTrace/AppSettings.swift` | 偏好的可观察包装, 改动即落盘 |
| `Sources/TimeTrace/Views/MainView.swift` | 三页切换、明细与网站排行、Chrome 展开 |
| `Sources/TimeTrace/Views/BoardView.swift` | 看板: 指标卡、分类环、24 小时柱、7 天趋势 |
| `Sources/TimeTrace/Views/DiaryView.swift` | 自记表单、24 小时轴、块与列表 |
| `Sources/TimeTrace/Views/DiaryEditorSheet.swift` | 改开始/结束/内容的弹窗 |
| `Sources/TimeTrace/Views/ExportSheet.swift` | 导出弹窗: 统计、提示词预览、保存 JSON |
| `Sources/TimeTrace/Views/ImportSheet.swift` | 导入弹窗: 粘贴/选文件、校验预览、确认写库 |
| `Sources/TimeTrace/Views/CategoryPalette.swift` | 四类配色(三处共用) |
| `Sources/TimeTrace/Views/HoverSupport.swift` | 悬停底色与指针管理 |
| `Sources/TimeTrace/Views/URLButtons.swift` | 地址复制/打开 |
| `Sources/TimeTrace/Views/SettingsView.swift` | 设置面板(通用→语言, 明细左栏排行两节) |
| `Sources/TimeTrace/SettingsWindowController.swift` | 设置小窗与 activationPolicy |
| `Sources/TimeTrace/MenuBarController.swift` | 菜单栏 |
| `Sources/TimeTrace/MainWindowController.swift` | 窗口与 activationPolicy |
| `Sources/TimeTrace/AppDelegate.swift` | 组装、测试钩子、退出 |
| `chrome-extension/src/background.ts` | MV3 service worker: 事件监听、重连、状态持久化 |
| `scripts/fake-native-client.mjs` | 假 Native Messaging 客户端(验收用) |
| `install-host.sh` | 写 Chrome host 清单(幂等, 含 ID 校验) |
