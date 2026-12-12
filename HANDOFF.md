# HANDOFF — 收工记录

更新时间: 2026-12-13 03:55 (设置面板与左栏排行形态 v0.7.0)

## 当前阶段

**Phase 2 (Chrome 标签页记录) 已真实跑通**; **Phase 3 第一项「页面分类」已实现并验收 (v0.3.0)**;
**v0.3.1 解决「App 在应用列表里找不到」**; **v0.4.0 让明细每一行都能右键分类, 并给出全天四类汇总**;
**v0.4.1 补上 app 图标**; **v0.5.0 加看板页** (顶部左上角「看板 / 明细」切换, 看板为默认页);
**v0.5.1 补悬停反馈, 并让 Chrome 标签页地址可复制/可打开**;
**v0.6.x 加「自记」页** (自记时间段/时间轴/修改弹窗/悬停时刻/分类环悬停/短块时长);
**v0.7.0 立起设置面板**, 首个设置项是明细左栏「上下堆叠 / 分段切换」(ADR-030)。
下一个建议: 设置项补齐(闲置阈值可调 + 登录时启动) → 看板加 30 天视图/时间线 → CSV 导出。

## 最近两轮 (0.6.6 / 0.7.0)

- **0.7.0 设置面板**: 独立小窗 (`SettingsWindowController` + `Views/SettingsView.swift`), 入口是顶部齿轮
  与菜单栏「设置…」; 偏好存 `UserDefaults` (`TimeTraceCore/SettingsStore.swift`, 未知值回落默认),
  走 `AppSettings` 这个 `ObservableObject` 包装, 改完主窗口立刻重排.
  首个设置项: 明细左栏排行 = `stacked`(默认, 与旧版一致) / `tabs`(顶部「应用 / 网站」分段).
  无网站数据时不显示死页签; 分段形态不再重复画「按应用」「网站排行」大标题.
  设置面板里带示意图, 面板高度 464×424.
- 顺手修: 网站分区的「按分类拆分」由一行四个改成两列网格 (左栏 320pt 宽, 一行四个会折行).
- 验收后门: `TIMETRACE_RANKING_LAYOUT=tabs|stacked` 覆盖本次进程且不落盘;
  `TIMETRACE_SNAPSHOT_WINDOW=settings` 让快照抓设置窗.
- 0.6.6: 只有一行高的自记块也显示时长(「内容 · 时长」并排, 内容可截断), 撑高的块在悬停提示里说明.

## 本次完成

- 协议层: MV3 扩展 (`chrome-extension/`, TS + 纯 tsc) + `TimeTraceNativeHost` (Chrome 拉起的 stdio 子进程)。
- 通信: 本机 Unix domain socket (`timetrace-tabs.sock`, 0600, 无端口监听), host 侧断线重连。
- 主 App: `TabEventServer` + `TabMonitor` 状态机, 累加条件复用 `MonitorEngine.isRecordingChrome`。
- 数据库: schema v2 (`page_usage` + `page_gap` + 索引), `PRAGMA user_version` 1→2 迁移, 老数据保留。
- 界面: 今日「网站排行」(域名/时长/占比 + 标题 Top 5)、Chrome 行展开看标签页、对账行。
- 界面 (本轮追加): 明细记录改为**最新在最上面** (`UsageStatistics.summary` 按 startedAt 倒序,
  id 倒序兜底); 明细里 Chrome 行应用列显示 `Google Chrome — 该时段占用最久的标签页标题`
  (`AppModel.displayName(for:)`, 优先按 `app_usage_id` 精确关联, 缺失时退回时间重叠; 无标题退域名,
  无页面退 `Google Chrome`)。
- 脚本: `install-host.sh` (幂等, 从 `manifest.key` 反推扩展 ID 做一致性校验)、`scripts/fake-native-client.mjs`。
- 自测: 24 → **53** 全绿 (新增明细倒序 1 项, 页面分类 6 项)。
- 文档: README / AGENTS / TASKS / ROADMAP / DECISIONS (ADR-012~017) / CHANGELOG (0.2.0) /
  docs/design.md (Phase 2 架构与时序) / REPORT (Phase 2 章节) / chrome-extension/README.md。
