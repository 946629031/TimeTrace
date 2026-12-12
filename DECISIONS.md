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

---

## ADR-012: host 与主 App 用本机 Unix domain socket 通信

**背景**: Chrome 启动的 Native Messaging host 是一个短命的标准 IO 子进程, 需要把事件交给
长期运行的主 App。候选方案: XPC / 分布式通知 / Unix domain socket / 本地 HTTP。

**决策**:

- 用 **Unix domain socket**, 文件位于
  `~/Library/Application Support/com.timetrace.TimeTrace/timetrace-tabs.sock`,
  权限 `0600`。
- 协议是**一行一个 UTF-8 JSON**(`TabEvent`), 由 host 把 Chrome 的
  `4 字节 LE 长度 + JSON` 帧转换过来。
- 主 App 侧 `TabEventServer` 只 `bind` 文件系统路径, **不监听任何 TCP 端口**。

**为什么不选其他**:

- **XPC**: 需要 `MachServices` + 签名要求, ad-hoc 签名(ADR-001)下不稳;
  且 host 是 Chrome 拉起的进程, 不是 App 的 helper, 注册 Mach service 很别扭。
- **分布式通知**: 只能带很小的 userInfo, 没有投递确认, 丢失无法感知。
- **本地 HTTP**: 要占端口, 任何本机进程都能连, 隐私红线容易破。
- **socket**: 有文件权限(0600)把关, 有 TCP 式背压与断线感知, 实现不到 200 行。

**代价**: 主 App 没运行时 host 只能丢弃事件(限频打 stderr); 主 App 崩溃留下的
socket 文件需要在启动时 `unlink` 后重建(已实现)。

**可测性**: `TIMETRACE_SOCKET_PATH` 可覆盖路径, 自测与假客户端都用它。

---

## ADR-013: 固定扩展 ID + host 侧 origin 校验

**背景**: Chrome 每次以 `argv[1]` 把扩展 origin 传给 host, 官方要求 host 校验,
否则任意扩展都能连上本地 host 偷数据。而 unpacked 扩展每次重载 ID 会变, 除非
`manifest.json` 里有 `key`。

**决策**:

- `chrome-extension/manifest.json` 带 `key`(RSA 公钥 DER base64), 扩展 ID 固定为
  `dfdhmnbnckefaeeiiphdblpenkmignkj`。
- 同一 ID 写死在三处, 必须同步: `ChromeIntegration.extensionID`、
  `install-host.sh` 的 `allowed_origins`、`fake-native-client.mjs`。
- host 启动时校验 `argv[1]`, 不匹配立即 `exit(3)`。
- `install-host.sh` 在写清单前用 node 从 `manifest.key` 重新推导 ID, 与写死值
  不一致就报错退出, 防止"改了密钥忘了改代码"。

**代价**: 换密钥要同时改 3 个地方(脚本会帮你发现)。私钥 `keys/*.pem` 已 gitignore,
只在需要重新生成 ID 时用。

---

## ADR-014: schema v2, 新增 page_usage 与 page_gap

**背景**: 规格只给了 `page_usage` 一张表, 但要求"Chrome 总时长与标签页时长之和的差额
可解释"。

**决策**:

