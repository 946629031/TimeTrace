import Foundation
import TimeTraceCore

/// 双语基础设施的契约测试。这里的红线是:
/// 1. 每个语言枚举 case 都注册了字典 (新增语言忘了注册这里先挂);
/// 2. zh 与 en 的 key 完全一致 (增删 key 忘了同步另一边这里先挂);
/// 3. 取词回落与格式化行为符合 L10n.text 的约定;
/// 4. 语言偏好的读写/脏值回落与 detailRankingLayout 同一套规则。
func runLocalizationTests(_ t: TestHarness) {
    t.test("语言枚举与字典注册一一对应, rawValue 是持久化契约") {
        t.equal(AppLanguage.allCases.count, L10n.tables.count, "枚举每个 case 都要注册一张表")
        for language in AppLanguage.allCases {
            t.expect(L10n.tables[language] != nil, "\(language.rawValue) 缺字典")
            t.expect(!language.displayName.isEmpty, "\(language.rawValue) 缺母语名")
        }
        t.equal(AppLanguage.zh.rawValue, "zh", "zh")
        t.equal(AppLanguage.en.rawValue, "en", "en")
    }

    t.test("zh 与 en 的 key 集合完全一致, 且值非空") {
        let zhKeys = Set(L10nTable.zh.keys)
        let enKeys = Set(L10nTable.en.keys)
        t.equal(enKeys, zhKeys, "两边 key 必须一致 (差集: \(zhKeys.symmetricDifference(enKeys).sorted()))")
        t.expect(L10nTable.zh.values.allSatisfy { !$0.isEmpty }, "zh 有空值")
        t.expect(L10nTable.en.values.allSatisfy { !$0.isEmpty }, "en 有空值")
    }

    t.test("按当前语言取词: zh/en 各取一个样本") {
        let saved = L10n.language
        defer { L10n.language = saved }

        L10n.language = .zh
        t.equal(L("cat.study"), "学习", "zh 取词")
        t.equal(L("status.running"), "运行中", "zh 状态")

        L10n.language = .en
        t.equal(L("cat.study"), "Study", "en 取词")
        t.equal(L("status.running"), "Running", "en 状态")
    }

    t.test("带参数的 key 按 String(format:) 展开") {
        let saved = L10n.language
        defer { L10n.language = saved }

        L10n.language = .zh
        t.equal(L("summary.appsCount", 3), "3 个应用", "zh %d")
        t.equal(L("header.recording", "Chrome"), "正在记录 Chrome", "zh %@")

        L10n.language = .en
        t.equal(L("summary.appsCount", 3), "3 apps", "en %d")
    }

    t.test("缺失的 key 返回 key 本身, 不崩") {
        t.equal(L("not.a.real.key"), "not.a.real.key", "裸 key 兜底")
    }

    t.test("DurationFormat.human 随语言切换 (中文 1 小时 05 分, 英文 1h 05m)") {
        let saved = L10n.language
        defer { L10n.language = saved }

        L10n.language = .zh
        t.equal(DurationFormat.human(45), "45 秒", "zh 秒")
        t.equal(DurationFormat.human(200), "3 分 20 秒", "zh 分秒")
        t.equal(DurationFormat.human(3900), "1 小时 05 分", "zh 时分")

        L10n.language = .en
        t.equal(DurationFormat.human(45), "45s", "en 秒")
        t.equal(DurationFormat.human(200), "3m 20s", "en 分秒")
        t.equal(DurationFormat.human(3900), "1h 05m", "en 时分")
    }

    t.test("语言偏好: 默认跟随系统, 写入能读回, 脏值回落") {
        let suiteName = "com.timetrace.selftest.settings.language"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)

        let store = SettingsStore(defaults: defaults)
        t.equal(store.language, AppLanguage.systemDefault(), "没存过时跟随系统")

        store.language = .en
        t.equal(SettingsStore(defaults: defaults).language, .en, "重启后读回 en")

        store.language = .zh
        t.equal(SettingsStore(defaults: defaults).language, .zh, "改回 zh")

        defaults.set("spanish", forKey: SettingsStore.Key.language)
        t.equal(SettingsStore(defaults: defaults).language, AppLanguage.systemDefault(), "脏值回落系统默认")
        defaults.removePersistentDomain(forName: suiteName)
    }
}
