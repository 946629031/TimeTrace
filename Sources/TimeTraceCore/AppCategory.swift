import Foundation

// MARK: - 应用分类

/// 应用级分类的 key。
///
/// 为什么还需要应用级分类：页面分类只覆盖 Chrome 里能看到 URL 的时间，
/// 其它应用（编辑器、聊天、剪辑软件）根本没有 URL。要让「学习 / 工作 / 娱乐」
/// 覆盖整天的时长，就得能给应用本身打一个标签。
///
/// Chrome 例外：同一个浏览器里既有学习也有娱乐，Chrome 只走页面级分类，
/// 界面不会给 Chrome 写应用级标签（`isChrome` 用来把这个规则收在一处）。
public enum AppCategoryKey {
    /// 有 bundle id 就用 bundle id；没有就退化为 `name:<小写应用名>`。
    /// 与 `AppIdentity.key` 的区别：这里直接落库，不需要 `bundle:` 前缀。
    public static func key(bundleID: String?, name: String) -> String {
        let id = (bundleID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !id.isEmpty { return id }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "name:\(trimmedName)"
    }

    public static func isChrome(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return ChromeIntegration.bundleIDs.contains(bundleID)
    }

    public static func isChrome(summaryKey: String) -> Bool {
        guard summaryKey.hasPrefix("bundle:") else { return false }
        return isChrome(bundleID: String(summaryKey.dropFirst("bundle:".count)))
    }
}

public struct AppCategoryEntry: Equatable, Sendable {
    public let category: PageCategory
    public let source: String
    public let updatedAt: Date

    public init(category: PageCategory, source: String, updatedAt: Date) {
        self.category = category
        self.source = source
        self.updatedAt = updatedAt
    }

    public var isUserOverride: Bool { source == CategorySource.user }
}
