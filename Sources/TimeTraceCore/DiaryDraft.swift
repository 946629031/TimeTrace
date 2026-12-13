import Foundation

/// 自记页正在填的那一段。
///
/// `startPinned` / `endPinned` 是给「开始记录」「记录结束」两个按钮用的：
/// 点过之后这一端就由用户说了算, 图标从时钟变成对勾.
/// 切页不再写入「当前时刻」: 草稿里已有的值一律保留, 只有空值才按默认规则播种
/// （接在这一天最后一条之后, 再没有就停在 09:00）.
/// 两端允许完全相等（记一件当下发生、没有长度的事）, 只要求开始不晚于结束.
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
    /// - 开始时间: 草稿里已有且仍属于这一天的值一律保留（不管有没有点过「开始记录」）;
    ///   否则接在这一天最后一条之后、再没有就停在 09:00. **不再用「此刻」覆盖**,
    ///   所以切走再切回来、或添加完一条接着记下一段时, 填好的时间不会被系统改写.
    /// - 结束时间: 手工记过且不早于开始时间就保留（相等也算, 允许零时长）, 否则顺延一小时.
    ///
    /// `now` 留在签名里只是为了少改调用方, 播种规则已经和当前时刻无关.
    public static func seed(draft: DiaryDraft,
                            day: Date,
                            now: Date,
                            lastEntryEnd: Date?,
                            calendar: Calendar) -> DiaryDraft {
        var result = draft

        let keepStart = draft.start.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        if !keepStart {
            if let lastEntryEnd, calendar.isDate(lastEntryEnd, inSameDayAs: day) {
                result.start = lastEntryEnd
            } else {
                result.start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
            }
            result.startPinned = false
        }

        let start = result.start ?? now
        // 结束等于开始是合法的零时长, 用 >= 保留, 别顺延成一小时.
        let keepEnd = result.endPinned && (result.end.map { $0 >= start } ?? false)
        if !keepEnd {
            result.end = min(start.addingTimeInterval(3600), dayLastMinute(of: day, calendar: calendar))
            result.endPinned = false
        }

        return result
    }

    /// 「开始记录」: 把此刻写进开始时间并钉住.
    ///
    /// 已经记过的结束时间只要不早于新的开始就留着（用户只是想修正开始时刻, 相等也算）;
    /// 早于新开始的旧结束已经不作数了, 重新给一小时.
    public static func markStart(draft: DiaryDraft,
                                 now: Date,
                                 day: Date,
                                 calendar: Calendar) -> DiaryDraft {
        var result = draft
        let stamp = minutePrecision(now)
        result.start = stamp
        result.startPinned = true

        if let end = result.end, end >= stamp {
            // 保留用户已经记过的结束时刻（含与开始相等的情况）
        } else {
            result.end = min(stamp.addingTimeInterval(3600),
                             dayLastMinute(of: day, calendar: calendar))
            result.endPinned = false
        }
        return result
    }
}
