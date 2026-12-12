# TASKS — 时迹

当前阶段: **Phase 2 (Chrome 标签页记录) 完成**。Phase 1 已于 2026-12-12 完成并验收。
下一阶段见 ROADMAP.md。

## Phase 1 任务清单（已完成）

### 工程与构建

- [x] `git init` + `.gitignore`（忽略 `.build/`、`TimeTrace.app`、`*.sqlite3`、日志）
- [x] `Package.swift`：`TimeTraceCore` / `TimeTrace` / `TimeTraceSelfTest`
- [x] `build.sh`：release 构建 + 组装 .app + Info.plist + ad-hoc codesign
- [x] `test.sh` + 自研 TestHarness（CLT 无 XCTest）
- [x] deployment target 固定 14.0，不使用 15+ API

### 核心功能

- [x] SQLite 三表（app_usage / monitor_session / meta）+ WAL + 索引
- [x] 启动采样当前前台应用
- [x] `NSWorkspace.didActivateApplication` 切换封口
- [x] 同应用重复激活去重
- [x] 应用退出时封口
- [x] <1 秒片段丢弃（噪声过滤）
- [x] 时长计算：单调时钟 + 墙钟双向钳制（回拨不为负）
- [x] 闲置检测（CGEventSource，5s 轮询，180s 阈值，无需权限）
- [x] 闲置进入时按 `now - idleSeconds` 回溯封口
- [x] 闲置恢复后等真实输入再开片段
- [x] `willSleep` 封口、`didWake` 进入等待输入
- [x] 锁屏/解锁通知处理
- [x] 暂停/恢复（引擎状态 + UI + 菜单栏）
- [x] 15s 心跳（仅写 meta 一行）
- [x] 崩溃/强杀后按心跳封口，未结束会话补 note

### UI

- [x] 今日：总时长、当前应用实时秒数、占比条、明细表
- [x] 历史：日期选择、前一天/后一天/回到今天、跨日裁剪
- [x] 状态徽章（运行中/闲置/已暂停/睡眠）
- [x] 菜单栏：打开主窗口、暂停/恢复、退出
- [x] 关闭主窗口切 `.accessory` 常驻，重新打开切 `.regular`
- [x] 中文文案、空状态提示

### 文档与验收

- [x] README.md / AGENTS.md / ROADMAP.md / DECISIONS.md / CHANGELOG.md
- [x] docs/design.md（架构、两个状态机、时序、数据库）
- [x] HANDOFF.md
- [x] REPORT.md（10 项真实结果 + 未验证清单）
- [x] 真实界面截图 `docs/images/`
- [x] 24 个自测用例全绿
- [x] 运行时验收（真实切换、闲置、崩溃恢复、暂停、关窗）

## Phase 2 任务清单（Chrome 标签页，已完成）

### 协议与扩展

- [x] MV3 扩展骨架（`chrome-extension/`，TypeScript + 纯 `tsc`，无打包器）
- [x] `manifest.json` 加 `key` 固定扩展 ID `dfdhmnbnckefaeeiiphdblpenkmignkj`
- [x] 事件源：`tabs.onActivated` / `tabs.onUpdated` / `windows.onFocusChanged` / 启动时 `tabs.query`
- [x] 上报 `type/tabId/windowId/url/title/domain/ts`
- [x] service worker 挂起后从 `storage.session` 恢复并补发
- [x] Native Messaging 断线指数退避重连（1s→30s）
- [x] 权限最小化：`tabs` + `nativeMessaging` + `storage`

### Native Messaging host

- [x] 独立可执行 `TimeTraceNativeHost`（打进入 .app）
- [x] 校验 `argv[1]` 扩展 origin，不匹配退出码 3
- [x] Chrome 协议：4 字节 LE 长度 + UTF-8 JSON，含长度上限与截断保护
- [x] 转发到主 App 的 Unix domain socket（一行一个 JSON），断线自动重连
- [x] `install-host.sh` 写清单、可重复执行、从 `manifest.key` 反推 ID 做一致性校验

### 主 App 侧

- [x] `TabEventServer`：本机 socket 服务端（0600，无端口监听），逐行解码切主线程
- [x] `TabMonitor`：标签页状态机，累加条件复用 `MonitorEngine.isRecordingChrome`
- [x] 切标签页/切窗口/失焦/闲置/暂停/睡眠 → 封口；闲置时用引擎回溯时间对齐
- [x] 启动时按心跳封口上次崩溃留下的页面与间隙
- [x] `<1s` 页面片段丢弃
- [x] `page_gap` 记录“在 Chrome 但没算到页面”的时间，带原因

### 数据库

