# 时迹 TimeTrace — Phase 1 开发规格（由协调者下发给 worker）

你的角色：本项目的技术负责人 + 实现者 + 自测者。当前**只做 Phase 1**。

> **【2026-12-12 老板确认】目标机就是本机 macOS 14.4.1，不必迁就 12.7.1。**
> 因此：deployment target 用 **14.0**；Swift Charts（macOS 13+）**允许直接使用**；不需要为 12.0 写任何降级实现。
> 唯一限制：不得使用 14.4.1 之后（macOS 15 / 26）才引入的 API。下文第 0 节中关于 12.0 兼容的段落按此覆盖。

## 0. 已由协调者核实的本机事实（以此为准，不要重复探测浪费时间，但要自己复核构建工具链）

```
macOS 产品版本 : 14.4.1 (23E224)      ← 注意：老板口头说目标机是 12.7.1
架构           : arm64 (Apple Silicon, MacBook Air)
Swift          : Apple Swift 5.10 (swiftlang-5.10.0.13)
Xcode          : 未安装 /Applications/Xcode.app；xcode-select -p = /Library/Developer/CommandLineTools
                  → xcodebuild 不可用
项目目录       : /Users/Admin/Documents/code/TimeTrace-时迹  （已存在，为空，尚未 git init）
```

**由此确定的两条硬约束：**

1. **不能用 xcodebuild 建工程**。用 Swift Package Manager 构建可执行文件，再用手写脚本组装 `.app` bundle（Info.plist + Contents/MacOS/ + 可选 ad-hoc codesign）。必须给出 `make` 或 `./build.sh` 一条命令产物即 `.app`。
2. **兼容性以本机为准**。`MACOSX_DEPLOYMENT_TARGET=14.0`。SwiftUI/AppKit/Swift Charts 只要 macOS 14.4.1 支持就可以直接用；不要使用 macOS 15+ 或更新系统的 API。本机运行时测试即目标机测试，不需要写"仅静态兼容"这类免责声明。

<details><summary>历史约束（已被上文覆盖，仅留档）</summary>

- ~~deployment target 12.0、所有 API 必须 12.0 可用~~
- ~~Swift Charts 是 macOS 13+，Phase 1 不要依赖它~~

</details>

## 1. 目标

一个在后台常驻的原生 macOS 应用：自动记录前台 APP 使用时长，本地 SQLite 持久化，SwiftUI 界面查看今日/历史统计，菜单栏控制暂停与恢复。

## 2. 技术栈（不得更换）

Swift + SwiftUI + AppKit + NSWorkspace + CoreGraphics(idle) + SQLite（系统 libsqlite3，不要引入第三方 Swift 包）。

## 3. Phase 1 功能清单

### 3.1 前台 APP 监控
- 启动时主动取一次当前前台 APP。
- `NSWorkspace.shared.notificationCenter` 监听 `didActivateApplicationNotification`（必要时加 `didDeactivateApplicationNotification`、`didTerminateApplicationNotification`）。
- 记录：app_name、bundle_id、started_at、ended_at、duration_seconds。
- 切换时结束上一条、开启新一条；同一 APP 连续激活不得产生重复行（去重逻辑要有说明）。
- **只在状态变化时写库**，禁止按秒写入。计时用单调时间（`DispatchTime` / `mach_absolute_time`）或墙钟+校准，写文档说明如何避免时钟漂移与睡眠导致的负数时长。
- 处理：APP 退出、系统睡眠/唤醒（`NSWorkspace.willSleepNotification` / `didWakeNotification`）、系统锁屏。
- 未结束记录（应用崩溃/被杀）在下次启动时如何收尾：必须有明确规则（例如以最后心跳或 sleep 事件时间封口），并写进文档。

### 3.2 闲置检测
- 推荐 `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .init(rawValue: ~0)!)` 或 `.hidSystemState`；先验证在无辅助功能权限时是否可用（本项目**不申请键盘监听权限**，不采集输入内容）。
- 阈值 180 秒无键鼠活动 → 闲置；闲置期间不计入有效时长；恢复操作后继续。
- 实现方式建议：单个 5 秒定时器轮询 idle 秒数（定时器只影响内存状态，不写库）。
- 睡眠期间一律暂停。
- 闲置与前台 APP 状态**分成两个独立状态机**，文档说明两者组合出的四种情况。

### 3.3 SQLite
表设计（允许你调整，但要在 DECISIONS.md 写原因）：

