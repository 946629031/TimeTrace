import SwiftUI
import TimeTraceCore

/// 分类配色。全 App 只此一处, 明细、网站排行、看板都从这里取, 避免两套颜色漂移。
enum CategoryPalette {
    static func color(_ category: PageCategory) -> Color {
        switch category {
        case .study: return .blue
        case .work: return .purple
        case .entertainment: return .orange
        case .unknown: return .secondary
        }
    }
}
