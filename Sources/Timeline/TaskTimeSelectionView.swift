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
        }.frame(minWidth: 310)
    }
}

private struct TaskTimeRow: View {
    @Binding var date: Date
    let label: String
    let mode: TaskTimeMode
    @State private var calendarOpen = false

    var body: some View {
        HStack(spacing: 3) {
            Text(LocalizedStringKey(label)).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 2)
            DeadlineTextInput(due: $date, component: .day).frame(width: 100, height: 30)
            Button {
                NSApp.keyWindow?.makeFirstResponder(nil)
                calendarOpen = true
            } label: {
                Image(systemName: "calendar").frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain).raisedOnHover(radius: 6).foregroundStyle(Palette.accent)
            .accessibilityLabel(LocalizedStringKey(label))
            .popover(isPresented: $calendarOpen) {
                DeadlineMonthPicker(due: $date) { calendarOpen = false }
                    .padding(10).frame(width: 300).foregroundStyle(Palette.ink)
            }
            if mode == .interval {
                DeadlineTextInput(due: $date, component: .clock24, fieldLabel: label)
                    .frame(width: 54, height: 30).help("HH:mm")
                step(-5)
                step(5)
            } else if mode == .deadline {
                DeadlineTextInput(due: $date, component: .hour24).frame(width: 40, height: 30)
                Text(":").foregroundStyle(Palette.muted)
                DeadlineTextInput(due: $date, component: .minute).frame(width: 40, height: 30)
            }
        }
    }

    private func step(_ minutes: Int) -> some View {
        Button { shift(minutes) } label: {
            Image(systemName: minutes > 0 ? "plus" : "minus")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 30, height: 30)
                .background(Palette.muted.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).raisedOnHover(radius: 7)
        .accessibilityLabel(Text(LocalizedStringKey(label)) + Text(" ") + Text(minutes > 0 ? "推后 5 分钟" : "提前 5 分钟"))
        .help(minutes > 0 ? "推后 5 分钟" : "提前 5 分钟")
    }

    private func shift(_ minutes: Int) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        date = date.addingTimeInterval(Double(minutes * 60))
    }
}
