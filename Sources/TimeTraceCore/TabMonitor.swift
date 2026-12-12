import Foundation

/// 标签页监控状态机。
///
/// 输入：Chrome 扩展经 Native Messaging → host → Unix socket 送来的 `TabEvent`。
/// 累加条件：**Chrome 是前台应用且未闲置**——直接复用 `MonitorEngine` 的判定
/// （通过注入闭包读取 `engine.isRecordingChrome`），不另写一套前台/闲置逻辑。
///
/// 时间语义：
/// - 标签页片段用事件里的 `ts` 作为边界（浏览器侧时间，同机）；
///   引擎状态变化（失焦/闲置/暂停/睡眠）则用引擎给出的精确结束时间封口，
///   闲置回溯封口时标签页与 app_usage 的结束点保持一致。
/// - 与 Phase 1 一致：<1 秒的片段丢弃（快速切标签页噪声）。
/// - 非 http/https 页面、扩展没上报、页面信息缺失的时间不写 page_usage，
///   而是写 `page_gap`，用于和 Chrome 的 app_usage 对账。
public final class TabMonitor {
    // MARK: 外部装配（AppDelegate 注入，测试可替换）

    /// Chrome 是否正在被记录（引擎：running 且前台是 Chrome）。
    public var isChromeForeground: () -> Bool = { false }
    /// 引擎刚刚封口的 Chrome 片段结束时间；用于闲置回溯封口对齐。
    public var chromeSegmentEnd: () -> Date? = { nil }
    /// 当前 Chrome 的 app_usage 行 id，写入 page_usage.app_usage_id。
    public var currentAppUsageID: () -> Int64? = { nil }

    // MARK: 状态

    public private(set) var knownPage: TabPage?
    public private(set) var isRecording: Bool = false

    /// 当前页面的归一化 URL key，供 MonitorEngine 判「Chrome 还是同一个页面」。
    /// 用 `knownPage`（最后一次上报）而不是 `openPage`：引擎在切回前台的瞬间就要判定，
    /// 那时标签页段还没重新打开。
    public var currentPageURLKey: String? {
        guard let page = knownPage else { return nil }
        return PageURLKey.normalize(page.url)
    }

    private struct ClosedPageInfo {
        let id: Int64
        let urlKey: String
        let startedAt: Date
        let endedAt: Date
    }

    private struct KnownTab {
        let tabId: Int
        let windowId: Int
        let page: TabPage?
        let unsupportedReason: String?
    }

    private struct OpenPage {
        let id: Int64
        let tab: KnownTab
        var page: TabPage
        let startedAt: Date
    }

    private struct OpenGap {
        let id: Int64
        let reason: String
        let startedAt: Date
    }

    private let database: TimeTraceDatabase
    private let clock: TimeSource
    private let logger: FileLogger?

    private var pending: KnownTab?
    private var chromeWindowFocused = true
    private var openPage: OpenPage?
    private var openGap: OpenGap?
    private var lastBoundary: Date?
    /// 刚刚封口的页面段。只有它可能被接续；一旦中间出现别的页面或 page_gap 就清空。
    private var lastClosedPage: ClosedPageInfo?

    public init(database: TimeTraceDatabase,
                clock: TimeSource = SystemTimeSource(),
                logger: FileLogger? = nil) {
        self.database = database
        self.clock = clock
        self.logger = logger
    }

    // MARK: - 事件入口

    public func handle(_ event: TabEvent) {
        let now = clock.now
        let ts = min(event.ts, now)

        switch event.type {
        case .windowBlur:
            chromeWindowFocused = false
            closeCurrent(at: ts, now: now)
            log("Chrome 窗口失焦，封口标签页")
            return
        case .windowFocus, .tabActivated, .startup:
            chromeWindowFocused = true
        case .tabUpdated:
            break
        }

        let (page, reason) = event.page()
        let known = KnownTab(tabId: event.tabId,
                             windowId: event.windowId,
                             page: page,
                             unsupportedReason: reason)

        // 同一个标签页、同一个 URL：只更新标题，不拆片段。
        if let open = openPage, isSamePage(open, known) {
            if let page, page.title != open.page.title {
                openPage?.page = page
                knownPage = page
                do {
                    try database.updatePageTitle(id: open.id, title: page.title)
                } catch {
                    log("更新页面标题失败：\(error)", tag: "ERROR")
                }
            }
            pending = known
            return
        }

        // 同一个“不可统计”页面重复上报：保持 gap，不重复写。
        if openGap != nil, isSameUnsupported(known), pending?.unsupportedReason == known.unsupportedReason {
            pending = known
            return
        }

        // 标签页/URL 变化：先封口旧片段，再按当前前台状态开新片段。
        pending = known
        closeCurrent(at: ts, now: now)
        guard isChromeForeground() else { return }
        openForPending(at: ts, now: now)
    }

