# HANDOFF — 收工记录

更新时间: 2026-12-13 04:10 (空态说清原因与截图进程自动退出 v0.7.1)

## 当前阶段

**Phase 1 完成** (前台应用计时, 0.1.x); **Phase 2 完成** (Chrome 标签页 + 网站排行 + 对账, 0.2.0);
**Phase 3 进行中**, 已完成五项:

| 项 | 版本 | 一句话 |
| --- | --- | --- |
| 页面分类 + 应用分类 | 0.3.0 / 0.4.0 | URL 级打标、四类汇总、右键手改, 运行时不联网 |
| 看板页 | 0.5.0 | 三页顶部切换, 指标卡 + 分类环 + 24 小时柱 + 排行 + 7 天趋势, 全自绘 |
| 悬停与地址操作 | 0.5.1 | 行/柱淡底色反馈; 标签页地址复制/打开只放行 http(s) |
| 自记页 | 0.6.0 ~ 0.6.6 | 独立 `diary_entry` 表、24 小时时间轴、开始/结束按钮、右键改时间、悬停时刻 |
| 设置面板 | 0.7.0 / 0.7.1 | 独立小窗 + 偏好存 `UserDefaults`; 首个设置项是明细左栏排行形态 |

下一个建议: 设置项补齐 (**闲置阈值可调** → 登录时启动) → 看板 30 天视图/时间线 → CSV 导出。

## 最近三轮 (0.6.6 / 0.7.0 / 0.7.1)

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

## 本轮修掉的问题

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

- 应用当前从 `/Applications/时迹.app` 以 **0.7.1** 运行, 真实库 `user_version=5`.
- **闲置阈值仍固定 180 秒** (仅测试可用 `TIMETRACE_IDLE_SECONDS` 覆盖); 登录时启动、保留天数、
  是否记录 Finder 都还没做. 设置面板目前只有一节.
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
./test.sh   → 总计：96 个用例，通过 96，失败 0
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

## 最近 commit

```
bd803b3 docs(memory): 记录 v0.7.1 残留截图实例冒充正式应用的事故
f906bce docs: v0.7.1 空态文案与截图进程自动退出
445b2c0 fix(app): 空态说清原因, 截图进程写盘后自动退出 v0.7.1
fbc1015 docs(memory): 记录 v0.7.0 设置面板的分层与两个环境坑
8e89967 docs: v0.7.0 设置面板、ADR-030 与两张截图
db00efd feat(app): 设置面板与明细左栏排行形态 v0.7.0
7da6d1a docs(memory): 记录 v0.6.6 短块时长的定位与取舍
126752d docs: 重拍自记页截图(短块显示时长)
ca15676 fix(diary): 短块也显示时长, 撑高的块在提示里说明 v0.6.6
dd28c52 feat(board): 分类环支持悬停, 扇区外移 + 环心换成该类数据 v0.6.5
f45d7bc feat(diary): 悬停显示起止时刻, 滚动位置改为记录优先 v0.6.4
c03da9f feat(diary): 右键支持更新到当前时间与修改起止时间 v0.6.3
b338a58 feat(diary): 开始记录 / 记录结束 按钮, 手工时刻优先于切页默认值 v0.6.2
2eaf1fc feat(diary): 切进自记页时开始时间取当前时刻 v0.6.1
d022a89 feat(diary): 自记页与 24 小时时间轴 v0.6.0
f17f223 feat(brand): 换成玻璃沙漏图标 v0.5.2
```

## 未提交变更

无。工作区干净 (`git status` 为空)。

## 下一步具体操作

1. **闲置阈值可调** (60/180/300/自定义): 引擎侧要允许运行时改 `idleThreshold` 并立即生效
   (现在只有启动参数), 设置页加一节 + 重启后读回; 预览/保存都写回 `AppSettings` (ADR-030 的套路).
2. 登录时启动 (`SMAppService.mainApp`, 默认关闭) → 数据保留天数 → 是否记录 Finder.
3. 看板 30 天视图 / 时间线; 图例行点击接「筛明细」.
4. 明细左栏「页面 Top」仍需滚动的排版; 窗口记忆尺寸.
5. CSV / JSON 导出 (本地文件, 不上传); 数据维护 (删某天 / 清空 / 备份).

## 接手提示

- 只改 `Sources/TimeTraceCore` 必须同步跑 `./test.sh`.
- 标签页相关改动先读 `docs/design.md` §3.4 与 §4.6 (状态机与时间边界), 再读 DECISIONS ADR-012~017.
- 新增测试钩子沿用 `TIMETRACE_TEST_*` 前缀并登记到 README 表格.
- 新增设置项: 枚举 + 读写放 `TimeTraceCore/SettingsStore.swift`, app 层在 `AppSettings` 补属性,
  界面往 `SettingsView` 同一个 `VStack` 追加; 别把偏好塞进数据库或 `AppModel` (ADR-030).
- 验收设置相关改动不需要真人点鼠标: `TIMETRACE_RANKING_LAYOUT` 覆盖形态,
  `TIMETRACE_SNAPSHOT_WINDOW=settings` 截设置窗.
- 清理截图实例别只看进程名: 中文目录名 `时迹.app` 与项目内 `TimeTrace.app` 只差几个字符,
  用 `lsof -p <pid>` 确认它开的是哪个库 (ADR-031).
- 本会话环境的 `swift build` 若报 `sandbox-exec: Operation not permitted`, 加 `--disable-sandbox`;
  不要为此改 `build.sh`/`test.sh`.
- 不要引入第三方包, 不要用 xcodebuild, 不要申请辅助功能/录屏权限, 不要监听端口.
