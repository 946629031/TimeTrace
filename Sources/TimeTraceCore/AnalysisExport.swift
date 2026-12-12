import Foundation

// MARK: - 导出数据包

/// 「把某一天交给 AI 分析」的数据包。
///
/// 它不是给人读的报告，而是**自带的说明 + 数据**：`prompt` 写清每张表是什么、
/// 要求返回什么 JSON，`expected_output` 给出形状。agent 只要拿到这一个文件，
/// 就知道该怎么分析、输出什么格式，不需要我们再口述一遍。
///
/// 时间用本地 `HH:mm:ss`（时区写在 `timezone` 里），比 UTC 更适合让人和模型阅读；
/// 库里仍存 UTC，转换只发生在导出这一层。
public struct AnalysisExportPayload: Encodable, Equatable, Sendable {
    public struct Totals: Encodable, Equatable, Sendable {
        public let recordedSeconds: Int
        public let appSegments: Int
        public let pageSegments: Int
        /// 页面太多时只保留占时最久的那些，这里是被省掉的条数（0 表示没有省略）。
        public let omittedPages: Int
        public let gaps: Int
        public let diaryEntries: Int

        public init(recordedSeconds: Int, appSegments: Int, pageSegments: Int,
                    omittedPages: Int, gaps: Int, diaryEntries: Int) {
            self.recordedSeconds = recordedSeconds
            self.appSegments = appSegments
            self.pageSegments = pageSegments
            self.omittedPages = omittedPages
            self.gaps = gaps
            self.diaryEntries = diaryEntries
        }

        private enum CodingKeys: String, CodingKey {
            case recordedSeconds = "recorded_seconds"
            case appSegments = "app_segments"
            case pageSegments = "page_segments"
            case omittedPages = "omitted_pages"
            case gaps
            case diaryEntries = "diary_entries"
        }
    }

    public struct Segment: Encodable, Equatable, Sendable {
        public let app: String
        public let bundleID: String?
        public let start: String
        public let end: String
        public let seconds: Int
        /// 只在进行中的片段出现（true）。已封口的不写这个字段。
        public let open: Bool?

        public init(app: String, bundleID: String?, start: String, end: String,
                    seconds: Int, open: Bool?) {
            self.app = app
            self.bundleID = bundleID
            self.start = start
            self.end = end
            self.seconds = seconds
            self.open = open
        }

        private enum CodingKeys: String, CodingKey {
            case app
            case bundleID = "bundle_id"
            case start
            case end
            case seconds
            case open
        }
    }

    public struct Page: Encodable, Equatable, Sendable {
        public let start: String
        public let end: String
        public let seconds: Int
        public let domain: String
        public let title: String?
        public let url: String
        public let category: String

        public init(start: String, end: String, seconds: Int, domain: String,
                    title: String?, url: String, category: String) {
            self.start = start
            self.end = end
            self.seconds = seconds
            self.domain = domain
            self.title = title
            self.url = url
            self.category = category
        }
    }

    public struct Gap: Encodable, Equatable, Sendable {
        public let start: String
        public let end: String
        public let seconds: Int
        public let reason: String

        public init(start: String, end: String, seconds: Int, reason: String) {
            self.start = start
            self.end = end
            self.seconds = seconds
            self.reason = reason
        }
    }

    public struct Diary: Encodable, Equatable, Sendable {
        public let start: String
        public let end: String
        public let seconds: Int
        public let label: String

        public init(start: String, end: String, seconds: Int, label: String) {
            self.start = start
            self.end = end
            self.seconds = seconds
            self.label = label
        }
    }

    public struct DataBlock: Encodable, Equatable, Sendable {
        public let appUsage: [Segment]
        public let pageUsage: [Page]
        public let pageGap: [Gap]
        public let diary: [Diary]
        public let pageCategories: [String: String]
        public let appCategories: [String: String]

        public init(appUsage: [Segment], pageUsage: [Page], pageGap: [Gap], diary: [Diary],
                    pageCategories: [String: String], appCategories: [String: String]) {
            self.appUsage = appUsage
            self.pageUsage = pageUsage
            self.pageGap = pageGap
            self.diary = diary
            self.pageCategories = pageCategories
            self.appCategories = appCategories
        }

