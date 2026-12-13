import SwiftUI
import TimelineCore

struct TaskTimeFields: View {
    @Binding var timing: TaskTimeDraft
    var hasDue: Binding<Bool>?

    private func value(_ endpoint: TaskTimeEndpoint) -> Binding<Date> {
        Binding(get: { timing.date(for: endpoint) }, set: { timing.edit(endpoint, to: $0) })
    }

    private func row(_ endpoint: TaskTimeEndpoint) -> some View {
        let label = timing.mode == .interval ? endpoint.title : (timing.hasTime ? "截止时刻" : "日期")
        return DatePicker(L(label), selection: value(endpoint),
                          displayedComponents: timing.hasTime ? [.date, .hourAndMinute] : [.date])
            .datePickerStyle(.compact)
            .frame(minHeight: TaskEditorMetrics.control)
            .font(.subheadline)
            .accessibilityIdentifier("task-time-endpoint-" + endpoint.rawValue)
    }

    var body: some View {
        TaskScheduleFields(timing: $timing, hasDue: hasDue) {
            if timing.mode == .interval { row(.start) }
            row(.end)
        }
        .environment(\.timeZone, JournalDates.calendar.timeZone)
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.action)) { note in
            guard timing.mode == .interval else { return }
            switch note.object as? String {
            case "taskIntervalStart":
                let duration = timing.end.timeIntervalSince(timing.start)
                value(.start).wrappedValue = timing.start.addingTimeInterval(900)
                print("[perf] DIRECT_START \(timing.end.timeIntervalSince(timing.start) == duration ? "PASS" : "FAIL")")
            case "taskIntervalEnd":
                let start = timing.start
                value(.end).wrappedValue = start.addingTimeInterval(5400)
                print("[perf] DIRECT_END \(timing.start == start && timing.end.timeIntervalSince(start) == 5400 ? "PASS" : "FAIL")")
            case "taskNextDay":
                value(.end).wrappedValue = timing.start.addingTimeInterval(-900)
                if let end = timing.nextDayEnd { timing.end = end }
                print("[perf] NEXT_DAY \(timing.isValid ? "PASS" : "FAIL")")
            default: break
            }
        }
    }
}