```sql
CREATE TABLE app_usage (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_name TEXT NOT NULL,
  bundle_id TEXT,
  started_at TEXT NOT NULL,      -- ISO8601 UTC
  ended_at TEXT,                 -- NULL = 进行中
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE TABLE monitor_session (   -- 支持暂停/恢复/异常恢复
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  started_at TEXT NOT NULL,
  ended_at TEXT,
  paused_seconds INTEGER NOT NULL DEFAULT 0,
  note TEXT
);
```
- 数据库路径：`~/Library/Application Support/<bundle-id>/timetrace.sqlite3`。
- 时间统一 ISO8601 UTC 存储，展示时再转本地时区；跨日期记录查询用本地日界换算，不得用字符串截断。
- 为 Phase 2 预留字段可以写进 DECISIONS，但**不要提前建无用表**。

### 3.4 SwiftUI 界面
- 今日：有效总时长、按 APP 聚合与占比、按时长降序。
- 今日明细表：APP / 开始 / 结束 / 时长（进行中的标「进行中」）。
- 历史日期选择（DatePicker 或左右翻页）。
- 暂停/恢复按钮 + 当前状态显示（运行中 / 已暂停 / 闲置中）。
- 简洁原生，不做管理后台。

### 3.5 菜单栏与后台
- `NSStatusItem` 菜单栏图标；菜单含：打开主窗口、暂停/恢复、退出。
- 关闭主窗口不退出；`applicationShouldTerminateAfterLastWindowClosed = false`。
- 不要做成 `LSUIElement` 一刀切导致主窗口无法正常激活，二者要能共存（说明取舍）。
- Phase 1 不做开机自启。

### 3.6 隐私（硬红线）
不采集键鼠内容、不截图、不读网页、不联网上传。只存 APP 名称/BundleID/时间。

## 4. 必须建立的文档（项目根目录，纳入 git）

`README.md`、`AGENTS.md`、`ROADMAP.md`、`TASKS.md`、`HANDOFF.md`、`DECISIONS.md`、`CHANGELOG.md`，外加一份 `docs/design.md`（架构、状态机、数据库、时序）。

内容要求：
- AGENTS.md 写清：接手必读顺序、构建命令、测试方法、代码规范、不许碰的红线、如何更新文档。
- HANDOFF.md 每次收工必更：当前阶段、已完成、未完成、已知 bug、最近测试结果、最近 commit、未提交变更、下一步具体操作。
- DECISIONS.md 记录：为何 SPM+手写 bundle 而非 xcodeproj、为何不用 Swift Charts、去重与封口规则、Finder/系统进程/桌面是否记录（必须给出明确策略并说明原因）。

## 5. 工作方式

1. 先 `git init`，`.gitignore` 忽略 `.build/`、`*.sqlite3`、`DerivedData`。
2. 按小任务推进：监控 → 去重 → SQLite → 闲置 → 睡眠唤醒 → UI → 菜单栏 → 暂停恢复。**每个任务先能编译通过，再进下一个**。
3. 每完成一个可验证的功能提交一次 git commit（信息写清做了什么）。
4. 代码审查自查：资源泄漏（timer/notification 未移除）、重复注册监听、时长计算错误、崩溃后数据丢失、12.0 兼容性、过度设计。

## 6. 测试与报告（强制诚实）

必须实际运行应用验证，不能只以编译通过为准。至少覆盖：
1. 打开 VS Code → 是否记录
2. 切到 Chrome → 上一条是否结束
3. 切到 Terminal → 是否记录
4. 连续切换多个 APP → 是否重复记录
5. 长时间不操作 → 是否识别闲置
6. 闲置后恢复 → 是否继续
7. 睡眠/唤醒 → 记录是否正确
8. 关闭主窗口 → 后台是否继续
9. 退出再启动 → 历史是否保留、未结束记录是否被封口
10. 暂停 → 是否真停止记录

**做不到的项目必须写「未验证」并说明原因。禁止编造测试结果。** 本机是 14.4.1，任何"12.7.1 上成立"的结论只能写「静态兼容（deployment target 12.0 + 无 13+ API）」，不得写成已实测。

## 7. 交付物

- 可 `./build.sh` 产出 `TimeTrace.app` 的工程
- 七份文档 + docs/design.md
- 一份 `REPORT.md`：完成了什么、每项测试的真实结果（通过/失败/未验证）、已知问题、下一步
- git 历史可追溯

完成后用 worker_done 汇报，附：构建命令、启动方式（如何绕过 Gatekeeper 提示）、10 项测试的真实结果表、未验证清单、下一步建议。
