import Foundation
import Combine
import TimeTraceCore

/// UI 背后的视图模型：持有引擎与数据库，定时快照（2 秒）供 SwiftUI 展示。
/// 快照只在内存里算，不写库。
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var summary: UsageSummary = .empty
    @Published private(set) var pageSummary: PageUsageSummary = .empty
    @Published private(set) var categories: [String: PageCategoryEntry] = [:]
    @Published private(set) var appCategories: [String: AppCategoryEntry] = [:]
    @Published private(set) var categorySummary: CategorySummary = .empty
    @Published private(set) var boardHourly: [BoardHourBucket] = []
    @Published private(set) var boardWeek: [BoardDayBucket] = []
    @Published private(set) var diaryEntries: [DiaryEntryRecord] = []
    @Published private(set) var diaryBlocks: [DiaryBlock] = []

    /// 自记页的录入草稿。
    ///
    /// 切到看板/明细会把 `DiaryView` 整个销毁重建，`@State` 一样都留不住。
    /// 用户点过「开始记录」之后再切页回来，不能把这个时刻又改成「现在」，
    /// 所以草稿和「是否手工记过」这两个信息必须放在 model 里。
    @Published var diaryDraft = DiaryDraft()
    @Published private(set) var todaySeconds: Int = 0
    @Published private(set) var status: MonitorStatus = .running
    @Published private(set) var currentAppName: String?
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var liveSeconds: Int = 0
    @Published private(set) var loadError: String?
    @Published var selectedDate: Date = Date() {
        didSet {
            guard !Calendar.current.isDate(oldValue, inSameDayAs: selectedDate) else { return }
            refresh()
        }
    }

    /// 顶部「导出 / 导入」弹窗的路由。放在 model 里是为了让菜单栏也能打开它，
    /// 不用把窗口控制器再往菜单栏传一层（ADR-032）。
    @Published var dataSheet: DataSheet?

    enum DataSheet: String, Identifiable {
        case exportDay
        case importAnalysis

        var id: String { rawValue }
    }

    let engine: MonitorEngine
    let database: TimeTraceDatabase

    private var refreshTimer: Timer?
    private var isRefreshing = false

    init(engine: MonitorEngine, database: TimeTraceDatabase) {
        self.engine = engine
        self.database = database
        refresh()

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    deinit {
        refreshTimer?.invalidate()
    }

    var isViewingToday: Bool {
        Calendar.current.isDateInToday(selectedDate)
    }

    var selectedDayTitle: String {
        if isViewingToday { return L("common.today") }
        let formatter = DateFormatter()
        formatter.locale = L10n.dateLocale
        formatter.dateFormat = L("date.format.long")
        formatter.timeZone = .current
        return formatter.string(from: selectedDate)
    }

    // MARK: - 操作

    func togglePause() {
        engine.togglePaused()
        refresh()
    }

    func goPreviousDay() {
        shiftDay(by: -1)
    }

    func goNextDay() {
        shiftDay(by: 1)
    }

    func goToToday() {
        selectedDate = Date()
    }

    private func shiftDay(by days: Int) {
        guard let newDate = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) else { return }
        // 不允许翻到未来。
        if days > 0, Calendar.current.startOfDay(for: newDate) > Calendar.current.startOfDay(for: Date()) { return }
        selectedDate = newDate
    }

    // MARK: - 刷新

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let now = Date()
        do {
            let range = UsageStatistics.dayRange(containing: selectedDate)
            let records = try database.records(overlapping: range)
            summary = UsageStatistics.summary(records: records, range: range, now: now)

            let pages = try database.pages(overlapping: range)
            let gaps = try database.gaps(overlapping: range)
            let chromeRecords = records.filter { record in
                guard let bundleID = record.bundleID else { return false }
                return ChromeIntegration.bundleIDs.contains(bundleID)
            }
            categories = try database.pageCategories()
            appCategories = try database.appCategories()
            pageSummary = PageStatistics.summary(pages: pages,
                                                 gaps: gaps,
                                                 chromeRecords: chromeRecords,
                                                 categories: categories,
                                                 range: range,
                                                 now: now)

            categorySummary = CategoryStatistics.summary(usage: summary,
                                                          pages: pageSummary,
                                                          appCategories: appCategories)

            let calendar = Calendar.current
            boardHourly = BoardStatistics.hourlyBuckets(segments: summary.segments,
                                                        range: range,
                                                        now: now,
                                                        calendar: calendar)
            let weekStart = calendar.date(byAdding: .day, value: -6, to: range.start) ?? range.start
            let weekRecords = try database.records(overlapping: DateInterval(start: weekStart, end: range.end))
            boardWeek = BoardStatistics.dailyBuckets(records: weekRecords,
                                                     days: 7,
                                                     endingAt: selectedDate,
                                                     now: now,
                                                     calendar: calendar)

            diaryEntries = try database.diaryEntries(overlapping: range)
            diaryBlocks = DiaryStatistics.layout(entries: diaryEntries)

            let todayRange = UsageStatistics.dayRange(containing: now)
            let todayRecords = try database.records(overlapping: todayRange)
            todaySeconds = UsageStatistics.summary(records: todayRecords, range: todayRange, now: now).totalSeconds
            loadError = nil
        } catch {
            loadError = L("error.dbRead", "\(error)")
        }

        status = engine.status
        isPaused = engine.isPaused
        liveSeconds = engine.liveSeconds
        currentAppName = engine.currentApp?.name
    }

    // MARK: - 自记

    /// 当天自记合计时长。
    var diaryTotalSeconds: Int {
        diaryEntries.reduce(0) { $0 + $1.durationSeconds }
    }

    /// 添加一条自记。返回 nil 表示成功，否则是给用户看的错误提示。
    @discardableResult
    func addDiaryEntry(start: Date, end: Date, label: String) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return L("error.diary.writeSomethingAdd") }
        guard end >= start else { return L("error.diary.endBeforeStart") }
        do {
            try database.insertDiaryEntry(startAt: start, endAt: end, label: trimmed)
            refresh()
            return nil
        } catch {
            return L("error.diary.save", "\(error)")
        }
    }

    func deleteDiaryEntry(id: Int64) {
        do {
            try database.deleteDiaryEntry(id: id)
            refresh()
        } catch {
            loadError = L("error.diary.delete", "\(error)")
        }
    }

    /// 改一条已有的自记。返回 nil 表示成功，否则是给用户看的错误提示。
    @discardableResult
    func updateDiaryEntry(id: Int64, start: Date, end: Date, label: String) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return L("error.diary.writeSomethingSave") }
        guard end >= start else { return L("error.diary.endBeforeStart") }
        do {
            try database.updateDiaryEntry(id: id, startAt: start, endAt: end, label: trimmed)
            refresh()
            return nil
        } catch {
            return L("error.diary.save", "\(error)")
        }
    }

    /// 把某条自记的结束时间拉到此刻（「这件事我一直做到现在」）。
    @discardableResult
    func extendDiaryEntryToNow(id: Int64) -> String? {
        guard let entry = diaryEntries.first(where: { $0.id == id }) else {
            return L("error.diary.gone")
        }
        let now = DiaryDraftPlanner.minutePrecision(Date())
        guard now >= entry.startAt else {
            return L("error.diary.notYetStart", DiaryTimeFormat.hhmm(DiaryDraftPlanner.minutePrecision(entry.startAt)))
        }
        guard now != entry.endAt else { return L("error.diary.alreadyNow") }
        return updateDiaryEntry(id: id, start: entry.startAt, end: now, label: entry.label)
    }

    // MARK: - 导出 / 导入（交给 AI 分析）

    func requestDataSheet(_ sheet: DataSheet) {
        dataSheet = sheet
    }

    /// 组装当前所选日期的导出包。
    ///
    /// 这里重新向数据库要一次间隙记录：`pageSummary.gaps` 已经按原因聚合成数字，
    /// 导出要的是「几点到几点、什么原因」，只能拿原始行再裁到当天。
    func makeExportPayload() throws -> AnalysisExportPayload {
        let range = UsageStatistics.dayRange(containing: selectedDate)
        let gaps = try database.gaps(overlapping: range)
        return AnalysisExportBuilder.build(
            day: selectedDate,
            range: range,
            segments: summary.segments,
            pages: pageSummary.pages,
            gaps: gaps,
            diary: diaryEntries,
            pageCategories: categories,
            appCategories: appCategories,
            now: Date()
        )
    }

    /// 把解析好的分析结果写库。返回 nil 表示成功，否则是给用户看的错误提示。
    @discardableResult
    func importAnalysis(_ preview: AnalysisImportPreview, source: String, rawText: String) -> String? {
        do {
            try database.insertAnalysisRun(day: preview.day,
                                           source: source,
                                           summary: preview.summary,
                                           highlights: preview.highlights,
                                           rawJSON: rawText,
                                           intervals: preview.intervals)
            return nil
        } catch {
            return L("error.import.db", "\(error)")
        }
    }

    /// 某一天已经导入过几次（用来在导入成功后说「第 N 次」）。
    func analysisRunCount(day: String) -> Int {
        (try? database.analysisRuns(day: day).count) ?? 0
    }

    // MARK: - 页面明细

    /// 某条 app_usage 片段覆盖时间内的标签页记录（用于 Chrome 行展开）。
    func pages(overlapping segment: UsageSegmentRow) -> [PageUsageRow] {
        let end = segment.endedAt ?? Date()
        return pageSummary.pages.filter { page in
            let pageEnd = page.endedAt ?? Date()
            return page.startedAt < end && pageEnd > segment.startedAt
        }
    }

    static func isChromeRow(_ row: UsageSegmentRow) -> Bool {
        guard let bundleID = row.bundleID else { return false }
        return ChromeIntegration.bundleIDs.contains(bundleID)
    }

    // MARK: - 页面分类

    /// 用户在界面里给某个页面定分类。写 `source = user`，离线打标时不会被覆盖。
    /// 选「未分类」等价于撤回结论（删行），以后可以重新打标。
    func setCategory(_ category: PageCategory, forURLKey urlKey: String) {
        guard !urlKey.isEmpty else { return }
        do {
            try database.setPageCategory(urlKey: urlKey, category: category, source: CategorySource.user)
            refresh()
        } catch {
            loadError = L("error.categoryWrite", "\(error)")
        }
    }

    func category(forURLKey urlKey: String) -> PageCategory {
        categories[urlKey]?.category ?? .unknown
    }

    // MARK: - 应用分类

    /// 用户在界面里给某个应用定分类，对该应用的全部记录生效。
    func setCategory(_ category: PageCategory, forAppKey appKey: String) {
        guard !appKey.isEmpty else { return }
        do {
            try database.setAppCategory(appKey: appKey, category: category, source: CategorySource.user)
            refresh()
        } catch {
            loadError = L("error.categoryWrite", "\(error)")
        }
    }

    func category(forAppKey appKey: String) -> PageCategory {
        appCategories[appKey]?.category ?? .unknown
    }

    // MARK: - 明细行的分类目标

    /// 右键一条明细时到底改什么：
    /// - Chrome 行 → 该段占用最久的那条页面（同一 URL 的结论全局生效）；
    /// - 其它应用 → 应用本身（整天的该应用记录一起变）。
    enum CategoryTarget: Equatable {
        case page(urlKey: String, label: String)
        case app(appKey: String, label: String)
        case unavailable(String)
    }

    func categoryTarget(for row: UsageSegmentRow) -> CategoryTarget {
        if Self.isChromeRow(row) {
            guard let page = dominantPage(for: row) else {
                return .unavailable(L("category.unavailable.noTabData"))
            }
            let title = page.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .page(urlKey: page.urlKey, label: title.isEmpty ? page.domain : title)
        }
        let appKey = AppCategoryKey.key(bundleID: row.bundleID, name: row.appName)
        return .app(appKey: appKey, label: Self.shortAppName(row.appName))
    }

    func category(for row: UsageSegmentRow) -> PageCategory {
        switch categoryTarget(for: row) {
        case .page(let urlKey, _): return category(forURLKey: urlKey)
        case .app(let appKey, _): return category(forAppKey: appKey)
        case .unavailable: return .unknown
        }
    }

    /// 「按应用」列表里的一行：Chrome 不能按应用分类（同浏览器里学习/娱乐混在一起）。
    func categoryTarget(for app: AppUsageSummary) -> CategoryTarget {
        if AppCategoryKey.isChrome(summaryKey: app.key) {
            return .unavailable(L("category.unavailable.chrome"))
        }
        let appKey = AppCategoryKey.key(bundleID: app.bundleID, name: app.appName)
        return .app(appKey: appKey, label: Self.shortAppName(app.appName))
    }

    func category(for app: AppUsageSummary) -> PageCategory {
        switch categoryTarget(for: app) {
        case .page(let urlKey, _): return category(forURLKey: urlKey)
        case .app(let appKey, _): return category(forAppKey: appKey)
        case .unavailable: return .unknown
        }
    }

    /// 展示用应用名：`Google Chrome` → `Chrome`（Beta / Canary 保留后缀）。
    /// 只影响界面，库里、统计口径里仍是系统名，历史数据不用迁移。
    static func shortAppName(_ name: String) -> String {
        let longName = "Google Chrome"
        guard name.hasPrefix(longName) else { return name }
        let suffix = name.dropFirst(longName.count)
        return suffix.isEmpty ? ChromeIntegration.displayName : "\(ChromeIntegration.displayName)\(suffix)"
    }

    /// 明细行"应用"列的显示名。
    ///
    /// Chrome 记录会带上这段里占用最久的标签页，例如 `Chrome — GitHub · TimeTrace`。
    /// 应用名用短名 `Chrome`（系统名是 `Google Chrome`，列表里太长）。
    /// 取不到的标题时退化为域名，连页面都没有则只显示 `Chrome`。
    func displayName(for row: UsageSegmentRow) -> String {
        guard Self.isChromeRow(row) else { return row.appName }
        guard let page = dominantPage(for: row) else { return ChromeIntegration.displayName }

        let title = page.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = title.isEmpty ? page.domain : title
        return "\(ChromeIntegration.displayName) — \(label)"
    }

    /// 该 app_usage 片段里最"占时间"的那条页面记录。
    ///
    /// 先用 `app_usage_id` 精确关联（同一时刻相邻片段的时间可能重叠，按时间取会串页），
    /// 外键缺失（老数据/扩展重启）时才退回按时间重叠匹配。
    private func dominantPage(for row: UsageSegmentRow) -> PageUsageRow? {
        let linked = pageSummary.pages.filter { $0.appUsageID == row.id }
        let candidates = linked.isEmpty ? pages(overlapping: row) : linked
        return candidates.max { lhs, rhs in
            if lhs.durationSeconds == rhs.durationSeconds { return lhs.startedAt > rhs.startedAt }
            return lhs.durationSeconds < rhs.durationSeconds
        }
    }
}
