# AGENTS.md — 接手时迹的必读说明

面向后续接手本项目的 AI/人类开发者。**先读文档，再动代码；先跑测试，再提交。**

## 1. 必读顺序

1. `README.md` — 面向用户的产品介绍(英文, GitHub 首页默认显示); `README_CN.md` — 同一份介绍的中文版;
   `docs/DEVELOPMENT.md` — 构建/运行/测试/数据在哪。改用户介绍时**两份 README 要同步改**, 头部互链不要删。
2. `docs/design.md` — 架构、两个状态机、数据库、关键时序。
3. `DECISIONS.md` — 为什么这么设计（别重复踩坑）。
4. `HANDOFF.md` — 上一班做到哪、还没做什么。
5. `TASKS.md` / `ROADMAP.md` — 当前任务与后续方向。

## 2. 构建与测试

```bash
./build.sh                 # 构建 release 并同步装到 /Applications/时迹.app
CONFIG=debug ./build.sh    # debug 构建
INSTALL_APP=0 ./build.sh   # 只产项目内 TimeTrace.app，不写 /Applications
./test.sh                  # 128 个自测用例（必须全绿）
./install-host.sh          # 装 Chrome Native Messaging host 清单（幂等）
./scripts/make-icon.sh     # 重新生成 Resources/AppIcon.icns（只在改图标设计时跑）
open -a "时迹"    # 运行安装副本；open TimeTrace.app 跑项目内副本也行
```

- 两份副本同 bundle id/数据库/socket，靠**单实例守卫**保证不会双写（见 DECISIONS ADR-019）。
  改启动逻辑时别把守卫放到 `NSApplication` 跑起来之后，也别取消测试环境变量放行，
  否则自动化验收（截图/注入）全会被自己挡住。
- 行的悬停反馈用 `hoverHighlight()`（`Views/HoverSupport.swift`），别自己写 `onHover` +
  `NSCursor.push`：指针有 `depth` 计数与 `onDisappear` 兜底，手写容易漏 pop 把手型卡住。
  只有真能点的地方才 `pointer: true`。地址的复制/打开统一走 `URLActions`（`Views/URLButtons.swift`）。
- 界面分三页（`MainView.MainTab`）：**看板**（`Views/BoardView.swift`，默认页，图表自绘）、
  **明细**（原左右栏布局）与**自记**（`Views/DiaryView.swift`）。加界面时先确认放在哪一页，别把统计口径再写一套——
  分桶用 `BoardStatistics`，分类配色用 `CategoryPalette`（见 ADR-022）。
- 设置是**独立小窗**（`SettingsWindowController` + `Views/SettingsView.swift`），不是主窗口里的一页；
  入口是顶部齿轮与菜单栏「设置…」。加设置项的固定套路（ADR-030）：枚举与读写放
  `TimeTraceCore/SettingsStore.swift`（只 import Foundation、带默认值回落），app 层在 `AppSettings`
  补一个 `@Published` 属性并在 `didSet` 里落盘，界面往 `SettingsView` 的同一个 `VStack` 追加一节。
  **不要把偏好塞进数据库或 `AppModel`**：偏好丢了不损失记录，不值得开 schema 迁移。
- 数据弹窗（`ExportSheet` / `ImportSheet`）用**固定高度**：里面一旦用 `maxHeight: .infinity`
  或外层 `ScrollView`，sheet 会按理想尺寸长到上千点，而不是设定的 640×580。
  弹窗由 `AppModel.dataSheet` 路由，菜单栏也能打开它。
- 导出给 AI 的格式是**契约**（ADR-032）：改字段/时间写法/分类取值必须同时改
  `AnalysisPrompt.text`、`AnalysisImportParser` 与 `AnalysisExportPayload.formatVersion`。
  导入结果只存不统计——别把它混进 `UsageStatistics` / `CategoryStatistics`，否则重复计时。
- app 图标是脚本画的（`scripts/make-app-icon.swift`），`Resources/AppIcon.icns` 已提交；
  构建缺它时会自动重画。图标靠 `CFBundleIconFile` 生效，别改成 `CFBundleIconName`（见 ADR-021）。
