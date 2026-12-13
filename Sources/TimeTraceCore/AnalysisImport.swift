import Foundation

// MARK: - 导入模型

/// agent 分析出来的一段活动。时间已换算成绝对时刻（内部按 UTC 存库）。
public struct ParsedAnalysisInterval: Equatable, Sendable {
    public let startAt: Date
    public let endAt: Date
    public let label: String
    public let category: PageCategory
    public let confidence: Double?
    public let note: String?

    public init(startAt: Date, endAt: Date, label: String, category: PageCategory,
                confidence: Double?, note: String?) {
        self.startAt = startAt
        self.endAt = endAt
        self.label = label
        self.category = category
        self.confidence = confidence
        self.note = note
    }

    public var durationSeconds: Int {
        max(0, Int(endAt.timeIntervalSince(startAt).rounded()))
    }
}

/// 解析 + 校验通过、但还没写库的结果。界面拿它做预览，用户确认后才落库。
public struct AnalysisImportPreview: Equatable, Sendable {
    public let day: String
    public let dayStart: Date
    public let dayEnd: Date
    public let summary: String
    public let highlights: [String]
    public let intervals: [ParsedAnalysisInterval]
    /// 能导入但值得提一句的问题（分类写错被当未分类、置信度越界被夹回等）。
    public let warnings: [String]

    public init(day: String, dayStart: Date, dayEnd: Date, summary: String,
                highlights: [String], intervals: [ParsedAnalysisInterval], warnings: [String]) {
        self.day = day
        self.dayStart = dayStart
        self.dayEnd = dayEnd
        self.summary = summary
        self.highlights = highlights
        self.intervals = intervals
        self.warnings = warnings
    }

    public var totalSeconds: Int {
        intervals.reduce(0) { $0 + $1.durationSeconds }
    }

    public func seconds(in category: PageCategory) -> Int {
        intervals.reduce(0) { $0 + ($1.category == category ? $1.durationSeconds : 0) }
    }
}

// MARK: - 错误

public enum AnalysisImportError: Error, Equatable, CustomStringConvertible {
    case empty
    case notJSON
    case missingDay
    case badDay(String)
    case missingIntervals
    case emptyIntervals
    case badInterval(index: Int, reason: String)
    case overlap(currentStart: String, previousEnd: String)
    case outOfDay(index: Int, start: String, end: String)

    public var description: String {
        switch self {
        case .empty:
            return L("import.err.empty")
        case .notJSON:
            return L("import.err.notJSON")
        case .missingDay:
            return L("import.err.missingDay")
        case .badDay(let value):
            return L("import.err.badDay", value)
        case .missingIntervals:
            return L("import.err.missingIntervals")
        case .emptyIntervals:
            return L("import.err.emptyIntervals")
        case .badInterval(let index, let reason):
            return L("import.err.badInterval", index, reason)
        case .overlap(let currentStart, let previousEnd):
            return L("import.err.overlap", currentStart, previousEnd)
        case .outOfDay(let index, let start, let end):
            return L("import.err.outOfDay", index, start, end)
        }
    }
}

// MARK: - 解析

public enum AnalysisImportParser {
    /// 解析 agent 返回的文本。
    ///
    /// 容忍三件事（都是模型常见的输出习惯）：用 ```json 围栏包住、summary 缺失、
    /// category 写成中文。不能容忍的是时间重叠与超出当天——那会把数据库写成两份账。
    public static func parse(text: String,
                             timeZone: TimeZone = .current,
                             calendar: Calendar = .current) throws -> AnalysisImportPreview {
        let cleaned = stripCodeFence(from: text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw AnalysisImportError.empty }
        guard let data = cleaned.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any]
        else { throw AnalysisImportError.notJSON }

