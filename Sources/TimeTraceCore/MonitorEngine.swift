import Foundation

/// 监控核心状态机。
///
/// 设计要点（详见 docs/design.md）：
/// - **前台应用状态机**与**闲置状态机**互相独立，只在"是否可以记录"这一层汇合。
/// - 只有状态变化才写 app_usage；唯一的周期写入是 meta 心跳（默认 15 秒一次，单行），
///   用于崩溃后封口，绝不按秒写业务表。
/// - 时长优先用单调时钟，墙钟只用于展示与跨日裁剪，并对墙钟回拨/睡眠跳变做钳制。
/// - 本类在主线程/单线程使用（AppKit 通知 + 一个 5 秒 Timer），内部不再加锁。
public final class MonitorEngine {
    /// 最近一次被关闭的 app 片段。TabMonitor 用它把标签页片段封口到
    /// 与 Chrome 的 app_usage 完全相同的结束时间（闲置回溯封口时尤其重要）。
    public struct ClosedSegmentInfo: Equatable, Sendable {
        public let app: AppIdentity
        public let endedAt: Date
        public let durationSeconds: Int
        public let reason: String
    }

    // 对外只读状态
    public private(set) var status: MonitorStatus = .running
    public private(set) var currentApp: AppIdentity?
    public private(set) var lastIdleSeconds: Double = 0
    public private(set) var isRunning = false
    public private(set) var lastClosedSegment: ClosedSegmentInfo?

    /// 记录上下文变化（前台应用/闲置/暂停/睡眠/锁屏/片段开关）时回调。
    /// TabMonitor 订阅它来开/封标签页片段。默认 nil，自测不受影响。
    public var onContextChange: (() -> Void)?

    public var currentSegmentID: Int64? { openSegment?.id }

    /// 是否正在记录 Chrome（状态机判定，TabMonitor 直接复用，不另写一套）。
    public var isRecordingChrome: Bool {
        isRunning && status == .running && ChromeIntegration.isChrome(currentApp)
    }

    /// 当前页面的归一化 URL key。AppDelegate 接到 TabMonitor 上。
    /// 只有 Chrome 需要它做「同一个 URL」判定；返回 nil 时不接续，避免错合并。
    public var currentPageURLKey: (() -> String?)?

    public let idleThreshold: Double
    public let heartbeatInterval: Double

    private struct OpenSegment {
        let id: Int64
        let app: AppIdentity
        let startedAt: Date
        let monoStart: UInt64
        /// 接续上一条得来的段：关闭时不能再被「<1 秒噪声」规则误删。
        let isReused: Bool
    }

    private let database: TimeTraceDatabase
    private let clock: TimeSource
    private let logger: FileLogger?

    private var openSegment: OpenSegment?
    private var pendingApp: AppIdentity?
    private var userPaused = false
    private var idle = false
    private var asleep = false
    private var locked = false

    private var sessionID: Int64?
    private var accumulatedPausedSeconds: Int = 0
    private var pauseStartedAt: Date?
    private var lastHeartbeatAt: Date = .distantPast

    public init(database: TimeTraceDatabase,
                clock: TimeSource = SystemTimeSource(),
                idleThreshold: Double = 180,
                heartbeatInterval: Double = 15,
                logger: FileLogger? = nil) {
        self.database = database
        self.clock = clock
        self.idleThreshold = max(1, idleThreshold)
        self.heartbeatInterval = max(1, heartbeatInterval)
        self.logger = logger
    }

    // MARK: - 生命周期

    /// 启动：封口上次异常退出的记录，开一个新的 monitor_session，并立即尝试记录当前前台应用。
    public func bootstrap(frontmost: AppIdentity?, idleSeconds: Double) {
        guard !isRunning else { return }
        let now = clock.now
        sealOrphans(now: now)

        do {
            sessionID = try database.startMonitorSession(at: now)
        } catch {
            log("创建 monitor_session 失败：\(error)", tag: "ERROR")
        }

        isRunning = true
        lastIdleSeconds = idleSeconds
        idle = idleSeconds >= idleThreshold
        pendingApp = recordable(frontmost)
        writeHeartbeat(now)
        recompute()
        if !idle { startSegmentIfPossible() }
        log("监控启动：前台=\(frontmost?.name ?? "无")，闲置=\(String(format: "%.1f", idleSeconds))s，阈值=\(Int(idleThreshold))s")
        notifyContextChange()
    }