- 截图: `ui-today.png` / `ui-sites.png` 均已按新顺序与「Chrome — 标题」重拍。
- 页面分类 (v0.3.0, ADR-018): 分类挂**归一后的 URL**; schema v3 (`page_category` +
  `page_usage.url_key`, 启动幂等回填); 四类 study/work/entertainment/unknown;
  网站排行域名标签 + 四类时长一行 + 页面 Top/Chrome 明细右键手改 (`source=user` 优先);
  打标契约 `docs/classify.md`; **App 不联网、不做自动分类**.
- 真实库迁移已验证: v2 → v3, 18 条页面记录 `url_key` 全回填, 5 条被归一.
- 分发入口 (v0.3.1, ADR-019): `build.sh` 组装完自动调 `install-app.sh` 同步到
  `/Applications/时迹.app` (同级临时目录 + `mv` 换位, 再 `lsregister -f` 刷新, 并 `lsregister -u` 注销
  项目内副本), 启动台/聚焦能搜到「时迹」; `INSTALL_APP=0 ./build.sh` 只构建.
- 单实例守卫 (`main.swift`): 同 bundle id 已有实例 → 激活它并退出; 带 `TIMETRACE_TEST_MODE` /
  `DB_PATH` / `SOCKET_PATH` / `SNAPSHOT_PATH` 的自动化运行放行.
- 安装副本目录名用中文 `时迹.app` (内部可执行文件仍 `TimeTrace`): 只加 `zh_CN.lproj/InfoPlist.strings`
  时 `mdls kMDItemDisplayName` 仍为 `TimeTrace`, 聚焦搜「时迹」搜不到; 改名后立刻命中.
  `install-app.sh` 会顺手删掉 0.3.0 时代装的 ASCII 副本, 避免启动台出现两个图标.
- `install-host.sh` 的 host 路径优先取 `/Applications` 副本, 避免重建时 `rm -rf` 造成的 host 空档.
- `FileLogger` 改 `open(O_APPEND)` 追加写; 新增自测「多实例交替写行不互相覆盖」(第 54 项).
- 分类 v0.4.0 (ADR-020): schema v4 新增 `app_category`; 应用分类只覆盖非 Chrome 时间,
  Chrome 仍按页面 URL 拆 (同浏览器里学习/娱乐混在一起); 明细行右键按行类型分派到页面或应用;
  「按应用」也能右键 (Chrome 行菜单禁用并说明原因); 明细行在应用名后显示分类标签.
- 全天分类 `CategoryStatistics`: 页面分类 + 应用分类合成四类, 未分类用减法兜底,
  四类之和恒等于总时长; 页面分类超出 Chrome 时长时按比例压回, 不重复计时.
- 自测 54 → **59**: 应用分类写库/待打标清单/全天合成/Chrome 不吃应用标签/页面分类压回/v3→v4 迁移.
- 截图 `docs/images/ui-today.png` 用真实库副本 + 4 条应用分类重拍 (展示堆叠条与行内标签).
- 图标 v0.4.1 (ADR-021): `scripts/make-app-icon.swift` 用 CoreGraphics 矢量画 (superellipse 底 +
  未闭合进度环 + 时钟指针 + 缺口处渐隐小点), `scripts/make-icon.sh` 出 16～1024 十个尺寸打成
  `Resources/AppIcon.icns` (~900KB, 已提交). 小尺寸降级: ≤32px 线宽 ×2.4 且去掉时针/小点,
  ≤64px 去掉时针. `build.sh` 装配时复制 icns + 写 `CFBundleIconFile` (不用 `CFBundleIconName`),
  icns 缺失自动重画; 装完 `lsregister -f`, 必要时 `killall iconservicesagent` 刷缓存.
- 看板 v0.5.0 (ADR-022): 顶部左上角 `Picker(.segmented)` 切「看板 / 明细」, 看板默认;
  看板四块 (指标卡 + 分类环 / 24 小时活跃柱 / 应用·站点排行 / 近 7 天趋势); 明细页原左右栏保留.
