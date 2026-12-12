# TASKS — 时迹

当前阶段：**Phase 1 完成（2026-12-12）**。下一阶段见 ROADMAP.md。

## Phase 1 任务清单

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

## Phase 2 待办

- [ ] 偏好设置窗口（闲置阈值、保留天数、是否记录 Finder）
- [ ] 最近 7/30 天趋势图（Swift Charts）
- [ ] 周/月汇总与按应用筛选
- [ ] CSV / JSON 本地导出
- [ ] 数据维护（删除某天、清空、备份）
- [ ] 正式应用图标与关于窗口
- [ ] 开机自启（SMAppService，默认关闭）
- [ ] 心跳间隔自适应，降低崩溃丢失上限
