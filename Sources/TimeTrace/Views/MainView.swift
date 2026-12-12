import SwiftUI
import TimeTraceCore

struct MainView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            toolbar
            Divider()
            HStack(spacing: 0) {
                summaryColumn
                    .frame(width: 330)
                Divider()
                detailColumn
            }
        }
        .frame(minWidth: 800, minHeight: 580)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - 顶部

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "hourglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.tint)
            Text("时迹")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            statusBadge

            if model.status == .running, let app = model.currentAppName {
                Text("正在记录 \(app)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if model.status == .idle {
                Text("闲置超过阈值，暂停计入")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.togglePause()
            } label: {
                Label(model.isPaused ? "恢复记录" : "暂停记录",
                      systemImage: model.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(model.isPaused ? .accentColor : .orange)
            .help(model.isPaused ? "恢复记录前台应用使用时长" : "暂停记录，所有计时立即停止")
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
            .help("前一天")

            DatePicker("", selection: $model.selectedDate, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .frame(width: 130)

            Button { model.goNextDay() } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .disabled(model.isViewingToday)
            .help("后一天")

            if !model.isViewingToday {
                Button("回到今天") { model.goToToday() }
                    .buttonStyle(.link)
            }

            Spacer()

            if let error = model.loadError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                Text("仅统计前台应用 · 闲置不计入 · 数据只保存在本机")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
    }

    // MARK: - 左列：汇总

    private var summaryColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.isViewingToday ? "今日有效时长" : "当日有效时长")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(DurationFormat.human(model.summary.totalSeconds))
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("\(model.summary.apps.count) 个应用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if model.isViewingToday, model.status == .running, model.liveSeconds > 0, let app = model.currentAppName {
                HStack(spacing: 6) {
                    Image(systemName: "record.circle")
                        .foregroundStyle(.red)
                    Text("\(app) \(DurationFormat.compact(model.liveSeconds))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Text("按应用")
                .font(.headline)

            if model.summary.apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 26))
                        .foregroundStyle(.tertiary)
                    Text(model.isViewingToday ? "今天还没有记录" : "这一天没有记录")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(model.summary.apps) { app in
                            appRow(app)
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func appRow(_ app: AppUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(app.appName)
                    .lineLimit(1)
                    .truncationMode(.tail)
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
    }

    // MARK: - 右列：明细

    private var detailColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("明细记录")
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
                    Text("暂无记录")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.summary.segments) {
                    TableColumn("应用") { row in
                        Text(row.appName).lineLimit(1)
                    }
                    .width(min: 140, ideal: 220)

                    TableColumn("开始") { row in
                        Text(Self.timeString(row.startedAt))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 64, ideal: 80)

                    TableColumn("结束") { row in
                        if row.isOpen {
                            Text("进行中")
                                .foregroundStyle(.green)
                        } else if let ended = row.endedAt {
                            Text(Self.timeString(ended))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 64, ideal: 80)

                    TableColumn("时长") { row in
                        Text(DurationFormat.human(row.durationSeconds))
                            .monospacedDigit()
                    }
                    .width(min: 80, ideal: 100)
                }
                .tableStyle(.inset)
                .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.bottom, 12)
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .current
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm:ss" : "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