- 分桶在 core `BoardStatistics`: `hourlyBuckets` 切已裁剪片段并按同口径配平 (余数补给小数最大桶),
  保证「24 根柱子之和 == 当日总时长」; `dailyBuckets` 直接对每天调 `UsageStatistics.summary`.
- 图表全自绘 (`Shape` / `Canvas` / `GeometryReader`), 不引 Swift Charts, 不加任何第三方包.
- 分类配色抽 `CategoryPalette`, 明细 / 网站排行 / 看板共用; 前两者改成转调它.
- 自测 59 → **63** (小时分桶 3 项: 跨小时按比例 / 跨日裁剪 / 进行中收口; 7 天趋势 1 项).
- 截图: `docs/images/ui-board.png` (看板, 980×640 默认窗口) + `docs/images/ui-detail.png` (带标签的明细页).
- 悬停与地址 v0.5.1 (ADR-023): `Views/HoverSupport.swift` 的 `hoverHighlight()` 加 padding 画底色
  再减回去, 布局不动; 指针只在能点的地方变手型, 带 `depth` 计数与 `onDisappear` 兜底.
  左栏三类行 / 看板条形如实反馈; 近 7 天柱子改成按钮, 点一下切到那天.
  地址操作 `URLActions` (`Views/URLButtons.swift`): 复制写 NSPasteboard 并对勾 1.2s,
  打开走 `NSWorkspace` 且只放行 http/https; 右键菜单同步这两项; 面板背景改成铺满整列.
- 验证: `NSWorkspace.icon(forFile:)` 取到的 reps 含 16～1024 全套, 渲染出来的就是自绘时钟图标;
  `plist CFBundleIconFile = AppIcon`, 安装副本 `Resources/AppIcon.icns` 906636 字节.

## 本轮修掉的问题

- `install-host.sh` 第 71 行 `$EXTENSION_ID，` 里的全角逗号被 bash 并入变量名, `set -u` 下报
  `unbound variable` 并退出码 1。改成 `${EXTENSION_ID}`; 全脚本同类写法一并加花括号。
- `install-host.sh` 缺可执行位 (100644), `./install-host.sh` 直接 permission denied。已 chmod +x。
- 新增测试钩子 `TIMETRACE_TEST_ACTIVE_AT` / `TIMETRACE_TEST_IDLE_AT` / `TIMETRACE_TEST_FREEZE_IDLE`
  (原实现无法在自动化环境构造"活动→闲置"转换)。
- `install-app.sh` 里 `$RUNNING_PID，` 同样的全角逗号吞变量问题 (第二次运行时才触发), 改 `${RUNNING_PID}`。
- 日志偶发半行乱码: 守卫退出进程与原实例各自持 FileHandle 按偏移写同一文件; 已改 O_APPEND. 

## 未完成 / 已知问题

- **真实 Chrome 手测已完成** (23:25 用户加载扩展): 真实库 10 段页面 (`15:25:13Z`~`15:34:34Z`),
  youtube 132s / chatgpt 22s, 5 段 `unsupported-url` 间隙 67s, Chrome 303s =
  154 + 67 + 82(未归类, 全在扩展上线前的 `15:01`~`15:08`)。明细见 REPORT P2-5.1。
- 真人静置 3 分钟(默认 180s)未实等; 已用注入 tick 验证同一状态机路径。
- 扩展 service worker 回收后的补发未在真实 Chrome 中观察。
- Chrome 多窗口 / beta / canary 未实机验证。
- 聚焦搜索可能同时命中 `/Applications` 与项目内两份 `TimeTrace.app`; 启动台里只有一个, 点哪个都落到同一实例。
- 应用当前从 `/Applications/时迹.app` 以 **0.7.0** 运行, 数据仍写同一个库 (`user_version=5`)。
- 设置面板目前只有一节(左栏排行); 闲置阈值仍固定 180 秒, 登录时启动、保留天数都还没做。
- 设置面板没有「恢复默认」按钮; 想复位只能 `defaults delete com.timetrace.TimeTrace detailRankingLayout`。
- 尚无"登录时自动启动": 未开机的时段没有记录, 建议随偏好设置窗口一起做 (LaunchAgent / SMAppService)。

