# REPORT — Phase 1 验收报告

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
