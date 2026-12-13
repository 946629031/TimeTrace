# HANDOFF — 收工记录

更新时间: 2026-12-13 15:55 (界面双语 中文/English, v0.9.0)

## 当前阶段

**Phase 1 完成** (前台应用计时, 0.1.x); **Phase 2 完成** (Chrome 标签页 + 网站排行 + 对账, 0.2.0);
**Phase 3 进行中**, 已完成六项:

| 项 | 版本 | 一句话 |
| --- | --- | --- |
| 页面分类 + 应用分类 | 0.3.0 / 0.4.0 | URL 级打标、四类汇总、右键手改, 运行时不联网 |
| 看板页 | 0.5.0 | 三页顶部切换, 指标卡 + 分类环 + 24 小时柱 + 排行 + 7 天趋势, 全自绘 |
| 悬停与地址操作 | 0.5.1 | 行/柱淡底色反馈; 标签页地址复制/打开只放行 http(s) |
| 自记页 | 0.6.0 ~ 0.6.6 | 独立 `diary_entry` 表、24 小时时间轴、开始/结束按钮、右键改时间、悬停时刻 |
| 设置面板 | 0.7.0 / 0.7.1 | 独立小窗 + 偏好存 `UserDefaults`; 首个设置项是明细左栏排行形态 |
| 导出给 AI / 导回分析 | 0.8.0 | 自描述 JSON（含提示词）→ agent 分析 → 校验预览后写入 `analysis_run` |
| 相邻段接续 | 0.8.1 | 写入时合并相邻同应用同 URL 段, 空隙 ≤10 秒计入时长, 历史不改 |
| Finder 不记录 | 0.8.2 | 访达/桌面不再产生 `app_usage` 行, ADR-005 已反转; 旧数据保留 |
| 自记草稿默认时刻 | 0.8.3 | 切页不再写入当前时刻, 草稿已有值一律保留; 手动按钮不变 |
| 自记允许零时长 | 0.8.4 | 开始/结束可完全相等, 全链路校验 `start <= end`; 消除同分钟点两按钮残留的 +1 小时 |
| 界面双语 | 0.9.0 | 设置加「语言」(中文/English), 全部 UI 文案走 core 的 L10n 目录表, 加新语言零改调用点 (ADR-034) |
| 开源 README | Unreleased | 英文 README.md(首页默认) + 中文 README_CN.md 双语互链, 开发文档在 `docs/DEVELOPMENT.md`, 补 MIT LICENSE, 截图用演示数据 |

下一个建议: **把分析结果显示出来**（看板/明细各接一处）→ 闲置阈值可调 → CSV 导出。
开源已落地: 仓库 `https://github.com/946629031/TimeTrace`(public), 两份 README 已填真实地址,
Release v0.8.4 已发布(应用 zip + 扩展 zip, 含 xattr 放行说明与自包含 host 注册命令)。
尚未做: Apple 签名公证(下载仍需 xattr)、扩展私钥仍在公开仓库 `chrome-extension/keys/`(风险低, 可考虑清理)。

## 最近七轮 (0.8.0 ~ 0.9.0)

- **0.9.0 界面双语**: 用户要求设置里加语言选项 (先英语), 且设计上预留西语/日语等扩展。
  自建 L10n 目录表 (`TimeTraceCore/L10n.swift` + `L10nTableZh/En.swift`, 无 Xcode 用不了
  String Catalog): `L("key", args...)` 取词, 回落链 当前语言→中文→key; `AppLanguage`
  枚举 (zh/en, rawValue 兼作持久化契约与系统语言匹配) + `SettingsStore.appLanguage` +
  `AppSettings.@Published language` (didSet 拨 `L10n.language`)。切换即时生效: SwiftUI 树
  靠 MainView/SettingsView 观察同一 settings 对象; 菜单栏 item 全留引用由 2 秒 refresh()
  改标题; 窗口标题走 AppDelegate 的 Combine sink。日期 formatter 的 zh_CN 写死改
  `L10n.dateLocale`。日志保持中文; 导出给 AI 的提示词是 ADR-032 契约不翻译。
  自测 121 → 128 (runLocalizationTests: 表注册/key 一致性/取词/回落/偏好读写)。
  验收: 截图进程用 `defaults write com.timetrace.TimeTrace appLanguage en` 切语言,
  中英两版 board/detail/diary/settings/export 均核过, 无残留中文与裸 key;
  未验证: 真人点设置里语言选择器的即时刷新 (自动化环境点不了, 机制上靠
  objectWillChange 全树重算, 见 REPORT「未验证」节)。

