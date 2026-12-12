import Foundation
import TimeTraceCore

/// 设置面板唯一的设置项: 明细左栏排行的展示形态。
/// 这里只测「读写 + 回落」这条持久化契约, 布局本身由截图验收。
func runSettingsTests(_ t: TestHarness) {
    let suiteName = "com.timetrace.selftest.settings"

    /// 每个用例一套干净的 defaults, 别把测试偏好写进真实配置。
    func freshStore() -> SettingsStore {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return SettingsStore(defaults: defaults)
    }

    t.test("没存过偏好时默认「上下堆叠」，与老版本表现一致") {
        let store = freshStore()
        t.equal(store.detailRankingLayout, .stacked, "默认值")
    }

    t.test("写入后能从新实例读回来（重启不丢）") {
        let suite = UserDefaults(suiteName: suiteName)!
        suite.removePersistentDomain(forName: suiteName)

        SettingsStore(defaults: suite).detailRankingLayout = .tabs
        // 新实例、同一份 defaults: 模拟重启后的冷读。
        t.equal(SettingsStore(defaults: suite).detailRankingLayout, .tabs, "读回")

        SettingsStore(defaults: suite).detailRankingLayout = .stacked
        t.equal(SettingsStore(defaults: suite).detailRankingLayout, .stacked, "改回")
    }

    t.test("存了不认识的值（手改 plist / 删过选项）回落到默认，不崩") {
        let suite = UserDefaults(suiteName: suiteName)!
        suite.removePersistentDomain(forName: suiteName)
        suite.set("side-by-side", forKey: SettingsStore.Key.detailRankingLayout)
        t.equal(SettingsStore(defaults: suite).detailRankingLayout, .stacked, "脏值回落")

        suite.set(42, forKey: SettingsStore.Key.detailRankingLayout)
        t.equal(SettingsStore(defaults: suite).detailRankingLayout, .stacked, "非字符串同样回落")
        suite.removePersistentDomain(forName: suiteName)
    }

    t.test("rawValue 是持久化契约，改名会让用户设置悄悄丢失") {
        t.equal(DetailRankingLayout.tabs.rawValue, "tabs", "tabs")
        t.equal(DetailRankingLayout.stacked.rawValue, "stacked", "stacked")
        t.equal(DetailRankingLayout.allCases.count, 2, "只有两种形态")
        t.expect(DetailRankingLayout.allCases.allSatisfy { !$0.displayName.isEmpty }, "都有中文名")
    }

    t.test("设置读写只落在自己的 defaults（测试库不影响真实偏好）") {
        let suiteA = "com.timetrace.selftest.settings.a"
        let suiteB = "com.timetrace.selftest.settings.b"
        let storeA = SettingsStore(defaults: UserDefaults(suiteName: suiteA)!)
        let storeB = SettingsStore(defaults: UserDefaults(suiteName: suiteB)!)
        UserDefaults(suiteName: suiteA)?.removePersistentDomain(forName: suiteA)
        UserDefaults(suiteName: suiteB)?.removePersistentDomain(forName: suiteB)

        storeA.detailRankingLayout = .tabs
        t.equal(storeA.detailRankingLayout, .tabs, "a 是 tabs")
        t.equal(storeB.detailRankingLayout, .stacked, "b 不受影响")

        UserDefaults(suiteName: suiteA)?.removePersistentDomain(forName: suiteA)
        UserDefaults(suiteName: suiteB)?.removePersistentDomain(forName: suiteB)
    }
}
