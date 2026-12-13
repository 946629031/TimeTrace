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
        case .tabs: return L("layout.tabs")
        case .stacked: return L("layout.stacked")
        }
    }

    public var summary: String {
        switch self {
        case .tabs: return L("layout.tabs.summary")
        case .stacked: return L("layout.stacked.summary")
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
        public static let language = "appLanguage"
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

    /// 界面语言。没设置过时跟随系统首选语言。
    public var language: AppLanguage {
        get {
            guard let raw = defaults.string(forKey: Key.language),
                  let language = AppLanguage(rawValue: raw) else {
                return AppLanguage.systemDefault()
            }
            return language
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.language)
        }
    }
}