- **0.8.4 自记允许零时长**: 用户要求开始/结束可完全相等, 只保证 `start <= end`.
  根因: 点「开始记录」预填 +1 小时, 同分钟内点「记录结束」被严格 `now > start` 判错,
  结束停在 +1 小时. 全链路 `>` 放宽为 `>=` (core 的 seed/markStart、DiaryView.markEnd、
  DiaryEditorSheet、AppModel 的 add/update/extendToNow), 文案改为「不能早于」;
  相等时显示「合计 0 秒」, 零时长照常落库与取回. 自测 118 → 121; ADR-025 再修订.
- **0.8.3 自记草稿不再写当前时刻**: 用户要求去掉「切到自记 tab 时记录当前时间」机制。: 用户要求去掉「切到自记 tab 时记录当前时间」机制。
  `DiaryDraftPlanner.seed` 删掉 `isToday` 分支, 不再调用 `minutePrecision(now)`;
  开始时间的优先级收敛成「草稿里已有且属于当天的值一律保留, 空值才接上一条 / 09:00」。
  `startPinned` / `endPinned` 只剩 UI 对勾与手动置位语义, 两个手动按钮照旧。
  自测 116 → 118; ADR-025 追加修订说明。
- **0.8.2 Finder 不记录**: 按用户要求把 Finder 加进 `AppPolicy.ignoredBundleIDs`,
  `ignoredNames` 同时补 Finder/访达 (拿不到 bundle id 时不漏)。ADR-005 从「记录 Finder」
  改为「不记录」, 旧库里的 Finder 行不删不回填, 策略只对以后生效。短暂回桌面由 ADR-033
  的写入时接续吸收。自测 114 → 116。
- **0.8.1 写入时接续**: 明细里相邻两条「同一个应用 (Chrome 还是同一个 URL)」的重复,
  来自短暂切到不记录的应用又切回来; 现在 `MonitorEngine.startSegment` 与
  `TabMonitor.openForPending` 在写入前判定, 满足条件就重开上一条而不新增行。
  阈值 `RecordContinuity.maxReuseGap = 10` 秒, 空隙计入时长; 拿不到 URL 不接续,
  跨过 `page_gap` 不接续 (ADR-033)。历史行一条不改, 也没有回填入口。自测 106 → 114。
- **0.8.0 导出/导入**: 导出自描述 JSON（`prompt` + `expected_output` + 数据），
  入口是明细工具条「导出 / 导入」与菜单栏两项；导入在 core `AnalysisImportParser` 里
  剥围栏、认四种时间写法与中文分类、拒绝重叠/越界，界面先预览再写库（ADR-032）。
  schema v6 新增 `analysis_run`（批次 + raw_json）与 `analysis_interval`；**暂不显示**，
  也不参与任何统计。页面上限 400、间隙 200，超出在 `totals.omitted_pages` 报数。
  无界面导出钩子 `TIMETRACE_EXPORT_PATH` 供自动化验收。
- **0.7.0 设置面板**: 独立小窗 (`SettingsWindowController` + `Views/SettingsView.swift`, 464×424),
  入口是顶部齿轮与菜单栏「设置…」; 偏好存 `UserDefaults` (`TimeTraceCore/SettingsStore.swift`,
  未知值回落默认), 走 `AppSettings` 这个 `ObservableObject` 包装, 改完主窗口立刻重排.
  首个设置项: 明细左栏排行 = `stacked`(默认, 与旧版一致) / `tabs`(顶部「应用 / 网站」分段).
  无网站数据时不显示死页签; 分段形态不再重复画「按应用」「网站排行」大标题.
