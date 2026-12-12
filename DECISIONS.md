# DECISIONS — 架构与规则决策记录

记录“为什么这样做”，避免后人重复争论。新增决策请追加编号。

---

## ADR-001：用 SPM + 手写 bundle，而不是 xcodeproj

**背景**：目标机只有 Command Line Tools（`xcode-select -p = /Library/Developer/CommandLineTools`），
没有 `/Applications/Xcode.app`，`xcodebuild` 不可用。

**决策**：
- `Package.swift` 定义 3 个目标：`TimeTraceCore`（纯逻辑库）、`TimeTrace`（可执行）、`TimeTraceSelfTest`（测试执行器）。
- `build.sh` 用 `swift build -c release` 产出可执行文件，再手写 `Info.plist`、组装 `Contents/MacOS/`、做 ad-hoc codesign。
- 不用 Interface Builder，界面全部代码化（SwiftUI）。

**代价**：
- 没有 Xcode 的调试器/预览；UI 依赖运行时验证（本次用窗口 bitmap 快照验收）。
- 没有 XCTest（见 ADR-009）。
- 新增文件、资源、权限描述需手动维护 `Info.plist` 与脚本。

**收益**：一条 `./build.sh` 即可在本机得到可运行的 `.app`，CI/无 Xcode 环境同样可构建。

---

## ADR-002：deployment target 14.0；允许但暂不使用 Swift Charts

**背景**：2026-12-12 老板确认目标机就是本机 macOS 14.4.1，覆盖了早期“兼容 12.0”的约束。

**决策**：
- `platforms: [.macOS(.v14)]`，`MACOSX_DEPLOYMENT_TARGET=14.0`。
- 不使用 macOS 15 / 26 才有的 API。
- Swift Charts（macOS 13+）**允许使用**，但 Phase 1 **不引入**。

**为什么 Phase 1 不用 Charts**：
- 当前只有一个维度（按 APP 聚合），自绘占比条已经足够，视觉更轻。
- Table/列表是主信息载体，图表不是必需品，避免为“有图表”而增加复杂度。
- Phase 2 做“每日趋势/时段分布”时再引入 Swift Charts，届时数据维度才值得图表。

---

## ADR-003：数据库结构微调（meta 表、索引、心跳）

相对规格的三处调整：

1. **新增 `meta` 表**（key/value）：存 `heartbeat_at`、`active_segment_id`、`last_sleep_at`。
   规格只给了两张表，但崩溃封口需要一个“最后存活时间”。放 `monitor_session.note` 里会污染语义，
   单独 meta 更直观、可扩展（Phase 2 的 schema 版本/偏好也能放）。
2. **新增 `idx_app_usage_started_at`**：所有历史查询都按 `started_at` 过滤，单日查询从全表扫降为索引范围扫。
3. **不给 `app_usage` 加心跳列**：心跳是“进程级”的，不是“行级”的；单行全局心跳即可，
   避免每行都写。

另外：
- 时间仍用 `TEXT` + ISO8601 UTC（固定宽度、带毫秒），字符串比较即时间比较。
- 不提前建 Phase 2 的表（分类、目标、导出都不建），避免空表与无效迁移。
- `PRAGMA user_version=1` 已写入，后续迁移按版本号递增。

---

## ADR-004：去重、噪声过滤与崩溃封口规则

**去重**：
- 身份键 = `bundle:<BundleID>`，无 BundleID 时 `name:<名称>`。
- 收到激活通知时，若与当前片段键相同 → 忽略。AppKit 偶发重复激活通知不会产生重复行。
- 不使用 PID 作为键：同一应用重启后 PID 会变，但用户视角仍是同一个应用。

**噪声过滤**：
- 关闭片段时有效时长 <1 秒 → 删除该行。快速 Alt-Tab 会产生大量 0 秒行，明细表不可读；
  1 秒以内的“使用”也没有统计意义。
- 闲置恢复/暂停恢复产生新片段是**有意的拆分**，不是重复。

**崩溃封口**：
- 运行中每 15 秒更新一次 `meta.heartbeat_at`（单行 UPDATE），每次状态变化也立即更新。
- 启动时把所有 `ended_at IS NULL` 的记录封口在 `min(heartbeat_at, now)`；
  若没有心跳，退化到该行 `started_at`（时长 0 → 删除）。
- 未结束的 `monitor_session` 一并封口并写明原因。
- 最坏丢失 15 秒。这是“不按秒写业务表”的必然代价，接受。
- 测试时可用 `TIMETRACE_HEARTBEAT_SECONDS` 缩短间隔验证。

---

## ADR-005：Finder / 系统进程 / 桌面是否记录

**决策**：
- **记录 Finder 与桌面**：Finder 是用户真实操作的应用；关闭主窗口回到桌面时前台就是 Finder。
  不记录会让“桌面整理/文件操作”凭空消失。
