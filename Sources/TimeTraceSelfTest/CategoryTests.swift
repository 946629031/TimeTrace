import Foundation
import SQLite3
import TimeTraceCore

/// 应用分类（v4）与全天分类汇总的用例。
func runCategoryTests(_ t: TestHarness) {
    t.test("应用分类写库: 用户覆盖 agent, 设未分类等于删行") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let key = AppCategoryKey.key(bundleID: "com.example.editor", name: "Editor")
        t.equal(key, "com.example.editor", "有 bundle id 时直接用 bundle id")

        try db.setAppCategory(appKey: key, category: .work, source: CategorySource.agent)
        var all = try db.appCategories()
        t.equal(all[key]?.category, .work)
        t.equal(all[key]?.isUserOverride, false)

        try db.setAppCategory(appKey: key, category: .study, source: CategorySource.user)
        all = try db.appCategories()
        t.equal(all[key]?.category, .study)
        t.equal(all[key]?.isUserOverride, true)

        try db.setAppCategory(appKey: key, category: .unknown)
        t.equal(try db.appCategories().isEmpty, true)
    }

    t.test("待打标应用: 排除已分类与 Chrome, 没有 bundle id 退回 name: 前缀") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let chromeBundleID = try t.unwrap(ChromeIntegration.bundleIDs.sorted().first, "缺少 Chrome bundle id")
        let start = Date(timeIntervalSince1970: 1_700_000_000)

        func addSegment(_ name: String, _ bundleID: String?, seconds: Int) throws -> Int64 {
            let id = try db.insertOpenSegment(appName: name, bundleID: bundleID, startedAt: start)
            try db.closeSegment(id: id, endedAt: start.addingTimeInterval(TimeInterval(seconds)),
                                durationSeconds: seconds)
            return id
        }

        _ = try addSegment("Editor", "com.example.editor", seconds: 600)
        _ = try addSegment("Chat", "com.example.chat", seconds: 120)
        _ = try addSegment("命令行", nil, seconds: 30)
        _ = try addSegment("Google Chrome", chromeBundleID, seconds: 300)

        try db.setAppCategory(appKey: "com.example.editor", category: .work)
        let pending = try db.unclassifiedApps()
        t.equal(pending.count, 2, "已分类的 Editor 与 Chrome 都不该出现")
        t.equal(pending.first?.appKey, "com.example.chat", "按累计时长降序")
        t.equal(pending.first?.seconds, 120)
        t.equal(pending.last?.appKey, "name:命令行")
    }

    t.test("全天分类: 应用分类 + 页面分类合成四类, 四类之和等于总时长") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let day = UsageStatistics.dayRange(containing: Date(timeIntervalSince1970: 1_700_000_000))
        let chromeBundleID = try t.unwrap(ChromeIntegration.bundleIDs.sorted().first, "缺少 Chrome bundle id")

        let editorStart = day.start
        let editorID = try db.insertOpenSegment(appName: "Editor", bundleID: "com.example.editor",
                                                startedAt: editorStart)
        try db.closeSegment(id: editorID, endedAt: editorStart.addingTimeInterval(600), durationSeconds: 600)

        let chromeStart = editorStart.addingTimeInterval(600)
        let chromeID = try db.insertOpenSegment(appName: "Google Chrome", bundleID: chromeBundleID,
                                                startedAt: chromeStart)
        try db.closeSegment(id: chromeID, endedAt: chromeStart.addingTimeInterval(300), durationSeconds: 300)

        func addPage(_ url: String, seconds: Int, offset: Int) throws {
            let startedAt = chromeStart.addingTimeInterval(TimeInterval(offset))
            let id = try db.insertOpenPage(appUsageID: chromeID, url: url, title: url, domain: "example.com",
                                           host: "example.com", startedAt: startedAt)
            try db.closePage(id: id, endedAt: startedAt.addingTimeInterval(TimeInterval(seconds)),
                             durationSeconds: seconds)
        }
        try addPage("https://example.com/lecture", seconds: 200, offset: 0)
        try addPage("https://example.com/fun", seconds: 50, offset: 200)
        try addPage("https://example.com/other", seconds: 50, offset: 250)

        try db.setPageCategory(urlKey: "https://example.com/lecture", category: .study)
        try db.setPageCategory(urlKey: "https://example.com/fun", category: .entertainment)
        try db.setAppCategory(appKey: "com.example.editor", category: .work)

        let now = day.start.addingTimeInterval(1000)
        let records = try db.records(overlapping: day)
        let usage = UsageStatistics.summary(records: records, range: day, now: now)
        let pages = PageStatistics.summary(pages: try db.pages(overlapping: day),
                                           gaps: try db.gaps(overlapping: day),
                                           chromeRecords: records.filter {
                                               ChromeIntegration.bundleIDs.contains($0.bundleID ?? "")
                                           },
                                           categories: try db.pageCategories(),
                                           range: day,
                                           now: now)
        let summary = CategoryStatistics.summary(usage: usage,
                                                 pages: pages,
                                                 appCategories: try db.appCategories())

        t.equal(summary.totalSeconds, 900)
        t.equal(summary.seconds(in: .work), 600, "编辑器按应用分类算 work")
        t.equal(summary.seconds(in: .study), 200)
        t.equal(summary.seconds(in: .entertainment), 50)
        t.equal(summary.seconds(in: .unknown), 50, "没打标的页面落在未分类")
        let sum = PageCategory.allCases.reduce(0) { $0 + summary.seconds(in: $1) }
        t.equal(sum, summary.totalSeconds, "四类之和必须等于总时长")
    }

    t.test("Chrome 的应用级标签不参与统计, 页面分类超出 Chrome 时长时按比例压回") {
        let chromeBundleID = try t.unwrap(ChromeIntegration.bundleIDs.sorted().first, "缺少 Chrome bundle id")
        let range = DateInterval(start: Date(timeIntervalSince1970: 1_700_000_000), duration: 3600)
        let segment = UsageSegmentRow(id: 1, appName: "Google Chrome", bundleID: chromeBundleID,
                                      startedAt: range.start, endedAt: range.start.addingTimeInterval(300),
                                      durationSeconds: 300, isOpen: false)
        let usage = UsageSummary(range: range, totalSeconds: 300, apps: [], segments: [segment])
        let pages = PageUsageSummary(range: range, domains: [], pages: [], gaps: [], topPages: [],
                                     chromeSeconds: 300, pageSeconds: 400, gapSeconds: 0,
                                     unclassifiedSeconds: 0,
                                     categorySeconds: [.study: 400])
        let summary = CategoryStatistics.summary(
            usage: usage,
            pages: pages,
            appCategories: [chromeBundleID: AppCategoryEntry(category: .entertainment,
                                                             source: CategorySource.user,
                                                             updatedAt: range.start)]
        )
        t.equal(summary.seconds(in: .entertainment), 0, "Chrome 不看应用级标签")
        t.equal(summary.seconds(in: .study), 300, "超出 Chrome 时长的页面分类被压回")
        t.equal(summary.seconds(in: .unknown), 0)
        t.equal(summary.totalSeconds, 300)
    }

    t.test("v3 老库升到最新: 页面分类保留, 新表按需建出") {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("timetrace-v3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("timetrace.sqlite3").path

        var raw: OpaquePointer?
        t.equal(sqlite3_open(path, &raw), SQLITE_OK)
        let legacySQL = """
        CREATE TABLE app_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_name TEXT NOT NULL,
          bundle_id TEXT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        );
        CREATE TABLE page_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_usage_id INTEGER, url TEXT NOT NULL, title TEXT, domain TEXT NOT NULL, host TEXT,
          started_at TEXT NOT NULL, ended_at TEXT, duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL, url_key TEXT
        );
        CREATE TABLE page_category (
          url TEXT PRIMARY KEY, category TEXT NOT NULL, source TEXT NOT NULL, updated_at TEXT NOT NULL
        );
        INSERT INTO page_category (url, category, source, updated_at)
        VALUES ('https://example.com/a', 'study', 'agent', '2026-12-12T01:00:00.000Z');
        PRAGMA user_version = 3;
        """
        t.equal(sqlite3_exec(raw, legacySQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(raw)

        let db = try TimeTraceDatabase(path: path)
        t.equal(try db.userVersion(), TimeTraceDatabase.schemaVersion, "一路升到最新版本")
        t.equal(try db.pageCategories()["https://example.com/a"]?.category, .study, "页面分类不得丢失")
        t.equal(try db.appCategories().isEmpty, true, "新表为空")
        // v5 的自记表也要在老库上建出来
        try db.insertDiaryEntry(startAt: Date(), endAt: Date().addingTimeInterval(1800), label: "冒烟")
        t.equal(try db.diaryEntries(overlapping: DateInterval(start: Date().addingTimeInterval(-86400),
                                                             duration: 86400 * 3)).count, 1)
    }

    // MARK: 分类环(悬停高亮)

    let quarter = CategorySummary(totalSeconds: 3600,
                                  seconds: [.study: 900, .work: 900,
                                            .entertainment: 900, .unknown: 900])

    /// 与 core 同一套角度: 0 度在 3 点方向, 顺时针为正, 所以 -90 在正上方.
    func point(angle: Double, radius: Double, size: Double = 90) -> CGPoint {
        let radians = angle * .pi / 180
        return CGPoint(x: size / 2 + cos(radians) * radius,
                       y: size / 2 + sin(radians) * radius)
    }

    t.test("分类环: 四等分切成四段, 首段从正上方起, 相邻留缝") {
        let segments = CategoryRingLayout.segments(summary: quarter)
        t.equal(segments.count, 4)
        t.equal(segments.first?.category, .study)
        t.equal(segments.first!.startDegrees, -90 + 0.6, "从正上方略过缝隙开始")
        t.equal(segments.last!.endDegrees, 270 - 0.6, "绕完一圈回到正上方前收住")
        t.equal(segments.map(\.sweepDegrees).allSatisfy { abs($0 - (90 - 1.2)) < 0.001 }, true)
    }

    t.test("分类环: 没有时长的分类不占扇区") {
        let summary = CategorySummary(totalSeconds: 600, seconds: [.work: 600])
        let segments = CategoryRingLayout.segments(summary: summary)
        t.equal(segments.count, 1)
        t.equal(segments.first?.category, .work)
        t.equal(segments.first!.sweepDegrees, 360, "只有一类时不留缝, 整圈都是它")
    }

    t.test("分类环: 命中判定与扇区一致(正上方 → 第一类, 3 点 → 第二类)") {
        let hit: (Double) -> PageCategory? = { degrees in
            CategoryRingLayout.category(at: point(angle: degrees, radius: 33),
                                        in: CGSize(width: 90, height: 90),
                                        ringWidth: 12,
                                        summary: quarter)
        }
        t.equal(hit(-89), .study, "正上方稍微顺时针一点就是第一类")
        t.equal(hit(-45), .study, "第一段的中段")
        t.equal(hit(45), .work, "3 点方向属于第二类")
        t.equal(hit(135), .entertainment, "6 点方向一带是第三类")
        t.equal(hit(225), .unknown, "9 点方向一带是第四类")
    }

    t.test("分类环: 落在两段之间的缝里, 归给最近的一段而不是消失") {
        let size = CGSize(width: 90, height: 90)
        let hit: (Double) -> PageCategory? = { angle in
            CategoryRingLayout.category(at: point(angle: angle, radius: 33),
                                        in: size, ringWidth: 12, summary: quarter)
        }
        // 四等分时缝在 0 / 90 / 180 度附近: study 结束于 -0.6, work 从 0.6 开始
        t.equal(hit(0), .study, "正 3 点方向恰在缝上, 归给前一段(距离相等取靠前的)")
        t.equal(hit(91), .entertainment, "偏下一点就该是第三类了")
        t.equal(hit(-1), .study, "缝左侧仍是第一类")
        t.equal(hit(1), .work, "缝右侧已是第二类")
    }

    t.test("分类环: 中心文字区与外侧底环都不算命中") {
        let size = CGSize(width: 90, height: 90)
        let center = CGPoint(x: 45, y: 45)
        t.equal(CategoryRingLayout.category(at: center, in: size, ringWidth: 12,
                                            summary: quarter), nil, "圆心是文字, 不属于任何一类")
        let inner = point(angle: -89, radius: 20, size: 90)
        t.equal(CategoryRingLayout.category(at: inner, in: size, ringWidth: 12,
                                            summary: quarter), nil, "环内圈的空白不算")
        let outer = point(angle: -89, radius: 43, size: 90)
        t.equal(CategoryRingLayout.category(at: outer, in: size, ringWidth: 12,
                                            summary: quarter), nil, "外圈底环的托不算")
    }

    t.test("分类环: 空数据没有扇区, 也不会命中") {
        t.equal(CategoryRingLayout.segments(summary: .empty).isEmpty, true)
        t.equal(CategoryRingLayout.category(at: point(angle: -89, radius: 33),
                                            in: CGSize(width: 90, height: 90),
                                            ringWidth: 12,
                                            summary: .empty), nil)
    }
}