        private enum CodingKeys: String, CodingKey {
            case appUsage = "app_usage"
            case pageUsage = "page_usage"
            case pageGap = "page_gap"
            case diary
            case pageCategories = "page_categories"
            case appCategories = "app_categories"
        }
    }

    public struct ExpectedOutput: Encodable, Equatable, Sendable {
        public struct Interval: Encodable, Equatable, Sendable {
            public let start: String
            public let end: String
            public let label: String
            public let category: String
            public let confidence: Double
            public let note: String

            public init(start: String, end: String, label: String, category: String,
                        confidence: Double, note: String) {
                self.start = start
                self.end = end
                self.label = label
                self.category = category
                self.confidence = confidence
                self.note = note
            }
        }

        public struct Shape: Encodable, Equatable, Sendable {
            public let day: String
            public let summary: String
            public let intervals: [Interval]
            public let highlights: [String]

            public init(day: String, summary: String, intervals: [Interval], highlights: [String]) {
                self.day = day
                self.summary = summary
                self.intervals = intervals
                self.highlights = highlights
            }
        }

        public let description: String
        public let shape: Shape

        public init(description: String, shape: Shape) {
            self.description = description
            self.shape = shape
        }
    }

    public let format: String
    public let formatVersion: Int
    public let exportedAt: String
    public let day: String
    public let timezone: String
    public let totals: Totals
    public let prompt: String
    public let expectedOutput: ExpectedOutput
    public let data: DataBlock

    public init(format: String = AnalysisExportPayload.formatName,
                formatVersion: Int = AnalysisExportPayload.formatVersion,
                exportedAt: String,
                day: String,
                timezone: String,
                totals: Totals,
                prompt: String,
                expectedOutput: ExpectedOutput,
                data: DataBlock) {
        self.format = format
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.day = day
        self.timezone = timezone
        self.totals = totals
        self.prompt = prompt
        self.expectedOutput = expectedOutput
        self.data = data
    }

    public static let formatName = "timetrace-day-export"
    public static let formatVersion = 1

    /// 导出文件的建议文件名，例如 `timetrace-2026-12-13.json`。
    public var suggestedFileName: String { "timetrace-\(day).json" }

    private enum CodingKeys: String, CodingKey {
        case format
        case formatVersion = "format_version"
        case exportedAt = "exported_at"
        case day
        case timezone
        case totals
        case prompt
        case expectedOutput = "expected_output"
        case data
    }

    /// 给 agent 看的 JSON 文本（缩进两格、不转义斜杠）。
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]
        return try encoder.encode(self)
    }

    public func jsonText() throws -> String {
        String(data: try jsonData(), encoding: .utf8) ?? ""
    }
}

// MARK: - 提示词

