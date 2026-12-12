# 时迹 TimeTrace

本地优先的 macOS 前台应用时间记录器。Phase 1 已完成：自动记录前台 APP 使用时长、SQLite 本地持久化、今日/历史统计、菜单栏暂停与恢复。

![今日界面](docs/images/ui-today.png)

## 当前能力（Phase 1）

- 自动记录前台应用：应用名、Bundle ID、开始/结束时间、有效时长。
- 应用切换立即封口上一条；同一应用重复激活通知不会产生重复行。
- 闲置检测：默认 180 秒无键鼠活动即暂停计时，闲置期间不计入时长；恢复操作后自动继续。
- 睡眠 / 唤醒 / 锁屏 / 解锁：睡眠与锁屏期间不记录，唤醒后等待真实输入再恢复。
- 暂停 / 恢复：通过界面按钮或菜单栏控制，立即停止写库。
- 崩溃恢复：强杀/崩溃后，下次启动按最后心跳（默认 15 秒一次）封口未结束记录。
- 今日统计：有效总时长、按应用聚合与占比、按时长降序、明细表（进行中标记）。
- 历史统计：日期选择、前后翻页、回到今天；按本地日界裁剪跨日记录。
- 菜单栏常驻：打开主窗口、暂停/恢复、退出。关闭主窗口不退出，后台继续记录。
- 全程离线：不联网、不截图、不监听按键内容，只保存 APP 名称/BundleID/时间。

## 环境要求

- macOS **14.0+**（开发与验收机：macOS 14.4.1 arm64）。
- **Command Line Tools**（Swift 5.10）。不需要安装 Xcode，也不使用 xcodebuild。
- 系统自带 libsqlite3；无任何第三方 Swift 包。

## 构建

```bash
./build.sh          # 等价于 make
```

产物：项目根目录的 `TimeTrace.app`（ad-hoc 签名）。部署目标固定在 14.0。

## 运行

```bash
open TimeTrace.app
```

- 本机构建产物没有 quarantine 属性，通常直接可运行。
- 如果 App 是从网络/压缩包拷来的，被 Gatekeeper 拦下时执行：

```bash
xattr -dr com.apple.quarantine TimeTrace.app
```

- 首次启动会在 `~/Library/Application Support/com.timetrace.TimeTrace/` 创建数据库与日志。
- 关闭主窗口后菜单栏图标仍常驻，记录不中断；点菜单栏「打开主窗口」可恢复界面。
- 退出请用菜单栏「退出时迹」或 `kill -TERM <pid>`；正常退出会封口当前记录。

## 测试

```bash
./test.sh           # 24 个自测用例
```

> 本机只有 Command Line Tools，**没有 XCTest.framework**，`swift test` 会报 `XCTest not available`。
> 因此测试改用自研 TestHarness 可执行目标 `TimeTraceSelfTest`，断言覆盖状态机、统计与 SQLite。
> 详见 DECISIONS.md ADR-009。

运行时验收用的环境变量（仅测试，正常启动不要设置）：

| 变量 | 作用 |
| --- | --- |
| `TIMETRACE_DB_PATH` | 指定数据库路径（避免污染真实数据） |
| `TIMETRACE_TEST_MODE=1` | 不显示主窗口，按 accessory 运行 |
| `TIMETRACE_IDLE_SECONDS` | 覆盖闲置阈值（默认 180） |
| `TIMETRACE_HEARTBEAT_SECONDS` | 覆盖心跳间隔（默认 15） |
| `TIMETRACE_TEST_AUTOCLOSE_SECONDS` | N 秒后调用 `performClose` 关闭主窗口 |
| `TIMETRACE_TEST_PAUSE_AT` / `TIMETRACE_TEST_RESUME_AT` | N 秒后触发暂停 / 恢复 |
| `TIMETRACE_TEST_SLEEP_AT` / `TIMETRACE_TEST_WAKE_AT` | N 秒后模拟 `willSleep` / `didWake` |
| `TIMETRACE_SNAPSHOT_PATH` | 启动 2 秒后把真实主窗口渲染成 PNG（验收截图） |
| `TIMETRACE_SNAPSHOT_DAY_OFFSET` | 截图前把界面切到 N 天前（验收历史页） |

示例：

```bash
TIMETRACE_TEST_MODE=1 TIMETRACE_DB_PATH=/tmp/tt.sqlite3 \
  ./TimeTrace.app/Contents/MacOS/TimeTrace
```

## 数据与隐私

- 数据库：`~/Library/Application Support/com.timetrace.TimeTrace/timetrace.sqlite3`
- 日志：同目录 `timetrace.log`（只含应用切换/状态/错误，不含输入内容）
- 表：`app_usage`、`monitor_session`、`meta`（心跳/游标）
- 时间统一 ISO8601 UTC 存储，展示时转本地时区；跨日查询用本地日界换算，不做字符串截断。
- 隐私红线：不采集键鼠内容、不截图、不读网页、不联网上传。

## 目录结构

```
Package.swift               SPM 工程定义（core 库 + app + 自测执行器）
build.sh / Makefile         构建并组装 TimeTrace.app
test.sh                     运行自测
Sources/TimeTraceCore/      无 UI 的核心：SQLite、状态机、统计、时间/日志
Sources/TimeTrace/          AppKit + SwiftUI 外壳：窗口、菜单栏、视图
Sources/TimeTraceSelfTest/  自测执行器
Tests/                      已移除（CLT 无 XCTest，见 ADR-009）
docs/design.md              架构、状态机、数据库、时序
docs/images/                真实界面截图
```

## 文档

- 架构与状态机：[docs/design.md](docs/design.md)
- 决策记录：[DECISIONS.md](DECISIONS.md)
- 接手说明：[AGENTS.md](AGENTS.md)
- 进度与下一步：[ROADMAP.md](ROADMAP.md) / [TASKS.md](TASKS.md)
- 最近一次收工状态：[HANDOFF.md](HANDOFF.md)
- 验收报告：[REPORT.md](REPORT.md)
- 变更记录：[CHANGELOG.md](CHANGELOG.md)

## 已知限制（Phase 1）

- 崩溃最多丢失一个心跳间隔（默认 15 秒）的时长；<1 秒片段直接丢弃。
- 时迹自身的使用不计入统计；切到时迹会结束上一条记录。
- 闲置阈值固定 180 秒（仅测试可用环境变量覆盖），Phase 2 再做偏好设置。
- 暂停状态不跨重启保留（重启后默认运行）。
- ad-hoc 签名，未做公证；跨机器分发需要自行签名/公证。
