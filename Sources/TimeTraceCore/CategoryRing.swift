import Foundation

/// 分类环上的一段弧。
///
/// 角度沿用 SwiftUI `Path.addArc` 的坐标系: 0 度在 3 点方向, **顺时针**为正,
/// 因此 `-90` 是正上方。整个环从 -90 开始, 到 270 结束。
public struct CategoryRingSegment: Equatable, Sendable, Identifiable {
    public let category: PageCategory
    public let startDegrees: Double
    public let endDegrees: Double

    public init(category: PageCategory, startDegrees: Double, endDegrees: Double) {
        self.category = category
        self.startDegrees = startDegrees
        self.endDegrees = endDegrees
    }

    public var id: PageCategory { category }
    public var sweepDegrees: Double { endDegrees - startDegrees }
    public var midDegrees: Double { (startDegrees + endDegrees) / 2 }
}

/// 环的几何与命中判定。
///
/// 放在 core 而不是视图里, 是因为「哪一段占多少度」和「鼠标落在哪一段」必须用同一套角度,
/// 一旦两边各算各的, 表现就是「指针在紫色上, 高亮的是灰色」这种没法靠肉眼回归的 bug。
public enum CategoryRingLayout {
    /// 相邻扇区之间的缝。不留缝的话两个大扇区颜色直接相接, 分不清边界。
    public static let gapDegrees: Double = 1.2

    /// 不到这个角度就不画: 0.05 度在 90pt 的环上还不到 0.04pt, 画了也看不见,
    /// 但会让 `ForEach` 多出一个空视图。
    public static let minimumVisibleDegrees: Double = 0.05

    /// 按 `CategorySummary` 切出可见的扇区, 顺序固定为 `PageCategory.allCases`。
    ///
    /// 缝隙从每一段首尾各收一半, 扇区特别窄时按比例收, 免得整段被缝隙吃掉。
    public static func segments(summary: CategorySummary) -> [CategoryRingSegment] {
        guard summary.totalSeconds > 0 else { return [] }

        var result: [CategoryRingSegment] = []
        var cursor = -90.0

        for category in PageCategory.allCases {
            let fraction = summary.fraction(in: category)
            guard fraction > 0 else { continue }

            let sweep = fraction * 360
            // 只有一类时不留缝: 否则正上方那一小段会既不属于任何一类, 又没有别的东西可看
            let inset = sweep >= 360 ? 0 : min(gapDegrees / 2, sweep / 2)
            let start = cursor + inset
            let end = cursor + sweep - inset

            if end - start > minimumVisibleDegrees {
                result.append(CategoryRingSegment(category: category,
                                                  startDegrees: start,
                                                  endDegrees: end))
            }
            cursor += sweep
        }
        return result
    }

    /// 鼠标位置 → 落在哪一类。只在环那一圈里判定:
    /// 中心是文字, 外侧是底环的托, 都不该被当成某一类。
    ///
    /// - Parameters:
    ///   - point: 视图内坐标(原点左上, y 向下, 与 SwiftUI 一致)。
    ///   - size: 环的边长。
    ///   - ringWidth: 环的线宽, 用来算中线与容差。
    public static func category(at point: CGPoint,
                                in size: CGSize,
                                ringWidth: CGFloat,
                                summary: CategorySummary) -> PageCategory? {
        let dx = Double(point.x - size.width / 2)
        let dy = Double(point.y - size.height / 2)
        let distance = (dx * dx + dy * dy).squareRoot()

        let centerline = Double(min(size.width, size.height) / 2 - ringWidth)
        let half = Double(ringWidth) / 2 + 1.5
        guard distance >= centerline - half, distance <= centerline + half else { return nil }

        // atan2(dx, -dy): 0 度在正上方、顺时针为正; 再减 90 换到扇区那套坐标
        var degrees = atan2(dx, -dy) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        let angle = degrees - 90
        let segments = segments(summary: summary)

        if let exact = segments.first(where: { angle >= $0.startDegrees && angle < $0.endDegrees }) {
            return exact.category
        }

        // 落在扇区之间的缝里. 缝只有 1.2 度(90pt 的环上不到半像素), 但指针停上去会
        // 表现为「高亮忽然没了」. 归给最近的一段, 缝隙就不再是死区.
        guard let nearest = segments.min(by: { angularDistance(angle, $0) < angularDistance(angle, $1) }),
              angularDistance(angle, nearest) <= gapDegrees else { return nil }
        return nearest.category
    }

    /// 角度到某一段的角距离, 落在段内为 0.
    private static func angularDistance(_ angle: Double, _ segment: CategoryRingSegment) -> Double {
        if angle < segment.startDegrees { return segment.startDegrees - angle }
        if angle > segment.endDegrees { return angle - segment.endDegrees }
        return 0
    }
}