## 最近测试结果

```
./test.sh   → 总计：96 个用例，通过 96，失败 0
./build.sh  → ==> 构建产物：.../TimeTrace.app（ad-hoc codesign 完成）
              ==> 安装到 /Applications/时迹.app
```

本轮运行时证据 (全部是临时库, 不污染真实数据):

| 验证 | 结果 |
| --- | --- |
| 假客户端端到端 (`/tmp/tt-p3.sqlite3`) | gap 3s + 页面 3/2/2s, Chrome 13s → `13 = 7 + 3 + 3(未归类)` |
| origin 校验 | 错误 origin → host 退出码 3 |
| 闲置封口 (`/tmp/tt-p6.sqlite3`) | 页面与 Chrome 边界同为 `46.583→50.583` (4s); 闲置期间再来事件 → 0 新增行 |
| 老库迁移 (`/tmp/tt-legacy.sqlite3`) | v1→v2, `LegacyApp` 600s 旧行完好, 新表已建 |
| `install-host.sh` | 连跑两次清单完全一致 (幂等) |
| 真实 Chrome 手测 (真实库) | 10 段页面 + 5 段间隙, `303 = 154 + 67 + 82`; 未归类全部来自扩展上线前 |
| 重启后 host 重连 | host 进程未退出, 重连到新实例的同一 socket (lsof 可见已连接 fd) |
| 安装副本可被系统识别 | `/Applications/时迹.app` codesign=adhoc, `lsappinfo` 报 `LSBundlePath=/Applications/时迹.app`, 版本 0.3.1 |
| 单实例守卫 | 运行中直启安装副本 → 打印 `[SINGLE] 已有实例在运行（pid=93631）…退出`, 进程数仍为 1, 日志行完整无乱码 |
| 聚焦可见性 | `mdfind -onlyin /Applications 时迹` → `/Applications/时迹.app`; `mdls kMDItemDisplayName` = 时迹 |
| app 图标 | `CFBundleIconFile=AppIcon`; `Resources/AppIcon.icns` 906KB; `NSWorkspace.icon(forFile:)` 返回 16～1024 全套 rep, 渲染图即自绘时钟 |
| 看板截图 | 默认 980×640 窗口, 内容完整无滚动条; 应用/站点排行与明细页数字一致 (WorkBuddy 19m28s、Chrome 15m56s、notebook 4m27s) |
| 看板对账 | 12-12 看板 57m44s == 明细 totalSeconds; 与 SQL `sum(duration_seconds)=69m18s` 差 694s, 正是 WorkBuddy 23:55 那段跨到 12-13 的部分 (已按日裁剪, 非 bug) |
| 明细页未受影响 | 临时把默认页改成 `.detail` 截图确认: 左栏排行、右栏表格、行内分类标签都在, 之后再改回 `.board` |
| 标签页地址按钮 | 临时选中一条带页面的 Chrome 段截图: 面板铺满整列, 地址后是复制图标(带描边)与「打开」胶囊, 无重叠/越界 |
| 悬停反馈 | 行底色走 `Color.secondary.opacity(0.075)`(看板条形 0.06); 悬停视觉无法在离屏快照里体现, 以代码路径 + 用户实机为准 |

## 最近 commit

```
(v0.7.0 待提交: 设置面板 + 左栏排行形态)
a9f4bf9 docs: v0.5.0 看板页、ADR-022 与截图
e1e80e5 feat(ui): 看板页与顶部看板/明细切换
43696b9 feat(core): 看板分桶（按小时/按天）与自测
(v0.5.1 待提交)
2436c5c docs: v0.4.1 应用图标与 ADR-021
3fc99b8 feat(build): 自绘 app 图标（矢量脚本生成 icns）并装配进 bundle
e8395d4 docs: v0.4.0 两层分类、ADR-020 与重拍截图
bd56bec feat(ui): 明细/按应用右键分类与今日分类汇总
78f3791 feat(core): 应用分类 schema v4 与全天四类统计
(v0.4.1 待提交)
9f2df4b docs: v0.3.1 安装位置、单实例与 ADR-019
db30bdb feat(build): 构建后自动装到 /Applications，启动台/聚焦能搜到
21707b1 feat(app): 单实例守卫，两份副本不会双写记录
a766d01 fix(core): 日志改 O_APPEND 追加写，多进程不再写出半行乱码
```

