# HANDOFF — 收工记录

更新时间：2026-12-12（Phase 1 收尾）

## 当前阶段

**Phase 1 已完成并验收**。可构建、可运行、可记录、可统计、可暂停、可崩溃恢复。
文档齐备，测试全绿。下一步进入 Phase 2（见 ROADMAP.md），不要在这个状态上继续堆功能。

## 本次完成

- 核心：SQLite 三表 + WAL、前台状态机、闲置/睡眠/锁屏/暂停、心跳封口、统计裁剪。
- 外壳：SwiftUI 今日/历史界面、菜单栏、关窗常驻、暂停按钮。
- 自测：24 个用例全绿（`./test.sh`）。
- 运行时验收：真实应用切换、去重、真实闲置/恢复、SIGKILL 封口、暂停、关窗后台记录。
- 文档：README、AGENTS、ROADMAP、TASKS、DECISIONS、CHANGELOG、docs/design.md、REPORT.md。
- 截图：`docs/images/ui-today.png`、`docs/images/ui-history.png`（真实窗口渲染，非设计稿）。

## 未完成 / 已知问题

- 真实合盖睡眠未实测（用注入 `willSleep`/`didWake` 验证同一路径）；建议人工合盖后查库。
- 默认 180s 闲置阈值未实等，用 10s 阈值验证同一代码路径。
- VS Code 未安装，用 Cursor 替代验证。
- 崩溃最多丢一个心跳间隔（15s）；<1s 片段被丢弃；暂停不跨重启；闲置阈值不可在界面调。
- 菜单栏点击/红点关窗无法脚本化（无辅助功能权限），用钩子覆盖同一代码路径。

## 最近测试结果

```
./test.sh   → 总计：24 个用例，通过 24，失败 0
./build.sh  → ==> 完成：.../TimeTrace.app（ad-hoc codesign 完成）
```

运行时关键证据（临时库 + 日志）：

- 闲置：Chrome 150s（idle）→ `进入闲置`，真实输入 → `恢复活动` → 新片段 69s。
- 崩溃：SIGKILL 后重启，未结束行封口到最后心跳（5s），会话 note 写明原因。
- 暂停：`结束记录：Google Chrome 21s（pause）`，暂停期间启动的应用未落库。
- 关窗：`activationPolicy=accessory` 后继续记录。

## 最近 commit

`ae0247d docs: Phase 1 文档、验收报告与真实界面截图`
（功能提交：`d18e5d6` 快照钩子、`f38fff5` 界面、`e124025` 核心、`5a84b45` 骨架）

## 未提交变更

无（收工时工作区干净）。若 `git status` 有改动，先跑 `./test.sh` + `./build.sh` 再决定提交。

## 下一步具体操作

1. 读 `AGENTS.md` → `docs/design.md` → `DECISIONS.md`。
2. 人工复核一次真实合盖睡眠：`open TimeTrace.app` → 合盖 1 分钟 → 唤醒 → 查
   `~/Library/Application Support/com.timetrace.TimeTrace/timetrace.sqlite3` 是否无跨睡眠长片段。
3. Phase 2 第一件事：偏好设置（闲置阈值/保留天数/是否记录 Finder），同时补对应自测。
4. 做趋势图时再引入 Swift Charts，避免过早依赖。

## 接手提示

- 只改 `Sources/TimeTraceCore` 的逻辑必须同步跑 `./test.sh`。
- 新增测试钩子请沿用 `TIMETRACE_TEST_*` 前缀，并在 README 表格登记。
- 验收辅助 `TIMETRACE_SNAPSHOT_PATH` 会真实渲染主窗口到 PNG，正常使用不要设置。
- 不要引入第三方包，不要用 xcodebuild，不要申请辅助功能/录屏权限。