    /// 正常退出：结束当前片段、结束会话、刷新 WAL。
    public func shutdown() {
        guard isRunning else { return }
        defer { notifyContextChange() }
        let now = clock.now
        closeCurrent(at: now, reason: "quit")
        if let pauseStartedAt {
            accumulatedPausedSeconds += Int(max(0, now.timeIntervalSince(pauseStartedAt)).rounded())
            self.pauseStartedAt = nil
        }
        if let sessionID {
            do {
                try database.finishMonitorSession(id: sessionID,
                                                  at: now,
                                                  pausedSeconds: accumulatedPausedSeconds,
                                                  note: "正常退出")
            } catch {
                log("结束 monitor_session 失败：\(error)", tag: "ERROR")
            }
        }
        sessionID = nil
        isRunning = false
        try? database.setMeta("active_segment_id", "")
        writeHeartbeat(now)
        database.checkpoint()
        log("监控已停止（正常退出）")
    }

    // MARK: - 前台应用状态机

    /// NSWorkspace 激活通知入口。传入 nil 表示"没有可记录的前台应用"。
    public func noteFrontmost(_ app: AppIdentity?) {
        guard isRunning else { return }
        defer { notifyContextChange() }
        let recordableApp = recordable(app)

        // 不可记录状态（暂停/闲置/睡眠/锁屏）下只更新"待恢复后再记"的应用，
        // 绝不写库；同时如果当前有未结束片段（例如刚进入锁屏），先结束它。
        guard canRecordNow else {
            if openSegment != nil {
                closeCurrent(at: clock.now, reason: "state-change")
            }
            pendingApp = recordableApp
            return
        }

        guard let recordableApp else {
            pendingApp = nil
            if openSegment != nil {
                closeCurrent(at: clock.now, reason: "ignored-app")
            }
            return
        }

        pendingApp = recordableApp

        // 去重：同一个应用连续收到激活通知（AppKit 偶尔会重复发），不产生新行。
        if let current = openSegment, current.app.key == recordableApp.key {
            return
        }

        closeCurrent(at: clock.now, reason: "switch")
        startSegment(recordableApp)
    }

    /// 应用退出：如果退出的正是当前记录的应用，立即封口，避免时长继续膨胀。
    public func noteTerminated(_ app: AppIdentity) {
        guard isRunning, let current = openSegment, current.app.key == app.key else { return }
        closeCurrent(at: clock.now, reason: "terminated")
        if pendingApp?.key == app.key { pendingApp = nil }
        notifyContextChange()
    }

    // MARK: - 闲置状态机

    /// 5 秒 Timer 调用，只影响内存状态；`idleSeconds` 来自 CGEventSource。
    public func tick(idleSeconds: Double) {
        guard isRunning else { return }
        defer { notifyContextChange() }
        lastIdleSeconds = idleSeconds
        let shouldIdle = idleSeconds >= idleThreshold

        if shouldIdle != idle {
            idle = shouldIdle
            if idle {
                // 闲置起点 = 现在 - 已闲置秒数；把片段在闲置起点封口，
                // 只把真实操作时间计入有效时长。
                if let segment = openSegment {
                    let idleStart = clock.now.addingTimeInterval(-idleSeconds)
                    let monoElapsed = monotonicElapsed(segment)
                    let effective = max(0, monoElapsed - idleSeconds)
                    closeCurrent(at: idleStart, duration: effective, reason: "idle")
                }
                log("进入闲置（已 \(Int(idleSeconds)) 秒无键鼠）")
            } else {
                log("恢复活动")
            }
            recompute()
            if !idle { startSegmentIfPossible() }
        }

        heartbeatIfNeeded(now: clock.now)
    }

    // MARK: - 睡眠 / 唤醒 / 锁屏

    public func beginSleep() {
        guard isRunning, !asleep else { return }
        asleep = true
        closeCurrent(at: clock.now, reason: "sleep")
        try? database.setMeta("last_sleep_at", Timestamp.string(from: clock.now))
        writeHeartbeat(clock.now)
        recompute()
        log("系统睡眠：已封口当前片段")
        notifyContextChange()
    }

    public func endSleep() {
        guard isRunning, asleep else { return }
        asleep = false
        // 唤醒后不立刻记录：必须等真实键鼠输入，避免把睡眠/唤醒过程算进使用时长。
        idle = true
        recompute()
        log("系统唤醒：等待用户输入后恢复记录")
        notifyContextChange()
    }

    public func lockScreen() {
        guard isRunning, !locked else { return }
        locked = true
        closeCurrent(at: clock.now, reason: "lock")
        writeHeartbeat(clock.now)
        recompute()
        log("屏幕锁定：已封口当前片段")
        notifyContextChange()
    }

    public func unlockScreen() {
        guard isRunning, locked else { return }
        locked = false
        idle = true
        recompute()
        log("屏幕解锁：等待用户输入后恢复记录")
        notifyContextChange()
    }

    // MARK: - 暂停 / 恢复