- 顺手修: 网站分区的「按分类拆分」由一行四个改成两列网格 (左栏 320pt 宽, 一行四个会折行).
- 验收后门: `TIMETRACE_RANKING_LAYOUT=tabs|stacked` 覆盖本次进程且不落盘;
  `TIMETRACE_SNAPSHOT_WINDOW=settings` 让快照抓设置窗.
- **0.7.1 两个修复**: ① 带 `TIMETRACE_SNAPSHOT_PATH` 的进程**写盘后 0.5 秒自动退出**
  (此前它长期驻留, 连临时库+锁日期, 被 `open -a` 接到, 看起来像数据丢了, 见 ADR-031);
  ② Chrome 行没有标签页记录时, 若该段早于当天最早的页面记录, 明说「那时扩展还没上报」.
- 0.6.6: 只有一行高的自记块也显示时长(「内容 · 时长」并排, 内容可截断), 撑高的块在悬停提示里说明.

## 已完成里程碑 (压缩)

- **Phase 1 (0.1.x)**: 前台应用计时 (启动采样 + 激活/退出封口 + 同应用去重 + <1s 过滤);
  闲置 180s (CGEventSource, 无权限) / 睡眠 / 锁屏 / 暂停; 心跳 15s 崩溃恢复;
  SQLite 三表 (app_usage / monitor_session / meta) + WAL; 今日/历史统计; 菜单栏常驻;
  单实例守卫; 装到 `/Applications/时迹.app` (中文目录名, 启动台/聚焦可搜); 自绘 app 图标 (0.4.1).
- **Phase 2 (0.2.0)**: MV3 扩展 + `TimeTraceNativeHost` + 本机 Unix socket (不监听端口);
  `TabMonitor` 状态机复用 `MonitorEngine.isRecordingChrome`; schema v2 (`page_usage` / `page_gap`);
  网站排行 + Chrome 行展开 + 对账 `Chrome = 页面 + 间隙 + 未归类`; 明细改为最新在上.
  真实 Chrome 手测已跑通 (12-12 23:25 用户加载扩展, 见 REPORT P2-5.1).
- **分类 (0.3.0 / 0.4.0)**: schema v3 (`page_category` + `page_usage.url_key`, 启动幂等回填) 与
  schema v4 (`app_category`); 四类 study/work/entertainment/unknown; Chrome 按页面、其它应用按应用;
  `CategoryStatistics` 四类之和 == 总时长 (未分类减法兜底); 右键手改 `source=user` 优先.
- **看板 (0.5.0)**: `MainView.MainTab` 三页 (`board` 默认 / `detail` / `diary`); 分桶在 core
  `BoardStatistics` (`hourlyBuckets` 配平, 柱之和 == 当日总时长); 配色抽 `CategoryPalette`.
- **悬停与地址 (0.5.1)**: `Views/HoverSupport.swift` 的 `hoverHighlight()`; `URLActions` 复制/打开.
- **自记 (0.6.0 ~ 0.6.6)**: schema v5 `diary_entry`; `DiaryStatistics.layout()` 按渲染后区间判重叠分列,
  短事件 30 分钟最小高度; `DiaryDraft` / `DiaryDraftPlanner` (切页默认时刻 vs 「开始记录」钉住);
  `DiaryEditorSheet` 原地 UPDATE (不换 id、不动 created_at); 悬停块内两端显示起止时刻.
- **分类环悬停 (0.6.5)**: `CategoryRingLayout` 抽到 core, 每段一个 `DonutArc`, `radiusOffset` 进
  `animatableData`; 环心换该类数据, 图例双向联动.
- **导出给 AI / 导回分析 (0.8.0)**: `AnalysisExportBuilder` 组装自描述包（prompt 由
  `AnalysisPrompt.text(day:)` 生成）; `AnalysisImportParser` 解析并给 `AnalysisImportPreview`;
  `Database.insertAnalysisRun` 事务写批次 + 时间段; `ExportSheet` / `ImportSheet` 两个弹窗.

