import Foundation

/// 时间轴上的一块自记。
///
/// `column` / `columnCount` 由 `DiaryStatistics.layout` 算好：同一段纵向区间里
/// 有几块重叠，就把可用宽度切成几列并排，避免块压块看不见文字。
public struct DiaryBlock: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let startAt: Date
    public let endAt: Date
    public let label: String
    /// 横向第几列，从 0 开始。
    public let column: Int
    /// 这一簇总共几列，用来算每块宽度。
    public let columnCount: Int

    public init(id: Int64, startAt: Date, endAt: Date, label: String,
                column: Int, columnCount: Int) {
        self.id = id
        self.startAt = startAt
        self.endAt = endAt
        self.label = label
        self.column = column
        self.columnCount = columnCount
    }

    public var durationSeconds: Int { max(0, Int(endAt.timeIntervalSince(startAt))) }
}

public enum DiaryStatistics {
    /// 太短的事件按这个"可视时长"占位（30 分钟）。9 分钟在 46pt/小时 的刻度上
    /// 只有 7 个像素，字都放不下；撑到这个高度才能点到、才能读。
    public static let minimumVisualSeconds: Int = 30 * 60

    /// 把自记排成时间轴上的块。
    ///
    /// 两件事一起做：
    /// 1. 短事件按 `minimumVisualSeconds` 撑高，否则小事件会挤成一条线；
    /// 2. 用**渲染后的区间**判断重叠（不是真实时间），重叠的分列并排。
    ///    撑高之后本来不重叠的两条也可能撞上，所以必须用渲染区间。
    ///
    /// 相互不重叠的事件归成同一"簇"，簇内列数相同 —— 这样只有两块撞上时，
    /// 它们各占一半宽，而不是全轴都缩成两列。
    public static func layout(entries: [DiaryEntryRecord],
                              minimumVisualSeconds: Int = DiaryStatistics.minimumVisualSeconds) -> [DiaryBlock] {
        let minSpan = TimeInterval(max(0, minimumVisualSeconds))
        let sorted = entries.sorted {
            if $0.startAt == $1.startAt { return $0.id < $1.id }
            return $0.startAt < $1.startAt
        }

        var blocks: [DiaryBlock] = []
        var pending: [(record: DiaryEntryRecord, column: Int)] = []
        var columnEnds: [Date] = []

        func flush() {
            guard !pending.isEmpty else { return }
            let count = max(1, columnEnds.count)
            for item in pending {
                blocks.append(DiaryBlock(
                    id: item.record.id,
                    startAt: item.record.startAt,
                    endAt: item.record.endAt,
                    label: item.record.label,
                    column: item.column,
                    columnCount: count
                ))
            }
            pending.removeAll()
            columnEnds.removeAll()
        }

        for record in sorted {
            let visualEnd = max(record.endAt, record.startAt.addingTimeInterval(minSpan))

            // 当前事件开始得比整簇最晚的渲染结束还晚 -> 前面那簇彻底结束
            if let clusterEnd = columnEnds.max(), record.startAt >= clusterEnd {
                flush()
            }

            var column = columnEnds.firstIndex { $0 <= record.startAt }
            if let existing = column {
                columnEnds[existing] = visualEnd
            } else {
                columnEnds.append(visualEnd)
                column = columnEnds.count - 1
            }
            pending.append((record, column ?? 0))
        }
        flush()

        return blocks
    }
}