    public func setPaused(_ paused: Bool) {
        guard isRunning, paused != userPaused else { return }
        defer { notifyContextChange() }
        let now = clock.now
        if paused {
            closeCurrent(at: now, reason: "pause")
            userPaused = true
            pauseStartedAt = now
            log("用户暂停记录")
        } else {
            if let pauseStartedAt {
                accumulatedPausedSeconds += Int(max(0, now.timeIntervalSince(pauseStartedAt)).rounded())
            }
            pauseStartedAt = nil
            userPaused = false
            log("用户恢复记录")
        }
        recompute()
        if !paused { startSegmentIfPossible() }
    }

    public func togglePaused() {
        setPaused(!userPaused)
    }

    public var isPaused: Bool { userPaused }

    // MARK: - 实时数据

    /// 当前片段已记录的秒数（仅内存读取，不写库）。
    public var liveSeconds: Int {
        guard let segment = openSegment else { return 0 }
        return Int(estimatedDuration(segment, endingAt: clock.now).rounded())
    }

    // MARK: - 内部：片段管理

    private var canRecordNow: Bool {
        !userPaused && !asleep && !locked && !idle
    }

    private func recordable(_ app: AppIdentity?) -> AppIdentity? {
        guard let app, AppPolicy.shouldRecord(app) else { return nil }
        return app
    }

    private func startSegmentIfPossible() {
        guard canRecordNow, let app = pendingApp else { return }
        if let current = openSegment, current.app.key == app.key { return }
        startSegment(app)
    }

    private func startSegment(_ app: AppIdentity) {
        let now = clock.now

        // 写入时接续：短暂切走又切回同一个应用（Chrome 还要求同一个 URL）时，
        // 不产生新行，而是把上一条重新打开继续累积。历史行一条不改。
        if let reused = tryReuseLastSegment(app: app, now: now) {
            openSegment = reused
            currentApp = app
            writeHeartbeat(now)
            log("接续记录：\(app.name)（沿用第 \(reused.id) 条，空隙计入时长）")
            return
        }

        do {
            let id = try database.insertOpenSegment(appName: app.name,
                                                    bundleID: app.bundleID,
                                                    startedAt: now,
                                                    createdAt: now)
            openSegment = OpenSegment(id: id, app: app, startedAt: now,
                                      monoStart: clock.uptimeNanoseconds, isReused: false)
            currentApp = app
            writeHeartbeat(now)
            log("开始记录：\(app.name)（\(app.bundleID ?? "无 bundle id")）")
        } catch {
            log("写入开始记录失败：\(error)", tag: "ERROR")
        }
    }

    /// 尝试把新段接续到最近一条已闭合段上。
    ///
    /// 三个条件缺一不可：同一个应用、空隙在 [0, 10] 秒内、Chrome 还必须是同一个 URL。
    /// 空隙按用户选择计入时长：单调时钟基线回溯到上一条的 started_at，
    /// 所以最终 `duration = 现在的 wall time - 上一条的 started_at`（含中间空档）。
    private func tryReuseLastSegment(app: AppIdentity, now: Date) -> OpenSegment? {
        guard let last = try? database.lastClosedSegment(),
              let endedAt = last.endedAt else { return nil }

        // 同一个应用：用 AppIdentity.key 判（bundle id 优先，无 bundle id 回退名称）。
        let lastApp = AppIdentity(name: last.appName, bundleID: last.bundleID)
        guard lastApp == app else { return nil }

        let gap = now.timeIntervalSince(endedAt)
        guard gap >= RecordContinuity.minReuseGap,
              gap <= RecordContinuity.maxReuseGap else { return nil }

        // Chrome 必须同一个页面。任意一侧拿不到 URL 就宁可不接续：
        // 拿不到时无法证明"还是同一件事"，错合并的代价高于多一行。
        if ChromeIntegration.isChrome(app) {
            guard let current = currentPageURLKey?(),
                  let previous = try? database.lastPageURLKey(appUsageID: last.id),
                  current == previous else { return nil }
        }

        guard (try? database.reopenSegment(id: last.id)) != nil else { return nil }

        // 单调时钟基线回溯到上一条的起点：elapsed 从原 started_at 算起，空隙自然计入。
        let elapsed = max(0, now.timeIntervalSince(last.startedAt))
        let backdate = UInt64(elapsed * 1_000_000_000)
        return OpenSegment(id: last.id,
                           app: app,
                           startedAt: last.startedAt,
                           monoStart: clock.uptimeNanoseconds &- backdate,
                           isReused: true)
    }