## 本轮修掉的问题

- **弹窗被内容撑大 (0.8.0)**: 导出/导入弹窗里用了 `maxHeight: .infinity` 与外层 `ScrollView`,
  结果 sheet 会按「理想尺寸」长到约 1080×944, 而不是设定的 640×580 / 660×600.
  改为固定高度（提示词框 300、预览列表 340）+ 去掉外层滚动, sheet 才稳定在设定尺寸.
- **截图进程被 sheet 卡住不退出 (0.8.0)**: 弹窗是模态 sheet, `NSApp.terminate` 可能等 sheet 结束,
  截图进程写完盘却不退出. 补一个 2.5 秒后 `exit(0)` 的兜底（一次性进程, 用临时库）.
- **占位文案里的反引号被当 Markdown (0.8.0)**: `Text("...```json...")` 被 SwiftUI 解析成代码样式,
  占位提示显示成怪符号; 改写文案, 不再用反引号.
- **截图实例冒充正式应用 (0.7.1)**: 验收截图进程漏杀, 占了 bundle id, 用户 `open -a 时迹` 被接到
  那个「连临时库 + 日期锁在 12 日」的窗口上, 以为历史数据丢了. 三条证据: `lsof -p` 开着 `/tmp` 的库、
  `meta.heartbeat_at` 不更新、日志末行「监控已停止」. 修法是截图进程用完即退 (ADR-031), 不是收紧守卫.
- **空态文案含糊 (0.7.1)**: 「该时段没有标签页数据」不区分「本来就没有」与「数据丢了」, 改为按
  当天最早的页面记录判断并说明原因.
- **窄栏折行 (0.7.0)**: 网站分区四类时长一行四个, 320pt 宽会折行, 改两列网格.
- **自记短块无时长 (0.6.6)**: 35 分钟块高度 > 30 不成立, 第二行画不出来, 改成单行「内容 · 时长」.
- **分类环悬停闪断 (0.6.5)**: 1.2 度缝内 `category(at:)` 返回 nil, 改归给角距离最近的段.
- **自记 hover 时刻撞刻度 (0.6.4)**: 画在块外左侧会压刻度区、并排放会压邻块, 改画在块内两端.

## 未完成 / 已知问题

- 应用当前从 `/Applications/时迹.app` 以 **0.8.4** 运行 (pid 70172), 真实库 `user_version=6`
  (已建出 `analysis_run` / `analysis_interval`, 页面记录未受影响).
- **历史里的相邻重复没有回填**: 0.8.1 只影响新写入的段, 旧库那 21 处同应用相邻仍是两行;
  要清理得另做一次有明确取舍的迁移 (空隙算不算、对账怎么改), 不要顺手改。
- **导入的分析结果只存不显示**: 两张新表有数据, 看板/明细都还没读它; 也没有「选哪一批」的入口,
  同一天重复导入只会并列堆着.
- **导出会截断**: 页面保留占时最久的 400 条、间隙 200 条, 省略条数只写在 `totals` 里;
  被省略的短页面进不了分析.
- `analysis_run.raw_json` 随导入次数线性增长, 目前没有清理入口 (与「数据维护」一起排).
- **闲置阈值仍固定 180 秒** (仅测试可用 `TIMETRACE_IDLE_SECONDS` 覆盖); 登录时启动、保留天数
  都还没做. 设置面板目前只有一节. Finder 已按用户要求直接不记录, 不再做成设置项.
- 设置面板没有「恢复默认」按钮; 想复位只能 `defaults delete com.timetrace.TimeTrace detailRankingLayout`.
- 自记与自动采集**没有对账视图** (用户口述 vs 系统记录); 草稿只有一份、不按日期分开存;
  点过「开始记录」后没有取消入口; 改自记没有撤销/变更历史.
