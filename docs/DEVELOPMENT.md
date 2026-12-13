# 时迹 TimeTrace — 开发文档

> 面向开发者与接手人: 构建、测试、环境变量、数据库与目录结构。
> 面向用户的介绍见仓库根目录的 [README.md](../README.md)(英文)或 [README_CN.md](../README_CN.md)(中文)。

本地优先的 macOS 前台应用时间记录器。Phase 1 记录前台 APP 使用时长、SQLite 本地持久化、今日/历史统计、菜单栏暂停与恢复;
Phase 2 加入 **Chrome 标签页级记录**(URL/标题/域名/时长)与网站排行;
Phase 3 继续做「看得懂」: **页面与应用的分类**、**看板页**、**自记页**（自己记几点到几点在做什么）、
**设置面板**，以及**把某天导出给 AI 分析、再把结果导回来存库**。

![看板页](images/ui-board.png)

**看板页（默认页）**：总时长 / 已归类 / Chrome 三张指标卡、分类占比环、24 小时活跃柱、
应用与站点排行（按分类着色）、近 7 天趋势。顶部左上角「看板 / 明细」切换。

明细页保留原来的左栏排行与逐条明细：

![明细页](images/ui-detail.png)

Phase 2 的网站排行（真实窗口渲染）：

![网站排行](images/ui-sites.png)

明细左栏的排行可以换成「分段切换」（设置 → 明细 → 左栏排行）：

![左栏分段切换](images/ui-detail-tabs.png)

![设置面板](images/ui-settings.png)

> 明细页的左栏在默认窗口高度下仍需滚动才能看完「页面 Top」与对账行；把窗口拉高即可。
> 看板页在默认 980×640 窗口里刚好放得下，缩小到最小尺寸时需要滚动。

## 当前能力

### Phase 1（应用时长）

- 自动记录前台应用：应用名、Bundle ID、开始/结束时间、有效时长。
- 应用切换立即封口上一条；同一应用重复激活通知不会产生重复行。
- 闲置检测：默认 180 秒无键鼠活动即暂停计时，闲置期间不计入时长；恢复操作后自动继续。
- 睡眠 / 唤醒 / 锁屏 / 解锁：睡眠与锁屏期间不记录，唤醒后等待真实输入再恢复。
- 暂停 / 恢复：通过界面按钮或菜单栏控制，立即停止写库。
- 崩溃恢复：强杀/崩溃后，下次启动按最后心跳（默认 15 秒一次）封口未结束记录。
- 今日统计：有效总时长、按应用聚合与占比、按时长降序、明细表（最新在最上面，进行中标记）。
- 历史统计：日期选择、前后翻页、回到今天；按本地日界裁剪跨日记录。
- 菜单栏常驻：打开主窗口、暂停/恢复、退出。关闭主窗口不退出，后台继续记录。
- 全程离线：不联网、不截图、不监听按键内容，只保存 APP 名称/BundleID/时间。

### Phase 2（Chrome 标签页）

- 记录当前标签页：URL、标题、域名、开始/结束时间、时长；只在 **Chrome 是前台且用户不闲置** 时累加。
- 切标签页/切窗口/Chrome 失焦/进入闲置/睡眠 → 当前标签页立即封口。
- 今日视图「网站排行」：按域名聚合时长与占比(分母是 Chrome 总时长)，并给出该域名下最长的页面标题 Top 5。
- 明细表里 Chrome 行显示 `Chrome — 该时段最久的标签页标题`（系统名 `Google Chrome` 在界面上统一简写为 `Chrome`），选中后可在下方查看该时段逐条标签页；
  每条标签页的地址都能选中复制，右侧另有复制按钮与「打开」（交给默认浏览器）按钮，右键菜单同样有这两项。