- `page_usage` 按规格建表, 只多一列 `host`(完整主机名, 便于排查 `www.` 归一问题)。
- 新增 **`page_gap`** 表: 同样是"在 Chrome 里但没算到具体页面"的时间, 带 `reason`:
  - `no-tab-event`: 扩展没上报(未安装/未唤醒/断线)
  - `unsupported-url`: 非 http/https(chrome://、扩展页、file:)
  - `missing-data`: 事件里没有 URL
- 迁移用 `PRAGMA user_version`, 1 → 2 只做 `CREATE TABLE IF NOT EXISTS`,
  **不改任何旧表**, 老数据原样保留(自测用例覆盖"老库升级后旧记录仍在")。
- 对账恒等式: `Chrome 总时长 = 页面时长 + 间隙时长 + 未归类时长`。
  未归类是切换瞬间、<1s 噪声过滤、窗口失焦后事件停止这几类, 界面上写明。

**为什么不把间隙塞进 page_usage 的伪记录**: 会污染域名排行, 且 url/domain 非空约束
无意义; 单独一张表语义干净, 也能按 reason 聚合。

---

## ADR-015: 标签页时间边界取事件时间戳, 引擎变化取引擎时间

**背景**: 标签页切换的"那一刻"只有浏览器知道(事件的 `ts`), 而失焦/闲置/暂停只有引擎知道。

**决策**:

- 收到 `tab-activated` / `tab-updated` / `window-blur`: 用事件 `ts` 作为上一条的
  `ended_at` 与下一条的 `started_at`, 保证**首尾相接、不重叠不留缝**。
- 引擎状态变化(`onContextChange`): 用引擎给出的时间封口。闲置时引擎会给出
  `now - idleSeconds` 这个回溯点, `TabMonitor.chromeSegmentEnd()` 复用它,
  因此**标签页片段与 Chrome 的 app_usage 边界完全对齐**(实测同一条 4s)。
- `ts` 做上限钳制 `min(ts, now)`, 防止浏览器时钟偏快产生未来时间。
- 与 Phase 1 一致: 片段 <1 秒直接删行。

**代价**: 事件 `ts` 与 App 收到的时刻之间有几毫秒延迟, 边界可能早于实际;
这个误差远小于 1 秒的噪声阈值, 接受。

---

## ADR-016: 只统计 http/https, 其余记间隙

**决策**: `DomainNormalizer` 只接受 `http`/`https` 且 host 非空的 URL; 其它一律
`unsupported-url` 间隙。域名 = host 去掉末尾点、去 `www.`、小写; 完整 host 另存一列。

**理由**: `chrome://extensions`、`chrome-extension://`、`about:blank`、`file://`
不是"网站", 混进排行会让域名榜出现一堆伪域名; 而它们确实占了 Chrome 的使用时间,
所以用间隙记账, 保证对账恒等式成立。

---

## ADR-017: 闲置/活动可注入, 且可冻结真实轮询

**背景**: SPEC 要求"Chrome 前台静置 3 分钟验证标签页时长停止增长"。但自动化验收环境
(CI / 无人工干预的会话)**产生不了真实键鼠输入**, `CGEventSource` 的闲置秒数只会一直
增长, 无法在短时间内构造"活动 → 闲置"的真实转换; 反过来, 真实轮询读到的是几百秒闲置,
会立刻把注入的"活动"覆盖掉。

**决策**: 增加三个 `TIMETRACE_TEST_*` 钩子(只在测试时设置):

| 变量 | 作用 |
| --- | --- |
| `TIMETRACE_TEST_ACTIVE_AT` | N 秒后调用 `engine.tick(idleSeconds: 0)`, 模拟轮询发现"恢复活动" |
| `TIMETRACE_TEST_IDLE_AT` | N 秒后调用 `engine.tick(idleSeconds: 阈值)`, 模拟轮询发现"已闲置" |
| `TIMETRACE_TEST_FREEZE_IDLE` | `1` 时不启动真实的 5 秒闲置 Timer, 由上面两个钩子驱动 |

**关键**: 钩子调用的是 `WorkspaceMonitor` 每 5 秒真正调用的**同一个**
`engine.tick(idleSeconds:)`, 不是另写一条判定捷径; 因此验证的是真实状态机 + 真实
`TabMonitor` + 真实库, 只有"闲置秒数的来源"是注入的。

**诚实边界**: 这不等价于真人静置 3 分钟。REPORT 里记为"注入闲置事件验证", 并给出
人工复核清单。真实 180 秒闲置在 Phase 1 已由真人操作验证过引擎路径。

---

## ADR-018: 页面分类挂在 URL 上, 且只离线打标

**背景**: 用户要区分「学习 / 工作 / 娱乐」。候选粒度有域名级和页面级两种。

**决策**:

- 分类挂在**归一后的页面 URL** 上 (`page_category.url`), 不挂域名。
  理由: `youtube.com/watch?v=A` 是课程、`?v=B` 是综艺, 域名级会把两者抹平。
  域名级结论由页面级结论**聚合**出来 (取占时最久的那一类), 只用于在网站上排行里显示标签。
- 归一规则放在 `PageURLKey.normalize`: 去 fragment / host 小写去末尾点去 `www.` /
  抹 `utm_*` 与少量已知跟踪参数 / **保留 path 和其余 query** (`?v=` 是页面身份)。
- 归一结果在写 `page_usage` 时物化进 `url_key` 列 (schema v3 加列 + 启动时幂等回填),
  打标方直接抄库里的 `url_key`, **双方不需要各自实现一遍规则**, 不存在口径漂移。
- 只做四个值: `study` / `work` / `entertainment` / `unknown`。不给自由文本,
  避免措辞漂移让统计和配色失效。`unknown` 不需要写行 (没行就是未分类)。
- **不做自动分类, 也不在运行时联网**。分类由人 (或人指挥的 coding agent) 离线完成:
  读库 → 判断 → 写 `page_category`。契约见 `docs/classify.md`。
- 界面提供右键改分类, 写 `source='user'`; 打标时 SQL 带
  `WHERE page_category.source = 'agent'`, 保证用户手改的结论不被覆盖。
- 选「未分类」= 删行 (撤回结论), 之后可以重新打标。

**为什么不让 App 调大模型自动分类**:

- 撞两条红线: 不联网上传任何数据 / 工程中无网络代码。
- 数据敏感: 要分类就得把 URL、标题传出去 (含会话 id、私密标题)。
- 域名/页面集合是**有限且稳定**的, 每个 URL 判一次长期有效, 常驻网络通道处理
  「一天几个新 URL」的量, 收益与风险不成比例。

**代价**:

- URL 级需要人为每个 URL 打一次标, 比域名级多; 跟踪参数已抹掉, 量级压到一半左右。
- 分类是「视图层标签」: `page_usage` 的原始 URL/时长一字不改, 规则改了只需改 `page_category`,
  历史数据自动跟着变。

---

## ADR-019: 构建产物默认装到 /Applications, 并加单实例守卫

**背景**: 应用只存在于项目目录 (`~/Documents/code/TimeTrace-时迹/TimeTrace.app`),
启动台、聚焦、「应用程序」列表里都搜不到, 用户想自己打开时找不到入口。

**决策**:

- `./build.sh` 仍然先在项目根目录组装 `TimeTrace.app` (自测与验收脚本按路径直接调用它),
  随后调用 `install-app.sh` 把同一份 bundle **同步到 `/Applications/时迹.app`**。
  `INSTALL_APP=0 ./build.sh` 可跳过安装 (CI/纯自测)。
- 安装副本的**目录名用中文 `时迹.app`**, 内部可执行文件仍是 `TimeTrace`, bundle id 不变。
  原因: 聚焦按文件名匹配最稳, `TimeTrace.app` 加 `zh_CN.lproj/InfoPlist.strings` 试过,
  `mdls kMDItemDisplayName` 仍停在 `TimeTrace`, 搜「时迹」搜不到; 改成中文目录名后 `mdfind 时迹`
  立刻命中, 启动台/Finder 里也直接显示中文。老的 ASCII 安装副本会被顺手清掉。
- `install-app.sh` 用「同级临时目录 + `mv` 换位」而不是原地覆盖, 避免替换到一半留下半个 bundle;
  换完调 `lsregister -f` 让启动台/聚焦立刻认到新副本, 并用 `lsregister -u` 注销项目内副本,
  避免应用列表里出现两个同名「时迹」。
- `install-host.sh` 写 Native Messaging 清单时**优先指向 `/Applications` 里的 host**:
  重建会 `rm -rf` 项目里的 `.app`, 若清单指向项目目录, 那个窗口期 Chrome 拉起 host 会失败。
- 两份副本同 bundle id、同数据库、同 socket, 因此 `main.swift` 增加**单实例守卫**:
  发现同 bundle id 的其它实例就激活它并退出。带 `TIMETRACE_TEST_MODE` / `TIMETRACE_DB_PATH` /
  `TIMETRACE_SOCKET_PATH` / `TIMETRACE_SNAPSHOT_PATH` 的自动化运行放行, 否则截图与验收全部跑不起来。
- `FileLogger` 改用 `open(O_APPEND)` 追加写, 而不是 `FileHandle(forWritingTo:)` + `seekToEnd`.
  守卫退出的那个进程也会写一行日志, 两个 FileHandle 按各自偏移写会覆盖出半行乱码。

**代价**:

- 构建多了一步 `/Applications` 写入, 目标目录只对 admin 组可写, 换非管理员账号会失败 (脚本不静默跳过)。
- 项目里仍留一份构建产物: 聚焦搜索可能同时命中两份, 但点哪个都落到同一个实例/同一份数据。
- 守卫判定要在 `NSApplication` 启动前完成, 所以「激活已有窗口」用的是 `NSRunningApplication.activate(from:)`
  (macOS 14 起 `activate(options:)` 已废弃), 需要 deployment target 14.0 保持不变。

---

## ADR-020: 分类分两层, 应用级只覆盖非 Chrome 时间

**背景**: 用户要求「明细记录里每一项都能右键选分类」, 好让学习/工作/娱乐覆盖整天,
而不只是 Chrome 里的页面。

**决策**:

- 新增 schema v4 表 `app_category(app_key TEXT PRIMARY KEY, category, source, updated_at)`,
  `app_key` = 有 bundle id 就用 bundle id, 否则 `name:<小写应用名>`。
  与 `page_category` 结构一致, 同样四值枚举、同样 `source=user` 优先、同样「未分类=删行」。
- 分类分层, 时间不重叠:
  - **Chrome 的时间只按页面分类拆**。不给 Chrome 写应用级标签 (界面也不给这个入口),
    因为同一浏览器里学习和娱乐混在一起, 应用级结论会把两者抹平。
  - **其它应用按应用分类**。编辑器/聊天/视频客户端没有 URL, 只能按应用本身判断。
- 明细行右键的目标由行决定: Chrome 行 → 该段占用最久的那条页面 (与显示名同源, 都由
  `dominantPage` 选出); 其它应用 → 应用本身。
- 全天分类 `CategoryStatistics.summary` 把两处合成一份, **未分类用减法兜底**
  (`total - 学习 - 工作 - 娱乐`), 因此四类之和恒等于总时长; 页面分类若因跨日裁剪/记录重叠
  超过 Chrome 总时长, 先按比例压回 Chrome 时长, 不会重复计时。
- `unclassifiedApps()` 给离线打标用: 按累计时长列出还没有结论的应用, 排除 Chrome。

**代价**:

- 多一张表 + 一次迁移; 统计多一层聚合 (segment 级, 仍然只是内存计算)。
- 应用级标签是「整天粒度」: 同一个聊天工具的工作沟通与私人闲聊无法区分。
  要更细只能以后做「按时间段打标」, 现在刻意不做。
- 「按应用」里 Chrome 那一行的右键菜单是禁用的 (只显示一句说明), 引导用户去明细里按页面分类。

---

## ADR-021: app 图标用矢量脚本生成, 产物提交进仓库

**背景**: `Resources/` 从来是空的, `Info.plist` 里也没有 `CFBundleIconFile`,
启动台 / 聚焦 / 程序坞 / 「应用程序」列表里显示的都是空白占位图。

**决策**:

- 图标不引入设计稿或图片素材, 改用 **CoreGraphics 矢量绘制**:
  `scripts/make-app-icon.swift` 按 1024 画布画 (superellipse 底 + 未闭合进度环 + 时钟指针 +
  缺口处渐隐小点), 逐尺寸直接重绘而不是缩放; `scripts/make-icon.sh` 把 16～1024 的十个
  尺寸打成 `Resources/AppIcon.icns` (`iconutil`).
- **`.icns` 提交进仓库**。构建不该依赖一次性的绘图步骤, 换机器/重装 CLT 也能立刻构建;
  脚本只在改设计时手动跑, 或 `build.sh` 发现 icns 缺失时兜底调用。
- 小尺寸单独降级: ≤32px 线宽 ×2.4 并去掉时针与小圆点, ≤64px 去掉时针, 否则 16px 会被抗锯齿糊掉。
- `build.sh` 在组装 bundle 时写 `CFBundleIconFile = AppIcon`, 并把 icns 复制进
  `Contents/Resources/`; 只在 `CFBundleIconFile` 生效, **不写 `CFBundleIconName`**
  (那是给 `Assets.car` 资源目录用的, 指不到 asset 反而多一层歧义)。
- 装完 `install-app.sh` 会 `lsregister -f`; 图标缓存由 `iconservicesagent` 负责,
  必要时 `killall iconservicesagent` 让它重建 (无感, 不影响运行中的 app).

**代价**:

- icns 有 ~900KB (十个尺寸全是 PNG 压缩), 作为唯一二进制资源提交, 仓库体积增加。
- 脚本里 `swift` 必须用 `/usr/bin/swift`: 构建用的 `PATH` shim 会把 `--disable-sandbox`
  插到脚本名和参数之间, 绘图不写 build 目录, 不需要那个开关。脚本已固定为绝对路径并留
  `SWIFT_BIN` 覆盖口。
- 图标是代码画的, 改配色要改脚本并重跑, 不适合非技术同学直接换图。

---

## ADR-022: 看板页与明细页并列, 图表全部自绘

**背景**: 原来的单窗口是「左栏排行 + 右栏明细」, 左栏在默认 980×640 窗口下必须滚动才能看完
「页面 Top」与对账行, 右栏表格也被挤得很窄。用户提出要做 UI 看板。

**决策**:

- 窗口顶部左上角放 `Picker(.segmented)` 切「看板 / 明细」两页, **看板是默认页**;
  明细页原样保留 (左栏排行 + 右栏表格), 只是不再默认打开。左栏没有删除。
- 看板四块: 指标卡 + 分类环; 24 小时活跃柱; 应用/站点排行; 近 7 天趋势。
- **图表全部用 SwiftUI 自绘** (`Shape` / `Canvas` / `GeometryReader`), 不引 Swift Charts,
  也不引任何第三方包:
  - 本机只有 Command Line Tools, 系统框架可用性受 SDK 影响, 自绘零风险;
  - 环的四段用 `Canvas` 逐段 `addArc` + 1.2° 间隙, 柱状用 `RoundedRectangle` + `GeometryReader`
    按比例给宽度, 都不需要图表库。
- 分桶口径写在 core 的 `BoardStatistics` 里, 与明细共用同一套裁剪:
  - `hourlyBuckets` 切的是**已经被 `dayRange` 裁剪过的片段**, 期望总和按同样的裁剪算法算,
    余数补给小数部分最大的桶, 保证「24 根柱子之和 == 当日总时长」;
  - `dailyBuckets` 直接对每天调用 `UsageStatistics.summary`, 不另写一套跨日逻辑。
- 7 天趋势以**所选日**结束 (不是固定到今天), 翻看历史时趋势跟着走; 高亮也用所选日。
- 分类配色抽到 `CategoryPalette`, 明细、网站排行、看板共用, 避免两套颜色漂移。

**代价**:

- `refresh()` 每 2 秒多查一次 7 天范围的记录 (几百行) 并跑 7 次 summary; 数据量小,
  但记录量大到十万级时要改成缓存或增量查询。
- 看板在最小窗口 (860×580) 下仍需滚动一点; 默认 980×640 刚好放得下, 再往下压就要牺牲卡片内容。
- 自绘图没有 Swift Charts 现成的缩放/选框/无障碍描述, 以后要做交互图表得自己补。

---

## ADR-023: 悬停反馈统一走 HoverHighlight, 地址用系统浏览器打开

**背景**: 用户反馈界面「悬停上去没有交互感」, 以及明细里 Chrome 标签页的地址
既不能复制也没有打开入口.

**决策**:

- 悬停反馈抽成 `Views/HoverSupport.swift` 里的 `HoverHighlight`:
  加 padding 画底色再减同样的 padding, **布局占位不变**, 所以左栏文字不会因为加反馈而整体偏移;
  底色只用语义色 `Color.secondary.opacity(0.075)`, 深浅色模式自动跟随.
- 指针只在**真的能点**的地方变手型 (7 天柱子, 复制 / 打开按钮);
  只是承载右键菜单的行只变底色 —— 手型加右键菜单会让人以为左键也有动作.
- 光标走 push / pop 并带 `depth` 计数, 且只在悬停状态翻转时调用;
  行被整体销毁 (切页 / 换日期) 时 `onDisappear` 兜底收针, 不会把手型卡在指针上.
- 「近 7 天」的柱子改成按钮, 点一下 `model.selectedDate = 那天`, 复用现有的 `didSet → refresh`,
  不新增一套切日逻辑.
- 地址操作收在 `Views/URLButtons.swift` 的 `URLActions` 里, 右键菜单和行内按钮共用:
  - 复制: `NSPasteboard.general` 写纯文本, 按钮图标变对勾 1.2 秒作为反馈;
  - 打开: `NSWorkspace.shared.open`, **只放行 http/https**; 其它 scheme 按钮置灰,
    避免 `file://` 或自定义 scheme 从记录里被误触发.
- 地址文本加 `textSelection(.enabled)` 保留手动选中复制这条路; 显示用尾部省略,
  完整地址放在 tooltip 里 (复制按钮拿到的始终是完整串).
- 「Chrome 标签页」面板背景改成铺满整列 (`maxWidth: .infinity, alignment: .leading`):
  原先按内容宽度收窄, 一条记录时地址只剩两百来像素, 加了按钮更挤.

**代价**:

- 每行多一层背景视图, 左栏几十行、看板十来行, 绘制开销可以忽略.
- 悬停底色是统一的灰, 没有按分类配色; 想更花哨可以以后按行分类上色, 现在刻意不做.
- 打开动作会把浏览器拉到前台, 时迹自己可能因此失去前台 —— 这是预期行为,
  记录会正常切成 Chrome.

## ADR-024: 自记单独一页、单独一张表, 时间轴按渲染区间分列

**背景**: 用户想自己记录「13:00-15:18 学习」这类时间段, 用来对照自动采集到底准不准。
参考图给的是一个 24 小时轴 + 左侧录入表单 + 下方明细。

**决策**:

- **单独一张表 `diary_entry`**（schema v5）, 绝对时刻 `start_at` / `end_at` + 纯文本 `label`,
  **不并进 `app_usage`, 也不复用 `page_category`**:
  - 自动采集是「事实」, 自记是「用户口述」, 两者的统计口径不能混在一起算,
    否则「有效时长」到底信谁就说不清了;
  - `app_usage` 的每一行都有 bundle id、窗口、页面, 自记什么都没有, 硬塞进去会让所有
    现有查询多一层 `WHERE source='manual'`;
  - 存绝对时刻而不是「日期 + 分钟数」, 跨零点的那一段在两天里都能看到, 不用特判.
- **独立页签**而不是塞进明细页: 明细是「对账」的视角, 自记是「写给自己的」, 混在一起两边都变重.
  页签从两栏变三栏, 分段控件宽度 128 → 186.
- **布局算法在 core 里**（`DiaryStatistics.layout`）, 视图只管画:
  - 短事件按 `minimumVisualSeconds = 30 分钟` 撑高 —— 9 分钟在 46pt/小时 的刻度上只有 7 个像素,
    字放不进去, 也点不到;
  - **重叠判断用渲染后的区间**, 不是真实时间: 撑高之后本来不重叠的两条也可能撞上;
  - 互不重叠的事件分成独立「簇」, 簇内才分列. 否则一天里有一处重叠, 整条轴都会缩成两列.
- 块宽上限 340pt: 单列时不让色块铺满整条轴, 太长的一条色块压得整页很重.
- 录入表单**接续**上一段: 添加成功后开始时间 = 这一段的结束, 结束时间顺延一小时.
- 切进本页时开始时间 = **切过来的那一刻**（v0.6.1 调整, 原先是 09:00 或接着当天最后一条）.
  理由是切过来通常就要记刚做完的一段, 给一个固定时刻等于让用户每次都改两次.
  看的是别的日子时仍按老规则播种, 因为「此时此刻」对那一天没有意义.
  时间轴与空轴提示一起跟着开始时间滚, 否则输入框写着 02:20、轴上停在 13:00, 两边对不上.
- 日期跟随顶部工具条的 `selectedDate`, 翻到别的日子就只看那天的自记.

**代价**:

- 自记和自动采集**暂时不对账**: 页面上只有两条独立的时间轴（看板/明细是自动的, 自记是手写的）,
  还没有「你说 2 小时 18 分, 实际 1 小时 55 分」这种比较. 这是下一步.
- 时间轴上的块**视觉高度 ≥ 真实时长**（30 分钟下限）, 9 分钟和 30 分钟看起来一样高,
  精确时长靠块内文字和下方列表给出.
- 块统一用 accent 蓝, 没有按内容上色; 想按「学习/工作/娱乐」上色得先给自记加分类字段, 现在刻意不做.
- 小尺寸截图验收受窗口最小高度限制, 全貌要靠滚动.

## ADR-025: 「开始记录 / 记录结束」钉住草稿, 状态必须离开视图

**背景**: 用户希望点一下按钮就把「此刻」落进时间框, 并且**点过之后切标签页不许再被自动填入覆盖**.
第二句是难点: `MainView` 用 `switch tab` 渲染, 切走会把 `DiaryView` 整棵子树销毁,
`@State` 一样留不住, 正好也是 v0.6.1「切页 = 此刻」得以生效的机制.

**决策**:

- 草稿（开始 / 结束 / 内容）**整体搬进 `AppModel.diaryDraft`**, 视图里不再有 `@State` 存这些.
  留在 `@State` 里就会「切走 = 忘掉」, 和「钉住」的语义直接冲突.
- 两端各带一个 `startPinned` / `endPinned` 标记, 语义是「这一端由用户说了算」:
  - 点按钮 → 写时刻 + 置位;
  - **手动改时间框也算置位**（都是用户的明确指定, 不该区别对待）;
  - 播种时只有「未置位」的那一端才参与默认规则.
- 规则本身抽到 core 的 `DiaryDraftPlanner.seed` / `.markStart`, 视图只把上下文递进去.
  理由和 `DiaryStatistics.layout` 一样: 这类「if 谁优先」的规则最容易在改版时悄悄坏掉,
  放在视图里只能靠人眼回归, 放 core 就能被 `TimeTraceSelfTest` 钉死（本次补了 11 条）.
- 时间统一到分钟（`minutePrecision`）: 输入框只显示到分钟, 库里存到秒会让「框里 02:29、
  数据里 02:29:47」看起来像两回事. 按钮取到的秒数直接抹掉.
- 非今天（翻历史日）时按钮仍然可用, 但钉住值会被「属于哪一天」的检查否掉:
  昨天的 08:00 不能当成今天的开始时间.
- 添加成功后两端**取消钉住**, 开始时间接这一段的结束 —— 连续记下一段时回到自动接续.

**代价**:

- 点「开始记录」后再点一次只是更新时间, 没有「取消」入口; 想回到自动默认得先添加一条或换日期.
- 「记录结束」在翻看历史日时语义含糊（记下的是今天的此刻, 落到历史那一天）,
  目前不给特殊处理, 等有人真这么用再说.
- 草稿只有一份, 没有按日期分别保存: 今天填了一半去看昨天, 今天那份会被昨天的播种值盖掉.

## ADR-026: 改旧记录用原地 UPDATE + 独立编辑弹窗

**背景**: 用户要在已记好的条目上右键改两件事: 「更新到当前时间」和「修改开始 / 结束时间」.

**决策**:

- **原地 UPDATE 而不是「删掉再插一条」**: 删了再插会换 id, 时间轴块的 id 变化会让
  `ForEach` 认为这是另一个块（动画与滚动锚点都会跳）, `created_at` 也会被改成现在,
  以后想做「这条是什么时候记的」就查不到了.
- **编辑用独立 sheet, 不把记录载回左侧表单**: 左表单的按钮叫「添加」, 一旦进入编辑态,
  同一个按钮就得同时表示「新增」和「保存修改」, 用户没法从界面看出现在按下去会发生什么.
  弹窗还有个好处: 编辑中途取消, 左侧正在填的新一段完全不受影响.
- 弹窗里显示「原先 13:00 – 15:18 · 2 小时 18 分」, 改完当场显示新时长:
  改时间最常见的诉求就是「我记错了多少」, 直接把差额摆出来.
- 「更新到当前时间」是**修改结束时间**的快捷方式, 不是新概念:
  它直接复用 `updateDiaryEntry`, 只在 `now > startAt` 时可用, 否则菜单项置灰.
  这样「一直做到现在」不用先弹窗再手填时间.
- 时间仍然抹到分钟（复用 `DiaryDraftPlanner.minutePrecision`）, 与录入侧一致.

**代价**:

- 只能改时间和内容, 不能改「这条属于哪一天」—— 跨零点后改时间会自然落到两天里都能看到
  （按交集的取法本来就支持）, 但没有「挪到明天」这种显式操作.
- 改完不做撤销, 也没有变更历史; 记错了只能再改回来.

## ADR-027: 悬停时间放在色块内部两端

**背景**: 用户希望在时间轴上悬停某条自记时, 能看到这条的准确起止时刻 ——
轴上的刻度只有 3 小时一格, 看色块看不出「到底几点开始、几点结束」.

**决策**:

- 先试了把时刻画在色块**外侧**左右各一个胶囊, 渲染出来两个问题:
  - 左边的落进刻度区（`leftGutter` 只有 64pt, 装着 00:00 这类刻度），灰字和刻度数字糊在一起；
  - 并排两块时，右边的胶囊正好压在相邻那块的字上 —— 而并排恰恰是最需要看清的时候.
- 所以改成画在色块**内部的两端**: 开始贴左、结束贴右, 与用户说的「条的左边 / 右边」一致,
  且永远不会遮挡别的东西、不会被视口裁掉、也不会让块的位置漂移.
- 两种块高分别处理, 保证悬停时信息不减少:
  - 高块（> 30 分钟）: 第一行 = 两个时刻, 第二行 = 「内容 · 时长」;
  - 短块（只有一行）: 一行内三段 `开始 内容 结束`, 内容 `layoutPriority(-1)` 可截断.
- 顺带把滚动锚点从「只跟开始时间」改成「有记录先看记录」: 0.6.1 让开始时间 = 此刻后,
  凌晨切进自记页会定位到凌晨, 一屏空白, 而下方列表明明有六条 —— 比想象中更像丢数据.

**代价**:

- 悬停时色块里的「内容」字号会从 11 掉到 10（给时间腾位置）, 行数也从最多两行变一行.
- 短块悬停时看不到时长（只有两个时刻 + 内容）, 时长要去下方列表看.

## ADR-028: 分类环拆成独立扇区, 几何与命中都放 core

**背景**: 用户希望分类环也有悬停反馈. 原先环是一笔 `Canvas` 画完, 只有一个视图,
既没法让某一段单独动, 也没法知道指针在哪一段上.

**决策**:

- **每个扇区一个 `Shape`**（`DonutArc`）, 只把外移距离放进 `animatableData`.
  换掉 `Canvas` 不是审美问题: `Canvas` 的绘制闭包里改了状态也只会整块重画,
  没有可插值的中间值, 悬停时扇区会「跳」到外侧而不是滑出去.
- **外移而不是加粗**: 12pt 的环加粗到 18pt 会盖住相邻扇区之间那道缝, 看着像两段粘在一起;
  沿半径外移 3.5pt 既读得出「这一段被选中」, 又不动别人的边界.
- **其余三段降到 0.3 不透明度**, 环心文字同步换成被指到那一类的时长和名字（同色）.
  数字仍然在同一个位置, 所以眼睛不用来回找.
- **扇区切分与命中判定放 core**（`CategoryRingLayout.segments` / `.category(at:in:ringWidth:summary:)`）:
  两边必须共用同一套角度（0 在 3 点、顺时针、-90 在正上）, 各算各的必然出现
  「指针在紫色上、高亮的是灰色」这种只能靠肉眼发现、又很难复现的 bug. 放 core 就能被自测钉住.
- **缝里归最近一段**: 相邻扇区留 1.2 度缝（90pt 的环上不到半像素）, 严格判定会在缝上返回 nil,
  表现是「高亮忽然消失」. 用「角距离最近的段」兜底, 缝就不再是死区.
- **0 秒的分类**只在图例里出现: 环上没有它的段, 悬停它时只亮图例行, 不改变环的状态.
- 只有一类占满全天时**不留缝**, 否则正上方那一小段既不属于任何一类、又没别的可看.

**代价**:

- 悬停时环心不再显示当天总量, 要看总量得把鼠标移开; 想要「总量 + 悬停百分比」还得再排一版布局.
- 图例行的点击没有行为（现在只做悬停联动）, 点一下筛明细是下一步.
- 扇区之间 1.2 度的缝在极小尺寸（< 60pt）会被缝吃掉一部分视觉面积.
