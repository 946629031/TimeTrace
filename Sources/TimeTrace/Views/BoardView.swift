import SwiftUI
import TimeTraceCore

/// 看板页：把一天的时间压成几张卡片。
///
/// 数据口径与明细页完全一致：这里的每一块都由 `AppModel` 用同一批 segment / 页面记录算出来，
/// 所以"总时长"和柱子加起来不会互相打脸。
struct BoardView: View {
    @ObservedObject var model: AppModel

    /// 分类环当前被指到的分类. 环上扇区和右侧图例行共用这一份状态, 互相点亮.
    @State private var hoveredCategory: PageCategory?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                topRow
                hoursCard
                HStack(alignment: .top, spacing: 12) {
                    appsCard
                    sitesCard
                }
                weekCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - 概览 + 分类环

    private var topRow: some View {
        HStack(alignment: .top, spacing: 12) {
            HStack(spacing: 8) {
                metricCard(title: L("board.total"),
                           value: DurationFormat.human(model.summary.totalSeconds),
                           note: L("board.segmentCount", model.summary.segments.count))
                metricCard(title: L("common.classified"),
                           value: classifiedPercent,
                           note: L("board.classifiedLeft", DurationFormat.human(model.categorySummary.seconds(in: .unknown))))
                metricCard(title: "Chrome",
                           value: DurationFormat.human(model.pageSummary.chromeSeconds),
                           note: L("board.siteCount", model.pageSummary.domains.count))
            }
            categoryCard
                .frame(width: 300)
        }
    }

    private var classifiedPercent: String {
        guard model.categorySummary.totalSeconds > 0 else { return "—" }
        let ratio = Double(model.categorySummary.classifiedSeconds) / Double(model.categorySummary.totalSeconds)
        return "\(Int((ratio * 100).rounded()))%"
    }