- 截图用 `TIMETRACE_SNAPSHOT_PATH` 的进程**写盘后自动退出**（ADR-031）：它连的是临时库、日期还锁在
  截图那天，长期驻留会被 `open -a 时迹` 接到，看起来就像正式数据丢了。别把自动退出改回去；
  要连着做手工检查就单独起 `TIMETRACE_TEST_MODE=1` 的实例。
- 探针脚本（自测、截图）用项目内 `./TimeTrace.app/Contents/MacOS/TimeTrace` 按路径直跑，
  不经过 LaunchServices，不受安装副本影响。

- 环境：macOS 14.4.1 + Command Line Tools，**没有 Xcode**。
- **不要**尝试 `xcodebuild`、`.xcodeproj`、Interface Builder。
- `swift test` 在本机不可用（CLT 不带 XCTest），别把 CI 写成 `swift test`。
- 构建时出现的 `xcrun: error: unable to lookup item 'PlatformPath'` 是无害噪音，来自 SwiftPM 探测 XCTest。
- 若 `swift build` 报 `sandbox-exec: sandbox_apply: Operation not permitted`，是**执行环境**禁了
  嵌套沙箱，加 `--disable-sandbox` 即可，不是项目问题。

## 3. 代码规范

- Swift 5.10，deployment target **14.0**；不得使用 macOS 15 / 26 才引入的 API。
- 不引入第三方 Swift 包；SQLite 用系统 `libsqlite3`（`import SQLite3`）。
- 核心逻辑放 `TimeTraceCore`，不 import AppKit/SwiftUI，保证可被自测执行器直接调用。
- `MonitorEngine` 是**单线程/主线程**对象，不要跨线程调用；数据库自身有串行队列。
- 时间：业务时长用单调时钟（`DispatchTime`），墙钟只做展示/跨日裁剪，并对回拨做钳制。
- 写库：只在状态变化时写 `app_usage`；唯一周期写入是 `meta` 心跳（默认 15 秒，单行）。
  **禁止按秒写业务表。**
- 相邻同应用 (Chrome 还要求同 URL) 且空隙 ≤10 秒的新段, 走**写入时接续**:
  `MonitorEngine.startSegment` 与 `TabMonitor.openForPending` 都先尝试重开刚封口的那一条,
  不要事后回填历史行。阈值只在 `RecordContinuity.maxReuseGap` 定义一处;
  任一 URL 拿不到就不合并, 跨 `page_gap` 不合并。改这块必须同时跑自测里的接续用例。
- 资源：新增通知/定时器必须在 stop/deinit 里移除；监听注册要幂等（`started` 标志）。
- 界面双语（中文/English, ADR-034）: **不要在界面代码里写死任何文案**, 一律走
  `L("key")` / `L("key", args...)`（core 的 `L10n.swift`, 字典在 `L10nTableZh/En.swift`）。
  新增文案时 zh/en 两份字典同步加 key（自测会查 key 集合一致性）; 写死 `zh_CN` 的
  DateFormatter 一律改用 `L10n.dateLocale`。加新语言三步: `AppLanguage` 加枚举值 →
  新建 `L10nTable` 字典 → `L10n.tables` 注册。日志保持中文; 导出给 AI 的提示词是
  ADR-032 契约, 不翻译。原生控件优先，不做管理后台式设计。
- 标签页侧（Phase 2）：
  - `TabMonitor` 也是**主线程**对象。`TabEventServer` 在后台队列收 socket，解码后
    `DispatchQueue.main.async` 交过去，别在后台线程碰引擎或数据库以外的东西。
  - 累加条件只能用 `MonitorEngine.isRecordingChrome`，**不要另写一套前台/闲置判断**。
  - 时间边界：切标签页用事件 `ts`，引擎状态变化用引擎时间（闲置时是 `now - idleSeconds`）。
    两者必须首尾相接，不允许重叠或留缝。
  - 非 http/https 页面、扩展未上报 → 写 `page_gap` 而不是 `page_usage`，否则域名排行会脏。
  - host 与 App 只走本机 Unix domain socket，禁止监听端口、禁止联网。
