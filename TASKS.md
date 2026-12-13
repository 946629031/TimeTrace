# TASKS — 时迹

当前阶段: **Phase 3 进行中**。Phase 1 与 Phase 2 已于 2026-12-12 完成并验收;
Phase 3 已完成「页面分类 / 看板 / 悬停与地址 / 自记页 / 设置面板 / 导出导入 / 段接续 / Finder 策略
/ 自记草稿默认时刻 / 自记允许零时长 / 界面双语」十一项, 版本 0.9.0。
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

## Phase 3 任务清单（进行中）

### 已完成 — 分发与外观

- [x] **装进应用程序列表（v0.3.1，ADR-019）**：`build.sh` 自动同步到 `/Applications/时迹.app`，
      启动台/聚焦可搜到；`install-app.sh` 幂等，`INSTALL_APP=0` 可跳过；单实例守卫防止两份副本双写。
- [x] **应用图标（v0.4.1，ADR-021）**：`scripts/make-icon.sh` 用 CoreGraphics 矢量画
      16～1024 十个尺寸打成 `Resources/AppIcon.icns`，已提交；`build.sh` 装配时写
      `CFBundleIconFile`，启动台/聚焦/程序坞/「应用程序」列表都有图标了。
- [x] **换成玻璃沙漏图标（v0.5.2）**：用用户提供的设计图，`scripts/clean-watermark.swift`
      按亮度找水印包围盒、用远处参考行逐列插值填补，再去掉卡片底、圆角遮罩、居中入 1024 画布。
- [x] **启动台缓存排查**：旧图标是 LaunchServices/iconservices 缓存，`lsregister -f` + `touch` +
      `killall Dock` 三步即可，不需要重装（结论写进 ADR/README）。

### 已完成 — 页面分类（v0.3.0 / v0.4.0）

- [x] **按 URL 打标**：不按域名（youtube/b站 同域混合）；枚举 `study` / `work` / `entertainment` / `unknown`；
      不写自动分类代码，由用户手动让 coding agent 离线打标写库；App 只负责存、展示、右键手改
      （`source='user'` 优先，agent 不得覆盖）。表 `page_category` + `page_usage.url_key`，
      schema v3 迁移与幂等回填；打标契约 `docs/classify.md`。
- [x] **应用分类（v0.4.0）**：schema v4 `app_category`；Chrome 只吃页面分类，其它应用按应用分类，
      两层时间不重叠；`CategoryStatistics` 合成四类，未分类减法兜底（四类之和 == 总时长）。
- [x] 分类展示：网站排行域名标签（占时最久）、四类时长一行、页面 Top 与 Chrome 明细右键改。

### 已完成 — 看板（v0.5.0 / v0.5.1 / v0.6.5）

- [x] **看板页（v0.5.0，ADR-022）**：顶部「看板 / 明细 / 自记」切换，看板为默认页；指标卡 + 分类环、
      24 小时活跃柱、应用/站点排行（按分类着色）、近 7 天趋势；分桶在 core `BoardStatistics`，
      柱之和 == 当日总时长；图表全自绘、零第三方依赖。
- [x] **悬停反馈与地址操作（v0.5.1，ADR-023）**：行与条形有淡底色，指针只在能点处变手型；
      近 7 天柱子可点着切日；标签页地址可复制 / 「打开」（只放行 http/https），右键菜单同步。
- [x] **分类环悬停（v0.6.5，ADR-028）**：`CategoryRingLayout` 抽到 core；悬停扇区外移 3.5pt、
      其余变淡，环心换成该类数据；图例与环双向联动。

### 已完成 — 自记页（v0.6.0 ~ v0.6.6）

- [x] **schema v5 `diary_entry`（v0.6.0，ADR-024）**：`start_at` / `end_at` / `label` / `created_at`，
      与自动采集的应用时长分开存、分开算。
- [x] **24 小时时间轴**：每 3 小时刻度 + 格栅；块高与时长成正比；时间上重叠的块按簇分列并排；
      短于 30 分钟按 30 分钟最小高度，悬停提示注明「短事件按最小高度显示」。