- 自记短于 30 分钟一律按 30 分钟画, 6 分钟与 35 分钟块高度近似 (都 23~27pt), 只能看数字区分.
- 看板上的图例行点击无行为 (可接「筛明细」); 看板只有 7 天窗口, 没有 30 天视图/时间线.
- 明细左栏在默认窗口高度下仍需滚动才能看完「页面 Top」与对账行; 窗口不记忆尺寸.
- 真人静置 180 秒未实等 (注入 tick 验证同一状态机路径); 扩展 service worker 回收后的补发未在真机观察;
  Chrome 多窗口 / beta / canary 未实机验证.
- 聚焦可能同时命中 `/Applications` 与项目内两份 `TimeTrace.app`; 启动台只有一个, 点哪个都落到同一实例.

## 最近测试结果

```
./test.sh   → 总计：106 个用例，通过 106，失败 0
./build.sh  → ==> 构建产物：.../TimeTrace.app（ad-hoc codesign 完成）
              ==> 安装到 /Applications/时迹.app
```

## 本轮运行时证据 (全部临时库, 不污染真实数据)

| 验证 | 结果 |
| --- | --- |
| 设置面板截图 | 464×424, 一节 + 示意图 + 页脚, 无裁断; `docs/images/ui-settings.png` |
| 分段形态截图 | 分类色条下是「应用 / 网站」分段控件, 无重复大标题; `docs/images/ui-detail-tabs.png` |
| 偏好持久化 | `defaults write … detailRankingLayout tabs` 后, 不设覆盖参数启动, 明细左栏读到分段形态 |
| 两套 defaults 隔离 | 自测 5 项 (默认值 / 重启读回 / 脏值回落 / rawValue 契约 / 域隔离) |
| 空态文案 | 12 日 22:59 那条 94s 的 Chrome 行, 面板写明「在当天最早的标签页记录 (23:25) 之前」 |
| 截图进程自动退出 | 写盘后 0.5 秒进程结束, 不再占住 bundle id |
| 正式实例心跳 | `meta.heartbeat_at` 与当前时间同步跳动, `page_usage` 持续新增 (04:08:06 仍在写) |
| 无界面导出真实一天 | `/tmp/day-export.json` 71KB: 285 段应用 / 51 条页面 / 12 段间隙 / 2 条自记, `day=2026-12-13`, 本地时刻与 `UTC+08:00` 正确 |
| 导出弹窗截图 | `docs/images/ui-export.png`: 统计行 + 提示词框 + 保存按钮, 无空白, 尺寸稳定 640×580 |
| 导入弹窗截图 | `docs/images/ui-import.png`(输入态) / `ui-import-preview.png`(预览态, 4 段 + 四类分布) |
| 真实库迁移 v6 | 重启后 `user_version=6`, 两张新表建出, `page_usage` 74 条完好 |
| 0.8.1 全量自测 | 114/114 通过 (新增接续 / 超 10 秒断开 / 不同应用 / URL 不同 / 跨 page_gap) |
| 0.8.2 全量自测 | 116/116 通过 (新增 Finder 策略判定 / 切到 Finder 封口再切回接续) |
| 0.8.3 全量自测 | 118/118 通过 (新增「未钉住草稿切页保留」/「草稿值优先于接续」, 改写 2 条此刻相关旧用例) |
| 0.8.4 全量自测 | 121/121 通过 (新增「相等结束保留」/「同分钟点两按钮保留零时长」/「零时长落库并按天取回」) |
| 0.8.4 重启 | 版本 0.8.4, pid 70172 连真实库, 心跳从 06:57:39 推进到 06:58:00; 按上一版教训先确认旧 pid 彻底消失再 `open -a`, 本次一次成功 |
| 0.8.1 重启验证 | SIGTERM 正常退出后未封口段为 0, 新实例 pid 74003 连真实库、心跳同步、版本 0.8.1 |

## 最近 commit