- [x] schema v2：`page_usage`（含 `host` 列）+ `page_gap` + 三个索引
- [x] `PRAGMA user_version` 1→2 迁移，只增不改，老数据保留
- [x] 迁移自测：老库升级后旧记录仍在；全新库直达 v2；重复打开不重复迁移

### 界面

- [x] 今日视图「网站排行」：域名 / 时长 / 占比，按时长降序，Top 10
- [x] 每个域名下的最长页面标题 Top 5
- [x] 明细表 Chrome 行显示 `Google Chrome — 该时段最久的标签页标题`，选中后可在下方查看逐条标签页
- [x] 明细记录按开始时间倒序（最新在最上面），同一时刻按 id 倒序兜底
- [x] 对账行：`Chrome = 网站 + 间隙 + 未归类`
- [x] 空状态文案区分「没有网站明细」与「这一天没有标签页记录」

### 测试与验收

- [x] 自测 23 个新用例（协议编解码、长度异常、origin 校验、去重封口、迁移、按 domain 聚合、对账、明细倒序）→ 合计 47
- [x] 假 Native Messaging 客户端 `scripts/fake-native-client.mjs` 灌事件验证分段
- [x] host origin 校验实测（错误 origin → 退出码 3）
- [x] 闲置时标签页停止累加（注入 tick + 冻结真实轮询，边界与 app_usage 对齐）
- [x] **真实 Chrome 手测**：加载 unpacked 扩展 → 切 3 个标签页 → 查库（2026-12-13 00:0x 完成，`303 = 154 + 67 + 82`，见 REPORT P2-5.1）

## Phase 3 待办

- [x] **装进应用程序列表（v0.3.1，ADR-019）**：`build.sh` 自动同步到 `/Applications/TimeTrace.app`，
      启动台/聚焦可搜到；`install-app.sh` 幂等，`INSTALL_APP=0` 可跳过；单实例守卫防止两份副本双写。
- [x] **应用图标（v0.4.1，ADR-021）**：`scripts/make-icon.sh` 用 CoreGraphics 矢量画
      16～1024 十个尺寸打成 `Resources/AppIcon.icns`，已提交；`build.sh` 装配时写
      `CFBundleIconFile`，启动台/聚焦/程序坞/「应用程序」列表都有图标了。
- [x] **看板页（v0.5.0，ADR-022）**：顶部左上角「看板 / 明细」切换，看板为默认页；
      指标卡 + 分类环、24 小时活跃柱、应用/站点排行（按分类着色）、近 7 天趋势；
      分桶在 core `BoardStatistics`，柱之和 == 当日总时长；图表全自绘、零第三方依赖。
- [x] **悬停反馈与地址操作（v0.5.1，ADR-023）**：左栏三类行与看板条形/柱子悬停有淡底色；
      近 7 天柱子可点着切日；Chrome 标签页地址可选中复制，另有复制按钮与「打开」
      （交给系统默认浏览器，只放行 http/https）；右键菜单同步这两项。
- [x] **设置窗口骨架（v0.7.0，ADR-030）**：独立小窗 + 顶部齿轮 / 菜单栏「设置…」入口；
      偏好存 `UserDefaults`(不进数据库, 未知值回落默认)；首个设置项是「明细左栏排行」——
      上下堆叠(默认) / 分段切换，设置面板里带示意图。
- [ ] 更多设置项：闲置阈值可调（60/180/300/自定义）、登录时启动、数据保留天数、是否记录 Finder
- [ ] 最近 7/30 天趋势图（Swift Charts）+ 时段热力图
- [ ] 周/月汇总与按应用/域名筛选、搜索
- [ ] CSV / JSON 本地导出
- [ ] 数据维护（删除某天、清空、备份）
- [ ] 正式应用图标与关于窗口
- [ ] 开机自启（SMAppService，默认关闭）
- [ ] 心跳间隔自适应，降低崩溃丢失上限
- [ ] 标签页：支持 Safari / Edge（需要各自的扩展与 host）
- [x] **页面分类（Phase 3 第一项，已完成）**：按 **URL** 打标，不按域名（youtube/b站 同域混合）；
      枚举 `study` / `work` / `entertainment` / `unknown`；不写自动分类代码，由用户手动让 coding agent
      离线打标写库；App 只负责存、展示、右键手改（`source='user'` 优先，agent 不得覆盖）。
      表 `page_category` + `page_usage.url_key`，schema v3 迁移与幂等回填；
      打标契约 `docs/classify.md`（表结构、可选值、待分类清单 SQL、写回 SQL）。
- [x] 分类展示：网站排行域名标签（占时最久）、四类时长一行、页面 Top 与 Chrome 明细右键改
- [x] 自测 6 项：URL 归一、分类聚合与域名主分类、无标记录入未分类、分类存取与撤回、待打标清单、v2→v3 回填
