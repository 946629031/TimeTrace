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

    /// 为 nil 表示本次进程不落盘（验收截图用的临时覆盖），退不退出都不改真实偏好。
    private let store: SettingsStore?

    init(store: SettingsStore = SettingsStore(), layoutOverride: DetailRankingLayout? = nil) {
        self.store = layoutOverride == nil ? store : nil
        self.detailRankingLayout = layoutOverride ?? store.detailRankingLayout
    }
}
