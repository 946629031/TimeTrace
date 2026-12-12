import Foundation

/// 明细页左栏「按应用 / 网站排行」怎么摆。
///
/// 两种形态看的是同一份数据，只是布局不同:
/// - `tabs`: 顶部一个分段控件, 一次只看一个排行, 单个列表能占满整屏高度;
/// - `stacked`: 两个排行上下连着排, 一起滚动(v0.6.x 及以前的样子)。
public enum DetailRankingLayout: String, CaseIterable, Sendable {
    case tabs
    case stacked

    public var displayName: String {
        switch self {
        case .tabs: return "分段切换"
        case .stacked: return "上下堆叠"
        }
    }

    public var summary: String {
        switch self {
        case .tabs: return "左栏顶部加一个切换器, 一次只看「应用」或「网站」, 列表能长一些。"
        case .stacked: return "应用排行与网站排行上下连着排, 同一次滚动里都能看到。"
        }
    }
}

/// 本机偏好, 只写 `UserDefaults`。
///
/// 偏好不进数据库: 它随时可以回到默认值, 丢了不损失任何记录, 不值得为它开一次 schema 迁移。
/// 读取时对未知/脏值一律回落到默认值 —— 手改 plist 或者以后删掉某个选项都不会崩。
public final class SettingsStore {
    public enum Key {
        public static let detailRankingLayout = "detailRankingLayout"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 没设置过时是 `stacked`, 也就是老用户升级后界面不变。
    public var detailRankingLayout: DetailRankingLayout {
        get {
            guard let raw = defaults.string(forKey: Key.detailRankingLayout),
                  let layout = DetailRankingLayout(rawValue: raw) else {
                return .stacked
            }
            return layout
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.detailRankingLayout)
        }
    }
}
