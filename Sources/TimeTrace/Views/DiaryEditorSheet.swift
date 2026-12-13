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
                Text(L("diaryEditor.title"))
                    .font(.system(size: 15, weight: .semibold))
                Text(L("diaryEditor.original",
                       DiaryTimeFormat.hhmm(entry.startAt),
                       DiaryTimeFormat.hhmm(entry.endAt),
                       DurationFormat.human(entry.durationSeconds)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                field(L("diary.startTime")) {
                    DatePicker("", selection: $start, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .frame(width: 110)
                }
                field(L("diary.endTime")) {
                    DatePicker("", selection: $end, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .frame(width: 110)
                }
                field(L("diary.content")) {
                    TextField(L("diary.contentPlaceholder"), text: $label)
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
                if !isValidRange {
                    Text(L("error.diary.endBeforeStart"))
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
                Button(L("common.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L("common.save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValidRange)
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

    private var isValidRange: Bool { end >= start }

    private var durationText: String {
        guard isValidRange else { return "—" }
        return L("diary.total", DurationFormat.human(Int(end.timeIntervalSince(start))))
    }

    private func save() {
        if let message = model.updateDiaryEntry(id: entry.id, start: start, end: end, label: label) {
            errorText = message
            return
        }
        dismiss()
    }
}
