import Foundation

// MARK: - 看板分桶

/// 一天里的第 N 个整点有多少秒被记录。
public struct BoardHourBucket: Identifiable, Equatable, Sendable {
    public let hour: Int
    public let seconds: Int

    public var id: Int { hour }

    public init(hour: Int, seconds: Int) {
        self.hour = hour
        self.seconds = seconds
    }
}

/// 趋势里的一根柱子：某一天的总时长。
public struct BoardDayBucket: Identifiable, Equatable, Sendable {
    public let day: Date
    public let seconds: Int
    public let isToday: Bool

    public var id: Date { day }

    public init(day: Date, seconds: Int, isToday: Bool) {
        self.day = day
        self.seconds = seconds
        self.isToday = isToday
    }
}

/// 看板需要的两种聚合：按小时、按天。
///
/// 只做分桶, 不重复定义口径: 按天直接复用 `UsageStatistics.summary` 的裁剪结果,
/// 按小时切的是已经裁剪过的明细片段, 因此看板数字与明细页永远对得上。
public enum BoardStatistics {

    /// 把一天的片段按**本地整点**切成 24 个桶。
    ///
    /// - 跨小时的片段按时间比例切开, 跨日部分先被 `range` 裁掉。
    /// - 24 个桶之和 == 这些片段的 `durationSeconds` 之和 (余数补给小数部分最大的桶),
    ///   界面上"总时长"和柱子加起来不会差一两秒。
    public static func hourlyBuckets(segments: [UsageSegmentRow],
                                     range: DateInterval,
                                     now: Date,
                                     calendar: Calendar = .current) -> [BoardHourBucket] {
        var accumulated = [Double](repeating: 0, count: 24)

        for segment in segments {
            let rawEnd = segment.endedAt ?? now
            var cursor = max(segment.startedAt, range.start)
            let stop = min(rawEnd, range.end)

            while cursor < stop {
                let hourEnd = calendar.dateInterval(of: .hour, for: cursor)?.end ?? stop
                let sliceEnd = min(hourEnd, stop)
                // 防御: 时区/日历异常时 hourEnd 可能不前进, 否则会死循环。
                guard sliceEnd > cursor else { break }

                let hour = calendar.component(.hour, from: cursor)
                if hour >= 0, hour < 24 {
                    accumulated[hour] += sliceEnd.timeIntervalSince(cursor)
                }
                cursor = sliceEnd
            }
        }

        // 与 `UsageStatistics.summary` 同一套裁剪口径: 期望总和 = 每段被区间裁剪后的整秒之和。
        let target = segments.reduce(0) { sum, segment in
            let end = segment.endedAt ?? now
            let clippedStart = max(segment.startedAt, range.start)
            let clippedEnd = min(end, range.end)
            guard clippedEnd > clippedStart else { return sum }
            return sum + max(0, Int(clippedEnd.timeIntervalSince(clippedStart).rounded()))
        }

        var values: [Int] = []
        var fractions: [(hour: Int, fraction: Double)] = []
        for hour in 0..<24 {
            let whole = Int(accumulated[hour])
            values.append(whole)
            fractions.append((hour, accumulated[hour] - Double(whole)))
        }

        var remainder = target - values.reduce(0, +)
        if remainder > 0 {
            for item in fractions.sorted(by: { $0.fraction > $1.fraction }) {
                guard remainder > 0 else { break }
                values[item.hour] += 1
                remainder -= 1
            }
        } else if remainder < 0 {
            var excess = -remainder
            for item in fractions.sorted(by: { $0.fraction < $1.fraction }) {
                guard excess > 0 else { break }
                if values[item.hour] > 0 {
                    values[item.hour] -= 1
                    excess -= 1
                }
            }
        }

        return (0..<24).map { BoardHourBucket(hour: $0, seconds: values[$0]) }
    }

    /// 以 `endingAt` 所在日作为最后一天, 往前取 `days` 天, 每天一条。
    ///
    /// - 没有记录的白天返回 0 (界面上画成一条很矮的底线), 不会跳过整格。
    /// - 复用 `UsageStatistics.summary`, 所以进行中的记录也会按 `now` 计入今天。
    public static func dailyBuckets(records: [AppUsageRecord],
                                    days: Int,
                                    endingAt: Date,
                                    now: Date,
                                    calendar: Calendar = .current) -> [BoardDayBucket] {
        guard days > 0 else { return [] }
        let lastDay = calendar.startOfDay(for: endingAt)
        var buckets: [BoardDayBucket] = []

        for offset in stride(from: days - 1, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: lastDay) else { continue }
            let range = UsageStatistics.dayRange(containing: day, calendar: calendar)
            let summary = UsageStatistics.summary(records: records, range: range, now: now)
            buckets.append(BoardDayBucket(day: day,
                                          seconds: summary.totalSeconds,
                                          isToday: calendar.isDate(day, inSameDayAs: now)))
        }
        return buckets
    }
}
