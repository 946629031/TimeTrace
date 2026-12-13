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

    t.test("自记: 开始等于结束的零时长记录能落库并按天取回") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let moment = date(12, 14, 30)
        try db.insertDiaryEntry(startAt: moment, endAt: moment, label: "当下这件事")

        let day = UsageStatistics.dayRange(containing: date(12, 20, 0), calendar: calendar)
        let rows = try db.diaryEntries(overlapping: day)
        t.equal(rows.count, 1, "零时长也要能查到")
        t.equal(rows.first?.durationSeconds, 0)
        t.equal(rows.first?.label, "当下这件事")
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

    t.test("自记: 改时间与内容后仍是同一条, created_at 不变") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let created = date(12, 1, 0)
        let id = try db.insertDiaryEntry(startAt: date(12, 13, 0), endAt: date(12, 15, 18),
                                        label: "学习", createdAt: created)
        try db.updateDiaryEntry(id: id, startAt: date(12, 13, 30), endAt: date(12, 16, 0),
                                label: "学习（续）")

        let day = UsageStatistics.dayRange(containing: date(12, 18, 0), calendar: calendar)
        let rows = try db.diaryEntries(overlapping: day)
        t.equal(rows.count, 1, "改不是删了再插")
        t.equal(rows.first?.id, id)
        t.equal(rows.first?.startAt, date(12, 13, 30))
        t.equal(rows.first?.endAt, date(12, 16, 0))
        t.equal(rows.first?.label, "学习（续）")
        t.equal(rows.first?.durationSeconds, 2 * 3600 + 30 * 60)
        t.equal(rows.first?.createdAt, created, "首次写入的时刻不动")
    }

    t.test("自记: 改到别的时间段后, 落在正确的日期里") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let id = try db.insertDiaryEntry(startAt: date(12, 22, 0), endAt: date(12, 23, 0), label: "夜读")
        // 往后挪一小时, 跨过零点
        try db.updateDiaryEntry(id: id, startAt: date(12, 23, 30), endAt: date(13, 0, 30), label: "夜读")

        let day12 = UsageStatistics.dayRange(containing: date(12, 12, 0), calendar: calendar)
        let day13 = UsageStatistics.dayRange(containing: date(13, 12, 0), calendar: calendar)
        t.equal(try db.diaryEntries(overlapping: day12).count, 1, "12 日仍能看到(23:30 起)")
        t.equal(try db.diaryEntries(overlapping: day13).count, 1, "13 日也能看到(到 00:30)")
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

    // MARK: 草稿播种（开始记录 / 记录结束）

    func seed(_ draft: DiaryDraft, now: Date, lastEnd: Date? = nil) -> DiaryDraft {
        DiaryDraftPlanner.seed(draft: draft,
                               day: date(12, 0, 0),
                               now: now,
                               lastEntryEnd: lastEnd,
                               calendar: calendar)
    }

    t.test("草稿: 今天也不再用此刻播种, 空草稿停在 09:00") {
        let draft = seed(DiaryDraft(), now: date(12, 14, 31))
        t.equal(draft.start, date(12, 9, 0), "不再写入切页的当前时刻")
        t.equal(draft.startPinned, false)
        t.equal(draft.end, date(12, 10, 0), "结束顺延一小时")
        t.equal(draft.endPinned, false)
    }

    t.test("草稿: 未钉住的开始时间切页后保留, 不被此刻覆盖") {
        let draft = DiaryDraft(start: date(12, 10, 15), end: date(12, 11, 15))
        let reseeded = seed(draft, now: date(12, 14, 31))
        t.equal(reseeded.start, date(12, 10, 15), "手工填的时间不能被当前时刻盖掉")
        t.equal(reseeded.startPinned, false, "没点过按钮就不该变成已钉住")
        t.equal(reseeded.end, date(12, 11, 15))
    }

    t.test("草稿: 已有值优先于接续当天最后一条") {
        let draft = DiaryDraft(start: date(12, 10, 15))
        let reseeded = seed(draft, now: date(12, 14, 0), lastEnd: date(12, 18, 0))
        t.equal(reseeded.start, date(12, 10, 15), "切页时草稿值比上一条结束更权威")
    }

    t.test("草稿: 点过开始记录后, 重新播种不会把时刻改成现在") {
        // 02:29 点了开始记录, 03:10 切走再切回来
        var pinned = seed(DiaryDraft(), now: date(12, 2, 29))
        pinned = DiaryDraftPlanner.markStart(draft: pinned, now: date(12, 2, 29),
                                             day: date(12, 0, 0), calendar: calendar)
        let reseeded = seed(pinned, now: date(12, 3, 10))
        t.equal(reseeded.start, date(12, 2, 29), "开始时间以「开始记录」为准")
        t.equal(reseeded.startPinned, true, "钉住状态要跨页存活")
    }

    t.test("草稿: 开始记录会抹掉秒, 只保留到分钟") {
        let now = date(12, 2, 29).addingTimeInterval(47)
        let draft = DiaryDraftPlanner.markStart(draft: DiaryDraft(), now: now,
                                                day: date(12, 0, 0), calendar: calendar)
        t.equal(draft.start, date(12, 2, 29), "02:29:47 记成 02:29, 和输入框显示一致")
        t.equal(draft.end, date(12, 3, 29), "结束仍在开始之后一小时")
    }

    t.test("草稿: 点过记录结束, 重新播种保留结束时刻") {
        let draft = DiaryDraft(start: date(12, 2, 29), end: date(12, 3, 10),
                               startPinned: true, endPinned: true)
        let reseeded = seed(draft, now: date(12, 5, 0))
        t.equal(reseeded.end, date(12, 3, 10), "结束时间也要跨页存活")
        t.equal(reseeded.endPinned, true)
    }

    t.test("草稿: 结束时刻早于开始时刻时不保留, 重新顺延一小时") {
        let draft = DiaryDraft(start: date(12, 10, 0), end: date(12, 9, 0),
                               startPinned: true, endPinned: true)
        let reseeded = seed(draft, now: date(12, 10, 5))
        t.equal(reseeded.end, date(12, 11, 0), "旧的结束无效, 回到开始 + 1 小时")
        t.equal(reseeded.endPinned, false)
    }

    t.test("草稿: 结束等于开始时保留, 不被顺延成一小时（零时长合法）") {
        let draft = DiaryDraft(start: date(12, 10, 0), end: date(12, 10, 0),
                               startPinned: true, endPinned: true)
        let reseeded = seed(draft, now: date(12, 10, 5))
        t.equal(reseeded.end, date(12, 10, 0), "相等是用户记下的零时长, 不是输错")
        t.equal(reseeded.endPinned, true, "仍由用户说了算")
    }

    t.test("草稿: 先记结束再记开始, 结束仍晚于新开始就保留") {
        var draft = DiaryDraft(start: date(12, 2, 0), end: date(12, 3, 20),
                               startPinned: true, endPinned: true)
        draft = DiaryDraftPlanner.markStart(draft: draft, now: date(12, 2, 40),
                                            day: date(12, 0, 0), calendar: calendar)
        t.equal(draft.start, date(12, 2, 40))
        t.equal(draft.end, date(12, 3, 20), "只是修正开始时刻, 不该吞掉已记的结束")
    }

    t.test("草稿: 新的开始晚于旧结束, 旧结束作废重给一小时") {
        let draft = DiaryDraft(start: date(12, 2, 0), end: date(12, 3, 0),
                               startPinned: true, endPinned: true)
        let marked = DiaryDraftPlanner.markStart(draft: draft, now: date(12, 3, 30),
                                                 day: date(12, 0, 0), calendar: calendar)
        t.equal(marked.start, date(12, 3, 30))
        t.equal(marked.end, date(12, 4, 30))
        t.equal(marked.endPinned, false)
    }

    t.test("草稿: 点开始记录时, 若已记的结束恰好等于此刻则保留（同分钟点两个按钮）") {
        let draft = DiaryDraft(start: date(12, 2, 0), end: date(12, 2, 30),
                               startPinned: true, endPinned: true)
        let marked = DiaryDraftPlanner.markStart(draft: draft, now: date(12, 2, 30),
                                                 day: date(12, 0, 0), calendar: calendar)
        t.equal(marked.start, date(12, 2, 30))
        t.equal(marked.end, date(12, 2, 30), "抹到分钟后两端相等, 不该被重设成 +1 小时")
        t.equal(marked.endPinned, true)
    }

    t.test("草稿: 顺延一小时不越过 23:59") {
        let draft = seed(DiaryDraft(start: date(12, 23, 40)), now: date(12, 23, 40))
        t.equal(draft.start, date(12, 23, 40))
        t.equal(draft.end, date(12, 23, 59), "跨零点会被判成结束早于开始")
    }

    t.test("草稿: 看别的日子时, 开始时间接在当天最后一条之后") {
        let draft = DiaryDraftPlanner.seed(draft: DiaryDraft(),
                                           day: date(11, 0, 0),
                                           now: date(12, 14, 0),
                                           lastEntryEnd: date(11, 18, 30),
                                           calendar: calendar)
        t.equal(draft.start, date(11, 18, 30), "不是此刻, 也不是 09:00")
        t.equal(draft.end, date(11, 19, 30))
    }

    t.test("草稿: 看别的日子且当天没记录时停在 09:00") {
        let draft = DiaryDraftPlanner.seed(draft: DiaryDraft(),
                                           day: date(10, 0, 0),
                                           now: date(12, 14, 0),
                                           lastEntryEnd: date(11, 18, 30),
                                           calendar: calendar)
        t.equal(draft.start, date(10, 9, 0), "别的日子的记录不接续过来")
    }

    t.test("草稿: 钉住的是昨天, 今天切回来不再用此刻") {
        let draft = DiaryDraft(start: date(11, 8, 0), end: date(11, 9, 0),
                               startPinned: true, endPinned: true)
        let reseeded = seed(draft, now: date(12, 14, 0))
        t.equal(reseeded.start, date(12, 9, 0), "跨日的钉住值不作数, 也不写当前时刻")
        t.equal(reseeded.startPinned, false)
    }
}
