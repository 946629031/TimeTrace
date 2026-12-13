import Foundation

// MARK: - 页面分类

/// 页面分类。只有四个固定值, 不给自由文本, 避免打标时用词漂移
/// (「学习 / 学习类 / Learning」) 让统计和配色失效。
///
/// `unknown` 表示「既不是明确学习也不是明确工作/娱乐」——包括娱乐之外的其余一切,
/// 以及还没打过标的页面。四个值加起来正好等于页面总时长, 不会出现第五块幽灵。
public enum PageCategory: String, CaseIterable, Sendable {
    case study
    case work
    case entertainment
    case unknown

    public var displayName: String {
        switch self {
        case .study: return L("cat.study")
        case .work: return L("cat.work")
        case .entertainment: return L("cat.entertainment")
        case .unknown: return L("cat.unknown")
        }
    }

    /// 明确归类 (用于「已归类时长」), `unknown` 不算。
    public var isClassified: Bool { self != .unknown }
}

/// 分类来源。`user` 优先级最高, agent 打标时不得覆盖。
public enum CategorySource {
    public static let agent = "agent"
    public static let user = "user"
}

public struct PageCategoryEntry: Equatable, Sendable {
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

// MARK: - 页面 URL 归一

/// 分类挂在**页面 URL** 上 (youtube/b 站 同域名下有学习也有娱乐), 所以需要一个稳定的 key。
///
/// 归一规则刻意很轻, 只做「同一个页面不会被写成好几个 key」这件事:
///
/// - 去 fragment (`#...`): 页内锚点不代表不同页面
/// - host 小写、去末尾点、去 `www.`
/// - 抹掉跟踪参数: `utm_*` 前缀 + 少量已知参数 (`spm_id_from`、`vd_source` 等)
/// - path 与其余 query **原样保留**: `?v=xxx` 这类是页面身份, 不能丢
///
/// 归一后的值在写入 `page_usage` 时就落进 `url_key` 列, 之后查分类只用它,
/// 打标方 (agent) 直接从库里读 `url_key`, 双方不需要各自实现一遍规则。
public enum PageURLKey {
    /// 精确匹配时抹掉的参数名 (小写比较)。`utm_*` 前缀另外统一处理。
    public static let droppedParameters: Set<String> = [
        "spm_id_from",
        "vd_source",
        "share_source",
        "gclid",
        "fbclid",
        "yclid",
        "msclkid"
    ]

    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        guard var components = URLComponents(string: trimmed),
              let rawHost = components.host?.lowercased()
        else {
            // 解析不了就退回原串: 宁可 key 不理想, 也不要让两条记录的 key 变成空。
            return trimmed
        }

        var host = rawHost
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        components.host = host
        if let scheme = components.scheme { components.scheme = scheme.lowercased() }
        components.fragment = nil

        if let items = components.queryItems {
            let kept = items.filter { item in
                let name = item.name.lowercased()
                if name.hasPrefix("utm_") { return false }
                return !droppedParameters.contains(name)
            }
            components.queryItems = kept.isEmpty ? nil : kept
        }

        return components.string ?? trimmed
    }
}