    @discardableResult
    private func closeCurrent(at endWall: Date,
                              duration explicitDuration: TimeInterval? = nil,
                              reason: String) -> Bool {
        guard let segment = openSegment else { return false }
        openSegment = nil
        currentApp = nil

        // 时长用未钳制的 endWall 估算：即使墙钟回拨，单调时钟仍然可信。
        let end = max(endWall, segment.startedAt)
        let seconds = max(0, explicitDuration ?? estimatedDuration(segment, endingAt: endWall))
        lastClosedSegment = ClosedSegmentInfo(
            app: segment.app,
            endedAt: end,
            durationSeconds: Int(seconds.rounded()),
            reason: reason
        )

        do {
            if seconds < 1 && !segment.isReused {
                // 快速 Alt-Tab 产生的 <1 秒噪声行不入库，保证明细表可读。
                // 接续来的段例外：它已经含有一条真实历史，删掉会连带丢掉过去那段。
                try database.deleteSegment(id: segment.id)
                log("丢弃 <1s 片段：\(segment.app.name)（\(reason)）")
            } else {
                let written = max(1, Int(seconds.rounded()))
                try database.closeSegment(id: segment.id,
                                          endedAt: end,
                                          durationSeconds: written)
                log("结束记录：\(segment.app.name) \(written)s（\(reason)）")
            }
        } catch {
            log("结束记录失败：\(error)", tag: "ERROR")
        }

        writeHeartbeat(clock.now)
        return true
    }

    /// 单调时钟时长，并用墙钟差做上限校核：
    /// - 墙钟被回拨（差为负）→ 完全信单调时钟；
    /// - 单调时钟包含了睡眠（比墙钟大 2 秒以上）→ 信墙钟。
    /// 结果永远 >= 0，不会出现负数时长。
    private func estimatedDuration(_ segment: OpenSegment, endingAt end: Date) -> TimeInterval {
        let monoDelta = monotonicElapsed(segment)
        let wallDelta = end.timeIntervalSince(segment.startedAt)
        if wallDelta < 0 { return max(0, monoDelta) }
        if wallDelta + 2 < monoDelta { return wallDelta }
        return max(0, monoDelta)
    }

    private func monotonicElapsed(_ segment: OpenSegment) -> TimeInterval {
        Double(clock.uptimeNanoseconds &- segment.monoStart) / 1_000_000_000
    }

    // MARK: - 内部：心跳与封口

    private func heartbeatIfNeeded(now: Date) {
        guard openSegment != nil else { return }
        guard now.timeIntervalSince(lastHeartbeatAt) >= heartbeatInterval else { return }
        writeHeartbeat(now)
    }

    private func writeHeartbeat(_ date: Date) {
        lastHeartbeatAt = date
        try? database.setMeta("heartbeat_at", Timestamp.string(from: date))
        try? database.setMeta("active_segment_id", openSegment.map { String($0.id) } ?? "")
    }

    /// 启动时处理上次崩溃/强杀留下的未结束记录：
    /// 用最后心跳时间封口；没有心跳则用 started_at（时长 0 → 直接删除）。
    private func sealOrphans(now: Date) {
        let heartbeat = (try? database.metaDate("heartbeat_at")) ?? nil
        let sealTime = min(heartbeat ?? now, now)
        do {
            let openRows = try database.openSegments()
            for row in openRows {
                // 有全局心跳则按心跳封口；没有心跳（极少见：连启动心跳都没写成）
                // 则退化为 started_at，0 秒行随后被删除，绝不虚增时长。
                let end = max(min(heartbeat ?? row.startedAt, now), row.startedAt)
                let seconds = Int(max(0, end.timeIntervalSince(row.startedAt)).rounded())
                if seconds < 1 {
                    try database.deleteSegment(id: row.id)
                } else {
                    try database.closeSegment(id: row.id, endedAt: end, durationSeconds: seconds)
                }
            }
            if !openRows.isEmpty {
                log("启动封口 \(openRows.count) 条未结束记录，封口时间 \(Timestamp.string(from: sealTime))")
            }
            try database.closeOrphanSessions(at: sealTime, note: "上次运行未正常退出，按最后心跳自动封口")
            try database.setMeta("active_segment_id", "")
        } catch {
            log("启动封口失败：\(error)", tag: "ERROR")
        }
    }

    // MARK: - 内部：状态

    private func recompute() {
        let next: MonitorStatus
        if userPaused {
            next = .paused
        } else if asleep {
            next = .asleep
        } else if locked {
            next = .locked
        } else if idle {
            next = .idle
        } else {
            next = .running
        }
        if next != status {
            log("监控状态：\(status.displayName) → \(next.displayName)")
            status = next
        }
    }

    private func log(_ message: String, tag: String = "INFO") {
        logger?.log(message, tag: tag)
    }

    private func notifyContextChange() {
        onContextChange?()
    }
}
