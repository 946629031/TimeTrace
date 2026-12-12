# 时迹 TimeTrace — Phase 2 开发规格：Chrome 标签页追踪

承接 Phase 1（已完成并验证：24/24 测试通过，`TimeTrace.app` 可运行）。现在只做 Phase 2，不要动 Phase 3/4。

## 0. 环境（已由协调者核实）

- macOS **14.4.1** arm64，deployment target 14.0（老板已确认不迁就 12）
- **无 Xcode.app**，只有 Command Line Tools → 继续用 SPM + `build.sh` 手写 .app bundle
- 已有 App bundle id `com.timetrace.TimeTrace`，产物 `./TimeTrace.app`
- 代码分层已存在：`Sources/TimeTrace`（App）、`Sources/TimeTraceCore`（引擎/DB）、`Sources/TimeTraceSelfTest`（测试）

## 1. 目标

Chrome 里当前在看的**具体标签页**（标题 / URL / 域名 / 起止时间）能被记录，并且时间只在「Chrome 是前台 APP 且用户未闲置」时才累加。

## 2. 架构（必须照此，不要自创方案）

```
Chrome 扩展(MV3, TS) --Native Messaging(stdio, JSON)--> 原生 host 进程 --> Swift 主 App
                                                             ↑ 复用已有前台/闲置状态机
```

### 2.1 Chrome 扩展
- 目录 `chrome-extension/`，Manifest V3，TypeScript 编译到 `dist/`（用 `tsc` 即可，不引入 webpack/vite）
- 事件源：`chrome.tabs.onActivated`、`chrome.tabs.onUpdated`、`chrome.windows.onFocusChanged`、service worker 启动时主动 `chrome.tabs.query({active:true, lastFocusedWindow:true})`
- 上报字段：`type`、`tabId`、`windowId`、`url`、`title`、`domain`、`ts`(ISO8601)
- **service worker 会挂起**：当前标签页状态写 `chrome.storage.session/local`，唤醒后先补发一次；断线要自动重连
- **固定扩展 ID**：`manifest.json` 加 `key` 字段（生成一对 RSA 密钥，公钥进 key），否则 Native Messaging 的 `allowed_origins` 对不上
- 权限最小化：`tabs` + `nativeMessaging`，不要 `history`/`cookies`/`webRequest`

### 2.2 Native Messaging host
- Chrome 启动 host 时传扩展的 origin 作为 argv[1]，**必须校验**（不匹配就退出），这是官方要求
- 协议：4 字节 little-endian 长度前缀 + UTF-8 JSON（Chrome 规定格式，不要改成换行分隔）
- 单条消息上限按 Chrome 规定限制（host→Chrome 1MB / Chrome→host 64MB），实现要防长度异常
- host 清单 `com.timetrace.timetrace.json` 放到 `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/`，由 `install-host.sh` 生成，`path` 指向 .app 内可执行文件
- host 与主 App 的通信方式你自己选，但必须**同机、无网络监听**（Unix domain socket / XPC / distributed notification 均可），并在 `DECISIONS.md` 写清为什么

### 2.3 主 App 侧
- 新增 `TabMonitor`：接收标签页事件；**累加条件 = Chrome 是前台 APP && 未闲置**（复用 Phase 1 的 `MonitorEngine` 状态，不要另写一套判定）
- 切标签页/切窗口/Chrome 失焦/进入闲置/睡眠 → 当前标签页片段封口
- 与 `app_usage` 里的 Chrome 记录对账：Chrome 总时长应 ≈ 各标签页时长之和 + 未覆盖间隙，误差要有解释（间隙是"标签页未上报"还是"在 Chrome 但没数据"要能查）

## 3. 数据库

新增表（允许调整，写进 DECISIONS）：

```sql
CREATE TABLE page_usage (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_usage_id INTEGER REFERENCES app_usage(id),
  url TEXT NOT NULL,
  title TEXT,
  domain TEXT NOT NULL,
  started_at TEXT NOT NULL,
  ended_at TEXT,
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE INDEX idx_page_usage_started ON page_usage(started_at);
```

- **必须做 schema 版本迁移**：现有用户库里已有数据，不得丢；用 `PRAGMA user_version` 或 meta 表记录版本，写迁移函数 + 测试（老库升级后旧记录仍在）
- 时间继续 UTC ISO8601；域名从 hostname 归一（去掉 `www.`、小写；保留完整 host 另存一列可选）

## 4. 界面

- 今日视图增加 **网站排行**：域名 / 时长 / 占比，按时长降序
- 明细里 Chrome 记录可展开看到其下标签页（或至少在网站排行里能看到具体页面标题 Top N）
- 保持简洁，不做管理后台

## 5. 隐私红线（不变）

不采集页面正文、不截图、不读表单内容、不联网上传。只存 URL / 标题 / 域名 / 时间。上传接口一律不要。

## 6. 测试要求（诚实第一）

必须真正跑通：
1. `./test.sh` 全部通过（含新增用例：协议编解码、长度异常、扩展 origin 校验、标签页去重与封口、老库迁移、按 domain 聚合）
2. 用**假的 Native Messaging 客户端脚本**（Node 或 bash+printf 即可）灌入一串标签页事件，验证库里的分段正确
3. 真实 Chrome 手测：加载 unpacked 扩展 → 切 3 个标签页 → 确认库里出现 3 段、时长合理、Chrome 失焦后停止累加
4. 闲置测试：Chrome 前台放 3 分钟不动 → 标签页时长停止增长

做不到的写「未验证」并说明原因，**禁止编造**。你需要老板手动操作的部分（加载扩展）写成清单，说明每一步点什么。

## 7. 交付

- `chrome-extension/`（源码 + dist + README 说明如何加载）
- `install-host.sh`（写 host 清单，可重复执行，幂等）
- 新增 Swift 代码 + 迁移 + 测试
- 文档更新：README / TASKS / HANDOFF / DECISIONS / CHANGELOG / docs/design.md
- `REPORT.md` 追加 Phase 2 章节：真实测试结果、未验证项、已知问题
- git commit 分小步提交

## 8. 收工时要报告

构建命令、安装扩展的完整步骤、4 项测试的真实结果、Chrome 总时长与标签页时长之和的对账数字、未验证清单、下一步建议。
