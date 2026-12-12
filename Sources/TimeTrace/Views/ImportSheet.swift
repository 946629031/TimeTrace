import SwiftUI
import AppKit
import UniformTypeIdentifiers
import TimeTraceCore

/// 导入 agent 分析好的 JSON。
///
/// 分两步：先解析校验并给出预览（不写库），用户确认后才落库。
/// 校验放在 core `AnalysisImportParser`，这一层只负责展示与确认。
/// 目前导入的结果不参与任何界面统计，先把数据存对，展示以后再做（ADR-032）。
struct ImportSheet: View {
    @ObservedObject var model: AppModel

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var phase: Phase = .input
    @State private var errorText: String?
    @State private var source = "粘贴"

    private enum Phase: Equatable {
        case input
        case preview(AnalysisImportPreview)
        case done(ImportResult)
    }

    private struct ImportResult: Equatable {
        let day: String
        let count: Int
        let runNumber: Int
        let totalSeconds: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            Group {
                switch phase {
                case .input:
                    inputSection
                case .preview(let preview):
                    previewSection(preview)
                case .done(let result):
                    doneSection(result)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            Divider()
            footer
        }
        .frame(width: 660, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("导入 AI 分析结果")
                .font(.system(size: 15, weight: .semibold))
            Text("把 agent 按提示词返回的 JSON 粘进来，或选择文件。只写库，暂时不在界面上显示。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    // MARK: - 输入

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("JSON")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    chooseFile()
                } label: {
                    Label("选择文件…", systemImage: "doc.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                Button("填入示例") {
                    text = sampleJSON
                    source = "示例"
                    errorText = nil
                }
                .buttonStyle(.link)
                .font(.caption)
                Button("清空") {
                    text = ""
                    errorText = nil
                }
                .buttonStyle(.link)
                .font(.caption)
                .disabled(text.isEmpty)
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.system(size: 11, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 380)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22)))
                    .onChange(of: text) { _, _ in
                        if case .preview = phase { phase = .input }
                        errorText = nil
                    }
                if text.isEmpty {
                    Text("粘贴 agent 返回的 JSON：可以带 json 代码块围栏，也可以直接是纯 JSON。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("要求：day 为 yyyy-MM-dd；intervals 按时间升序、不重叠；start / end 用 HH:mm 或 HH:mm:ss。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 预览

    private func previewSection(_ preview: AnalysisImportPreview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("准备导入 \(dayText(preview.day))")
                    .font(.callout.weight(.medium))
                Text("\(preview.intervals.count) 段 · 合计 \(DurationFormat.human(preview.totalSeconds))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            HStack(spacing: 14) {
                ForEach(PageCategory.allCases, id: \.self) { category in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(CategoryPalette.color(category))
                            .frame(width: 6, height: 6)
                        Text(category.displayName)
                            .foregroundStyle(.secondary)
                        Text(DurationFormat.human(preview.seconds(in: category)))
                            .monospacedDigit()
                    }
                    .font(.caption2)
                }
                Spacer(minLength: 0)
            }

            if !preview.summary.isEmpty {
                Text(preview.summary)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
            }

            if !preview.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(preview.warnings, id: \.self) { warning in
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(preview.intervals.indices, id: \.self) { index in
                        let interval = preview.intervals[index]
                        HStack(spacing: 8) {
                            Text("\(hhmm(interval.startAt))–\(hhmm(interval.endAt))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 100, alignment: .leading)
                            Circle()
                                .fill(CategoryPalette.color(interval.category))
                                .frame(width: 6, height: 6)
                            Text(interval.label)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                            Text(DurationFormat.human(interval.durationSeconds))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 4)
                        if index < preview.intervals.count - 1 {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
            .frame(height: 340)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.16)))
        }
    }

    // MARK: - 完成

    private func doneSection(_ result: ImportResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("已写入 \(dayText(result.day))")
                        .font(.callout.weight(.medium))
                    Text("\(result.count) 段 · \(DurationFormat.human(result.totalSeconds)) · 第 \(result.runNumber) 次导入")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text("结果存在数据库里，暂时不在看板或明细里显示；同一段数据重复导入会多一个批次，旧批次不删。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.08)))
    }

    // MARK: - 底部

    private var footer: some View {
        HStack(spacing: 8) {
            if case .input = phase {
                Text("写入前会先校验时间是否重叠、是否超出当天。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            switch phase {
            case .input:
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("检查") { check() }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            case .preview:
                Button("返回修改") { phase = .input }
                Button("确认导入") { confirm() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case .done:
                Button("关闭") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button("再导入一份") {
                    text = ""
                    phase = .input
                    errorText = nil
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - 动作

    private func check() {
        do {
            let preview = try AnalysisImportParser.parse(text: text)
            errorText = nil
            phase = .preview(preview)
        } catch let error as AnalysisImportError {
            errorText = error.description
            phase = .input
        } catch {
            errorText = "解析失败：\(error.localizedDescription)"
            phase = .input
        }
    }

    private func confirm() {
        guard case .preview(let preview) = phase else { return }
        if let message = model.importAnalysis(preview, source: source, rawText: text) {
            errorText = message
            return
        }
        let result = ImportResult(day: preview.day,
                                  count: preview.intervals.count,
                                  runNumber: model.analysisRunCount(day: preview.day),
                                  totalSeconds: preview.totalSeconds)
        phase = .done(result)
        errorText = nil
    }

    /// 给第一次用的人看的格式样例。日期跟着当前选中的日子走，导入后能直接和自记/明细对照。
    private var sampleJSON: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: model.selectedDate)
        return """
        {"day":"\(day)","summary":"示例：写代码 → 看视频 → 午休","intervals":[
          {"start":"09:00","end":"11:30","label":"写时迹的导出功能","category":"work","confidence":0.85,"note":"依据 Cursor 与 Chrome 记录"},
          {"start":"11:30","end":"12:00","label":"看 B 站视频","category":"entertainment","confidence":0.7},
          {"start":"12:00","end":"13:30","label":"午休","category":"unknown","confidence":0.6}
        ],"highlights":["上午最专注"]}
        """
    }

    private func chooseFile() {        let panel = NSOpenPanel()
        panel.title = "选择分析结果 JSON"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            text = content
            source = url.lastPathComponent
            errorText = nil
        } catch {
            errorText = "读文件失败：\(error.localizedDescription)"
        }
    }

    private func hhmm(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func dayText(_ day: String) -> String {
        let input = DateFormatter()
        input.locale = Locale(identifier: "en_US_POSIX")
        input.dateFormat = "yyyy-MM-dd"
        guard let date = input.date(from: day) else { return day }
        let output = DateFormatter()
        output.locale = Locale(identifier: "zh_CN")
        output.dateFormat = "yyyy 年 M 月 d 日"
        return output.string(from: date)
    }
}
