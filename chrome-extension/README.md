# 时迹 Chrome 扩展（Phase 2）

把 Chrome **当前活动标签页**的 URL、标题、域名、切换时间发给本机时迹 App。

只记这些。不读页面正文、不读表单、不截图、不读 cookie/history、不联网。

## 它上报什么

| 字段 | 示例 |
| --- | --- |
| `type` | `tab-activated` / `tab-updated` / `window-focus` / `window-blur` / `startup` |
| `tabId` / `windowId` | `123` / `1` |
| `url` | `https://news.ycombinator.com/item?id=1` |
| `title` | `Hacker News` |
| `domain` | `news.ycombinator.com`（去掉 `www.`，小写） |
| `ts` | `2026-12-12T15:09:02.888Z` |

只有 `http/https` 页面会进「网站排行」。`chrome://`、扩展页、`about:`、`file:` 等只记为间隙。

## 安装（手动，一次性）

前置：先构建并安装 host，否则扩展连不上 App。

```bash
cd ..                 # 回到项目根目录
./build.sh            # 产出 TimeTrace.app（含 TimeTraceNativeHost）
./install-host.sh     # 写 Chrome 的 Native Messaging host 清单
open TimeTrace.app    # 时迹要在运行，才收得到标签页事件
```

然后加载扩展：

1. Chrome 地址栏打开 `chrome://extensions`
2. 右上角打开「开发者模式」
3. 点「加载已解压的扩展程序」，选择本目录 `chrome-extension/`
4. 确认卡片上的 ID 是 `dfdhmnbnckefaeeiiphdblpenkmignkj`
   - 如果 ID 不是这个，说明 `manifest.json` 的 `key` 被改过。host 的 `allowed_origins`
     和 `ChromeIntegration.swift` 都写死了这个 ID，对不上就连不通。
5. 启用扩展
6. **完全退出 Chrome（Cmd+Q）再打开**，让 Chrome 重新读取 host 清单
7. 浏览几个网页、切 3 个标签页，时迹主窗口「网站排行」出现域名即成功

## 验证是否在跑

- 时迹窗口「网站排行」有域名和标题 Top 5。
- 时迹日志 `~/Library/Application Support/com.timetrace.TimeTrace/timetrace.log`
  出现 `开始记录标签页：...` / `结束标签页：...`。
- 扩展排错：`chrome://extensions` → 本扩展「Service Worker」→ 控制台。

## 排错

| 现象 | 原因 / 处理 |
| --- | --- |
| 网站排行一直显示「扩展未上报」 | host 清单没装或 App 没运行。跑 `./install-host.sh`，确认 `TimeTrace.app` 在跑，然后 Cmd+Q 重启 Chrome |
| 扩展卡片报红 / Service Worker 报 `Specified native messaging host not found` | host 清单缺失，或清单里 `path` 指向的 `.app` 被移动了。重跑 `./install-host.sh`（它按当前路径重写） |
| 报 `Access to the specified native messaging host is forbidden` | 扩展 ID 与 `allowed_origins` 不一致。检查第 4 步 |
| 有域名但时长明显偏小 | Chrome 不是前台、或用户处于闲置、或时迹被暂停。这三种情况按设计都不累加 |
| 切标签页没变化 | service worker 会被 Chrome 挂起，属正常；下次事件或唤醒会自动重连并补发 |

## 开发

只有 TypeScript 编译，不用打包器：

```bash
npm install        # 只装 typescript
npm run build      # src/ -> dist/
npm run watch      # 改 src 自动编译
```

- `src/background.ts` — 事件监听、Native Messaging 连接与重连、状态持久化
- `src/chrome.d.ts` — 手写的 Chrome API 类型子集（不引 `@types/chrome`，避免多余依赖）
- `dist/background.js` — **要提交**，加载扩展时 Chrome 直接读它

改完 `src` 记得 `npm run build`，否则 Chrome 跑的还是旧 `dist`。

## 可靠性设计

- service worker 会被回收：当前标签页状态写 `chrome.storage.session`，唤醒后先补发一次。
- Native Messaging 断线（时迹重启、Chrome 回收）指数退避重连，1s → 30s 封顶。
- 时迹没运行时 host 会静默丢弃并限频打 stderr，扩展不崩、不堆积。
- 同一页面重复上报只更新标题，不产生新片段（去重在 App 侧 `TabMonitor`，扩展侧也做了一层）。

## 权限说明

`permissions` 只有 `tabs`（读标签页 URL/标题）、`nativeMessaging`（连本机 host）、
`storage`（存当前标签页状态）。没有 `history`、`cookies`、`webRequest`、`scripting`。

`tabs` 权限会在扩展详情里显示「读取您的浏览记录」——它读的是标签页元信息，
不是历史记录库；这是 Chrome 权限文案的粒度问题，代码里没有调用 `chrome.history`。
