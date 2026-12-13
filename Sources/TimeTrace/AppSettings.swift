import Foundation
import TimeTraceCore

/// 偏好的可观察包装。
///
/// 读写逻辑留在 core 的 `SettingsStore`（不 import Combine/SwiftUI，自测能直接跑），
/// 这里只补 `objectWillChange` 和「改了就落盘」，界面直接绑这个对象。
@MainActor
final class AppSettings: ObservableObject {
    @Published var detailRankingLayout: DetailRankingLayout {
        didSet {
            guard oldValue != detailRankingLayout else { return }
            store?.detailRankingLayout = detailRankingLayout
        }
    }

    /// 界面语言。切换时同步拨 `L10n.language`, 所有走 `L()` 的文案立即换语言;
    /// 根视图 (MainView) 观察本对象, 语言变化会让整棵视图树重算 body。
    @Published var language: AppLanguage {
        didSet {
            guard oldValue != language else { return }
            store?.language = language
            L10n.language = language
        }
    }

    /// 为 nil 表示本次进程不落盘（验收截图用的临时覆盖），退不退出都不改真实偏好。
    private let store: SettingsStore?

    init(store: SettingsStore = SettingsStore(), layoutOverride: DetailRankingLayout? = nil) {
        self.store = layoutOverride == nil ? store : nil
        self.detailRankingLayout = layoutOverride ?? store.detailRankingLayout
        // 语言只在启动时读一次: 先把全局取词器拨到用户上次选的语言, 再发布出来。
        // 这里就算 store 为 nil (截图覆盖进程) 也照常设置, 只是后续改动不落盘。
        self.language = store.language
        L10n.language = self.language
    }
}
