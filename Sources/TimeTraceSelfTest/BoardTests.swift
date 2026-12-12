import Foundation
import TimeTraceCore

/// 看板分桶（按小时 / 按天）的用例。
func runBoardTests(_ t: TestHarness) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    calendar.locale = Locale(identifier: "zh_CN")

    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day,
                                           hour: hour, minute: minute))!
    }

    func segment(_ start: Date, _ end: Date, name: String = "App") -> UsageSegmentRow {
        UsageSegmentRow(id: 1, appName: name, bundleID: "com.example.app",
                        startedAt: start, endedAt: end,
                        durationSeconds: Int(end.timeIntervalSince(start).rounded()),
                        isOpen: false)
    }

    t.test("小时分桶: 22:30-23:30 按比例切成两桶") {
        let day = UsageStatistics.dayRange(containing: date(2026, 12, 12, 12, 0), calendar: calendar)
        let buckets = BoardStatistics.hourlyBuckets(
            segments: [segment(date(2026, 12, 12, 22, 30), date(2026, 12, 12, 23, 30))],
            range: day, now: date(2026, 12, 12, 23, 30), calendar: calendar)

        t.equal(buckets.count, 24, "固定 24 桶")
        t.equal(buckets[22].seconds, 1800)
        t.equal(buckets[23].seconds, 1800)
        t.equal(buckets.reduce(0) { $0 + $1.seconds }, 3600, "桶之和等于总时长")
        t.equal(buckets[0].seconds, 0)
    }

    t.test("小时分桶: 跨日部分被当天裁掉, 不串到次日") {
        let day = UsageStatistics.dayRange(containing: date(2026, 12, 12, 23, 0), calendar: calendar)
        let buckets = BoardStatistics.hourlyBuckets(
            segments: [segment(date(2026, 12, 12, 23, 0), date(2026, 12, 13, 1, 0))],
            range: day, now: date(2026, 12, 13, 1, 0), calendar: calendar)

        t.equal(buckets[23].seconds, 3600, "只算到当天 24 点")
        t.equal(buckets.reduce(0) { $0 + $1.seconds }, 3600)
    }

    t.test("小时分桶: 进行中的片段以 now 收口") {
        let day = UsageStatistics.dayRange(containing: date(2026, 12, 12, 9, 0), calendar: calendar)
        let open = UsageSegmentRow(id: 2, appName: "App", bundleID: nil,
                                   startedAt: date(2026, 12, 12, 9, 0), endedAt: nil,
                                   durationSeconds: 0, isOpen: true)
        let buckets = BoardStatistics.hourlyBuckets(
            segments: [open], range: day, now: date(2026, 12, 12, 9, 45), calendar: calendar)

        t.equal(buckets[9].seconds, 2700, "9:00 到 now 共 45 分钟")
        t.equal(buckets[10].seconds, 0)
    }

    t.test("近 7 天趋势: 空白天补 0, 最后一天是选中日, 今天有标记") {
        let now = date(2026, 12, 12, 12, 0)
        let records = [
            AppUsageRecord(id: 1, appName: "A", bundleID: nil,
                           startedAt: date(2026, 12, 12, 10, 0),
                           endedAt: date(2026, 12, 12, 10, 10),
                           durationSeconds: 600, createdAt: now),
            AppUsageRecord(id: 2, appName: "A", bundleID: nil,
                           startedAt: date(2026, 12, 9, 8, 0),
                           endedAt: date(2026, 12, 9, 8, 20),
                           durationSeconds: 1200, createdAt: now)
        ]

        let buckets = BoardStatistics.dailyBuckets(records: records, days: 7,
                                                  endingAt: now, now: now, calendar: calendar)
        t.equal(buckets.count, 7)
        t.equal(calendar.startOfDay(for: buckets.last!.day),
                calendar.startOfDay(for: now), "最后一格是选中日")
        t.equal(buckets.last?.seconds, 600)
        t.equal(buckets.last?.isToday, true)
        t.equal(buckets[buckets.count - 4].seconds, 1200, "9 号那笔落在倒数第 4 格")
        t.equal(buckets.first?.seconds, 0, "空白天补 0")
    }
}