/// 交给 agent 的说明。刻意写成「先讲数据是什么、再讲要什么」的顺序：
/// 模型最容易出错的是把 `page_gap` 当成「没在用电脑」，以及输出重叠的时间段。
public enum AnalysisPrompt {
    public static func text(day: String) -> String {
        """
        你是一名「时间记录分析师」。下面是一份由时迹（TimeTrace）导出的本地用时记录（JSON），日期是 \(day)。
        请据此还原我这一天从几点到几点分别在做什么。

        【数据是什么】
        - day：这一天（本地日期）。所有时间都是本地时间，格式 HH:mm:ss。
        - data.app_usage：前台应用片段。每条 = 一次连续使用；app 是应用名，seconds 是这一段的秒数。这是主干数据。
        - data.page_usage：Chrome 标签页片段。domain / url / title 描述具体页面，title 可能为空；
          category 是事先打过的标签（study / work / entertainment / unknown）。
        - data.page_gap：在 Chrome 里、但没归属到具体页面的时间（新标签页、chrome:// 页面、扩展没上报等）。
          这**不等于「没在用电脑」**，只是浏览器里的时间无法细分。
        - data.diary：我自己手记的「几点到几点在做什么」。条数少但可靠，优先级高于应用名。
        - data.page_categories / data.app_categories：之前打过的分类，可以参考，但不要盲从。
        - 同一时刻可能有多条记录：以 app_usage 为主线，page_usage 用来补充「在 Chrome 里具体看什么」。
          不需要逐条复述应用切换。

        【任务】
        把这一天切成连续的若干时间段，说明每一段在做什么。

        【输出要求】
        1. 只输出一个 JSON 对象。不要解释文字，不要用 markdown 代码块包裹。
        2. intervals 按时间升序；相邻两段首尾相接（上一段 end == 下一段 start），不允许重叠。
        3. 没有记录的空档也要单独成段，label 写「无记录 / 离开」这类说法，category 用 unknown。
        4. 同一件事尽量合并成一段（通常 10~30 分钟以上）；确实换了事情才切段。
        5. label 用中文，具体到能看懂在做什么，例如「用 Cursor 写导出功能」「看 B 站算法视频」「午休」；
           不要只写应用名。
        6. category 只能是 study / work / entertainment / unknown 之一。
        7. confidence 是 0~1 的小数，表示你对这一段的把握。
        8. note 可选，一句话说明依据（例如「diary 与 Chrome 记录一致」）。
        9. start / end 用 HH:mm；表示一天结束时用 24:00。

        【输出格式】
        {"day":"YYYY-MM-DD","summary":"一句话概括这一天","intervals":[{"start":"09:00","end":"10:30","label":"…","category":"work","confidence":0.9,"note":"…"}],"highlights":["…"]}
        """
    }
}

// MARK: - 组装

public enum AnalysisExportBuilder {
    /// 页面上限。一天里频繁切标签页可能有上千条，全塞进去既费 token 又淹没主线；
    /// 超出的按时长从短到长丢，并在 `totals.omitted_pages` 里报数。
    public static let defaultPageLimit = 400
    public static let defaultGapLimit = 200

