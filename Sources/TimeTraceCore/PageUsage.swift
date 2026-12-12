import Foundation

// MARK: - 页面记录模型

public struct PageUsageRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let appUsageID: Int64?
    public let url: String
    public let title: String?
    public let domain: String
    public let host: String?
    public let startedAt: Date
    public let endedAt: Date?
    public let durationSeconds: Int
    public let createdAt: Date

    public init(id: Int64,
                appUsageID: Int64?,
                url: String,
                title: String?,
                domain: String,
                host: String?,
                startedAt: Date,
                endedAt: Date?,
                durationSeconds: Int,
                createdAt: Date) {
        self.id = id
        self.appUsageID = appUsageID
        self.url = url
        self.title = title
        self.domain = domain
        self.host = host
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.createdAt = createdAt
    }

    public var isOpen: Bool { endedAt == nil }
}

public struct PageGapRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let appUsageID: Int64?
    public let startedAt: Date
    public let endedAt: Date?
    public let durationSeconds: Int
    public let reason: String
    public let createdAt: Date

    public init(id: Int64,
                appUsageID: Int64?,
                startedAt: Date,
                endedAt: Date?,
                durationSeconds: Int,
                reason: String,
                createdAt: Date) {
        self.id = id
        self.appUsageID = appUsageID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.reason = reason
        self.createdAt = createdAt
    }

    public var isOpen: Bool { endedAt == nil }
}

// MARK: - 页面统计模型

public struct SiteUsageSummary: Identifiable, Equatable, Sendable {
    public let domain: String
    public let seconds: Int
    public let fraction: Double
    public let topTitle: String?

    public var id: String { domain }

    public init(domain: String, seconds: Int, fraction: Double, topTitle: String?) {
        self.domain = domain
        self.seconds = seconds
        self.fraction = fraction
        self.topTitle = topTitle
    }
}

public struct PageUsageRow: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let appUsageID: Int64?
    public let url: String
    public let title: String?
    public let domain: String
    public let startedAt: Date
    public let endedAt: Date?
    public let durationSeconds: Int
    public let isOpen: Bool

    public init(id: Int64,
                appUsageID: Int64?,
                url: String,
                title: String?,
                domain: String,
                startedAt: Date,
                endedAt: Date?,
                durationSeconds: Int,
                isOpen: Bool) {
        self.id = id
        self.appUsageID = appUsageID
        self.url = url
        self.title = title
        self.domain = domain
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.isOpen = isOpen
    }
}

public struct PageGapSummary: Identifiable, Equatable, Sendable {
    public let reason: String
    public let seconds: Int

    public var id: String { reason }

    public var displayName: String {
        PageGapReason(rawValue: reason)?.displayName ?? reason
    }
}

/// 单日页面汇总。Chrome 总时长与页面时长之和的差额在这里给出解释：
/// `chromeSeconds = pageSeconds + gapSeconds + unclassifiedSeconds`（整数秒四舍五入误差除外）。
public struct PageUsageSummary: Equatable, Sendable {
    public let range: DateInterval
    public let domains: [SiteUsageSummary]
    public let pages: [PageUsageRow]
    public let gaps: [PageGapSummary]
    public let topPages: [PageUsageRow]
    public let chromeSeconds: Int
    public let pageSeconds: Int
    public let gapSeconds: Int
    public let unclassifiedSeconds: Int

    public init(range: DateInterval,
                domains: [SiteUsageSummary],
                pages: [PageUsageRow],
                gaps: [PageGapSummary],
                topPages: [PageUsageRow],
                chromeSeconds: Int,
                pageSeconds: Int,
                gapSeconds: Int,
                unclassifiedSeconds: Int) {
        self.range = range
        self.domains = domains
        self.pages = pages
        self.gaps = gaps
        self.topPages = topPages
        self.chromeSeconds = chromeSeconds
        self.pageSeconds = pageSeconds
        self.gapSeconds = gapSeconds
        self.unclassifiedSeconds = unclassifiedSeconds
    }

    public static let empty = PageUsageSummary(
        range: DateInterval(start: Date(), duration: 0),
        domains: [], pages: [], gaps: [], topPages: [],
        chromeSeconds: 0, pageSeconds: 0, gapSeconds: 0, unclassifiedSeconds: 0
    )
}

