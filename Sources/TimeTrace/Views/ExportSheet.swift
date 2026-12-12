import SwiftUI
import AppKit
import UniformTypeIdentifiers
import TimeTraceCore

/// 导出某一天的数据。
///
/// 产出一个自描述的 JSON：里面既有原始记录，也有「这份数据是什么 + 要求返回什么格式」
/// 的提示词。用户可以整份丢给 agent，也可以只复制提示词贴在对话里（文件另附）。
struct ExportSheet: View {
    @ObservedObject var model: AppModel

    @Environment(\.dismiss) private var dismiss
    @State private var payload: AnalysisExportPayload?
    @State private var loadError: String?
    @State private var saveError: String?
    @State private var savedURL: URL?
    @State private var copied = false

    private var dayTitle: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy 年 M 月 d 日"
        return formatter.string(from: model.selectedDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                if let payload {
                    stats(payload)
                    promptSection(payload)
                } else if let loadError {
                    Label(loadError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            Divider()
            footer
        }
        .frame(width: 640, height: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: load)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("导出 \(dayTitle) 的数据")
                .font(.system(size: 15, weight: .semibold))
            Text("文件里已经写好「这些是什么数据、要返回什么格式」，整份发给 AI 就行。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private func stats(_ payload: AnalysisExportPayload) -> some View {
        let totals = payload.totals
        let isEmpty = totals.appSegments == 0 && totals.diaryEntries == 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                statItem("记录时长", DurationFormat.human(totals.recordedSeconds))
                statItem("应用片段", "\(totals.appSegments)")
                statItem("标签页", "\(totals.pageSegments)")
                statItem("间隙", "\(totals.gaps)")
                statItem("自记", "\(totals.diaryEntries)")
                Spacer(minLength: 0)
            }
            if totals.omittedPages > 0 {
                Text("页面太多，已省略 \(totals.omittedPages) 条较短的标签页（保留占时最久的 \(totals.pageSegments) 条）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if isEmpty {
                Text("这一天还没有记录，导出的文件只有提示词。")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func statItem(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.medium))
                .monospacedDigit()
        }
    }

    private func promptSection(_ payload: AnalysisExportPayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("提示词")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("已写进 JSON 的 prompt 字段")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    copyPrompt(payload)
                } label: {
                    Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }

            ScrollView {
                Text(payload.prompt)
                    .font(.system(size: 11))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(height: 300)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22)))
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let saveError {
                Text(saveError)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let savedURL {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("已保存到 \(savedURL.path)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("在访达中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([savedURL])
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            } else {
                Text("存成本地 .json，不联网、不上传。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button {
                    save()
                } label: {
                    Label(savedURL == nil ? "保存 JSON…" : "再存一份…", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .disabled(payload == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func load() {
        do {
            payload = try model.makeExportPayload()
            loadError = nil
        } catch {
            payload = nil
            loadError = "读取数据库失败：\(error)"
        }
    }

    private func copyPrompt(_ payload: AnalysisExportPayload) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(payload.prompt, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            copied = false
        }
    }

    private func save() {
        let payload: AnalysisExportPayload
        do {
            payload = try model.makeExportPayload()
        } catch {
            saveError = "这一天的数据读不出来：\(error)"
            return
        }
        let panel = NSSavePanel()
        panel.title = "保存这一天的时间记录"
        panel.message = "这个文件可以直接发给 AI 分析。"
        panel.nameFieldStringValue = payload.suggestedFileName
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try payload.jsonData().write(to: url, options: .atomic)
            savedURL = url
            saveError = nil
        } catch {
            saveError = "写文件失败：\(error.localizedDescription)"
        }
    }
}
