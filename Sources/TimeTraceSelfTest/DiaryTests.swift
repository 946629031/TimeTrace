import Foundation
import TimeTraceCore

/// 自记（v5）的用例：落库、按天取、删除，以及时间块的分列布局。
func runDiaryTests(_ t: TestHarness) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    calendar.locale = Locale(identifier: "zh_CN")

    func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day,
                                           hour: hour, minute: minute))!
    }

    func entry(_ id: Int64, _ label: String, _ start: Date, _ end: Date) -> DiaryEntryRecord {
        DiaryEntryRecord(id: id, startAt: start, endAt: end, label: label, createdAt: start)
    }

    // MARK: 落库

    t.test("自记: 插入后能按天取回, 时长按 end-start 算") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let start = date(12, 13, 0), end = date(12, 15, 18)
        try db.insertDiaryEntry(startAt: start, endAt: end, label: "学习")

        let day = UsageStatistics.dayRange(containing: date(12, 20, 0), calendar: calendar)
        let rows = try db.diaryEntries(overlapping: day)
        t.equal(rows.count, 1)
        t.equal(rows.first?.label, "学习")
        t.equal(rows.first?.durationSeconds, 2 * 3600 + 18 * 60)
    }

    t.test("自记: 只取与当天有交集的记录") {
        let db = try TimeTraceDatabase(path: ":memory:")
        try db.insertDiaryEntry(startAt: date(11, 22, 0), endAt: date(11, 23, 0), label: "昨天")
        try db.insertDiaryEntry(startAt: date(12, 9, 0), endAt: date(12, 10, 0), label: "今天")
        try db.insertDiaryEntry(startAt: date(13, 9, 0), endAt: date(13, 10, 0), label: "明天")

        let day = UsageStatistics.dayRange(containing: date(12, 12, 0), calendar: calendar)
        let rows = try db.diaryEntries(overlapping: day)
        t.equal(rows.map(\.label), ["今天"])
    }

    t.test("自记: 跨零点的记录两天都能看到") {
        let db = try TimeTraceDatabase(path: ":memory:")
        try db.insertDiaryEntry(startAt: date(12, 23, 30), endAt: date(13, 0, 40), label: "加班")

        let day12 = UsageStatistics.dayRange(containing: date(12, 12, 0), calendar: calendar)
        let day13 = UsageStatistics.dayRange(containing: date(13, 12, 0), calendar: calendar)
        t.equal(try db.diaryEntries(overlapping: day12).count, 1)
        t.equal(try db.diaryEntries(overlapping: day13).count, 1)
    }

    t.test("自记: 按开始时间升序, 删除后不再出现") {
        let db = try TimeTraceDatabase(path: ":memory:")
        try db.insertDiaryEntry(startAt: date(12, 15, 0), endAt: date(12, 16, 0), label: "后")
        let earlyID = try db.insertDiaryEntry(startAt: date(12, 9, 0), endAt: date(12, 10, 0), label: "先")

        let day = UsageStatistics.dayRange(containing: date(12, 12, 0), calendar: calendar)
        t.equal(try db.diaryEntries(overlapping: day).map(\.label), ["先", "后"])

        try db.deleteDiaryEntry(id: earlyID)
        t.equal(try db.diaryEntries(overlapping: day).map(\.label), ["后"])
    }

    // MARK: 布局

    t.test("布局: 互不重叠的事件全在第一列") {
        let blocks = DiaryStatistics.layout(entries: [
            entry(1, "学习", date(12, 13, 0), date(12, 15, 18)),
            entry(2, "休息", date(12, 16, 30), date(12, 17, 0)),
        ])
        t.equal(blocks.count, 2)
        t.equal(blocks.map(\.column), [0, 0])
        t.equal(blocks.map(\.columnCount), [1, 1], "分成两簇, 各自独占整宽")
    }

    t.test("布局: 真重叠的事件分列并排") {
        let blocks = DiaryStatistics.layout(entries: [
            entry(1, "学习", date(12, 13, 0), date(12, 15, 0)),
            entry(2, "听歌", date(12, 14, 0), date(12, 14, 40)),
        ])
        t.equal(blocks.map(\.column), [0, 1])
        t.equal(blocks.map(\.columnCount), [2, 2], "同一簇里两块各占一半")
    }

    t.test("布局: 短事件被撑到最小时长后, 会把后面的事件挤到第二列") {
        // 9 分钟的真实时长撑到 30 分钟后, 14:00 的那条就撞上了 13:45 的尾巴
        let blocks = DiaryStatistics.layout(entries: [
            entry(1, "看抖音", date(12, 13, 45), date(12, 13, 54)),
            entry(2, "回消息", date(12, 14, 0), date(12, 14, 20)),
        ])
        t.equal(blocks.map(\.column), [0, 1], "第一块渲染到 14:15, 与第二块重叠")
        t.equal(blocks.map(\.columnCount), [2, 2])
    }

    t.test("布局: 分簇后列数各算各的, 不会全轴一起缩窄") {
        let blocks = DiaryStatistics.layout(entries: [
            entry(1, "A", date(12, 9, 0), date(12, 10, 0)),
            entry(2, "B", date(12, 9, 30), date(12, 10, 30)),
            entry(3, "C", date(12, 15, 0), date(12, 16, 0)),
        ])
        t.equal(blocks.map(\.column), [0, 1, 0])
        t.equal(blocks.map(\.columnCount), [2, 2, 1], "晚场只有一块, 独占整宽")
    }

    t.test("布局: 同一时刻开始的按 id 稳定排序") {
        let blocks = DiaryStatistics.layout(entries: [
            entry(7, "后来的", date(12, 10, 0), date(12, 11, 0)),
            entry(3, "先建的", date(12, 10, 0), date(12, 11, 0)),
        ])
        t.equal(blocks.map(\.id), [3, 7])
        t.equal(blocks.map(\.column), [0, 1], "完全重叠必然分两列")
    }
}
