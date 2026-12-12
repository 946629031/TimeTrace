import Foundation

// MARK: - 全天分类汇总

/// 一整天的「学习 / 工作 / 娱乐 / 未分类」时长。
///
/// 口径是把两处分类合成一份：
/// - Chrome 的时间来自**页面分类**（页面时长按 `url_key` 归类，间隙与切换瞬间落到未分类）；
/// - 其它应用的时间来自**应用分类**（按 bundle id 或应用名归类）。
///
/// `seconds` 四个值之和 == `totalSeconds`：未分类是「其余一切」的兜底差值，
/// 这样界面上不会出现四块之和大于总时长这种解释不了的数字。
public struct CategorySummary: Equatable, Sendable {
    public let totalSeconds: Int
    public let seconds: [PageCategory: Int]

    public init(totalSeconds: Int, seconds: [PageCategory: Int]) {
        self.totalSeconds = totalSeconds
        var normalized: [PageCategory: Int] = [:]
        for category in PageCategory.allCases {
            normalized[category] = max(0, seconds[category] ?? 0)
        }
        self.seconds = normalized
    }

    public func seconds(in category: PageCategory) -> Int {
        seconds[category] ?? 0
    }

    public func fraction(in category: PageCategory) -> Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(seconds(in: category)) / Double(totalSeconds)
    }

    /// 明确归类（学习 + 工作 + 娱乐）的时长。
    public var classifiedSeconds: Int {
        PageCategory.allCases.reduce(0) { sum, category in
            sum + (category.isClassified ? seconds(in: category) : 0)
        }
    }

    public static let empty = CategorySummary(totalSeconds: 0, seconds: [:])
}

public enum CategoryStatistics {
    /// 把应用使用汇总与页面汇总合成全天四类时长。
    ///
    /// - `appCategories` 只对非 Chrome 应用生效；Chrome 的时长由页面分类拆分。
    /// - 页面分类之和若因跨日裁剪 / 记录重叠超出 Chrome 总时长，会按比例压回去，
    ///   保证不会把 Chrome 的时间算成两遍。
    public static func summary(usage: UsageSummary,
                               pages: PageUsageSummary,
                               appCategories: [String: AppCategoryEntry]) -> CategorySummary {
        var pagePart: [PageCategory: Int] = [:]
        for (category, seconds) in pages.categorySeconds where category.isClassified {
            pagePart[category, default: 0] += seconds
        }
        pagePart = capped(pagePart, cap: pages.chromeSeconds)

        var appPart: [PageCategory: Int] = [:]
        for segment in usage.segments {
            guard !AppCategoryKey.isChrome(bundleID: segment.bundleID) else { continue }
            let key = AppCategoryKey.key(bundleID: segment.bundleID, name: segment.appName)
            guard let category = appCategories[key]?.category, category.isClassified else { continue }
            appPart[category, default: 0] += segment.durationSeconds
        }

        var classified: [PageCategory: Int] = [:]
        for (category, seconds) in pagePart { classified[category, default: 0] += seconds }
        for (category, seconds) in appPart { classified[category, default: 0] += seconds }
        classified = capped(classified, cap: usage.totalSeconds)

        let classifiedSum = classified.reduce(0) { $0 + $1.value }
        let unknown = max(0, usage.totalSeconds - classifiedSum)

        var result = classified
        result[.unknown] = unknown
        return CategorySummary(totalSeconds: usage.totalSeconds, seconds: result)
    }

    /// 超过上限时按比例压回去（整数秒，余数补给最大的一类），避免重复计时。
    private static func capped(_ seconds: [PageCategory: Int], cap: Int) -> [PageCategory: Int] {
        let total = seconds.reduce(0) { $0 + $1.value }
        guard total > cap, total > 0, cap >= 0 else { return seconds }
        guard cap > 0 else { return [:] }

        let ratio = Double(cap) / Double(total)
        var scaled: [PageCategory: Int] = [:]
        for (category, value) in seconds {
            scaled[category] = Int((Double(value) * ratio).rounded(.down))
        }
        var remainder = cap - scaled.reduce(0) { $0 + $1.value }
        // 余数补给原值最大的一类，顺序稳定（同值时按枚举顺序）。
        while remainder > 0 {
            let target = PageCategory.allCases
                .filter { scaled[$0] != nil }
                .max { lhs, rhs in
                    if scaled[lhs] == scaled[rhs] { return lhs.rawValue > rhs.rawValue }
                    return scaled[lhs]! < scaled[rhs]!
                }
            guard let target else { break }
            scaled[target, default: 0] += 1
            remainder -= 1
        }
        return scaled
    }
}
