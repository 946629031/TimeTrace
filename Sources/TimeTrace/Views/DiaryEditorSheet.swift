import SwiftUI
import TimeTraceCore

/// 改一条已有自记的时间与内容。
///
/// 单独开一个 sheet，而不是把这条载回左边的录入表单：
/// 表单是「新记一段」的流程，混进编辑态以后「添加」按钮的含义会变得说不清。
struct DiaryEditorSheet: View {
    @ObservedObject var model: AppModel
    let entry: DiaryEntryRecord

    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date
    @State private var label: String
    @State private var errorText: String?

    init(model: AppModel, entry: DiaryEntryRecord) {
        self.model = model
        self.entry = entry
        _start = State(initialValue: entry.startAt)
        _end = State(initialValue: entry.endAt)
        _label = State(initialValue: entry.label)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("修改自记")
                    .font(.system(size: 15, weight: .semibold))
                Text("原先 \(DiaryTimeFormat.hhmm(entry.startAt)) – \(DiaryTimeFormat.hhmm(entry.endAt)) · \(DurationFormat.human(entry.durationSeconds))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                field("开始时间") {
                    DatePicker("", selection: $start, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .frame(width: 110)
                }
                field("结束时间") {
                    DatePicker("", selection: $end, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .frame(width: 110)
                }
                field("事件内容") {
                    TextField("学习 / 休息 / 看抖音", text: $label)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity)
                        .onSubmit { save() }
                }
            }

            HStack(spacing: 6) {
                Text(durationText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !isEndAfterStart {
                    Text("结束时间要晚于开始时间")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!isEndAfterStart)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func field<Content: View>(_ title: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            content()
        }
    }

    private var isEndAfterStart: Bool { end > start }

    private var durationText: String {
        guard isEndAfterStart else { return "—" }
        return "合计 \(DurationFormat.human(Int(end.timeIntervalSince(start))))"
    }

    private func save() {
        if let message = model.updateDiaryEntry(id: entry.id, start: start, end: end, label: label) {
            errorText = message
            return
        }
        dismiss()
    }
}