    /// 引擎状态变化（前台应用切换 / 闲置进入或恢复 / 暂停 / 睡眠 / 锁屏 / 恢复）。
    public func contextDidChange() {
        let now = clock.now
        guard isChromeForeground() else {
            if openPage != nil || openGap != nil {
                // 优先用引擎封口 Chrome 的精确时间（闲置时是 now - idleSeconds）。
                let end = min(chromeSegmentEnd() ?? now, now)
                closeCurrent(at: end, now: now)
            }
            return
        }
        guard chromeWindowFocused else { return }
        if openPage == nil, openGap == nil {
            openForPending(at: now, now: now)
        }
    }

    /// 正常退出：封口当前标签页/间隙。
    public func shutdown() {
        let now = clock.now
        closeCurrent(at: now, now: now)
        log("标签页监控已停止")
    }

    /// 启动时封口上次崩溃/强杀留下的未结束页面与间隙（按最后心跳，与 app_usage 一致）。
    public func sealOrphanedSegments(now: Date? = nil) {
        let now = now ?? clock.now
        let heartbeat = (try? database.metaDate("heartbeat_at")) ?? nil
        let seal = min(heartbeat ?? now, now)
        do {
            let pages = try database.openPages()
            for page in pages {
                let end = max(min(seal, now), page.startedAt)
                let seconds = Int(max(0, end.timeIntervalSince(page.startedAt)).rounded())
                if seconds < 1 {
                    try database.deletePage(id: page.id)
                } else {
                    try database.closePage(id: page.id, endedAt: end, durationSeconds: seconds)
                }
            }
            let gaps = try database.openGaps()
            for gap in gaps {
                let end = max(min(seal, now), gap.startedAt)
                let seconds = Int(max(0, end.timeIntervalSince(gap.startedAt)).rounded())
                if seconds < 1 {
                    try database.deleteGap(id: gap.id)
                } else {
                    try database.closeGap(id: gap.id, endedAt: end, durationSeconds: seconds)
                }
            }
            if !pages.isEmpty || !gaps.isEmpty {
                log("启动封口 \(pages.count) 条未结束页面、\(gaps.count) 条间隙，时间 \(Timestamp.string(from: seal))")
            }
        } catch {
            log("启动封口页面失败：\(error)", tag: "ERROR")
        }
    }

    // MARK: - 内部

    private func isSamePage(_ open: OpenPage, _ known: KnownTab) -> Bool {
        guard let page = known.page else { return false }
        return open.tab.tabId == known.tabId
            && open.tab.windowId == known.windowId
            && open.page.url == page.url
    }

    private func isSameUnsupported(_ known: KnownTab) -> Bool {
        guard let pending else { return false }
        return pending.tabId == known.tabId
            && pending.windowId == known.windowId
            && pending.page == nil
            && known.page == nil
    }

    private func clampStart(_ date: Date, now: Date) -> Date {
        let base = max(date, lastBoundary ?? date)
        return min(base, now)
    }

