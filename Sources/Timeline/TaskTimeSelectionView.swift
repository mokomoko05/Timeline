import SwiftUI
import TimelineCore

struct TaskTimeSelectionView: View {
    @Binding var timing: TaskTimeDraft
    var hasDue: Binding<Bool>?

    private func value(_ endpoint: TaskTimeEndpoint) -> Binding<Date> {
        Binding(get: { timing.date(for: endpoint) }, set: { timing.edit(endpoint, to: $0) })
    }

    var body: some View {
        TaskScheduleFields(timing: $timing, hasDue: hasDue) {
            if timing.mode == .interval {
                TaskTimeRow(date: value(.start), label: TaskTimeEndpoint.start.title, mode: .interval)
            }
            TaskTimeRow(date: value(.end), label: timing.mode == .interval ? TaskTimeEndpoint.end.title : "截止日期",
                        mode: timing.mode)
        }.frame(minWidth: 280)
    }
}

private struct TaskTimeRow: View {
    @Binding var date: Date
    let label: String
    let mode: TaskTimeMode
    @State private var calendarOpen = false

    var body: some View {
        HStack(spacing: 4) {
            Text(LocalizedStringKey(label)).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 2)
            DeadlineTextInput(due: $date, component: .day).frame(width: 104, height: 24)
            Button {
                NSApp.keyWindow?.makeFirstResponder(nil)
                calendarOpen = true
            } label: {
                Image(systemName: "calendar").frame(width: 22, height: 24)
            }
            .buttonStyle(.plain).foregroundStyle(Palette.accent)
            .accessibilityLabel(LocalizedStringKey(label))
            .popover(isPresented: $calendarOpen) {
                DeadlineMonthPicker(due: $date) { calendarOpen = false }
                    .padding(10).frame(width: 300).foregroundStyle(Palette.ink)
            }
            if mode == .interval {
                DeadlineTextInput(due: $date, component: .clock24, fieldLabel: label)
                    .frame(width: 60, height: 24).help("HH:mm")
                Stepper(LocalizedStringKey(label), onIncrement: { shift(5) }, onDecrement: { shift(-5) })
                    .labelsHidden().controlSize(.small)
            } else if mode == .deadline {
                DeadlineTextInput(due: $date, component: .hour24).frame(width: 36, height: 24)
                Text(":").foregroundStyle(Palette.muted)
                DeadlineTextInput(due: $date, component: .minute).frame(width: 36, height: 24)
            }
        }
    }

    private func shift(_ minutes: Int) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        date = date.addingTimeInterval(Double(minutes * 60))
    }
}