    private func metricCard(title: String, value: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(note)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.09)))
    }

    private var categoryCard: some View {
        HStack(spacing: 14) {
            categoryRing
                .frame(width: ringSize, height: ringSize)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(PageCategory.allCases, id: \.self) { category in
                    legendRow(category)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.09)))
        .onChange(of: model.selectedDate) { _, _ in
            // 换了一天, 旧的高亮指向的扇区可能已经不存在了
            hoveredCategory = nil
        }
    }

    /// 分类环. 扇区各自是一个 `Shape`, 悬停时单独外移, 因此不能用 `Canvas` 一笔画完.
    private var categoryRing: some View {
        ZStack {
            // 底环: 比彩色环大一圈, 起「托」的作用
            Circle()
                .stroke(Color.secondary.opacity(0.14), lineWidth: ringWidth)
                .padding(6)

            ForEach(ringSegments) { segment in
                let isActive = segment.category == activeCategory
                DonutArc(startDegrees: segment.startDegrees,
                         endDegrees: segment.endDegrees,
                         radiusOffset: isActive ? ringLift : 0)
                    .stroke(CategoryPalette.color(segment.category),
                            style: StrokeStyle(lineWidth: ringWidth, lineCap: .butt))
                    .opacity(activeCategory == nil || isActive ? 1 : 0.3)
            }

            centerLabel
        }
        .contentShape(Circle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                setHovered(categoryHit(at: point))
            case .ended:
                setHovered(nil)
            }
        }
        .pointerOnHover()
        .help(hoveredCategory.map { "\($0.displayName) \(DurationFormat.human(model.categorySummary.seconds(in: $0)))" }
              ?? L("board.ringHelp"))
    }

    /// 中心文案: 平时是当天总量, 悬停时换成那一类自己的时长和名字.
    private var centerLabel: some View {
        VStack(spacing: 1) {
            if let active = activeCategory {
                Text(shortDuration(model.categorySummary.seconds(in: active)))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(active.displayName)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CategoryPalette.color(active))
                    .lineLimit(1)
            } else {
                Text(shortTotal)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(L("common.recorded"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: ringSize - 2 * ringWidth - 8)
        .allowsHitTesting(false)
    }

    private func legendRow(_ category: PageCategory) -> some View {
        let seconds = model.categorySummary.seconds(in: category)
        let isHighlighted = hoveredCategory == category
        let isDimmed = hoveredCategory != nil && !isHighlighted

        return HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(CategoryPalette.color(category))
                .frame(width: 8, height: 8)
                .opacity(isDimmed ? 0.4 : 1)
            Text(category.displayName)
                .foregroundStyle(isDimmed ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
            Spacer(minLength: 6)
            Text(seconds > 0 ? DurationFormat.human(seconds) : "—")
                .monospacedDigit()
                .foregroundStyle(isHighlighted ? AnyShapeStyle(.primary) : AnyShapeStyle(seconds > 0 ? .primary : .tertiary))
                .fontWeight(isHighlighted ? .semibold : .regular)
        }
        .font(.caption)
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.secondary.opacity(isHighlighted ? 0.12 : 0))
        )
        .contentShape(Rectangle())
        .onHover { inside in
            setHovered(inside && seconds > 0 ? category : nil)
        }
    }

    // MARK: 环的几何与命中

    private var ringSize: CGFloat { 90 }
    private var ringWidth: CGFloat { 12 }
    /// 悬停时扇区沿半径外移的距离. 外移而不是加粗: 加粗会盖住相邻扇区之间的缝.
    private var ringLift: CGFloat { 3.5 }

    /// 有实际时长的那一类. 悬停到 0 秒的分类(图例里有、环上没有)时不动环.
    private var activeCategory: PageCategory? {
        guard let hovered = hoveredCategory,
              model.categorySummary.seconds(in: hovered) > 0 else { return nil }
        return hovered
    }

    private var ringSegments: [CategoryRingSegment] {
        CategoryRingLayout.segments(summary: model.categorySummary)
    }

    /// 鼠标位置 → 落在哪一类. 判定规则在 core, 和扇区的切分共用同一套角度.
    private func categoryHit(at point: CGPoint) -> PageCategory? {
        CategoryRingLayout.category(at: point,
                                    in: CGSize(width: ringSize, height: ringSize),
                                    ringWidth: ringWidth,
                                    summary: model.categorySummary)
    }

    private func setHovered(_ category: PageCategory?) {
        guard hoveredCategory != category else { return }
        withAnimation(.easeOut(duration: 0.14)) {
            hoveredCategory = category
        }
    }

    private func shortDuration(_ seconds: Int) -> String {
        guard seconds > 0 else { return "0m" }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        return hours > 0 ? "\(hours)h\(String(format: "%02d", minutes))" : "\(minutes)m"
    }

    private var shortTotal: String {
        shortDuration(model.summary.totalSeconds)
    }

    // MARK: - 24 小时

    private var hoursCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L("board.hours24"))
                    .font(.subheadline.weight(.medium))
                Text(L("board.hours24Note"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if let peak = model.boardHourly.max(by: { $0.seconds < $1.seconds }), peak.seconds > 0 {
                    Text(L("board.peakHour", peak.hour))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            hourBars
                .frame(height: 48)

            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                    Text("\(hour)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    if hour != 24 { Spacer(minLength: 0) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.18), lineWidth: 0.5))
    }

    private var hourBars: some View {
        let peak = max(1, model.boardHourly.map(\.seconds).max() ?? 0)

        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(model.boardHourly) { bucket in
                HourBar(bucket: bucket, peak: peak)
            }
        }
    }

    // MARK: - 应用 / 站点

    private var appsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            cardHeader(L("ranking.apps"), trailing: L("board.appsNote"))

            if model.summary.apps.isEmpty {
                emptyHint(L("summary.noRecordsDay"))
            } else {
                let peak = max(1, model.summary.apps.first?.seconds ?? 1)
                ForEach(model.summary.apps.prefix(6)) { app in
                    let color = CategoryPalette.color(model.category(for: app))
                    BoardBarRow(label: AppModel.shortAppName(app.appName),
                                seconds: app.seconds,
                                ratio: Double(app.seconds) / Double(peak),
                                color: color)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 144, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.18), lineWidth: 0.5))
    }

    private var sitesCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            cardHeader(L("board.sites"), trailing: L("board.sitesNote"))

            if model.pageSummary.domains.isEmpty {
                emptyHint(model.pageSummary.chromeSeconds > 0
                          ? L("summary.sitesEmpty")
                          : L("summary.sitesEmptyDay"))
            } else {
                let peak = max(1, model.pageSummary.domains.first?.seconds ?? 1)
                ForEach(model.pageSummary.domains.prefix(6)) { site in
                    BoardBarRow(label: site.domain,
                                seconds: site.seconds,
                                ratio: Double(site.seconds) / Double(peak),
                                color: CategoryPalette.color(site.category))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 144, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.18), lineWidth: 0.5))
    }

    private func cardHeader(_ title: String, trailing: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium))
            Spacer()
            Text(trailing)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
    }

    // MARK: - 近 7 天

    private var weekCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L("board.week"))
                    .font(.subheadline.weight(.medium))
                Text(L("board.weekNote"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if let best = model.boardWeek.max(by: { $0.seconds < $1.seconds }), best.seconds > 0 {
                    Text(L("board.weekBest", Self.weekdayLabel(best.day), DurationFormat.human(best.seconds)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            weekBars
                .frame(height: 56)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.18), lineWidth: 0.5))
    }

    private var weekBars: some View {
        let peak = max(1, model.boardWeek.map(\.seconds).max() ?? 0)

        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(model.boardWeek) { bucket in
                WeekBar(bucket: bucket,
                        peak: peak,
                        isSelected: Calendar.current.isDate(bucket.day, inSameDayAs: model.selectedDate),
                        onSelect: { model.selectedDate = bucket.day })
            }
        }
    }

    static func weekdayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.dateLocale
        formatter.dateFormat = "M/d"
        return formatter.string(from: date)
    }

    static func dayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.dateLocale
        formatter.dateFormat = L("date.format.weekday")
        return formatter.string(from: date)
    }
}

