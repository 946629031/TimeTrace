import Foundation

/// 自记页正在填的那一段。
///
/// `startPinned` / `endPinned` 是给「开始记录」「记录结束」两个按钮用的：
/// 点过之后这一端就由用户说了算, 切到别的页签再切回来也不许被「当前时刻」盖掉.
/// 没点过的一端仍然按默认规则播种（今天 = 此刻, 别的日子 = 接续上一条）.
public struct DiaryDraft: Equatable, Sendable {
    public var start: Date?
    public var end: Date?
    public var startPinned: Bool
    public var endPinned: Bool
    public var label: String

    public init(start: Date? = nil,
                end: Date? = nil,
                startPinned: Bool = false,
                endPinned: Bool = false,
                label: String = "") {
        self.start = start
        self.end = end
        self.startPinned = startPinned
        self.endPinned = endPinned
        self.label = label
    }
}

/// 草稿的播种与「钉住」规则, 与视图无关, 便于自测。
///
/// 视图那边切页签会把整棵子树销毁重建, 所以这些规则必须能接受「当前草稿」当作输入,
/// 每次都从草稿 + 上下文重算一遍, 而不是依赖视图里留存的 `@State`.
public enum DiaryDraftPlanner {
    /// 时间输入只到分钟, 按钮点下来的时刻也抹到这个粒度,
    /// 免得框里显示 02:29 而库里存着 02:29:47, 对账时看着像两回事.
    public static func minutePrecision(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    /// 选中那天最后一分钟: 顺延一小时不要越过它,
    /// 否则跨零点后「结束早于开始」会被当成输错.
    public static func dayLastMinute(of day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day
    }

    /// 播种草稿。
    ///
    /// - 开始时间: 手工记过（`startPinned`）且仍属于这一天就原样保留 —— 这是用户要的优先级;
    ///   否则看今天用此刻、看别的日子接在这一天最后一条之后、再没有就停在 09:00.
    /// - 结束时间: 手工记过且仍然晚于开始时间就保留, 否则从开始时间顺延一小时.
    public static func seed(draft: DiaryDraft,
                            day: Date,
                            now: Date,
                            lastEntryEnd: Date?,
                            calendar: Calendar) -> DiaryDraft {
        var result = draft
        let isToday = calendar.isDate(now, inSameDayAs: day)

        let keepStart = isToday
            && draft.startPinned
            && (draft.start.map { calendar.isDate($0, inSameDayAs: day) } ?? false)

        if !keepStart {
            if isToday {
                result.start = minutePrecision(now)
            } else if let lastEntryEnd, calendar.isDate(lastEntryEnd, inSameDayAs: day) {
                result.start = lastEntryEnd
            } else {
                result.start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
            }
            result.startPinned = false
        }

        let start = result.start ?? now
        let keepEnd = result.endPinned && (result.end.map { $0 > start } ?? false)
        if !keepEnd {
            result.end = min(start.addingTimeInterval(3600), dayLastMinute(of: day, calendar: calendar))
            result.endPinned = false
        }

        return result
    }

    /// 「开始记录」: 把此刻写进开始时间并钉住.
    ///
    /// 已经记过的结束时间如果还在新的开始之后, 就留着（用户只是想修正开始时刻）;
    /// 早于新开始的旧结束已经不作数了, 重新给一小时.
    public static func markStart(draft: DiaryDraft,
                                 now: Date,
                                 day: Date,
                                 calendar: Calendar) -> DiaryDraft {
        var result = draft
        let stamp = minutePrecision(now)
        result.start = stamp
        result.startPinned = true

        if let end = result.end, end > stamp {
            // 保留用户已经记过的结束时刻
        } else {
            result.end = min(stamp.addingTimeInterval(3600),
                             dayLastMinute(of: day, calendar: calendar))
            result.endPinned = false
        }
        return result
    }
}
