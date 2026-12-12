import SwiftUI
import TimeTraceCore

/// 看板页：把一天的时间压成几张卡片。
///
/// 数据口径与明细页完全一致：这里的每一块都由 `AppModel` 用同一批 segment / 页面记录算出来，
/// 所以"总时长"和柱子加起来不会互相打脸。
struct BoardView: View {
    @ObservedObject var model: AppModel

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
                metricCard(title: "总时长",
                           value: DurationFormat.human(model.summary.totalSeconds),
                           note: "\(model.summary.segments.count) 段记录")
                metricCard(title: "已归类",
                           value: classifiedPercent,
                           note: "还剩 \(DurationFormat.human(model.categorySummary.seconds(in: .unknown)))")
                metricCard(title: "Chrome",
                           value: DurationFormat.human(model.pageSummary.chromeSeconds),
                           note: "\(model.pageSummary.domains.count) 个站点")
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
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.14), lineWidth: 12)
                    .padding(6)

                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let radius = min(size.width, size.height) / 2 - 12
                    var startDegrees = -90.0

                    for category in PageCategory.allCases {
                        let fraction = model.categorySummary.fraction(in: category)
                        guard fraction > 0 else { continue }
                        let sweep = max(0, fraction * 360 - 1.2)
                        guard sweep > 0 else { continue }
                        var path = Path()
                        path.addArc(center: center, radius: radius,
                                    startAngle: .degrees(startDegrees + 0.6),
                                    endAngle: .degrees(startDegrees + 0.6 + sweep),
                                    clockwise: false)
                        context.stroke(path,
                                       with: .color(CategoryPalette.color(category)),
                                       style: StrokeStyle(lineWidth: 12, lineCap: .butt))
                        startDegrees += fraction * 360
                    }
                }

                VStack(spacing: 1) {
                    Text(shortTotal)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("已记录")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 90, height: 90)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(PageCategory.allCases, id: \.self) { category in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(CategoryPalette.color(category))
                            .frame(width: 8, height: 8)
                        Text(category.displayName)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 6)
                        Text(model.categorySummary.seconds(in: category) > 0
                             ? DurationFormat.human(model.categorySummary.seconds(in: category))
                             : "—")
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                    .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.09)))
    }

    private var shortTotal: String {
        let seconds = model.summary.totalSeconds
        guard seconds > 0 else { return "0m" }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        return hours > 0 ? "\(hours)h\(String(format: "%02d", minutes))" : "\(minutes)m"
    }

    // MARK: - 24 小时

    private var hoursCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("24 小时")
                    .font(.subheadline.weight(.medium))
                Text("按整点活跃时长")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if let peak = model.boardHourly.max(by: { $0.seconds < $1.seconds }), peak.seconds > 0 {
                    Text("集中在 \(peak.hour) 点")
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
            cardHeader("应用", trailing: "按分类着色")

            if model.summary.apps.isEmpty {
                emptyHint("这一天还没有记录")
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
            cardHeader("站点", trailing: "Chrome 内")

            if model.pageSummary.domains.isEmpty {
                emptyHint(model.pageSummary.chromeSeconds > 0
                          ? "没有网站明细（扩展未上报或只访问了非网页页面）"
                          : "这一天还没有标签页记录")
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
                Text("近 7 天")
                    .font(.subheadline.weight(.medium))
                Text("以所选日结束")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if let best = model.boardWeek.max(by: { $0.seconds < $1.seconds }), best.seconds > 0 {
                    Text("最多 \(Self.weekdayLabel(best.day)) \(DurationFormat.human(best.seconds))")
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
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M/d"
        return formatter.string(from: date)
    }

    static func dayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M 月 d 日 EEEE"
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
        .help("\(BoardView.dayLabel(bucket.day)) · \(DurationFormat.human(bucket.seconds)) · 点击查看")
    }

    private var fillOpacity: Double {
        if isSelected { return 0.95 }
        return hovering ? 0.72 : 0.45
    }
}
