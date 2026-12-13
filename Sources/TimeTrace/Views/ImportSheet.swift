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
    @State private var source = L("import.source.paste")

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
            Text(L("import.title"))
                .font(.system(size: 15, weight: .semibold))
            Text(L("import.subtitle"))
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
                    Label(L("import.chooseFile"), systemImage: "doc.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                Button(L("import.fillSample")) {
                    text = sampleJSON
                    source = L("import.source.sample")
                    errorText = nil
                }
                .buttonStyle(.link)
                .font(.caption)
                Button(L("import.clear")) {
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
                    Text(L("import.placeholder"))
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

            Text(L("import.requirements"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 预览

    private func previewSection(_ preview: AnalysisImportPreview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L("import.previewTitle", dayText(preview.day)))
                    .font(.callout.weight(.medium))
                Text(L("import.previewCount", preview.intervals.count, DurationFormat.human(preview.totalSeconds)))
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
                    Text(L("import.done", dayText(result.day)))
                        .font(.callout.weight(.medium))
                    Text(L("import.doneCount", result.count, DurationFormat.human(result.totalSeconds), result.runNumber))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(L("import.doneNote"))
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
                Text(L("import.footerNote"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            switch phase {
            case .input:
                Button(L("common.close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L("import.check")) { check() }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            case .preview:
                Button(L("import.back")) { phase = .input }
                Button(L("import.confirm")) { confirm() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case .done:
                Button(L("common.close")) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button(L("import.again")) {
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
            errorText = L("import.error.parse", error.localizedDescription)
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
    /// 样例里的内容文字随界面语言走（它只是示例数据, 不参与任何契约）。
    private var sampleJSON: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: model.selectedDate)
        return """
        {"day":"\(day)","summary":"\(L("sample.summary"))","intervals":[
          {"start":"09:00","end":"11:30","label":"\(L("sample.label1"))","category":"work","confidence":0.85,"note":"\(L("sample.note1"))"},
          {"start":"11:30","end":"12:00","label":"\(L("sample.label2"))","category":"entertainment","confidence":0.7},
          {"start":"12:00","end":"13:30","label":"\(L("sample.label3"))","category":"unknown","confidence":0.6}
        ],"highlights":["\(L("sample.highlight"))"]}
        """
    }

    private func chooseFile() {        let panel = NSOpenPanel()
        panel.title = L("import.panel.title")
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
            errorText = L("import.error.fileRead", error.localizedDescription)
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
        output.locale = L10n.dateLocale
        output.dateFormat = L("date.format.long")
        return output.string(from: date)
    }
}