// MARK: - 页面统计

public enum PageStatistics {
    /// 把与区间有交集的页面/间隙裁剪到区间内，聚合域名排行，并与 Chrome 的 app_usage 对账。
    ///
    /// - `chromeRecords` 只传 Chrome 的 app_usage 记录（调用方按 bundle id 过滤）。
    /// - 占比分母是 Chrome 总时长（含未归类），因此“网站占比 + 未归类占比 = 100%”。
    public static func summary(pages: [PageUsageRecord],
                               gaps: [PageGapRecord],
                               chromeRecords: [AppUsageRecord],
                               range: DateInterval,
                               now: Date) -> PageUsageSummary {
        var buckets: [String: (seconds: Int, topTitle: String?, topSeconds: Int)] = [:]
        var rows: [PageUsageRow] = []
        var pageSeconds = 0

        for record in pages {
            let rawEnd = record.endedAt ?? now
            let start = max(record.startedAt, range.start)
            let end = min(rawEnd, range.end)
            guard end > start else { continue }
            let seconds = max(0, Int(end.timeIntervalSince(start).rounded()))
            guard seconds > 0 else { continue }
            pageSeconds += seconds

            if var bucket = buckets[record.domain] {
                bucket.seconds += seconds
                if seconds > bucket.topSeconds {
                    bucket.topTitle = record.title
                    bucket.topSeconds = seconds
                }
                buckets[record.domain] = bucket
            } else {
                buckets[record.domain] = (seconds, record.title, seconds)
            }

            rows.append(PageUsageRow(
                id: record.id,
                appUsageID: record.appUsageID,
                url: record.url,
                title: record.title,
                domain: record.domain,
                startedAt: start,
                endedAt: record.endedAt == nil ? nil : end,
                durationSeconds: seconds,
                isOpen: record.endedAt == nil
            ))
        }

        var gapBuckets: [String: Int] = [:]
        var gapSeconds = 0
        for gap in gaps {
            let rawEnd = gap.endedAt ?? now
            let start = max(gap.startedAt, range.start)
            let end = min(rawEnd, range.end)
            guard end > start else { continue }
            let seconds = max(0, Int(end.timeIntervalSince(start).rounded()))
            guard seconds > 0 else { continue }
            gapSeconds += seconds
            gapBuckets[gap.reason, default: 0] += seconds
        }

        var chromeSeconds = 0
        for record in chromeRecords {
            let rawEnd = record.endedAt ?? now
            let start = max(record.startedAt, range.start)
            let end = min(rawEnd, range.end)
            guard end > start else { continue }
            chromeSeconds += max(0, Int(end.timeIntervalSince(start).rounded()))
        }

        let unclassified = max(0, chromeSeconds - pageSeconds - gapSeconds)
        let denominator = chromeSeconds > 0 ? chromeSeconds : pageSeconds
        let domains = buckets.map { domain, bucket in
            SiteUsageSummary(
                domain: domain,
                seconds: bucket.seconds,
                fraction: denominator > 0 ? Double(bucket.seconds) / Double(denominator) : 0,
                topTitle: bucket.topTitle
            )
        }
        .sorted { lhs, rhs in
            if lhs.seconds == rhs.seconds { return lhs.domain < rhs.domain }
            return lhs.seconds > rhs.seconds
        }

        let gaps = gapBuckets.map { PageGapSummary(reason: $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }

        let topPages = rows.sorted { lhs, rhs in
            if lhs.durationSeconds == rhs.durationSeconds {
                return lhs.startedAt < rhs.startedAt
            }
            return lhs.durationSeconds > rhs.durationSeconds
        }

        return PageUsageSummary(
            range: range,
            domains: domains,
            pages: rows.sorted { $0.startedAt < $1.startedAt },
            gaps: gaps,
            topPages: Array(topPages.prefix(5)),
            chromeSeconds: chromeSeconds,
            pageSeconds: pageSeconds,
            gapSeconds: gapSeconds,
            unclassifiedSeconds: unclassified
        )
    }
}