- 对账：`Chrome 总时长 = 网站明细 + 间隙 + 未归类`，界面上直接显示这三个数字。
- 间隙带原因：扩展未上报 / 非网页页面(chrome://、扩展页、file:) / 页面信息缺失。
- 隐私不变：只存 URL/标题/域名/时间，不读页面正文、不截图、不联网。

### 分类（Phase 3）

- 分类挂在两处：**页面 URL**（Chrome 里有 URL 的时间，同一域名下可既有学习也有娱乐）和
  **应用本身**（编辑器、聊天、视频客户端这类没有 URL 的时间）。四个值：学习 / 工作 / 娱乐 / 未分类。
- 「今日分类」给出全天四类时长：Chrome 按页面拆，其它应用按应用拆，切换瞬间/未打标落「未分类」。
- **明细记录每一行都能右键**选分类：Chrome 行改该段占时最久的页面，其它应用改应用本身（整天一起变）；
  「按应用」列表同样支持右键。
- **不做自动分类、不在运行时联网**：由人（或人指挥的 coding agent）离线读库打标，契约见
  `docs/classify.md`；App 只负责存、展示、以及右键手改（手改优先，打标不会覆盖）。
- 「网站排行」每行显示该域名下占时最久的那一类，标题下方给出四类时长；
  「页面 Top」与 Chrome 明细里的每条标签页也能右键改分类。

### 看板（Phase 3）

- 顶部左上角「看板 / 明细 / 自记」三页，看板是默认页：先看整体，再进明细逐条对账。
- 鼠标移上去的行、柱子都有淡底色反馈；近 7 天的柱子点一下就切到那一天。
- 看板四块：三张指标卡 + 分类环；24 小时活跃柱（按本地整点分桶，柱之和 == 当日总时长）；
  应用 / 站点排行（按分类着色，灰 = 未分类）；近 7 天趋势（以所选日结束，选中日高亮）。
- **分类环可悬停**：指到某一段，这一段外移、其余变淡，环心换成这一类的时长与名字；
  右侧图例与环双向联动（指图例也会点亮对应扇区）。
- 数字口径与明细页完全一致：都从同一批片段与页面记录算出来，不存在两套统计。
- 全部自绘（`Shape` / `Canvas`），**不引入 Swift Charts 或任何第三方包**。

### 自记（Phase 3）

- 自己记「几点到几点在做什么」，存在独立的 `diary_entry` 表里，和自动采集的应用时长分开算。
- 两个时间框右边各有一个按钮：**「开始记录」**把此刻填进开始时间，**「记录结束」**填进结束时间；
  点过之后图标变成对勾，再点一次就更新为新的此刻。典型流程是点开始 → 去做事 → 回来点结束 → 写内容 → 添加。
- **切进这一页不会再自动写当前时间**: 草稿里填好的开始、结束和内容都原样保留, 切到看板/明细
  再回来也不会变; 只有还没填过时才有默认值 (接在当天最后一条自记之后, 没记录就停在 09:00,
  结束顺延一小时). 想用此刻就点一次「开始记录」或「记录结束」.
- 24 小时时间轴：每 3 小时一个刻度，小时格栅 + 竖虚线；**块高与时长成正比**，
  每块都标出时长（块够高时单独一行，只有一行高时和内容并排，内容过长截断、时长不被挤掉）。
- 短于 30 分钟的事件按 30 分钟的高度显示（46pt/小时的刻度上，再矮就放不下一行字），
  悬停提示会注明「短事件按最小高度显示」，所以看时长请以块里的数字为准。
- 时间上重叠的块自动并排（只缩窄真撞上的那几块，不是整条轴一起缩）。
- **鼠标悬停到块上，块内两端会显示开始与结束时刻**（够高的块第二行仍保留「内容 · 时长」）。
- 下方列出当天全部自记，含「N 条 · 合计 X 小时 Y 分」；行上悬停出现垃圾桶，右键菜单与时间轴上的块也能删。
- 已有记录**右键还能改**：**更新到当前时间**（把结束时间拉到此刻，「一直做到现在」）和
  **修改开始 / 结束时间…**（弹出窗口改开始、结束、内容，并显示原时段与改后时长）。

### 设置（Phase 3）

- 入口: 主窗口右上角齿轮、菜单栏「设置…」。独立小窗，改完立即生效，**只存本机**
  (`UserDefaults`，不动记录数据库)。
- 第一项 **明细 → 左栏排行**:
  - **上下堆叠**(默认, 与 0.6.x 一样): 应用排行与网站排行连着排, 一起滚动;
  - **分段切换**: 左栏顶部多一个「应用 / 网站」切换器, 一次只看一个排行.
  - 没有网站数据(没装扩展/当天没开 Chrome)时不分段, 自动退回上下堆叠.
  - 面板里有一张示意图, 不切过去也能看出两种摆法的差别.

### 导出给 AI 分析 / 把结果导回来（Phase 3）

- **导出**（明细工具条「导出」、菜单栏「导出某天数据…」）：把所选日子的记录写成一份
  `.json`。文件里既有原始数据（应用片段、Chrome 标签页、间隙、自记、已有分类），
  也有**提示词**：说清每张表是什么、`page_gap` 不等于「没在用电脑」、要求返回什么格式。
  整份发给 agent 就行；面板里也能只复制提示词。
- 返回格式是一段一段的 `{"start":"01:00","end":"03:18","label":"…","category":"study","confidence":0.9}`，
  外加 `summary` 与 `highlights`；时间段必须首尾相接、不重叠。
- **导入**（明细工具条「导入」、菜单栏「导入分析结果…」）：粘贴 JSON 或选文件，先校验并预览
  （哪一天、几段、合计多久、四类分布、逐段列表、警告），确认后才写库。
  支持 `HH:mm` / `HH:mm:ss` / `24:00` / RFC3339，容忍 ```json 围栏与中文分类；
  时间重叠、超出当天、缺 `day` 一律拒绝，不会把库写成两套账。
- 分析结果存 `analysis_run`（批次 + 原始 JSON）与 `analysis_interval`（每段），
  **暂时不在界面显示**——先把数据结构与校验做对，展示留到下一步。
- 「填入示例」可以先看看标准返回长什么样，不用等 agent。

![导出弹窗](images/ui-export.png)

![导入弹窗](images/ui-import.png)

![导入预览](images/ui-import-preview.png)

## 环境要求

- macOS **14.0+**（开发与验收机：macOS 14.4.1 arm64）。
- **Command Line Tools**（Swift 5.10）。不需要安装 Xcode，也不使用 xcodebuild。
- 系统自带 libsqlite3；无任何第三方 Swift 包。

## 构建

```bash
./build.sh          # 等价于 make
```

产物：项目根目录的 `TimeTrace.app`（ad-hoc 签名，带 `AppIcon.icns`），并自动同步一份到 `/Applications/时迹.app`
（部署目标固定在 14.0）。装在 `/Applications` 的那份才会出现在**启动台**、**聚焦（Cmd+Space 搜「时迹」）**
和「应用程序」列表里；项目里的那份留给自测脚本按路径调用。

> 安装副本的**目录名叫 `时迹.app`**，内部可执行文件仍叫 `TimeTrace`、bundle id 不变：
> 聚焦/启动台按文件名匹配中文最稳，试过只加 `zh_CN.lproj` 本地化字符串，`kMDItemDisplayName`
> 依旧停在 `TimeTrace`，搜「时迹」搜不到。

```bash
INSTALL_APP=0 ./build.sh     # 只产构建产物，不装到 /Applications（CI/自测用）
./install-app.sh            # 单独把现有构建产物同步到 /Applications（幂等）
```

## 运行

```bash
open -a "时迹"         # 从 /Applications 启动（推荐）
open TimeTrace.app    # 或直接跑项目里的构建产物
```

- 启动台里点「时迹」、聚焦里搜「时迹」都能启动；也可以从菜单栏图标进入主窗口。
- 两份副本共用同一个 bundle id、数据库与 socket，所以有**单实例守卫**：第二个实例会激活已有窗口后退出，
  不会双写数据（见 DECISIONS.md ADR-019）。
- 本机构建产物没有 quarantine 属性，通常直接可运行；若被 Gatekeeper 拦下：

```bash
xattr -dr com.apple.quarantine TimeTrace.app
```

- 首次启动会在 `~/Library/Application Support/com.timetrace.TimeTrace/` 创建数据库与日志。
- 关闭主窗口后菜单栏图标仍常驻，记录不中断；点菜单栏「打开主窗口」可恢复界面。
- 退出请用菜单栏「退出时迹」或 `kill -TERM <pid>`；正常退出会封口当前记录。

## Chrome 标签页记录（Phase 2，可选）

Phase 2 的标签页记录需要一次性手动安装 Chrome 扩展。**不装也能用**，只是没有网站排行，
Chrome 的使用会全部算作「扩展未上报」间隙。

```bash
./build.sh            # 产出 TimeTrace.app（内含 TimeTraceNativeHost），并装到 /Applications
./install-host.sh     # 写 Chrome 的 Native Messaging host 清单（可重复执行）
open -a "时迹"   # 时迹要在运行
```

然后：

1. Chrome 打开 `chrome://extensions`，右上角开启「开发者模式」
2. 「加载已解压的扩展程序」→ 选择 `chrome-extension/` 目录
3. 确认扩展 ID 是 `dfdhmnbnckefaeeiiphdblpenkmignkj`（host 清单与代码都写死了这个 ID）
4. 启用扩展，**完全退出 Chrome（Cmd+Q）后重新打开**
5. 浏览几个网页、切几个标签页 → 时迹「网站排行」出现域名即成功

细节与排错见 [chrome-extension/README.md](../chrome-extension/README.md)。

> 改了扩展源码要 `npm --prefix chrome-extension run build`，Chrome 读的是 `dist/background.js`。
> `install-host.sh` 写进清单的 `path` **优先指向 `/Applications/时迹.app` 里的 host**（没有安装副本时
> 退回项目里的 `TimeTrace.app`）。这样重建项目不会出现 host 二进制的空档，也不用因为移动项目目录而重跑。

## 测试

```bash
./test.sh           # 128 个自测用例（状态机 / 统计 / SQLite / 标签页 / 分类 / 看板 / 自记 / 设置 / 导出导入 / 本地化）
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
| `TIMETRACE_TEST_ACTIVE_AT` | N 秒后调用 `engine.tick(idleSeconds: 0)`，模拟闲置轮询发现「恢复活动」 |
| `TIMETRACE_TEST_IDLE_AT` | N 秒后调用 `engine.tick(idleSeconds: 阈值)`，模拟闲置轮询发现「已闲置」 |
| `TIMETRACE_TEST_FREEZE_IDLE=1` | 不启动真实的 5 秒闲置 Timer，闲置状态只由上面两个钩子驱动 |
| `TIMETRACE_SOCKET_PATH` | 覆盖标签页 socket 路径（host 与 App 必须一致） |
| `TIMETRACE_LOG_DISABLED=1` | 不写日志文件 |
| `TIMETRACE_SNAPSHOT_PATH` | 启动 2 秒后把真实主窗口渲染成 PNG（验收截图）；**写盘后自动退出** |
| `TIMETRACE_SNAPSHOT_DAY_OFFSET` | 截图前把界面切到 N 天前（验收历史页） |
| `TIMETRACE_SNAPSHOT_TAB` | 截图时打开哪一页：`board` / `detail` / `diary` |
| `TIMETRACE_SNAPSHOT_WINDOW` | 截哪个窗口：缺省主窗口，`settings` 设置面板，`export` / `import` 两个数据弹窗 |
| `TIMETRACE_EXPORT_PATH` | 无界面导出：启动后把所选日期的数据包写到这个路径并退出（验收用） |
| `TIMETRACE_RANKING_LAYOUT` | 临时覆盖明细左栏排行形态（`tabs` / `stacked`），**不写偏好** |

示例：

```bash
TIMETRACE_TEST_MODE=1 TIMETRACE_DB_PATH=/tmp/tt.sqlite3 \
  ./TimeTrace.app/Contents/MacOS/TimeTrace
```

假 Native Messaging 客户端（不装 Chrome 也能验链路，要求 Chrome 在前台）：

```bash
# 终端 A：用临时库和临时 socket 启动时迹
TIMETRACE_TEST_MODE=1 TIMETRACE_DB_PATH=/tmp/tt-p2.sqlite3 \
TIMETRACE_SOCKET_PATH=/tmp/tt-p2.sock \
  ./TimeTrace.app/Contents/MacOS/TimeTrace

# 终端 B：灌入 3 个标签页事件，最后发 window-blur
node scripts/fake-native-client.mjs \
  --host ./TimeTrace.app/Contents/MacOS/TimeTraceNativeHost \
  --socket /tmp/tt-p2.sock
# 验证 host 的 origin 校验：加 --bad-origin，期望退出码 3
# 只发一条事件（验证闲置封口）：加 --single
```

## 数据与隐私

- 数据库：`~/Library/Application Support/com.timetrace.TimeTrace/timetrace.sqlite3`
- 日志：同目录 `timetrace.log`（只含应用切换/状态/错误，不含输入内容）
- 标签页 socket：同目录 `timetrace-tabs.sock`（权限 0600，只在本机文件系统，不监听端口）
- 表：`app_usage`、`monitor_session`、`meta`（Phase 1）；`page_usage`、`page_gap`（Phase 2）；
  `page_category`、`app_category`（Phase 3，页面分类 + 应用分类）；`diary_entry`（Phase 3，自记）；
  `analysis_run`、`analysis_interval`（Phase 3，导入的 AI 分析结果，含原始 JSON）
- schema 版本：`PRAGMA user_version = 6`，每次升级只新增表/列，老数据原样保留，
  `page_usage.url_key` 在启动时幂等回填
- 时间统一 ISO8601 UTC 存储，展示时转本地时区；跨日查询用本地日界换算，不做字符串截断。
- 隐私红线：不采集键鼠内容、不截图、不读页面正文、不联网上传。
  **导出的 JSON 例外地含有 URL 与页面标题**（这是让 AI 分析的必要信息），
  它是你手动写出的本地文件，发给谁、传到哪由你决定。
- Chrome 扩展权限只有 `tabs` / `nativeMessaging` / `storage`，没有 `history` / `cookies` / `webRequest`。

## 目录结构

```
Package.swift               SPM 工程定义（core 库 + app + native host + 自测执行器）
build.sh / Makefile         构建并组装 TimeTrace.app（含 TimeTraceNativeHost），默认同步到 /Applications
install-app.sh              把项目里的构建产物装到 /Applications（幂等，供启动台/聚焦索引）
test.sh                     运行自测
install-host.sh             写 Chrome Native Messaging host 清单（幂等）
Sources/TimeTraceCore/      无 UI 的核心：SQLite/schema 迁移、两个状态机、页面统计、事件协议
Sources/TimeTrace/          AppKit + SwiftUI 外壳：窗口、菜单栏、视图、标签页 socket 服务端
Sources/TimeTraceNativeHost/ Chrome 拉起的 stdio host：origin 校验 + 帧解析 + 转发
Sources/TimeTraceSelfTest/  自测执行器
chrome-extension/           MV3 扩展（src/ 源码、dist/ 编译产物、README 说明）
Resources/AppIcon.icns      app 图标（由脚本生成，已提交；缺失时构建会自动重画）
scripts/                    验收脚本（假 Native Messaging 客户端）与图标脚本（make-icon.sh / 矢量方案 / 去水印 / 裁图入画布）
Tests/                      已移除（CLT 无 XCTest，见 ADR-009）
docs/design.md              架构、状态机、数据库、时序
docs/images/                真实界面截图（ui-board 看板 / ui-detail 明细 / ui-sites 网站排行 / ui-diary 自记 /
                            ui-diary-edit 自记编辑弹窗 / ui-settings 设置 / ui-detail-tabs 左栏分段 /
                            ui-export 导出 / ui-import 导入 / ui-import-preview 导入预览 / ui-today、ui-history 旧版）
```

## 文档

- 架构与状态机：[docs/design.md](design.md)
- 决策记录：[DECISIONS.md](../DECISIONS.md)
- 接手说明：[AGENTS.md](../AGENTS.md)
- 进度与下一步：[ROADMAP.md](../ROADMAP.md) / [TASKS.md](../TASKS.md)
- 最近一次收工状态：[HANDOFF.md](../HANDOFF.md)
- 验收报告：[REPORT.md](../REPORT.md)
- 变更记录：[CHANGELOG.md](../CHANGELOG.md)

## 已知限制

### Phase 1

- 崩溃最多丢失一个心跳间隔（默认 15 秒）的时长；<1 秒片段直接丢弃。
- 时迹自身的使用不计入统计；切到时迹会结束上一条记录。
- 闲置阈值暂固定 180 秒（仅测试可用环境变量覆盖）；设置面板已立起来（v0.7.0，首个设置项是左栏排行形态），
  阈值可调排在后面。
- 暂停状态不跨重启保留（重启后默认运行）。
- ad-hoc 签名，未做公证；跨机器分发需要自行签名/公证。

### Phase 2

- **只支持 Chrome**（含 beta/canary 的 bundle id 判定），Safari/Firefox/Edge 不记录标签页。
- 标签页时长只在「Chrome 前台 + 不闲置 + 未暂停」时累加；切到别的应用立刻停，所以标签页时长
  之和通常小于 Chrome 的应用时长，差额被划分为未归类。
- 扩展没装、被禁用、service worker 被回收期间，Chrome 的时间只能记成「扩展未上报」间隙。
- Chrome 使用多窗口时，失焦窗口的标签页不累加；重新聚焦后从当下重新开片段。
- 标签页边界取自浏览器事件时间戳，与 App 收到时刻有几毫秒差；远小于 1 秒噪声阈值。
- `install-host.sh` 写入的 host 路径优先指向 `/Applications/时迹.app`（未安装时退回项目内副本）。
- 未安装的扩展不影响应用计时；这是刻意的降级设计。

### Phase 3

- **分类不做自动化**：App 不联网、不调模型，未打标的页面/应用一律算「未分类」；
  打标要人（或人指挥的 coding agent）离线读库写入，契约见 `docs/classify.md`。
- **自记与自动采集分开算**：`diary_entry` 不参与「今日总时长」与四类分类，
  两者目前没有并排对账视图。
- **自记块高不严格等于时长比例**：短于 30 分钟的事件按最小高度画（再矮放不下一行字），
  悬停提示会注明；具体时长看块里的数字。
- 自记只支持单日 24 小时轴，没有跨零点、跨天的记录形式。
- **设置只有一项**（明细左栏排行形态）；闲置阈值仍固定 180 秒，登录时启动、保留天数未做。
- 看板趋势只有 7 天窗口；分类环图例可悬停联动，但点击图例暂时没有行为。
- 明细左栏在默认窗口高度下仍需滚动才能看完「页面 Top」与对账行，窗口不记忆尺寸。
- **导入的分析结果只存不显示**：`analysis_run` / `analysis_interval` 有数据，但看板与明细都没读它；
  同一天重复导入会多一个批次，界面上还没有「选哪一批」的入口。
- 导出会按「页面太多」截断（保留占时最久的 400 条、间隙 200 条），并报出省略条数；
  被省掉的短页面不会进入分析。