```
e758189 feat(diary): 自记开始与结束允许相等, 消除残留的1小时间隔 v0.8.4
a4b1604 fix(diary): 切页不再写入当前时刻 v0.8.3
9cba54b fix(core): 访达改为不记录 v0.8.2
976b327 feat(core): 相邻同应用同 URL 段写入时接续 v0.8.1
7748532 feat(app): 导出某天给 AI 分析, 导入结果写库 v0.8.0
0cb06ff docs: 交接与进度文档全量对齐到 v0.7.1
bd803b3 docs(memory): 记录 v0.7.1 残留截图实例冒充正式应用的事故
f906bce docs: v0.7.1 空态文案与截图进程自动退出
445b2c0 fix(app): 空态说清原因, 截图进程写盘后自动退出 v0.7.1
8e89967 docs: v0.7.0 设置面板、ADR-030 与两张截图
db00efd feat(app): 设置面板与明细左栏排行形态 v0.7.0
7da6d1a docs(memory): 记录 v0.6.6 短块时长的定位与取舍
ca15676 fix(diary): 短块也显示时长, 撑高的块在提示里说明 v0.6.6
dd28c52 feat(board): 分类环支持悬停, 扇区外移 + 环心换成该类数据 v0.6.5
f45d7bc feat(diary): 悬停显示起止时刻, 滚动位置改为记录优先 v0.6.4
c03da9f feat(diary): 右键支持更新到当前时间与修改起止时间 v0.6.3
b338a58 feat(diary): 开始记录 / 记录结束 按钮, 手工时刻优先于切页默认值 v0.6.2
```

## 未提交变更

无。工作区干净 (`git status` 为空)。

## 下一步具体操作

1. **把分析结果显示出来**: 看板加一张「AI 分析」卡片（当天最新批次的分段条 + summary），
   明细里点某段看 label/confidence/note；同一天多批次先默认取最新，之后再加切换。
   数据都在 `analysis_run` / `analysis_interval`, 直接 `database.analysisRuns(day:)` + `analysisIntervals(runID:)`。
2. **闲置阈值可调**: 引擎允许运行时改 `idleThreshold` 并立即生效, 设置页加一节 (ADR-030 的套路).
3. 登录时启动 (`SMAppService.mainApp`) → 数据保留天数.
4. 分析批次清理/raw_json 瘦身（与「数据维护」一起做）; CSV 导出。
5. 明细「页面 Top」与对账行的排版; 窗口记忆尺寸.

## 接手提示

- 只改 `Sources/TimeTraceCore` 必须同步跑 `./test.sh`.
- 标签页相关改动先读 `docs/design.md` §3.4 与 §4.6 (状态机与时间边界), 再读 DECISIONS ADR-012~017.
- 新增测试钩子沿用 `TIMETRACE_TEST_*` 前缀并登记到 README 表格.
- 新增设置项: 枚举 + 读写放 `TimeTraceCore/SettingsStore.swift`, app 层在 `AppSettings` 补属性,
  界面往 `SettingsView` 同一个 `VStack` 追加; 别把偏好塞进数据库或 `AppModel` (ADR-030).
- 验收设置相关改动不需要真人点鼠标: `TIMETRACE_RANKING_LAYOUT` 覆盖形态,
  `TIMETRACE_SNAPSHOT_WINDOW=settings` 截设置窗; 截数据弹窗用 `export` / `import`,
  无界面导出真实数据用 `TIMETRACE_EXPORT_PATH`.
- 改导出格式（字段名、时间写法、分类取值）必须同时改 `AnalysisPrompt.text`、解析器与
  `AnalysisExportPayload.formatVersion`, 否则旧文件会被按新规则读 (ADR-032).
- 别把导入结果混进 `UsageStatistics` / `CategoryStatistics`: 它是对已有数据的解释, 混进统计会重复计时.
- 清理截图实例别只看进程名: 中文目录名 `时迹.app` 与项目内 `TimeTrace.app` 只差几个字符,
  用 `lsof -p <pid>` 确认它开的是哪个库 (ADR-031).
- 本会话环境的 `swift build` 若报 `sandbox-exec: Operation not permitted`, 加 `--disable-sandbox`;
  不要为此改 `build.sh`/`test.sh`.
- 不要引入第三方包, 不要用 xcodebuild, 不要申请辅助功能/录屏权限, 不要监听端口.