        guard let rawDay = (root["day"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawDay.isEmpty
        else { throw AnalysisImportError.missingDay }

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"
        guard let parsedDay = dayFormatter.date(from: rawDay),
              dayFormatter.string(from: parsedDay) == rawDay
        else { throw AnalysisImportError.badDay(rawDay) }

        var dayCalendar = calendar
        dayCalendar.timeZone = timeZone
        let dayStart = dayCalendar.startOfDay(for: parsedDay)
        guard let dayEnd = dayCalendar.date(byAdding: .day, value: 1, to: dayStart) else {
            throw AnalysisImportError.badDay(rawDay)
        }

        let rawList: [Any]
        if let list = root["intervals"] as? [Any] {
            rawList = list
        } else if let list = root["segments"] as? [Any] {
            rawList = list
        } else {
            throw AnalysisImportError.missingIntervals
        }
        guard !rawList.isEmpty else { throw AnalysisImportError.emptyIntervals }

        var warnings: [String] = []
        var parsed: [(interval: ParsedAnalysisInterval, start: Date, end: Date)] = []

        for (offset, item) in rawList.enumerated() {
            let index = offset + 1
            guard let dict = item as? [String: Any] else {
                throw AnalysisImportError.badInterval(index: index, reason: L("import.reason.notObject"))
            }
            guard let startRaw = stringValue(dict["start"]), !startRaw.isEmpty,
                  let endRaw = stringValue(dict["end"]), !endRaw.isEmpty
            else {
                throw AnalysisImportError.badInterval(index: index, reason: L("import.reason.missingStartEnd"))
            }

            let start: Date
            let end: Date
            do {
                start = try parseClock(startRaw, dayStart: dayStart, dayEnd: dayEnd, timeZone: timeZone)
                end = try parseClock(endRaw, dayStart: dayStart, dayEnd: dayEnd, timeZone: timeZone)
            } catch {
                throw AnalysisImportError.badInterval(index: index, reason: L("import.reason.badTime", startRaw, endRaw))
            }

            guard end > start else {
                throw AnalysisImportError.badInterval(index: index, reason: L("import.reason.endBeforeStart"))
            }
            guard start >= dayStart, end <= dayEnd else {
                throw AnalysisImportError.outOfDay(
                    index: index,
                    start: clockText(start, base: dayStart),
                    end: clockText(end, base: dayStart)
                )
            }

            let label = (stringValue(dict["label"]) ?? stringValue(dict["activity"]) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else {
                throw AnalysisImportError.badInterval(index: index, reason: L("import.reason.emptyLabel"))
            }

            var category = PageCategory.unknown
            if let rawCategory = stringValue(dict["category"]), !rawCategory.isEmpty {
                if let mapped = parseCategory(from: rawCategory) {
                    category = mapped
                } else {
                    warnings.append(L("import.warn.badCategory", index, rawCategory))
                }
            }

            var confidence: Double?
            if let number = doubleValue(dict["confidence"]) {
                if number < 0 || number > 1 {
                    warnings.append(L("import.warn.confidence", index, "\(number)"))
                    confidence = min(max(number, 0), 1)
                } else {
                    confidence = number
                }
            }

            let note = (stringValue(dict["note"]) ?? stringValue(dict["reason"]))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { $0.isEmpty ? nil : $0 }

            let interval = ParsedAnalysisInterval(startAt: start, endAt: end, label: label,
                                                  category: category, confidence: confidence, note: note)
            parsed.append((interval, start, end))
        }

        let sorted = parsed.sorted { $0.start < $1.start }
        for (offset, current) in sorted.enumerated() where offset > 0 {
            let previous = sorted[offset - 1]
            guard current.start >= previous.end else {
                throw AnalysisImportError.overlap(
                    currentStart: clockText(current.start, base: dayStart),
                    previousEnd: clockText(previous.end, base: dayStart)
                )
            }
        }

        let summary = (stringValue(root["summary"]) ?? stringValue(root["overview"]) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let highlights = (root["highlights"] as? [Any])?
            .compactMap { stringValue($0) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []

        return AnalysisImportPreview(day: rawDay,
                                     dayStart: dayStart,
                                     dayEnd: dayEnd,
                                     summary: summary,
                                     highlights: highlights,
                                     intervals: sorted.map { $0.interval },
                                     warnings: warnings)
    }

    // MARK: 细节

    /// 去掉 agent 常见的外层 ```json 围栏。
    static func stripCodeFence(from text: String) -> String {
        guard let firstFence = text.range(of: "```") else { return text }
        var body = text[firstFence.upperBound...]
        if let newline = body.firstIndex(of: "\n") {
            body = body[body.index(after: newline)...]
        }
        if let closing = body.range(of: "```", options: .backwards) {
            body = body[body.startIndex..<closing.lowerBound]
        }
        return String(body)
    }

    /// 支持 `HH:mm`、`HH:mm:ss`、`24:00` 与完整的 RFC3339（带时区偏移）。
    static func parseClock(_ raw: String, dayStart: Date, dayEnd: Date, timeZone: TimeZone) throws -> Date {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.contains("T") || value.contains("+") || value.count > 8 && value.contains("-") {
            let withFraction = ISO8601DateFormatter()
            withFraction.timeZone = timeZone
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: value) { return date }
            let plain = ISO8601DateFormatter()
            plain.timeZone = timeZone
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: value) { return date }
        }

        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...59).contains(minute)
        else { throw AnalysisImportError.badInterval(index: 0, reason: L("import.reason.badTimeFormat")) }

        let second = parts.count == 3 ? Int(parts[2]) : 0
        guard let second, (0...59).contains(second) else {
            throw AnalysisImportError.badInterval(index: 0, reason: L("import.reason.badSeconds"))
        }
        if hour == 24 {
            guard minute == 0, second == 0 else {
                throw AnalysisImportError.badInterval(index: 0, reason: L("import.reason.onlyMidnight"))
            }
            return dayEnd
        }
        guard (0...23).contains(hour) else {
            throw AnalysisImportError.badInterval(index: 0, reason: L("import.reason.hourRange"))
        }
        return dayStart.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60 + second))
    }

    static func parseCategory(from raw: String) -> PageCategory? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "study", "学习", "学术", "learning": return .study
        case "work", "工作": return .work
        case "entertainment", "娱乐", "play": return .entertainment
        case "unknown", "未分类", "其他", "其它", "休息", "睡眠", "rest", "sleep": return .unknown
        default: return nil
        }
    }

    static func clockText(_ date: Date, base: Date) -> String {
        let seconds = Int(date.timeIntervalSince(base).rounded())
        if seconds >= 24 * 3600 { return "24:00" }
        return String(format: "%02d:%02d", seconds / 3600, (seconds % 3600) / 60)
    }

    static func stringValue(_ any: Any?) -> String? {
        if let text = any as? String { return text }
        if let number = any as? NSNumber { return number.stringValue }
        return nil
    }

    static func doubleValue(_ any: Any?) -> Double? {
        if let number = any as? NSNumber { return number.doubleValue }
        if let text = any as? String, let value = Double(text) { return value }
        return nil
    }
}