    /// 把一天的原始记录组装成导出包。片段与页面应当是**已按日裁剪**的（见 `AnalysisExportBuilder` 的调用方），
    /// 间隙在这里再裁一次，避免跨日间隙把两天混在一起。
    public static func build(day: Date,
                             range: DateInterval,
                             segments: [UsageSegmentRow],
                             pages: [PageUsageRow],
                             gaps: [PageGapRecord],
                             diary: [DiaryEntryRecord],
                             pageCategories: [String: PageCategoryEntry],
                             appCategories: [String: AppCategoryEntry],
                             now: Date,
                             timeZone: TimeZone = .current,
                             pageLimit: Int = defaultPageLimit,
                             gapLimit: Int = defaultGapLimit) -> AnalysisExportPayload {
        let clock = makeFormatter("HH:mm:ss", timeZone: timeZone)
        let dayKey = makeFormatter("yyyy-MM-dd", timeZone: timeZone)

        let stamp = makeFormatter("yyyy-MM-dd'T'HH:mm:ssZZZZZ", timeZone: timeZone)
        let dayText = dayKey.string(from: day)

        let appSegments = segments
            .filter { $0.durationSeconds > 0 }
            .sorted { $0.startedAt < $1.startedAt }
            .map { row in
                AnalysisExportPayload.Segment(
                    app: row.appName,
                    bundleID: row.bundleID,
                    start: clock.string(from: row.startedAt),
                    end: clock.string(from: row.endedAt ?? min(now, range.end)),
                    seconds: row.durationSeconds,
                    open: row.isOpen ? true : nil
                )
            }

        let pageRows = pages
            .filter { $0.durationSeconds > 0 }
            .sorted { $0.startedAt < $1.startedAt }

        var omittedPages = 0
        var keptPages = pageRows
        if pageRows.count > pageLimit {
            keptPages = Array(pageRows.sorted { $0.durationSeconds > $1.durationSeconds }.prefix(pageLimit))
                .sorted { $0.startedAt < $1.startedAt }
            omittedPages = pageRows.count - keptPages.count
        }

        let pageItems = keptPages.map { page in
            AnalysisExportPayload.Page(
                start: clock.string(from: page.startedAt),
                end: clock.string(from: page.endedAt ?? min(now, range.end)),
                seconds: page.durationSeconds,
                domain: page.domain,
                title: page.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                url: page.url,
                category: page.category.rawValue
            )
        }

        // 间隙裁到当天；跨日间隙在两天里各出现一次，各自只算自己那一段。
        var gapItems: [AnalysisExportPayload.Gap] = []
        for gap in gaps {
            let start = max(gap.startedAt, range.start)
            let end = min(gap.endedAt ?? now, range.end)
            let seconds = Int(end.timeIntervalSince(start).rounded())
            guard seconds > 0 else { continue }
            gapItems.append(AnalysisExportPayload.Gap(
                start: clock.string(from: start),
                end: clock.string(from: end),
                seconds: seconds,
                reason: gap.reason
            ))
        }
        gapItems.sort { $0.start < $1.start }
        if gapItems.count > gapLimit {
            gapItems = Array(gapItems.prefix(gapLimit))
        }

        let diaryItems = diary
            .sorted { $0.startAt < $1.startAt }
            .map { entry in
                AnalysisExportPayload.Diary(
                    start: clock.string(from: entry.startAt),
                    end: clock.string(from: entry.endAt),
                    seconds: entry.durationSeconds,
                    label: entry.label
                )
            }

        // 分类只带当天用到的，避免把整张表搬进文件。
        let usedURLKeys = Set(keptPages.map(\.urlKey))
        let pageCategoryMap = pageCategories.reduce(into: [String: String]()) { result, pair in
            guard usedURLKeys.contains(pair.key) else { return }
            result[pair.key] = pair.value.category.rawValue
        }
        let usedAppKeys = Set(segments.map { AppCategoryKey.key(bundleID: $0.bundleID, name: $0.appName) })
        let appCategoryMap = appCategories.reduce(into: [String: String]()) { result, pair in
            guard usedAppKeys.contains(pair.key) else { return }
            result[pair.key] = pair.value.category.rawValue
        }

        let recordedSeconds = segments.reduce(0) { $0 + $1.durationSeconds }

        let totals = AnalysisExportPayload.Totals(
            recordedSeconds: recordedSeconds,
            appSegments: appSegments.count,
            pageSegments: pageItems.count,
            omittedPages: omittedPages,
            gaps: gapItems.count,
            diaryEntries: diaryItems.count
        )

        let shape = AnalysisExportPayload.ExpectedOutput.Shape(
            day: dayText,
            summary: "一句话概括这一天",
            intervals: [
                AnalysisExportPayload.ExpectedOutput.Interval(
                    start: "09:00",
                    end: "10:30",
                    label: "用 Cursor 写导出功能",
                    category: PageCategory.work.rawValue,
                    confidence: 0.9,
                    note: "app_usage 与 page_usage 一致"
                )
            ],
            highlights: ["这一天最投入的时段", "最明显的分心来源"]
        )

        let zoneName = timeZone.identifier
        let offset = timeZone.secondsFromGMT(for: day)
        let sign = offset >= 0 ? "+" : "-"
        let hours = abs(offset) / 3600
        let minutes = (abs(offset) % 3600) / 60
        let offsetText = String(format: "%@%02d:%02d", sign, hours, minutes)

        return AnalysisExportPayload(
            exportedAt: stamp.string(from: now),
            day: dayText,
            timezone: "\(zoneName) (UTC\(offsetText))",
            totals: totals,
            prompt: AnalysisPrompt.text(day: dayText),
            expectedOutput: AnalysisExportPayload.ExpectedOutput(
                description: "只输出这一个 JSON 对象；intervals 首尾相接、不重叠，start/end 为本地 HH:mm。",
                shape: shape
            ),
            data: AnalysisExportPayload.DataBlock(
                appUsage: appSegments,
                pageUsage: pageItems,
                pageGap: gapItems,
                diary: diaryItems,
                pageCategories: pageCategoryMap,
                appCategories: appCategoryMap
            )
        )
    }

    private static func makeFormatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