上一轮 (含 0.3.0 分类) 留下的是占位提交 `739c824 temp: deepseek 额度用完了，现在切换 coding agent`（含 Phase 2 全部代码）。
本轮把它拆成按层的小步提交（每个提交都单独验证过可编译）：

```
3d55c15 docs: Phase 2 文档、验收报告与网站排行截图
c8f0d7f feat(extension): Chrome MV3 标签页上报扩展
3106046 feat(app): 接入标签页监控、网站排行与闲置测试钩子
01ce7b9 feat(host): Chrome Native Messaging host 与本机 socket 服务端
5e1c58b feat(core): 标签页状态机、Native Messaging 编解码与自测
a3ba57f feat(core): 标签页事件协议、schema v2 与页面记录模型
163fce3 docs: Phase 2 开发规格（Chrome 标签页追踪）
3ea4c03 chore: 忽略 Chrome 扩展的 node_modules 与私钥
```

## 未提交变更

v0.7.0: `Sources/TimeTraceCore/SettingsStore.swift`(新) / `Sources/TimeTrace/AppSettings.swift`(新) /
`Sources/TimeTrace/Views/SettingsView.swift`(新) / `Sources/TimeTrace/SettingsWindowController.swift`(新) /
`Sources/TimeTraceSelfTest/SettingsTests.swift`(新) / `Sources/TimeTrace/Views/MainView.swift` /
`MainWindowController.swift` / `MenuBarController.swift` / `AppDelegate.swift` / `AppEnvironment.swift` /
`main.swift`(自测登记) / `build.sh`(0.7.0) / `docs/images/ui-settings.png`(新) /
`docs/images/ui-detail-tabs.png`(新) / README / AGENTS / TASKS / docs/design.md /
CHANGELOG / DECISIONS(ADR-030) / HANDOFF。

## 下一步具体操作

1. 让真人点一下齿轮 / 菜单栏「设置…」, 切到「分段切换」看左栏是否立刻变成页签、切「网站」页签数字是否对得上。
2. 下一项设置优先做**闲置阈值可调**(60/180/300/自定义): 引擎侧要允许运行时改 `idleThreshold`
   并立即生效(现在只有启动参数), 预览/保存都要写回 `AppSettings`。
3. 然后: 登录时启动(SMAppService) → 看板 30 天视图/时间线 → 明细左栏「页面 Top」仍要滚动的排版 → CSV/JSON 导出。

## 接手提示

- 只改 `Sources/TimeTraceCore` 必须同步跑 `./test.sh`。
- 标签页相关改动先读 `docs/design.md` §3.4 与 §4.6 (状态机与时间边界), 再读 DECISIONS ADR-012~017。
- 新增测试钩子沿用 `TIMETRACE_TEST_*` 前缀并登记到 README 表格。
- 新增设置项: 枚举 + 读写放 `TimeTraceCore/SettingsStore.swift`, app 层在 `AppSettings` 补属性,
  界面往 `SettingsView` 同一个 `VStack` 追加; 别把偏好塞进数据库或 `AppModel` (ADR-030)。
- 验收设置相关改动不需要真人点鼠标: `TIMETRACE_RANKING_LAYOUT` 覆盖形态,
  `TIMETRACE_SNAPSHOT_WINDOW=settings` 截设置窗。
- 本会话环境的 `swift build` 若报 `sandbox-exec: Operation not permitted`, 加 `--disable-sandbox`;
  不要为此改 `build.sh`/`test.sh`。
- 不要引入第三方包, 不要用 xcodebuild, 不要申请辅助功能/录屏权限, 不要监听端口。
