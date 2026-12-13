import SwiftUI
import TimeTraceCore

/// 「自记」页：左边填时间段，右边把这段时间画到 24 小时轴上，下方是当天全部自记。
///
/// 和另外两页的分工：看板看统计、明细看自动采集的原始记录，这一页只装用户
/// 自己敲进去的「我以为我在干什么」，用来和实际使用对照。
struct DiaryView: View {
    @ObservedObject var model: AppModel

    /// 开始 / 结束时间与内容都存在 `model.diaryDraft` 里，不用 `@State`：
    /// 切到别的页签会把整个视图销毁，`@State` 留不住「已经开始记录了」这件事。
    @State private var errorText: String?
    /// 正在编辑的那条自记；非 nil 时弹修改窗口。
    @State private var editingEntry: DiaryEntryRecord?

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
            // 切进这一页只补空值: 草稿里已有的时间一律保留, 不再写「当前时刻」。
            // 手工按「开始记录 / 记录结束」的那一端另由 startPinned / endPinned 标记。
            seedDraft()
        }
        .onChange(of: model.selectedDate) { _, _ in
            errorText = nil
            seedDraft()
        }
        .sheet(item: $editingEntry) { entry in
            DiaryEditorSheet(model: model, entry: entry)
        }
    }

    // MARK: - 左栏：录入

    private var formPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("diary.title"))
                    .font(.system(size: 15, weight: .semibold))
                Text(model.isViewingToday ? L("diary.subtitleToday") : L("diary.subtitleDay"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                timeField(title: L("diary.startTime"),
                          value: startBinding,
                          isMarked: model.diaryDraft.startPinned,
                          actionTitle: L("diary.markStart"),
                          actionHelp: startHelp,
                          action: markStart)
                timeField(title: L("diary.endTime"),
                          value: endBinding,
                          isMarked: model.diaryDraft.endPinned,
                          actionTitle: L("diary.markEnd"),
                          actionHelp: endHelp,
                          action: markEnd)

                VStack(alignment: .leading, spacing: 4) {
                    Text(L("diary.content"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(L("diary.contentPlaceholder"), text: labelBinding)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { add() }
                }
            }
            .padding(.top, 2)

            Button {
                add()
            } label: {
                Text(L("diary.add"))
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

            if !model.diaryDraft.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let preview = durationPreview {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Text(L("diary.privacyNote"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
    }

    /// 一个时间输入框 + 右侧的「此刻」按钮。
    ///
    /// 按钮只做一件事：把点击那一刻填进对应的时间框，并把这一端标记成「用户说了算」。
    /// 图标从时钟变成对勾，表示这一端已经落了笔；切页回来不会改动它。
    private func timeField(title: String,
                           value: Binding<Date>,
                           isMarked: Bool,
                           actionTitle: String,
                           actionHelp: String,
                           action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                DatePicker("", selection: value, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.field)
                    .frame(width: 100)

                Button(action: action) {
                    HStack(spacing: 4) {
                        Image(systemName: isMarked ? "checkmark.circle.fill" : "clock")
                            .font(.system(size: 10, weight: .semibold))
                        Text(actionTitle)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(isMarked ? Color.accentColor : Color(nsColor: .secondaryLabelColor))
                .help(actionHelp)

                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - 时间框的读写

    private var startBinding: Binding<Date> {
        Binding(get: { model.diaryDraft.start ?? Date() },
                set: { model.diaryDraft.start = $0
                       model.diaryDraft.startPinned = true })
    }

    private var endBinding: Binding<Date> {
        Binding(get: { model.diaryDraft.end ?? Date() },
                set: { model.diaryDraft.end = $0
                       model.diaryDraft.endPinned = true })
    }

    private var labelBinding: Binding<String> {
        Binding(get: { model.diaryDraft.label },
                set: { model.diaryDraft.label = $0 })
    }

    private var startHelp: String {
        guard let start = model.diaryDraft.start, model.diaryDraft.startPinned else {
            return L("diary.markStartHelp")
        }
        return L("diary.markStartHelpSet", DiaryTimeFormat.hhmm(start))
    }

    private var endHelp: String {
        guard let end = model.diaryDraft.end, model.diaryDraft.endPinned else {
            return L("diary.markEndHelp")
        }
        return L("diary.markEndHelpSet", DiaryTimeFormat.hhmm(end))
    }

    /// 「开始 / 结束」只是时刻，日期取当前选中的那天。
    private func combine(_ time: Date) -> Date {
        let calendar = Calendar.current
        let timeParts = calendar.dateComponents([.hour, .minute, .second], from: time)
        let dayParts = calendar.dateComponents([.year, .month, .day], from: model.selectedDate)
        var parts = DateComponents()
        parts.year = dayParts.year
        parts.month = dayParts.month
        parts.day = dayParts.day
        parts.hour = timeParts.hour
        parts.minute = timeParts.minute
        parts.second = timeParts.second
        return calendar.date(from: parts) ?? model.selectedDate
    }

    private var durationPreview: String? {
        let start = combine(currentStart), end = combine(currentEnd)
        let seconds = Int(end.timeIntervalSince(start))
        // 允许零时长：两端相等时给出「合计 0 秒」的反馈, 不再当成无效输入藏掉.
        guard seconds >= 0 else { return nil }
        return L("diary.total", DurationFormat.human(seconds))
    }

    private var currentStart: Date { model.diaryDraft.start ?? Date() }
    private var currentEnd: Date { model.diaryDraft.end ?? Date() }

    /// 选中那天最后一分钟：顺延一小时不要越过它，否则「结束早于开始」会被当成输错。
    private var dayLastMinute: Date {
        DiaryDraftPlanner.dayLastMinute(of: model.selectedDate, calendar: .current)
    }

    /// 时间输入只到分钟，按钮点下来的时刻也抹到这个粒度。
    private func minutePrecision(_ date: Date = Date()) -> Date {
        DiaryDraftPlanner.minutePrecision(date)
    }

    /// 播种草稿。规则全在 `DiaryDraftPlanner`（core，可测），这里只负责把上下文递进去。
    private func seedDraft() {
        model.diaryDraft = DiaryDraftPlanner.seed(
            draft: model.diaryDraft,
            day: model.selectedDate,
            now: Date(),
            lastEntryEnd: model.diaryEntries.last?.endAt,
            calendar: .current
        )
    }

    /// 「开始记录」：把此刻写进开始时间，并钉住它。
    private func markStart() {
        model.diaryDraft = DiaryDraftPlanner.markStart(
            draft: model.diaryDraft,
            now: Date(),
            day: model.selectedDate,
            calendar: .current
        )
        errorText = nil
    }

    /// 「记录结束」：把此刻写进结束时间，并钉住它。
    private func markEnd() {
        let now = minutePrecision()
        // 允许与开始相等：同一分钟内点「开始记录」再点「记录结束」就是零时长, 不该被拦下,
        // 否则结束时间会停在 markStart 预填的 +1 小时, 平白多出一小时.
        guard now >= combine(currentStart) else {
            errorText = L("diary.markEndError")
            return
        }
        var draft = model.diaryDraft
        draft.end = now
        draft.endPinned = true
        model.diaryDraft = draft
        errorText = nil
    }

    private func add() {
        let start = combine(currentStart)
        let end = combine(currentEnd)
        if let message = model.addDiaryEntry(start: start, end: end,
                                             label: model.diaryDraft.label) {
            errorText = message
            return
        }
        errorText = nil

        // 接着上一段往下记：下一段的开始就是这次的结束，两端都回到「未钉住」状态；
        // 切页不会再把这个时间改回「此刻」（见 DiaryDraftPlanner.seed）。
        var draft = model.diaryDraft
        draft.label = ""
        draft.start = end
        draft.startPinned = false
        draft.end = min(end.addingTimeInterval(3600), dayLastMinute)
        draft.endPinned = false
        model.diaryDraft = draft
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

    /// 滚到焦点前一小时，让目标落在视野里而不是贴着顶边。
    ///
    /// 排序是「已有记录」优先于「开始时间」：切进本页时如果这一天已经记了几条，
    /// 用户想先看到它们；一条都没有的话才定位到待记的这段——
    /// 否则凌晨切进来会看到一整屏空白，误以为记录丢了。
    private var scrollAnchorID: String {
        let dayStart = UsageStatistics.dayRange(containing: model.selectedDate).start
        let focus = model.diaryBlocks.first?.startAt ?? currentStart
        let hour = Int(focus.timeIntervalSince(dayStart) / 3600)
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
            Text(L("diary.empty"))
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(L("diary.emptyHint"))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.leading, leftGutter + 8)
        .padding(.top, yPosition(for: currentStart) + 12)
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
        let realHeight = CGFloat(block.durationSeconds) / 3600 * hourHeight
        let height = max(hourHeight * 0.5, realHeight)

        return DiaryBlockView(
            block: block,
            columnWidth: columnWidth,
            height: height,
            realHeight: realHeight,
            center: CGPoint(x: x + columnWidth / 2, y: y + height / 2),
            onExtend: { extendToNow(block.id) },
            onEdit: { beginEditing(block.id) },
            onDelete: { model.deleteDiaryEntry(id: block.id) }
        )
    }

    // MARK: - 底部：当天列表

    private var listPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(L("diary.list.title"))
                    .font(.system(size: 13, weight: .semibold))
                Text(listSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.diaryEntries.isEmpty {
                    Text(L("diary.list.deleteHint"))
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
                    Text(L("diary.list.empty"))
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
        guard !model.diaryEntries.isEmpty else { return L("diary.list.countZero") }
        return L("diary.list.count", model.diaryEntries.count, DurationFormat.human(model.diaryTotalSeconds))
    }

    private func entryRow(_ entry: DiaryEntryRecord) -> some View {
        DiaryEntryRow(entry: entry,
                      onExtend: { extendToNow(entry.id) },
                      onEdit: { beginEditing(entry.id) },
                      onDelete: { model.deleteDiaryEntry(id: entry.id) })
    }

    /// 「这件事我一直做到现在」：把结束时间改为此刻。
    private func extendToNow(_ id: Int64) {
        if let message = model.extendDiaryEntryToNow(id: id) {
            errorText = message
        } else {
            errorText = nil
        }
    }

    private func beginEditing(_ id: Int64) {
        guard let entry = model.diaryEntries.first(where: { $0.id == id }) else { return }
        errorText = nil
        editingEntry = entry
    }
}

/// 时间轴上的一块。鼠标悬停时把「开始 …… 结束」贴到色块两端。
///
/// 试过把时刻画到色块外侧，两个问题躲不掉：左边的落进刻度区，和刻度数字糊在一起；
/// 并排时右边的又会压住相邻那块的字。所以时间放在色块**内部的两端** ——
/// 位置就是用户想看的「条的头和尾」，且永远不遮挡别的东西、也不会被视口裁掉。
private struct DiaryBlockView: View {
    let block: DiaryBlock
    let columnWidth: CGFloat
    let height: CGFloat
    /// 按真实时长算出来的高度. 短事件被撑到最小高度时, 这个值会比 `height` 小.
    let realHeight: CGFloat
    let center: CGPoint
    let onExtend: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    private var startText: String {
        DiaryTimeFormat.hhmm(block.startAt)
    }

    private var endText: String {
        DiaryTimeFormat.hhmm(block.startAt.addingTimeInterval(TimeInterval(block.durationSeconds)))
    }

    var body: some View {
        blockContent
            .position(x: center.x, y: center.y)
            .zIndex(isHovering ? 1 : 0)
            .id("block-\(block.id)")
    }

    private var blockContent: some View {
        VStack(alignment: .leading, spacing: 1) {
            if isHovering {
                timeRow
            } else if height > 30 {
                Text(block.label)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(height > 42 ? 2 : 1)
            } else {
                // 只有一行高度: 内容和时长并排, 时长永远可见 ——
                // 短块的时长本来就被撑高过, 再不写出来, 两条一长一短看着就像一样长.
                inlineRow
            }

            if height > 30 {
                if isHovering {
                    // 够高的块: 第一行让给时间, 第二行留「内容 · 时长」, 悬停时信息不减少
                    Text("\(block.label) · \(DurationFormat.human(block.durationSeconds))")
                        .font(.system(size: 10))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .opacity(0.85)
                } else {
                    Text(DurationFormat.human(block.durationSeconds))
                        .font(.system(size: 10))
                        .opacity(0.82)
                        .lineLimit(1)
                }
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
        .help(helpText)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = inside }
        }
        .contextMenu {
            Button(L("common.updateToNow"), action: onExtend)
                .disabled(Date() <= block.startAt)
            Button(L("common.editTimes"), action: onEdit)
            Divider()
            Button(L("common.deleteEntry"), role: .destructive, action: onDelete)
        }
    }

    /// 短事件被撑到最小高度时, 色块比真实时长要长.
    /// 界面上不为此加纹理(会压到文字), 但在提示里说清楚, 免得拿色块长短当依据。
    private var isStretched: Bool { height - realHeight > 0.6 }

    private var helpText: String {
        let base = "\(block.label) · \(DurationFormat.human(block.durationSeconds))"
        return isStretched ? base + " · " + L("diary.block.stretched") : base
    }

    /// 单行块的内容行: 内容占用剩余宽度、可截断, 时长固定在右端不被挤掉。
    private var inlineRow: some View {
        HStack(spacing: 4) {
            Text(block.label)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(-1)
            Text(DurationFormat.human(block.durationSeconds))
                .font(.system(size: 10))
                .monospacedDigit()
                .opacity(0.82)
                .fixedSize()
                .layoutPriority(1)
        }
    }

    /// 开始时间贴左、结束时间贴右。
    /// 只有一行高的短块没有第二行可用，就把内容夹在两个时间中间，免得悬停时认不出是哪条。
    private var timeRow: some View {
        HStack(spacing: 4) {
            Text(startText)
            Spacer(minLength: 4)
            if height <= 30 {
                Text(block.label)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
                Spacer(minLength: 4)
            }
            Text(endText)
        }
        .font(.system(size: 10, weight: .medium))
        .monospacedDigit()
        .opacity(0.92)
    }
}

/// 列表里的一行。删除按钮只在悬停时出现，平时不打断阅读；
/// 用固定宽度的占位撑住右侧时长，鼠标划过时数字不会左右跳。
private struct DiaryEntryRow: View {
    let entry: DiaryEntryRecord
    let onExtend: () -> Void
    let onEdit: () -> Void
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
                    .help(L("common.deleteEntry"))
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
            Button(L("common.updateToNow"), action: onExtend)
                .disabled(Date() <= entry.startAt)
            Button(L("common.editTimes"), action: onEdit)
            Divider()
            Button(L("common.deleteEntry"), role: .destructive, action: onDelete)
        }
    }

    private var timeRange: String {
        "\(DiaryTimeFormat.hhmm(entry.startAt)) – \(DiaryTimeFormat.hhmm(entry.endAt))"
    }
}

/// 时间统一只显示到分钟，页面上多处共用一份 formatter（编辑弹窗也用）。
enum DiaryTimeFormat {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = .current
        return formatter
    }()

    static func hhmm(_ date: Date) -> String {
        formatter.string(from: date)
    }
}
