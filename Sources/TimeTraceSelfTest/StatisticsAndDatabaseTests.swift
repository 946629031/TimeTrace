import Foundation
import TimeTraceCore

func runStatisticsTests(_ t: TestHarness) {
    func record(id: Int64, app: String, bundle: String?, start: Date, end: Date?, duration: Int) -> AppUsageRecord {
        AppUsageRecord(id: id, appName: app, bundleID: bundle, startedAt: start,
                       endedAt: end, durationSeconds: duration, createdAt: start)
    }

    t.test("按应用聚合、占比、按时长降序") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let records = [
            record(id: 1, app: "Safari", bundle: "com.apple.Safari", start: base, end: base.addingTimeInterval(100), duration: 100),
            record(id: 2, app: "Chrome", bundle: "com.google.Chrome", start: base.addingTimeInterval(100), end: base.addingTimeInterval(150), duration: 50),
            record(id: 3, app: "Safari", bundle: "com.apple.Safari", start: base.addingTimeInterval(150), end: base.addingTimeInterval(200), duration: 50)
        ]
        let range = DateInterval(start: base.addingTimeInterval(-10), duration: 400)
        let summary = UsageStatistics.summary(records: records, range: range, now: base.addingTimeInterval(200))

        t.equal(summary.totalSeconds, 200)
        t.equal(summary.apps.count, 2)
        t.equal(summary.apps[0].appName, "Safari")
        t.equal(summary.apps[0].seconds, 150)
        t.close(summary.apps[0].fraction, 0.75, accuracy: 0.0001)
        t.equal(summary.apps[1].seconds, 50)
        t.equal(summary.segments.count, 3)
    }

    t.test("明细行按开始时间倒序（最新在最上面）") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let records = [
            record(id: 1, app: "Safari", bundle: "com.apple.Safari", start: base, end: base.addingTimeInterval(100), duration: 100),
            record(id: 2, app: "Chrome", bundle: "com.google.Chrome", start: base.addingTimeInterval(100), end: base.addingTimeInterval(150), duration: 50),
            record(id: 3, app: "Terminal", bundle: "com.apple.Terminal", start: base.addingTimeInterval(150), end: base.addingTimeInterval(200), duration: 50)
        ]
        let range = DateInterval(start: base.addingTimeInterval(-10), duration: 400)
        let summary = UsageStatistics.summary(records: records, range: range, now: base.addingTimeInterval(200))

        t.equal(summary.segments.count, 3)
        t.equal(summary.segments.map(\.id), [3, 2, 1])
        // 应用汇总仍是时长降序，不受明细排序影响。
        t.equal(summary.apps.count, 3)
        t.equal(summary.apps[0].appName, "Safari")
    }

    t.test("跨日记录按本地日界裁剪，两日之和等于原记录") {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!

        let day1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 23, minute: 50))!
        let day2 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 0, minute: 10))!

        let records = [record(id: 1, app: "Safari", bundle: "com.apple.Safari", start: day1, end: day2, duration: 1200)]
        let range1 = UsageStatistics.dayRange(containing: day1, calendar: calendar)
        let range2 = UsageStatistics.dayRange(containing: day2, calendar: calendar)
        let now = day2.addingTimeInterval(60)

        let summary1 = UsageStatistics.summary(records: records, range: range1, now: now)
        let summary2 = UsageStatistics.summary(records: records, range: range2, now: now)

        t.equal(range1.start, calendar.date(from: DateComponents(year: 2026, month: 12, day: 11))!)
        t.equal(summary1.totalSeconds, 600)
        t.equal(summary2.totalSeconds, 600)
        t.equal(summary1.segments.count, 1)
        t.equal(summary2.segments[0].startedAt, range2.start)
        t.equal(summary1.totalSeconds + summary2.totalSeconds, 1200)
    }

    t.test("进行中的记录用 now 计算实时时长") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let records = [record(id: 1, app: "Safari", bundle: "com.apple.Safari", start: base, end: nil, duration: 0)]
        let range = DateInterval(start: base.addingTimeInterval(-10), duration: 100)
        let summary = UsageStatistics.summary(records: records, range: range, now: base.addingTimeInterval(30))

        t.equal(summary.totalSeconds, 30)
        t.equal(summary.segments.first?.isOpen, true)
        t.expect(summary.segments.first?.endedAt == nil, "进行中记录 endedAt 应为 nil")
    }

    t.test("区间外记录不计入") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let records = [
            record(id: 1, app: "Safari", bundle: nil, start: base.addingTimeInterval(-100), end: base.addingTimeInterval(-50), duration: 50)
        ]
        let range = DateInterval(start: base, duration: 100)
        let summary = UsageStatistics.summary(records: records, range: range, now: base)
        t.equal(summary.totalSeconds, 0)
        t.equal(summary.segments.count, 0)
    }
}