- **不记录时迹自身**：打开统计面板查看数据，不应算作“使用某应用”的时长；否则查看行为会污染统计。
- **不记录系统 UI 进程**：`com.apple.dock`、控制中心、通知中心、登录窗口、屏保引擎、
  `com.apple.WindowManager` 等。它们要么不是用户主动使用的应用，要么只在前台闪一下。
- **实现**：`AppPolicy.ignoredBundleIDs` 黑名单（见 `Support.swift`），其余一律记录。
  选黑名单而不是白名单：新应用无需维护即可被记录，符合“自动记录”的产品目标。

**副作用**：切到时迹主窗口会结束上一条记录（因为自身不记录）。这是明确取舍，已写入 README。

---

## ADR-006：闲置检测用 CGEventSource，不申请权限

**决策**：
- 用 `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)`
  读取“任意键鼠事件距今秒数”。
- 不安装事件 tap、不申请辅助功能/输入监控权限、不读取按键内容。
- 5 秒轮询一次；阈值 180 秒（测试可用 `TIMETRACE_IDLE_SECONDS` 覆盖）。
- 定时器只改内存状态，不写业务表。

**验证**：本机 `AXIsProcessTrusted() == false` 时该 API 正常返回数值（见 REPORT 环境探测）。
`~0` 是 CoreGraphics 约定的“任意事件”类型。

**取舍**：轮询精度 5 秒，闲置起点用 `now - idleSeconds` 反推，误差在 1 个轮询周期内；
换来的是实现简单、无权限弹窗。

---

## ADR-007：计时用单调时钟 + 墙钟钳制

**决策**：
- 片段开始同时记录墙钟与 `DispatchTime.uptimeNanoseconds`。
- 时长优先取单调差；墙钟回拨（差为负）时完全信单调时钟；
  单调差比墙钟差大 2 秒以上（疑似包含睡眠）时信墙钟。
- 结束时间 `ended_at` 钳制到不早于 `started_at`；时长最终 `max(0, …)`。
- 睡眠/锁屏前强制封口，从根上避免跨睡眠的长片段。

**理由**：单纯墙钟会因 NTP 校时/手动改时间产生负数或跳变；单纯单调时钟在部分硬件上
是否包含睡眠不统一。两者互相校核最稳。

---

## ADR-008：菜单栏 + 普通应用共存，不用 LSUIElement

**决策**：
- `Info.plist` **不设置** `LSUIElement`。
- 应用平时以 `.regular` 运行（有 Dock 图标，主窗口可正常激活）。
- 主窗口关闭时切到 `.accessory`（Dock 图标消失、菜单栏仍常驻）；再次打开切回 `.regular`。
- `applicationShouldTerminateAfterLastWindowClosed = false`。

**理由**：纯 `LSUIElement` 应用没有 Dock 图标、激活/切换窗口体验差；纯 `.regular` 关窗后
Dock 留一个空壳也不好看。动态切换兼顾“常驻后台”和“正常窗口应用”。

**代价**：切换策略时 Dock 图标会闪一下；Phase 1 接受。

---

## ADR-009：不用 XCTest，改用自研 TestHarness

**背景**：本机 Command Line Tools **不包含 XCTest.framework**；`swift test` 直接报
`error: XCTest not available`（xcrun 也无法解析 platform path）。

**决策**：
- 删除 SPM `testTarget`，新增可执行目标 `TimeTraceSelfTest`，用普通 `assert` 风格断言。
- `./test.sh` 运行全部 24 个用例，失败时进程退出码非 0。
- 测试覆盖：状态机（切换/去重/闲置/睡眠/锁屏/暂停/崩溃封口/时钟回拨）、统计裁剪、SQLite 读写。

**代价**：没有 XCTest 的 IDE 集成与测试报告格式；需自己维护断言工具（约 80 行）。

**收益**：在只有 CLT 的目标机上也能一键跑测试，不依赖 Xcode。

---

## ADR-010：暂停状态不跨重启保留

**决策**：应用重启后一律回到“运行中”；只有数据库里的历史片段保留。

**理由**：暂停是临时操作，用户重启通常意味着“继续记录”；持久化暂停容易导致
“以为在记录，其实一直是暂停”的静默数据缺失。Phase 2 若需要，可加显式偏好。

---

## ADR-011：闲置/睡眠恢复后等待输入，而不是立即计时

**决策**：`didWake` / 解锁 / 暂停恢复后，先把状态置为闲置，等 5 秒轮询确认
`idleSeconds < 阈值` 再开新片段。

**理由**：唤醒后系统事件可能误报、用户也可能只是碰了一下电源键。等待真实输入可以避免
把“刚唤醒但人不在”的时间算进使用时长。误差最多 5 秒，且方向是少记而不是多记。
