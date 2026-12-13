import SwiftUI
import TimeTraceCore

struct MainView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @State private var selectedSegmentID: Int64?
    @State private var tab: MainTab
    /// 左栏处于「分段切换」形态时，当前看的是哪一个排行。只活在本页，不落盘。
    @State private var rankingTab: RankingTab = .apps

    private let openSettings: () -> Void

    /// `initialTab` 只给验收快照用（TIMETRACE_SNAPSHOT_TAB），正常启动传 nil 走看板。
    init(model: AppModel,
         settings: AppSettings,
         initialTab: String? = nil,
         openSettings: @escaping () -> Void = {}) {
        self.model = model
        self.settings = settings
        self.openSettings = openSettings
        _tab = State(initialValue: MainTab(rawValue: initialTab ?? "") ?? .board)
    }

    /// 顶部的三页：看板看整体，明细逐条对账，自记记自己说的时间。
    /// 左栏只在明细页出现，看板与自记各自铺满整窗。
    enum MainTab: String, CaseIterable, Identifiable {
        case board
        case detail
        case diary

        var id: String { rawValue }
        var title: String {
            switch self {
            case .board: return L("tab.board")
            case .detail: return L("tab.detail")
            case .diary: return L("tab.diary")
            }
        }
    }

    /// 左栏分段切换形态下的两个排行。只在 `DetailRankingLayout.tabs` 时出现。
    enum RankingTab: String, CaseIterable, Identifiable {
        case apps
        case sites

        var id: String { rawValue }
        var title: String {
            switch self {
            case .apps: return L("ranking.apps")
            case .sites: return L("ranking.sites")
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            toolbar
            Divider()
            switch tab {
            case .board:
                BoardView(model: model)
            case .detail:
                HStack(spacing: 0) {
                    summaryColumn
                        .frame(width: 360)
                    Divider()
                    detailColumn
                }
            case .diary:
                DiaryView(model: model)
            }
        }
        .frame(minWidth: 860, minHeight: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $model.dataSheet) { sheet in
            switch sheet {
            case .exportDay:
                ExportSheet(model: model)
            case .importAnalysis:
                ImportSheet(model: model)
            }
        }
    }

    // MARK: - 顶部

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "hourglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.tint)
            Text(L("app.name"))
                .font(.system(size: 17, weight: .semibold, design: .rounded))

            Picker("", selection: $tab) {
                ForEach(MainTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 186)
            .help(L("tab.help"))

            statusBadge

            if model.status == .running, let app = model.currentAppName {
                Text(L("header.recording", AppModel.shortAppName(app)))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if model.status == .idle {
                Text(L("header.idlePaused"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.togglePause()
            } label: {
                Label(model.isPaused ? L("header.resume") : L("header.pause"),
                      systemImage: model.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(model.isPaused ? .accentColor : .orange)
            .help(model.isPaused ? L("header.resumeHelp") : L("header.pauseHelp"))

            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(.borderless)
            .pointerOnHover()
            .help(L("common.settings"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
            Text(model.status.displayName)
                .font(.callout.weight(.medium))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(statusColor.opacity(0.13)))
    }

    private var statusColor: Color {
        switch model.status {
        case .running: return .green
        case .paused: return .orange
        case .idle: return .gray
        case .asleep: return .purple
        case .locked: return .indigo
        }
    }

    // MARK: - 日期工具条

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button { model.goPreviousDay() } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            .help(L("toolbar.prevDay"))

            DatePicker("", selection: $model.selectedDate, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .frame(width: 130)

            Button { model.goNextDay() } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .disabled(model.isViewingToday)
            .help(L("toolbar.nextDay"))

            if !model.isViewingToday {
                Button(L("toolbar.backToToday")) { model.goToToday() }
                    .buttonStyle(.link)
            }

            Spacer()

            Button {
                model.dataSheet = .exportDay
            } label: {
                Label(L("toolbar.export"), systemImage: "square.and.arrow.up")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .help(L("toolbar.exportHelp"))

            Button {
                model.dataSheet = .importAnalysis
            } label: {
                Label(L("toolbar.import"), systemImage: "square.and.arrow.down")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .help(L("toolbar.importHelp"))

            if let error = model.loadError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            } else {
                Text(L("toolbar.privacyNote"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
    }

    // MARK: - 左列：汇总

    private var summaryColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.isViewingToday ? L("summary.effectiveToday") : L("summary.effectiveDay"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(DurationFormat.human(model.summary.totalSeconds))
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(L("summary.appsCount", model.summary.apps.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if model.isViewingToday, model.status == .running, model.liveSeconds > 0, let app = model.currentAppName {
                HStack(spacing: 6) {
                    Image(systemName: "record.circle")
                        .foregroundStyle(.red)
                    Text("\(AppModel.shortAppName(app)) \(DurationFormat.compact(model.liveSeconds))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            categorySection

            Divider()

            if usesRankingTabs {
                rankingTabs
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if usesRankingTabs {
                        // 分段形态只放选中的那一个排行：标题就写在分段控件上，正文里不再重复。
                        if rankingTab == .apps {
                            appsSection(showsTitle: false)
                        } else {
                            siteSection(showsTitle: false)
                        }
                    } else {
                        appsSection(showsTitle: true)
                        if hasSiteData {
                            siteSection(showsTitle: true)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// 分段形态只在「有网站数据」时启用：没有 Chrome 明细时多一个空页签只是噪音，
    /// 此时退回上下堆叠（反正只有「按应用」一节）。
    private var usesRankingTabs: Bool {
        settings.detailRankingLayout == .tabs && hasSiteData
    }

    private var rankingTabs: some View {
        Picker("", selection: $rankingTab) {
            ForEach(RankingTab.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .help(L("ranking.help"))
    }

    private var hasSiteData: Bool {
        !model.pageSummary.domains.isEmpty
            || !model.pageSummary.pages.isEmpty
            || model.pageSummary.chromeSeconds > 0
    }

    /// 全天分类：Chrome 的时间按页面分类拆，其它应用按应用分类拆，
    /// 剩下的（切换瞬间、扩展未上报、没打标的）统一落在「未分类」。
    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.isViewingToday ? L("summary.categoryToday") : L("summary.categoryDay"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(L("summary.classifiedNote", DurationFormat.human(model.categorySummary.classifiedSeconds)))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            GeometryReader { geometry in
                HStack(spacing: 1) {
                    ForEach(PageCategory.allCases, id: \.self) { category in
                        let fraction = model.categorySummary.fraction(in: category)
                        if fraction > 0 {
                            Rectangle()
                                .fill(Self.categoryColor(category).opacity(0.8))
                                .frame(width: max(2, geometry.size.width * fraction))
                        }
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            .background(Capsule().fill(Color.secondary.opacity(0.12)))

            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 4) {
                ForEach(PageCategory.allCases, id: \.self) { category in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Self.categoryColor(category))
                            .frame(width: 6, height: 6)
                        Text(category.displayName)
                            .foregroundStyle(.secondary)
                        Text(DurationFormat.human(model.categorySummary.seconds(in: category)))
                            .monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .font(.caption2)
                }
            }
        }
    }

    /// `showsTitle` 为 false 时不画「按应用」小标题：分段控件已经写着「应用」，
    /// 再顶一行同样的字只是重复。
    private func appsSection(showsTitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsTitle {
                Text(L("summary.byApp"))
                    .font(.headline)
            }

            if model.summary.apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 26))
                        .foregroundStyle(.tertiary)
                    Text(model.isViewingToday ? L("summary.noRecordsToday") : L("summary.noRecordsDay"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
            } else {
                ForEach(model.summary.apps) { app in
                    appRow(app)
                }
            }
        }
    }

    // MARK: 网站排行（Phase 2）

    private func siteSection(showsTitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if showsTitle {
                    Text(L("summary.sitesRanking"))
                        .font(.headline)
                }
                Spacer()
                Text(L("summary.chromeShare"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if model.pageSummary.domains.isEmpty {
                Text(model.pageSummary.chromeSeconds > 0
                     ? L("summary.sitesEmpty")
                     : L("summary.sitesEmptyDay"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                categoryBreakdown

                ForEach(model.pageSummary.domains.prefix(10)) { site in
                    siteRow(site)
                }
            }

            if !model.pageSummary.topPages.isEmpty {
                Divider()
                    .padding(.vertical, 2)
                Text(L("summary.topPages"))
                    .font(.subheadline.weight(.medium))
                ForEach(model.pageSummary.topPages) { page in
                    pageRow(page)
                }
            }

            reconciliationText
        }
    }

    /// 页面时长按分类拆开：四个数加起来等于页面总时长（不含间隙与未归类）。
    /// 用两列网格而不是一行四个：左栏只有 320pt 宽，分段形态下再挤就换行了。
    private var categoryBreakdown: some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                            GridItem(.flexible(), alignment: .leading)],
                  alignment: .leading, spacing: 3) {
            ForEach(PageCategory.allCases, id: \.self) { category in
                HStack(spacing: 3) {
                    Circle()
                        .fill(Self.categoryColor(category))
                        .frame(width: 6, height: 6)
                    Text(category.displayName)
                        .foregroundStyle(.secondary)
                    Text(DurationFormat.human(model.pageSummary.seconds(in: category)))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
            }
        }
        .font(.caption2)
        .padding(.top, 1)
    }

    private static func categoryColor(_ category: PageCategory) -> Color {
        CategoryPalette.color(category)
    }

    /// 已归类的页面才挂标签；「未分类」不挂，避免整屏噪音。
    private func categoryTag(_ category: PageCategory) -> some View {
        Text(category.displayName)
            .font(.caption2.weight(.medium))
            .foregroundStyle(Self.categoryColor(category))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Self.categoryColor(category).opacity(0.15), in: Capsule())
    }

    @ViewBuilder
    private func pageCategoryMenu(for page: PageUsageRow) -> some View {
        ForEach(PageCategory.allCases, id: \.self) { category in
            Button {
                model.setCategory(category, forURLKey: page.urlKey)
            } label: {
                if page.category == category {
                    Label(category.displayName, systemImage: "checkmark")
                } else {
                    Text(category.displayName)
                }
            }
        }
        Divider()
        Button {
            URLActions.copy(page.url)
        } label: {
            Label(L("common.copyAddress"), systemImage: "doc.on.doc")
        }
        Button {
            URLActions.open(page.url)
        } label: {
            Label(L("common.openInBrowser"), systemImage: "arrow.up.right.square")
        }
        .disabled(!URLActions.canOpen(page.url))
        Divider()
        Text(page.urlKey)
    }

    /// 明细行右键菜单：Chrome 行改「该段占用最久的页面」，其它应用改应用本身。
    @ViewBuilder
    private func detailCategoryMenu(for row: UsageSegmentRow) -> some View {
        switch model.categoryTarget(for: row) {
        case .page(let urlKey, let label):
            ForEach(PageCategory.allCases, id: \.self) { category in
                Button {
                    model.setCategory(category, forURLKey: urlKey)
                } label: {
                    if model.category(forURLKey: urlKey) == category {
                        Label(category.displayName, systemImage: "checkmark")
                    } else {
                        Text(category.displayName)
                    }
                }
            }
            Divider()
            Text(L("detail.menu.page", label))
        case .app(let appKey, let label):
            ForEach(PageCategory.allCases, id: \.self) { category in
                Button {
                    model.setCategory(category, forAppKey: appKey)
                } label: {
                    if model.category(forAppKey: appKey) == category {
                        Label(category.displayName, systemImage: "checkmark")
                    } else {
                        Text(category.displayName)
                    }
                }
            }
            Divider()
            Text(L("detail.menu.appAll", label))
        case .unavailable(let reason):
            Text(reason)
        }
    }

    @ViewBuilder
    private func appCategoryMenu(_ app: AppUsageSummary) -> some View {
        switch model.categoryTarget(for: app) {
        case .app(let appKey, let label):
            ForEach(PageCategory.allCases, id: \.self) { category in
                Button {
                    model.setCategory(category, forAppKey: appKey)
                } label: {
                    if model.category(forAppKey: appKey) == category {
                        Label(category.displayName, systemImage: "checkmark")
                    } else {
                        Text(category.displayName)
                    }
                }
            }
            Divider()
            Text(L("detail.menu.appAll", label))
        case .unavailable(let reason):
            Text(reason)
        case .page:
            EmptyView()
        }
    }

    private func siteRow(_ site: SiteUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(site.domain)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if site.category.isClassified {
                    categoryTag(site.category)
                }
                Spacer(minLength: 8)
                Text(DurationFormat.human(site.seconds))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text(DurationFormat.percent(site.fraction))
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 34, alignment: .trailing)
            }
            .font(.callout)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Capsule()
                        .fill(Color.teal.opacity(0.7))
                        .frame(width: max(3, geometry.size.width * min(1, site.fraction)))
                }
            }
            .frame(height: 5)

            if let title = site.topTitle, !title.isEmpty {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .hoverHighlight()
    }

    private func pageRow(_ page: PageUsageRow) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(page.title ?? page.url)
                        .font(.caption)
                        .lineLimit(1)
                    if page.category.isClassified {
                        categoryTag(page.category)
                    }
                }
                Text(page.domain)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(DurationFormat.human(page.durationSeconds))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contextMenu { pageCategoryMenu(for: page) }
        .hoverHighlight()
    }

    /// Chrome 总时长 = 网站明细 + 已记录间隙 + 未归类（切换瞬间/噪声过滤）。
    @ViewBuilder
    private var reconciliationText: some View {
        let page = model.pageSummary
        VStack(alignment: .leading, spacing: 2) {
            Text(L("summary.reconcile",
                   DurationFormat.human(page.chromeSeconds),
                   DurationFormat.human(page.pageSeconds),
                   DurationFormat.human(page.gapSeconds),
                   DurationFormat.human(page.unclassifiedSeconds)))
            if !page.gaps.isEmpty {
                Text(L("summary.gapBreakdown") + page.gaps.map { "\($0.displayName) \(DurationFormat.human($0.seconds))" }.joined(separator: " · "))
            }
            Text(L("summary.unclassifiedNote"))
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .padding(.top, 2)
    }

    private func appRow(_ app: AppUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(AppModel.shortAppName(app.appName))
                    .lineLimit(1)
                    .truncationMode(.tail)
                let category = model.category(for: app)
                if category.isClassified {
                    categoryTag(category)
                }
                Spacer(minLength: 8)
                Text(DurationFormat.human(app.seconds))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text(DurationFormat.percent(app.fraction))
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 34, alignment: .trailing)
            }
            .font(.callout)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.12))
                    Capsule()
                        .fill(Color.accentColor.opacity(0.75))
                        .frame(width: max(3, geometry.size.width * app.fraction))
                }
            }
            .frame(height: 6)
        }
        .contextMenu { appCategoryMenu(app) }
        .hoverHighlight()
    }

    // MARK: - 右列：明细

    private var detailColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("detail.records"))
                    .font(.headline)
                Spacer()
                Text(model.selectedDayTitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            if model.summary.segments.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 30))
                        .foregroundStyle(.tertiary)
                    Text(L("detail.empty"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.summary.segments, selection: $selectedSegmentID) {
                    TableColumn(L("detail.col.app")) { row in
                        HStack(spacing: 6) {
                            Text(model.displayName(for: row))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .help(model.displayName(for: row))
                            let category = model.category(for: row)
                            if category.isClassified {
                                categoryTag(category)
                            }
                        }
                    }
                    .width(min: 180, ideal: 250)

                    TableColumn(L("detail.col.start")) { row in
                        Text(Self.timeString(row.startedAt))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 64, ideal: 76)

                    TableColumn(L("detail.col.end")) { row in
                        if row.isOpen {
                            Text(L("detail.ongoing"))
                                .foregroundStyle(.green)
                        } else if let ended = row.endedAt {
                            Text(Self.timeString(ended))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 64, ideal: 76)

                    TableColumn(L("detail.col.duration")) { row in
                        Text(DurationFormat.human(row.durationSeconds))
                            .monospacedDigit()
                    }
                    .width(min: 80, ideal: 90)
                }
                .tableStyle(.inset)
                .contextMenu(forSelectionType: Int64.self) { ids in
                    if let id = ids.first,
                       let row = model.summary.segments.first(where: { $0.id == id }) {
                        detailCategoryMenu(for: row)
                    }
                }
                .padding(.horizontal, 12)

                if let row = selectedSegment {
                    chromePagesPanel(for: row)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                } else {
                    Text(L("detail.chromeHint"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.bottom, 12)
    }

    private var selectedSegment: UsageSegmentRow? {
        guard let selectedSegmentID else { return nil }
        return model.summary.segments.first { $0.id == selectedSegmentID }
    }

    @ViewBuilder
    private func chromePagesPanel(for row: UsageSegmentRow) -> some View {
        if AppModel.isChromeRow(row) {
            let pages = model.pages(overlapping: row)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(L("detail.chromeTabs"), systemImage: "globe")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(L("detail.pageCount", pages.count))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if pages.isEmpty {
                    Text(emptyPageHint(for: row))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(pages) { page in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(page.title ?? page.url)
                                                .font(.caption)
                                                .lineLimit(1)
                                            if page.category.isClassified {
                                                categoryTag(page.category)
                                            }
                                        }
                                        HStack(spacing: 5) {
                                            Text(page.url)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                                .textSelection(.enabled)
                                                .help(page.url)
                                            CopyURLButton(url: page.url)
                                            OpenURLButton(url: page.url)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Text("\(Self.timeString(page.startedAt)) · \(DurationFormat.human(page.durationSeconds))")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .contextMenu { pageCategoryMenu(for: page) }
                                .hoverHighlight(horizontalOutset: 4, verticalOutset: 3, opacity: 0.06)
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.07)))
        }
    }

    /// 面板空着时到底为什么空。
    ///
    /// 最常见的一种不是故障：这段发生在扩展第一次上报之前（装扩展 / 刚装完还没唤醒），
    /// 库里根本没有对应的 URL 行，说「扩展未安装」会和「数据丢了」混为一谈。
    private func emptyPageHint(for row: UsageSegmentRow) -> String {
        let end = row.endedAt ?? Date()
        if let firstPage = model.pageSummary.pages.first, end <= firstPage.startedAt {
            return L("detail.emptyBeforeFirstPage", Self.hourMinute(firstPage.startedAt))
        }
        return L("detail.emptyNoTabData")
    }

    private static func hourMinute(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.dateLocale
        formatter.timeZone = .current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.dateLocale
        formatter.timeZone = .current
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm:ss" : "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