func runDatabaseTests(_ t: TestHarness) {
    t.test("插入 / 关闭记录，重叠查询可读回") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let id = try db.insertOpenSegment(appName: "Safari", bundleID: "com.apple.Safari", startedAt: start)

        var open = try db.openSegments()
        t.equal(open.count, 1)
        t.equal(open.first?.id, id)
        t.equal(open.first?.isOpen, true)

        try db.closeSegment(id: id, endedAt: start.addingTimeInterval(12), durationSeconds: 12)
        open = try db.openSegments()
        t.equal(open.count, 0)

        let rows = try db.records(overlapping: DateInterval(start: start.addingTimeInterval(-60), duration: 600))
        t.equal(rows.count, 1)
        t.equal(rows.first?.durationSeconds, 12)
        t.equal(rows.first?.endedAt, start.addingTimeInterval(12))
    }

    t.test("重叠查询排除区间外记录") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let oldID = try db.insertOpenSegment(appName: "Old", bundleID: nil, startedAt: base.addingTimeInterval(-1000))
        try db.closeSegment(id: oldID, endedAt: base.addingTimeInterval(-900), durationSeconds: 100)
        let newID = try db.insertOpenSegment(appName: "New", bundleID: nil, startedAt: base.addingTimeInterval(100))
        try db.closeSegment(id: newID, endedAt: base.addingTimeInterval(200), durationSeconds: 100)

        let rows = try db.records(overlapping: DateInterval(start: base, duration: 1000))
        t.equal(rows.map(\.appName), ["New"])
    }

    t.test("meta 读写往返（含毫秒）") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let date = Date(timeIntervalSince1970: 1_700_000_123.456)
        try db.setMeta("heartbeat_at", Timestamp.string(from: date))
        let parsed = try t.unwrap(try db.metaDate("heartbeat_at"))
        t.close(parsed.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.01)
    }

    t.test("monitor_session 生命周期与暂停秒数") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let id = try db.startMonitorSession(at: start)
        t.equal(try db.openSessions().count, 1)

        try db.finishMonitorSession(id: id, at: start.addingTimeInterval(100), pausedSeconds: 30, note: "正常退出")
        t.equal(try db.openSessions().count, 0)

        let sessions = try db.allSessions()
        t.equal(sessions.count, 1)
        t.equal(sessions.first?.pausedSeconds, 30)
        t.equal(sessions.first?.note, "正常退出")
    }

    t.test("文件数据库关闭重开后数据保留") {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("timetrace-test-\(UUID().uuidString)")
            .appendingPathComponent("timetrace.sqlite3")
        defer { try? FileManager.default.removeItem(at: temp.deletingLastPathComponent()) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        do {
            let db = try TimeTraceDatabase(path: temp.path)
            _ = try db.insertOpenSegment(appName: "Safari", bundleID: "com.apple.Safari", startedAt: start)
            try db.setMeta("heartbeat_at", Timestamp.string(from: start.addingTimeInterval(5)))
        }
        let reopened = try TimeTraceDatabase(path: temp.path)
        t.equal(try reopened.openSegments().count, 1)
        t.expect(try reopened.metaDate("heartbeat_at") != nil, "心跳时间应持久化")
    }
}