    private func openForPending(at date: Date, now: Date) {
        guard isChromeForeground(), chromeWindowFocused else { return }
        let start = clampStart(date, now: now)
        let appUsageID = currentAppUsageID()

        if let page = pending?.page {
            // 写入时接续：同一个 URL、空隙够小就把刚封口的那条重新打开，
            // 不新写一行。与 MonitorEngine 的 app 段接续用同一个阈值。
            if let reused = tryReuseLastPage(page: page, at: start) {
                openPage = OpenPage(id: reused.id, tab: pending!, page: page, startedAt: reused.startedAt)
                openGap = nil
                knownPage = page
                isRecording = true
                lastBoundary = start
                log("接续标签页：\(page.domain) — \(page.title ?? page.url)（空隙计入时长）")
                return
            }
            do {
                let id = try database.insertOpenPage(
                    appUsageID: appUsageID,
                    url: page.url,
                    title: page.title,
                    domain: page.domain,
                    host: page.host,
                    startedAt: start,
                    createdAt: now
                )
                openPage = OpenPage(id: id, tab: pending!, page: page, startedAt: start)
                openGap = nil
                knownPage = page
                isRecording = true
                lastBoundary = start
                log("开始记录标签页：\(page.domain) — \(page.title ?? page.url)")
            } catch {
                log("写入标签页失败：\(error)", tag: "ERROR")
            }
        } else {
            let reason = pending?.unsupportedReason ?? PageGapReason.noTabEvent.rawValue
            openGap(reason: reason, at: start, now: now, appUsageID: appUsageID)
        }
    }

    /// 把刚封口的同 URL 页面段重新打开。任一侧拿不到归一化的 url_key 就不接续，
    /// 免得把「不知道是什么页面」的时间错算成当前页面。
    private func tryReuseLastPage(page: TabPage, at start: Date) -> ClosedPageInfo? {
        guard let last = lastClosedPage else { return nil }
        let urlKey = PageURLKey.normalize(page.url)
        guard last.urlKey == urlKey else { return nil }

        let gap = start.timeIntervalSince(last.endedAt)
        guard gap >= RecordContinuity.minReuseGap,
              gap <= RecordContinuity.maxReuseGap else { return nil }

        guard (try? database.reopenPage(id: last.id)) != nil else { return nil }
        lastClosedPage = nil
        return last
    }

    private func openGap(reason: String, at date: Date, now: Date, appUsageID: Int64?) {
        // 中间出现 page_gap 就跨不过去了：那段未知时间有自己的行，
        // 若还接续旧页面，会和 gap 在时间上重叠、重复计数。
        lastClosedPage = nil
        do {
            let id = try database.insertOpenGap(
                appUsageID: appUsageID,
                startedAt: date,
                reason: reason,
                createdAt: now
            )
            openGap = OpenGap(id: id, reason: reason, startedAt: date)
            isRecording = false
            lastBoundary = date
            let display = PageGapReason(rawValue: reason)?.displayName ?? reason
            log("标签页间隙：\(display)")
        } catch {
            log("写入页面间隙失败：\(error)", tag: "ERROR")
        }
    }

    private func closeCurrent(at endDate: Date, now: Date) {
        if let page = openPage {
            let end = min(max(endDate, page.startedAt), now)
            let seconds = Int(max(0, end.timeIntervalSince(page.startedAt)).rounded())
            do {
                if seconds < 1 {
                    try database.deletePage(id: page.id)
                    lastClosedPage = nil      // 这一段已不存在，不能作为接续候选
                    log("丢弃 <1s 标签页：\(page.page.domain)")
                } else {
                    try database.closePage(id: page.id, endedAt: end, durationSeconds: seconds)
                    // 只记住刚封口的这一段。之后若出现别的页面或 page_gap，会立刻清空。
                    lastClosedPage = ClosedPageInfo(
                        id: page.id,
                        urlKey: PageURLKey.normalize(page.page.url),
                        startedAt: page.startedAt,
                        endedAt: end
                    )
                    log("结束标签页：\(page.page.domain) \(seconds)s")
                }
            } catch {
                log("结束标签页失败：\(error)", tag: "ERROR")
            }
            lastBoundary = end
            openPage = nil
        }

        if let gap = openGap {
            let end = min(max(endDate, gap.startedAt), now)
            let seconds = Int(max(0, end.timeIntervalSince(gap.startedAt)).rounded())
            do {
                if seconds < 1 {
                    try database.deleteGap(id: gap.id)
                } else {
                    try database.closeGap(id: gap.id, endedAt: end, durationSeconds: seconds)
                }
            } catch {
                log("结束页面间隙失败：\(error)", tag: "ERROR")
            }
            lastBoundary = end
            openGap = nil
        }

        isRecording = false
    }

    private func log(_ message: String, tag: String = "INFO") {
        logger?.log(message, tag: tag)
    }
}
