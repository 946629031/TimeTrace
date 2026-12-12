import Foundation

// MARK: - 统计结果模型

public struct AppUsageSummary: Identifiable, Equatable, Sendable {
    public let key: String
    public let appName: String
    public let bundleID: String?
    public let seconds: Int
    public let fraction: Double

    public var id: String { key }
}

public struct UsageSegmentRow: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let appName: String
    public let bundleID: String?
    public let startedAt: Date
    public let endedAt: Date?
    public let durationSeconds: Int
    public let isOpen: Bool

    public init(id: Int64, appName: String, bundleID: String?, startedAt: Date,
                endedAt: Date?, durationSeconds: Int, isOpen: Bool) {
        self.id = id
        self.appName = appName
        self.bundleID = bundleID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.isOpen = isOpen
    }
}

public struct UsageSummary: Equatable, Sendable {
    public let range: DateInterval
    public let totalSeconds: Int
    public let apps: [AppUsageSummary]
    public let segments: [UsageSegmentRow]

    public init(range: DateInterval, totalSeconds: Int, apps: [AppUsageSummary], segments: [UsageSegmentRow]) {
        self.range = range
        self.totalSeconds = totalSeconds
        self.apps = apps
        self.segments = segments
    }

    public static let empty = UsageSummary(range: DateInterval(start: Date(), duration: 0), totalSeconds: 0, apps: [], segments: [])
}

// MARK: - 统计计算

public enum UsageStatistics {
    /// 把与某天有交集的记录裁剪到该天，聚合成按应用排序的汇总 + 明细行。
    ///
    /// - 裁剪用真实日期比较（DateInterval），不按字符串截断，天然支持任意时区与跨日。
    /// - 进行中的记录以 `now` 作为临时结束时间，因此今日总时长是"实时"的。
    /// - 明细行展示的是"该天内的片段"（跨日记录会被切成两行看），保证明细之和 == 总时长。
    /// - 明细行按开始时间**倒序**返回（最新在最上面）；应用汇总仍按总时长降序。
    public static func summary(records: [AppUsageRecord],
                               range: DateInterval,
                               now: Date) -> UsageSummary {
        var buckets: [String: (name: String, bundleID: String?, seconds: Int)] = [:]
        var rows: [UsageSegmentRow] = []

        for record in records {
            let rawEnd = record.endedAt ?? now
            let clippedStart = max(record.startedAt, range.start)
            let clippedEnd = min(rawEnd, range.end)

            // 完全落在区间外的记录跳过（SQL 已过滤，这里再兜底）。
            guard clippedEnd > clippedStart else { continue }

            let seconds = max(0, Int(clippedEnd.timeIntervalSince(clippedStart).rounded()))
            guard seconds > 0 else { continue }

            let key = record.bundleID?.isEmpty == false ? "bundle:\(record.bundleID!)" : "name:\(record.appName)"
            if var bucket = buckets[key] {
                bucket.seconds += seconds
                buckets[key] = bucket
            } else {
                buckets[key] = (record.appName, record.bundleID, seconds)
            }

            rows.append(UsageSegmentRow(
                id: record.id,
                appName: record.appName,
                bundleID: record.bundleID,
                startedAt: clippedStart,
                endedAt: record.endedAt == nil ? nil : clippedEnd,
                durationSeconds: seconds,
                isOpen: record.endedAt == nil
            ))
        }

        let total = buckets.values.reduce(0) { $0 + $1.seconds }
        let apps = buckets.map { key, value in
            AppUsageSummary(
                key: key,
                appName: value.name,
                bundleID: value.bundleID,
                seconds: value.seconds,
                fraction: total > 0 ? Double(value.seconds) / Double(total) : 0
            )
        }
        .sorted { lhs, rhs in
            if lhs.seconds == rhs.seconds { return lhs.appName < rhs.appName }
            return lhs.seconds > rhs.seconds
        }

        // 明细按"最新在最上面"展示：开始时间倒序，同一时刻用 id 倒序兜底，保证顺序稳定。
        let segments = rows.sorted { lhs, rhs in
            if lhs.startedAt == rhs.startedAt { return lhs.id > rhs.id }
            return lhs.startedAt > rhs.startedAt
        }

        return UsageSummary(range: range, totalSeconds: total, apps: apps, segments: segments)
    }

    /// 本地日界。历史查询、跨日裁剪全部基于它。
    public static func dayRange(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        if let interval = calendar.dateInterval(of: .day, for: date) { return interval }
        let start = calendar.startOfDay(for: date)
        return DateInterval(start: start, duration: 24 * 3600)
    }

    public static func isSameDay(_ lhs: Date, _ rhs: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(lhs, inSameDayAs: rhs)
    }
}
