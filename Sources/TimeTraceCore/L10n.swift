import Foundation

// MARK: - 语言与本地化 (ADR-034)

/// 界面语言。
///
/// `rawValue` 有两个身份，都不能随便改:
/// 1. 持久化契约 —— 存在 UserDefaults 里, 改名会悄悄丢用户设置;
/// 2. 系统语言匹配前缀 —— `systemDefault()` 用它跟 `Locale.preferredLanguages` 对前缀。
///
/// 新增一门语言 (比如西班牙语) 只需要三步, 不用碰任何调用点:
/// 1. 这里加一个枚举值 (rawValue 用 BCP-47 小写码, `es` / `ja`);
/// 2. 新建一份 `L10nTable` 字典 (key 与 zh 完全一致);
/// 3. 在 `L10n.tables` 注册一行。自测 `runLocalizationTests` 会逼着这三步做齐。
public enum AppLanguage: String, CaseIterable, Sendable {
    case zh
    case en

    /// 语言自己的名字, 永远用母语写 (语言选择器里的选项), 不随当前语言变。
    public var displayName: String {
        switch self {
        case .zh: return "中文"
        case .en: return "English"
        }
    }

    /// 系统首选语言。前缀匹配 (zh-Hans-CN 命中 zh), 匹配不到回落中文。
    public static func systemDefault() -> AppLanguage {
        let preferred = (Locale.preferredLanguages.first ?? "zh").lowercased()
        for language in allCases where preferred.hasPrefix(language.rawValue) {
            return language
        }
        return .zh
    }
}

/// 取词入口: `L("key")` 取纯文案, `L("key", arg1, arg2)` 套 printf 风格占位符。
///
/// 回落链: 当前语言 → 中文 → key 本身。所以新语言字典可以先翻一部分,
/// 缺的条目暂时显示中文而不是裸 key, 补完即切。
///
/// key 用「域.名字」的点分小写 (tab.board / status.running / error.dbRead),
/// 与 SwiftUI 的 String Catalog 无关 —— 本项目没有 Xcode, 自建表是唯一可行路径。
public func L(_ key: String, _ args: CVarArg...) -> String {
    L10n.text(key, args)
}

public enum L10n {
    /// 当前语言。启动时由 `AppSettings` 按偏好设定 (先于任何界面创建);
    /// 自测里可以手动拨动, 拨完记得还原。
    public static var language: AppLanguage = AppLanguage.systemDefault()

    /// 缺译回落语言。中文是产品的第一语言, 所有 key 必须在 zh 表里齐全。
    public static let fallback: AppLanguage = .zh

    /// 各语言字典。新增语言在这里注册一行, 自测会检查枚举每个 case 都有表。
    public static let tables: [AppLanguage: [String: String]] = [
        .zh: L10nTable.zh,
        .en: L10nTable.en,
    ]

    /// 日期 formatter 用的 locale。中文用 zh_CN, 其它语言各自配;
    /// 写死 zh_CN 的 formatter 一律改成走这里, 否则英文界面会出现「12月13日 星期六」。
    public static var dateLocale: Locale {
        Locale(identifier: language == .en ? "en_US" : "zh_CN")
    }

    /// 查一个 key。有参数时按 String(format:) 展开 (key 里写 %@ / %d / %02d)。
    public static func text(_ key: String, _ args: [CVarArg] = []) -> String {
        let raw = tables[language]?[key] ?? tables[fallback]?[key] ?? key
        guard !args.isEmpty else { return raw }
        return String(format: raw, arguments: args)
    }
}
