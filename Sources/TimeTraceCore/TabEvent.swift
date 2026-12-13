import Foundation

// MARK: - 标签页事件
//
// 扩展 → host → 主 App 的唯一数据形状。只包含 URL / 标题 / 域名 / 时间，
// 不包含页面正文、表单、截图、按键等内容（隐私红线）。

public struct TabEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case tabActivated = "tab-activated"
        case tabUpdated = "tab-updated"
        case windowFocus = "window-focus"
        case windowBlur = "window-blur"
        case startup = "startup"
    }

    public let type: Kind
    public let tabId: Int
    public let windowId: Int
    public let url: String?
    public let title: String?
    public let domain: String?
    public let ts: Date

    public init(type: Kind,
                tabId: Int,
                windowId: Int,
                url: String?,
                title: String?,
                domain: String?,
                ts: Date) {
        self.type = type
        self.tabId = tabId
        self.windowId = windowId
        self.url = url
        self.title = title
        self.domain = domain
        self.ts = ts
    }

    private enum CodingKeys: String, CodingKey {
        case type, tabId, windowId, url, title, domain, ts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(Kind.self, forKey: .type)
        tabId = try container.decodeIfPresent(Int.self, forKey: .tabId) ?? -1
        windowId = try container.decodeIfPresent(Int.self, forKey: .windowId) ?? -1
        url = try container.decodeIfPresent(String.self, forKey: .url)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        domain = try container.decodeIfPresent(String.self, forKey: .domain)
        let raw = try container.decode(String.self, forKey: .ts)
        guard let date = Timestamp.date(from: raw) else {
            throw DecodingError.dataCorruptedError(forKey: .ts, in: container,
                                                   debugDescription: "ts 不是 ISO8601 时间：\(raw)")
        }
        ts = date
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        try container.encode(tabId, forKey: .tabId)
        try container.encode(windowId, forKey: .windowId)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(domain, forKey: .domain)
        try container.encode(Timestamp.string(from: ts), forKey: .ts)
    }

    /// 字段边界。URL/标题来自浏览器，异常长内容直接拒绝，避免把库撑爆。
    public struct ValidationError: Error, CustomStringConvertible, Equatable {
        let message: String
        public var description: String { message }
    }

    public static let maxURLLength = 8192
    public static let maxTitleLength = 1024
    public static let maxDomainLength = 255

    public func validate() throws {
        switch type {
        case .tabActivated, .tabUpdated, .startup:
            guard tabId >= 0 else {
                throw ValidationError(message: "tab 事件缺少有效 tabId")
            }
            guard windowId >= 0 else {
                throw ValidationError(message: "tab 事件缺少有效 windowId")
            }
        case .windowFocus, .windowBlur:
            // 窗口焦点事件允许 tabId/windowId 为 -1（Chrome 的 WINDOW_ID_NONE）。
            break
        }
        if let url, url.count > Self.maxURLLength {
            throw ValidationError(message: "url 过长（\(url.count)）")
        }
        if let title, title.count > Self.maxTitleLength {
            throw ValidationError(message: "title 过长（\(title.count)）")
        }
        if let domain, domain.count > Self.maxDomainLength {
            throw ValidationError(message: "domain 过长（\(domain.count)）")
        }
        if ts.timeIntervalSince1970.isNaN || ts.timeIntervalSince1970.isInfinite {
            throw ValidationError(message: "ts 非法")
        }
    }

    /// 从 JSON Data 解码并校验。
    public static func decode(from data: Data, decoder: JSONDecoder = JSONDecoder()) throws -> TabEvent {
        let event = try decoder.decode(TabEvent.self, from: data)
        try event.validate()
        return event
    }
}

// MARK: - 页面判定

/// 一次事件对应的可统计页面。只有 http/https 才进入网站排行。
public struct TabPage: Equatable, Sendable {
    public let url: String
    public let title: String?
    public let domain: String
    public let host: String

    public init(url: String, title: String?, domain: String, host: String) {
        self.url = url
        self.title = title
        self.domain = domain
        self.host = host
    }
}

public extension TabEvent {
    /// 把事件翻译成页面；不可统计的页面返回 nil，并给出原因（用于 page_gap.reason）。
    func page() -> (page: TabPage?, unsupportedReason: String?) {
        guard let url, !url.isEmpty else {
            return (nil, PageGapReason.missingData.rawValue)
        }
        guard let parsed = URL(string: url) else {
            return (nil, PageGapReason.unsupportedURL.rawValue)
        }
        guard let normalized = DomainNormalizer.page(from: parsed) else {
            return (nil, PageGapReason.unsupportedURL.rawValue)
        }
        let page = TabPage(
            url: normalized.url,
            title: title?.isEmpty == true ? nil : title,
            domain: normalized.domain,
            host: normalized.host
        )
        return (page, nil)
    }

    var pageIdentity: String? {
        guard let page = page().page else { return nil }
        return "\(page.url)|\(page.title ?? "")"
    }
}

/// page_gap.reason 的稳定取值，写库与展示共用。
public enum PageGapReason: String, CaseIterable, Sendable {
    /// Chrome 在前台，但还没收到任何标签页事件（扩展未安装/未唤醒/未连接）。
    case noTabEvent = "no-tab-event"
    /// 当前页面不是 http/https（chrome://、扩展页、about:、file: 等）。
    case unsupportedURL = "unsupported-url"
    /// 事件里没有 URL（例如未加载完成的新标签页）。
    case missingData = "missing-data"

    public var displayName: String {
        switch self {
        case .noTabEvent: return L("gap.noTabEvent")
        case .unsupportedURL: return L("gap.unsupportedURL")
        case .missingData: return L("gap.missingData")
        }
    }
}