- [x] **开始 / 结束按钮（v0.6.2，ADR-025）**：时间框右边各一个，「开始记录」「记录结束」填入此刻，
      点过后图标变对勾、再点更新；点过「开始记录」后切页自动填入失效，以手工时刻为准。
- [x] **切进自记页开始时间取当前时刻（v0.6.1）**，结束时间顺延一小时；翻到别的日子按当天最后一条续。
- [x] **悬停显示起止时刻（v0.6.4，ADR-027）**：画在块内两端，避免撞刻度与压邻块；滚动锚点改为记录优先。
- [x] **右键操作（v0.6.3，ADR-026）**：更新到当前时间（原地拉长）；修改开始 / 结束时间…
      （独立 sheet，显示原先时段与改后时长，原地 UPDATE 不换 id、不动 created_at）。
- [x] **短块也显示时长（v0.6.6）**：只有一行高的块改成「内容 · 时长」并排，内容过长截断、时长不被挤掉。

### 已完成 — 设置（v0.7.0 / v0.7.1）

- [x] **设置窗口骨架（v0.7.0，ADR-030）**：独立小窗（464×424）+ 顶部齿轮 / 菜单栏「设置…」入口；
      偏好存 `UserDefaults`（不进数据库，未知值回落默认）；`SettingsStore`（core，只依赖 Foundation）
      + `AppSettings`（app 层 ObservableObject，`didSet` 落盘）分层。
- [x] **首个设置项「明细左栏排行」**：上下堆叠（默认）/ 分段切换；面板带示意图；
      无网站数据时不分段；分段形态下不重复画大标题。
- [x] **v0.7.1 两个修复（ADR-031）**：截图进程写盘后 0.5 秒自动退出，不再占住 bundle id 冒充正式实例；
      Chrome 行没有标签页记录时按「当天最早页面记录」说明原因，不再让人误以为数据丢了。
- [x] 顺手修：网站分区四类时长由一行四个改两列网格，窄栏不再折行。

### 已完成 — 导出给 AI / 导回分析（v0.8.0）

- [x] **导出某天数据（0.8.0，ADR-032）**：自描述 JSON（`prompt` + `expected_output` + 数据），
      入口是明细工具条「导出」与菜单栏「导出某天数据…」；面板里能看统计、复制提示词。
      页面按占时保留 400 条、间隙 200 条，省略条数写进 `totals.omitted_pages`。
