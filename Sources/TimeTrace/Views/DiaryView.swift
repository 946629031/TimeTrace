import SwiftUI
import TimeTraceCore

/// 「自记」页：左边填时间段，右边把这段时间画到 24 小时轴上，下方是当天全部自记。
///
/// 和另外两页的分工：看板看统计、明细看自动采集的原始记录，这一页只装用户
/// 自己敲进去的「我以为我在干什么」，用来和实际使用对照。
struct DiaryView: View {
    @ObservedObject var model: AppModel

    @State private var startTime: Date = Date()
    @State private var endTime: Date = Date()
    @State private var labelText: String = ""
    @State private var errorText: String?

    /// 时间轴刻度：每小时 46pt，24 小时一屏放不下，靠滚动。
    private let hourHeight: CGFloat = 46
    private let topPadding: CGFloat = 14
    private let leftGutter: CGFloat = 64
    private let rightPadding: CGFloat = 14
    private let blockGap: CGFloat = 6

    private var totalHeight: CGFloat { topPadding * 2 + hourHeight * 24 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                formPanel
                    .frame(width: 292)
                Divider()
                timelinePanel
            }
            Divider()
            listPanel
                .frame(height: 190)
        }
        .onAppear {
            // 每次切进这一页都把开始时间重置为「切过来的这一刻」。
            // 切过来通常就是想记刚做完的一段事, 默认停在 09:00 或接着上一条的
            // 结束都不如「现在」贴手; 想看别的日子靠顶部日期翻, 那时按历史规则播种。
            seedTimes()
        }
        .onChange(of: model.selectedDate) { _, _ in
            errorText = nil
            seedTimes()
        }
    }

    // MARK: - 左栏：录入

    private var formPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("自记")
                    .font(.system(size: 15, weight: .semibold))
                Text(model.isViewingToday ? "记下今天每一段在做什么" : "记下这一天每一段在做什么")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                timeField(title: "开始时间", value: $startTime)
                timeField(title: "结束时间", value: $endTime)

                VStack(alignment: .leading, spacing: 4) {
                    Text("事件内容")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("学习 / 休息 / 看抖音", text: $labelText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { add() }
                }
            }
            .padding(.top, 2)

            Button {
                add()
            } label: {
                Text("添加")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !labelText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let preview = durationPreview {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Text("这些记录只存在本机，和自动采集的应用时长分开存，互不影响。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
    }

    private func timeField(title: String, value: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            DatePicker("", selection: value, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.field)
                .frame(width: 124)
        }
    }

    /// 「开始 / 结束」只是时刻，日期取当前选中的那天。
    private func combine(_ time: Date) -> Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0,
                             minute: parts.minute ?? 0,
                             second: 0,
                             of: model.selectedDate) ?? model.selectedDate
    }

    private var durationPreview: String? {
        let start = combine(startTime), end = combine(endTime)
        let seconds = Int(end.timeIntervalSince(start))
        guard seconds > 0 else { return nil }
        return "合计 \(DurationFormat.human(seconds))"
    }

    /// 播种「开始 / 结束」两个输入框。
    ///
    /// 看的是今天: 开始 = 此刻（切到本页的时间）, 结束顺延一小时。
    /// 看的是别的日子: 接在这一天最后一条之后, 没记录就停在 09:00。
    private func seedTimes() {
        let calendar = Calendar.current
        let day = model.selectedDate
        let now = Date()

        if calendar.isDate(now, inSameDayAs: day) {
            startTime = now
        } else if let last = model.diaryEntries.last,
                  calendar.isDate(last.endAt, inSameDayAs: day) {
            startTime = last.endAt
        } else {
            startTime = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }

        // 顺延一小时, 但不要越过当天最后一分钟, 否则「结束早于开始」会被当成输错
        let lastMinute = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day
        endTime = min(startTime.addingTimeInterval(3600), lastMinute)
    }

    private func add() {
        let start = combine(startTime)
        let end = combine(endTime)
        if let message = model.addDiaryEntry(start: start, end: end, label: labelText) {
            errorText = message
            return
        }
        errorText = nil
        labelText = ""
        // 接着上一段往下记：下一段的开始就是这次的结束
        startTime = end
        let lastMinute = Calendar.current.date(bySettingHour: 23, minute: 59, second: 0,
                                               of: model.selectedDate) ?? end
        endTime = min(end.addingTimeInterval(3600), lastMinute)
    }

    // MARK: - 右栏：时间轴

    private var timelinePanel: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    ZStack(alignment: .topLeading) {
                        // 每小时一个真实占位的锚点列：scrollTo 只认有布局 frame 的视图，
                        // 用 .position 摆出来的刻度文字滚不过去。
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { hour in
                                Color.clear
                                    .frame(height: hourHeight)
                                    .id("hour-\(hour)")
                            }
                        }
                        .frame(width: 1)
                        .allowsHitTesting(false)

                        gridCanvas(width: geo.size.width)
                        hourLabels

                        ForEach(model.diaryBlocks) { block in
                            blockView(block, width: geo.size.width)
                        }

                        if model.diaryBlocks.isEmpty {
                            emptyHint
                        }
                    }
                    .frame(width: geo.size.width, height: totalHeight, alignment: .topLeading)
                }
                .onAppear { scrollToFocus(proxy) }
                .onChange(of: model.selectedDate) { _, _ in
                    scrollToFocus(proxy)
                }
                .onChange(of: model.diaryBlocks.count) { _, _ in
                    scrollToFocus(proxy)
                }
            }
        }
    }

    /// 滚到「开始时间」前一小时，让待记的这段落在视野里，而不是贴着顶边。
    /// 跟着开始时间走而不是跟着第一个事件走: 切进来时开始时间就是此刻,
    /// 用户想看到的是「我刚记的这段会画在哪」, 不是白天最早的那一条。
    private var scrollAnchorID: String {
        let dayStart = UsageStatistics.dayRange(containing: model.selectedDate).start
        let hour = Int(startTime.timeIntervalSince(dayStart) / 3600)
        return "hour-\(max(0, hour - 1))"
    }

    private func scrollToFocus(_ proxy: ScrollViewProxy) {
        // 等 SwiftUI 把这一轮内容真正排完版，scrollTo 才命中得到目标 id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            proxy.scrollTo(scrollAnchorID, anchor: .top)
        }
    }

    private func gridCanvas(width: CGFloat) -> some View {
        Canvas { context, _ in
            for hour in 0...24 {
                let y = topPadding + CGFloat(hour) * hourHeight
                var line = Path()
                line.move(to: CGPoint(x: leftGutter, y: y))
                line.addLine(to: CGPoint(x: width - rightPadding, y: y))
                let strong = hour % 3 == 0
                context.stroke(line,
                               with: .color(.primary.opacity(strong ? 0.16 : 0.075)),
                               lineWidth: 1)
            }

            // 时间刻度那条竖向虚线
            var spine = Path()
            spine.move(to: CGPoint(x: leftGutter - 10, y: 0))
            spine.addLine(to: CGPoint(x: leftGutter - 10, y: totalHeight))
            context.stroke(spine,
                           with: .color(.secondary.opacity(0.35)),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            for hour in stride(from: 0, through: 24, by: 3) {
                let y = topPadding + CGFloat(hour) * hourHeight
                let dot = CGRect(x: leftGutter - 13.5, y: y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: dot), with: .color(.secondary.opacity(0.55)))
            }
        }
        .frame(width: width, height: totalHeight)
        .allowsHitTesting(false)
    }

    private var hourLabels: some View {
        ForEach(Array(stride(from: 0, through: 21, by: 3)), id: \.self) { hour in
            Text(String(format: "%02d:00", hour))
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
                .position(x: 22, y: topPadding + CGFloat(hour) * hourHeight)
        }
    }

    /// 空轴提示跟着「开始时间」走，滚到哪儿提示就在哪儿，而不是钉在早上 8 点。
    private var emptyHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("这一天还没有自记")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("左边填好开始、结束和内容，点「添加」就会画到这条时间轴上。")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.leading, leftGutter + 8)
        .padding(.top, yPosition(for: startTime) + 12)
    }

    private func yPosition(for date: Date) -> CGFloat {
        let dayStart = UsageStatistics.dayRange(containing: model.selectedDate).start
        let minutes = max(0, date.timeIntervalSince(dayStart) / 60)
        return topPadding + CGFloat(minutes / 60) * hourHeight
    }

    private func blockView(_ block: DiaryBlock, width: CGFloat) -> some View {
        let columns = max(1, block.columnCount)
        let available = max(80, width - leftGutter - rightPadding)
        // 单列时不要把整条轴铺满，太长的一条色块压得整页很重
        let rawWidth = (available - blockGap * CGFloat(columns - 1)) / CGFloat(columns)
        let columnWidth = min(rawWidth, 340)
        let x = leftGutter + CGFloat(block.column) * (columnWidth + blockGap)
        let y = yPosition(for: block.startAt)
        // 与 DiaryStatistics 的最小可视时长保持一致：30 分钟 ≈ 23pt
        let height = max(hourHeight * 0.5, CGFloat(block.durationSeconds) / 3600 * hourHeight)

        return VStack(alignment: .leading, spacing: 1) {
            Text(block.label)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(height > 42 ? 2 : 1)
            if height > 30 {
                Text(DurationFormat.human(block.durationSeconds))
                    .font(.system(size: 10))
                    .opacity(0.82)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(width: columnWidth, height: height, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor)
        )
        .help("\(block.label) · \(DurationFormat.human(block.durationSeconds))")
        .contextMenu {
            Button("删除这条自记", role: .destructive) {
                model.deleteDiaryEntry(id: block.id)
            }
        }
        .position(x: x + columnWidth / 2, y: y + height / 2)
        .id("block-\(block.id)")
    }

    // MARK: - 底部：当天列表

    private var listPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("自记")
                    .font(.system(size: 13, weight: .semibold))
                Text(listSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.diaryEntries.isEmpty {
                    Text("右键一条可删除")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)

            Divider()

            if model.diaryEntries.isEmpty {
                VStack {
                    Spacer()
                    Text("没有记录")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.diaryEntries) { entry in
                            entryRow(entry)
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private var listSummary: String {
        guard !model.diaryEntries.isEmpty else { return "共 0 条" }
        return "\(model.diaryEntries.count) 条 · 合计 \(DurationFormat.human(model.diaryTotalSeconds))"
    }

    private func entryRow(_ entry: DiaryEntryRecord) -> some View {
        DiaryEntryRow(entry: entry) {
            model.deleteDiaryEntry(id: entry.id)
        }
    }
}

/// 列表里的一行。删除按钮只在悬停时出现，平时不打断阅读；
/// 用固定宽度的占位撑住右侧时长，鼠标划过时数字不会左右跳。
private struct DiaryEntryRow: View {
    let entry: DiaryEntryRecord
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            Text(timeRange)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 118, alignment: .leading)
            Text(entry.label)
                .font(.callout)
                .lineLimit(1)
            Spacer(minLength: 8)

            Group {
                if isHovering {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("删除这条自记")
                }
            }
            .frame(width: 18)

            Text(DurationFormat.human(entry.durationSeconds))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        .background(Color.secondary.opacity(isHovering ? 0.07 : 0))
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = inside }
        }
        .contextMenu {
            Button("删除这条自记", role: .destructive, action: onDelete)
        }
    }

    private var timeRange: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = .current
        return "\(formatter.string(from: entry.startAt)) – \(formatter.string(from: entry.endAt))"
    }
}