- 页面分类侧（Phase 3）：
  - 分类挂在**归一后的 URL** 上，不挂域名；归一规则只有 `PageURLKey.normalize` 一处实现，
    写入时物化进 `page_usage.url_key`，别在别处再造一套。
  - 分类只写 `page_category` / `app_category`（`study`/`work`/`entertainment`/`unknown` 四值），
    **App 不改 `page_usage` / `app_usage` 的原始记录**；分类是视图层标签。
  - 分层规则：**Chrome 只按页面分类**（同浏览器里学习/娱乐混在一起），其它应用按应用分类
    （`app_category`，key = bundle id 或 `name:<小写名>`）。两层时间不重叠，求和时不得重复计入。
  - 全天四类时长由 `CategoryStatistics.summary` 合成，**未分类是减法兜底**
    （总时长 − 学习 − 工作 − 娱乐），保持「四类之和 == 总时长」这条不变量。
  - **禁止在 App 内调大模型/联网分类**。打标是离线人工动作，契约在 `docs/classify.md`；
    写库时 SQL 必须带 `WHERE page_category.source = 'agent'`，不得覆盖用户手改的行。
  - 归一规则一改，历史 `url_key` 会与新写入的不一致：改规则就要同时做一次全量回填（见 ADR-018）。

## 4. 红线（不可协商）

- 不采集键盘/鼠标内容，不截图，不读**其他应用**的窗口标题，不读页面正文/表单。
- 不联网上传任何数据；无网络代码，不监听端口。
- 数据库只存 APP 名称、BundleID、时间、时长，以及心跳/会话元信息；
  Phase 2 额外存 Chrome 活动标签页的 URL、标题、域名、时间 —— **仅此三项，多一个字段都要先讨论**。
  Phase 3 只加分类标签（`page_category`），不含任何页面内容。
- 不申请辅助功能/输入监控/录屏权限。
- Chrome 扩展权限只有 `tabs`/`nativeMessaging`/`storage`；不要加 `history`/`cookies`/`webRequest`。

## 5. 文档更新规则

- 每次收工：更新 `HANDOFF.md`（阶段、完成、未完成、已知 bug、最近测试、最近 commit、未提交变更、下一步）。
- 架构/规则变化：在 `DECISIONS.md` 增加 ADR（编号递增），并同步 `docs/design.md`。
  新增表或 schema 迁移要补 `docs/design.md` §5 的 vN 小节, 并同步 `docs/DEVELOPMENT.md` 的「数据与隐私」表清单与版本号。
- 用户可见变化：写 `CHANGELOG.md`；功能块做完后往 `REPORT.md` 追加一节（做了什么 / 怎么验的 / 还没验什么）。
- 任务状态变化：勾选 `TASKS.md`，必要时调整 `ROADMAP.md`。
- 改动构建方式/测试方式: 同步 `docs/DEVELOPMENT.md` 与 `AGENTS.md`。
- `README.md`(英文)与 `README_CN.md`(中文)面向 GitHub 访客: 痛点 → 功能 → 隐私 → 上手 → 限制,
  不写 Phase / ADR / 环境变量表, 截图只用造出来的演示数据 (独立临时库 + 独立 socket), 不放真实使用记录。
  两者内容逐节对应, 改一处就要同步另一处, 头部语言互链保留。

## 6. 提交规范

- 小步提交，信息说清“做了什么”，例如 `feat(core): ...`、`fix(app): ...`、`docs: ...`。
- 提交前必须：`./test.sh` 全绿 + `./build.sh` 成功。
- 不提交 `.build/`、`TimeTrace.app`、`*.sqlite3`、日志。
- 不把测试数据写进真实数据库；验收用 `TIMETRACE_DB_PATH`。

## 7. 验收注意

- “编译通过”不等于完成：必须实际启动、切换应用、查库（见 `REPORT.md` 的 10 项 + Phase 2 章节）。
- 无法验证的项必须写「未验证」并说明原因，禁止编造结果。
- 真实合盖睡眠无法自动化测试时，用测试钩子模拟并在报告里注明。
- 标签页链路验收顺序：`./build.sh` → `./install-host.sh` → App 在运行 → 假客户端灌事件 → 查
  `page_usage`/`page_gap` → 对账数字能解释。**不要在 App 没运行时测 host，它按设计丢弃事件。**
- 自动化环境产生不了真实键鼠输入，闲置相关验证用 `TIMETRACE_TEST_ACTIVE_AT/IDLE_AT/FREEZE_IDLE`
  注入（走同一个 `engine.tick`），并在报告里写明是注入而非真人静置。