- [x] **导入分析结果（0.8.0）**：粘贴或选文件 → core 解析校验 → 预览（段数/四类/逐段）→ 确认写库。
      容忍 ```json 围栏、`HH:mm` / `HH:mm:ss` / `24:00` / RFC3339、中文分类；
      时间重叠、超出当天、缺 `day` 一律拒绝。
- [x] **schema v6**：`analysis_run`（批次 + summary + highlights + raw_json）+ `analysis_interval`；
      同一天多次导入保留旧批次。
- [x] **自测 10 项**（导出组装/截断/提示词/解析/拒绝/写库/v5→v6），合计 106。
- [x] 无界面导出钩子 `TIMETRACE_EXPORT_PATH`，真实一天导出 71KB 已验证。

### 已完成 — 相邻段写入时接续（v0.8.1）

- [x] **应用层接续**: `MonitorEngine.startSegment` 插入新行前先判「最近一条已闭合段」——
      同一个应用 + 空隙在 0~10 秒 + Chrome 还要求同一个 URL, 满足就 `reopenSegment` 沿用原 id
      与 started_at, 不产生新行; 单调时钟基线回溯, 空隙计入时长。
- [x] **页面层接续**: `TabMonitor` 记住刚封口的页面段, `openForPending` 同 URL 且空隙合格就
      `reopenPage`; 跨 `page_gap` 或中间有别的页面时清空记忆, 避免时间重复计数。
- [x] **保护与阈值**: 接续段关闭时豁免 `<1s` 噪声删除; `RecordContinuity.maxReuseGap = 10`
      在 core 单一来源, 两个状态机共用; Chrome 任一侧 URL 拿不到就不合并。
- [x] **自测 8 项** (接续、超 10 秒、不同应用、中间有应用、Chrome 无 URL、页面同 URL、
      页面 URL 不同、跨 gap), 合计 114; 0.8.1 已构建安装并重启, 连真实库、心跳正常。

### 已完成 — Finder 不记录（v0.8.2）

- [x] `AppPolicy.ignoredBundleIDs` 加 `com.apple.finder`, `ignoredNames` 补 Finder/访达回退
      (拿不到 bundle id 时也不漏); ADR-005 改为现行策略, 旧库 Finder 行不删不回填。
- [x] 自测 2 项 (策略判定; 切到 Finder 封口、切回原应用在 10 秒内接续), 合计 116。
- [x] 0.8.2 已构建安装并重启, 真实库未改动历史记录。

### 已完成 — 自记草稿不再写当前时刻（v0.8.3）

- [x] `DiaryDraftPlanner.seed` 删掉 `isToday` 分支与 `minutePrecision(now)`, 不再把切页时刻
      写进开始时间; 草稿已有且属于当天的值一律保留, 空值才接上一条 / 09:00。
- [x] `startPinned` / `endPinned` 只留 UI 对勾与手动置位语义; 「开始记录 / 记录结束 /
      更新到当前时间」三个手动入口行为不变。ADR-025 追加修订说明。
- [x] 自测 2 项新增 (未钉住草稿切页保留 / 草稿值优先于接续)、2 条旧用例改写, 合计 118。
- [x] 0.8.3 已构建安装并重启 (pid 11482), 连真实库、心跳同步。

### 已完成 — 自记允许零时长（v0.8.4）

- [x] 全链路把「结束严格晚于开始」放宽为 `start <= end`: `DiaryDraftPlanner.seed` / `.markStart`
      保留相等的结束、不再顺延一小时; `DiaryView.markEnd` / `durationPreview`、
      `DiaryEditorSheet`、`AppModel` 的 add / update / extendToNow 同口径, 文案改为「不能早于」。
- [x] 消除同分钟内点「开始记录」再点「记录结束」残留 +1 小时的 bug; 相等时显示「合计 0 秒」,
      零时长照常落库与按天取回。ADR-025 再修订。
- [x] 自测 3 项新增 (相等结束保留 / 同分钟两按钮保留零时长 / 零时长落库并按天取回), 合计 121。
- [x] 0.8.4 已构建安装并重启 (pid 70172), 连真实库、心跳同步。

### 待办（按优先级）

- [ ] **分析结果在看板/明细里显示**（当天最新批次的分段条 + summary；之后再接多批次切换）
- [ ] **闲置阈值可调**（60/180/300/自定义）：引擎允许运行时改并立即生效，设置页加一节
- [ ] **登录时启动**（`SMAppService.mainApp`，默认关闭）
- [ ] 更多设置项: 数据保留天数、设置「恢复默认」
- [ ] **自记与自动采集的对账视图**（用户口述 vs 系统记录）
- [ ] 自记草稿按日期分开存；「开始记录」后的取消入口；修改记录的撤销 / 变更历史
- [ ] 分析批次清理 / `raw_json` 瘦身；数据维护（删除某天、清空、备份）
- [ ] 看板 30 天视图 / 时间线；图例行点击接「筛明细」
- [ ] 明细「页面 Top」与对账行的排版（默认窗口高度下仍需滚动）；窗口记忆尺寸
- [ ] 周/月汇总与按应用/域名筛选、搜索
- [ ] CSV 导出（表格用；给 AI 的 JSON 导出已做）
- [ ] 关于窗口（图标已就位，缺版本信息页）
- [ ] 心跳间隔自适应，降低崩溃丢失上限
- [ ] 标签页：支持 Safari / Edge（需要各自的扩展与 host）