// MARK: - 看板里的小视图

/// 24 小时里的一根柱子。空时段也有一个浅槽, 悬停时槽变深,
/// 这样鼠标划过时能看出"扫到了哪一格", 不会像滑动在空白上。
private struct HourBar: View {
    let bucket: BoardHourBucket
    let peak: Int

    @State private var hovering = false

    var body: some View {
        let ratio = Double(bucket.seconds) / Double(max(1, peak))

        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.secondary.opacity(hovering ? 0.16 : 0.055))
            if bucket.seconds > 0 {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor.opacity(0.35 + 0.65 * ratio))
                    .frame(height: max(4, 48 * ratio))
            }
        }
        .frame(maxWidth: 26)
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help("\(bucket.hour):00 - \(bucket.hour + 1):00 · \(DurationFormat.human(bucket.seconds))")
    }
}

/// 应用 / 站点排行里的一行。悬停时轨道底色加深、数值提亮,
/// 用最小的改动给出"这一行是可指的"感觉, 不改变卡片内部排版。
private struct BoardBarRow: View {
    let label: String
    let seconds: Int
    let ratio: Double
    let color: Color

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 104, alignment: .leading)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(hovering ? 0.19 : 0.12))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: max(3, geometry.size.width * min(1, max(0, ratio))))
                }
            }
            .frame(height: 8)

            Text(DurationFormat.human(seconds))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .frame(width: 58, alignment: .trailing)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// 近 7 天里的一根柱子: 悬停提亮 + 手型, 点一下把整页切到那一天。
private struct WeekBar: View {
    let bucket: BoardDayBucket
    let peak: Int
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var hovering = false

    var body: some View {
        let ratio = Double(bucket.seconds) / Double(max(1, peak))

        Button(action: onSelect) {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(bucket.seconds > 0
                          ? Color.accentColor.opacity(fillOpacity)
                          : Color.secondary.opacity(hovering ? 0.26 : 0.14))
                    .frame(maxWidth: 46)
                    .frame(height: bucket.seconds > 0 ? max(4, 38 * ratio) : 3)
                    .frame(maxWidth: .infinity)
                Text(BoardView.weekdayLabel(bucket.day))
                    .font(.caption2)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            }
            .frame(maxWidth: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerOnHover()
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(L("board.barHelp", BoardView.dayLabel(bucket.day), DurationFormat.human(bucket.seconds)))
    }

    private var fillOpacity: Double {
        if isSelected { return 0.95 }
        return hovering ? 0.72 : 0.45
    }
}

/// 环上的一段. 只有会动的量写进 `animatableData`, 悬停外移才有过渡而不是跳一下.
private struct DonutArc: Shape {
    let startDegrees: Double
    let endDegrees: Double
    var radiusOffset: CGFloat = 0

    var animatableData: CGFloat {
        get { radiusOffset }
        set { radiusOffset = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY),
                    radius: min(rect.width, rect.height) / 2 - 12 + radiusOffset,
                    startAngle: .degrees(startDegrees),
                    endAngle: .degrees(endDegrees),
                    clockwise: false)
        return path
    }
}
