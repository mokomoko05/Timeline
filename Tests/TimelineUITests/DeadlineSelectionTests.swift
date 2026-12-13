import AppKit
import SwiftUI
import XCTest
import TimelineCore
@testable import Timeline

@MainActor
final class DeadlineSelectionTests: XCTestCase {
    private func date(_ hour: Int, _ minute: Int = 0, day: Int = 19) -> Date {
        JournalDates.calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    func testClockUsesTwelveHourTimeAndPreservesDateAndMinutes() {
        let midnight = DeadlineSelection.time(date(15, 37), hour: 12, pm: false)
        XCTAssertEqual(midnight, date(0, 37))
        XCTAssertEqual(DeadlineSelection.time(midnight, pm: true), date(12, 37))
        XCTAssertEqual(DeadlineSelection.time(date(23, 59), hour: 1), date(13, 59))
        XCTAssertEqual(DeadlineSelection.time(date(23, 59), minute: 0), date(23))
        XCTAssertEqual(DeadlineSelection.day(date(0, day: 31), keepingTime: date(15, 37)), date(15, 37, day: 31))
    }

    func testDialHitTestingCoversAllHoursAndExactMinutes() {
        for minute in 0..<60 {
            let angle = Double(minute) / 60 * 2 * Double.pi
            let point = CGPoint(x: 83 + sin(angle) * 64, y: 83 - cos(angle) * 64)
            XCTAssertEqual(DeadlineSelection.dialValue(at: point, size: 166, minutes: true), minute)
            if minute.isMultiple(of: 5) {
                XCTAssertEqual(DeadlineSelection.dialValue(at: point, size: 166, minutes: false), minute == 0 ? 12 : minute / 5)
            }
        }
    }

    func testHandsCanBeSelectedIndividuallyAndManualEditsKeepCurrentPeriod() {
        let value = date(15, 37)
        XCTAssertEqual(DeadlineSelection.hand(at: DeadlineSelection.endpoint(date: value, minutes: false), date: value), false)
        XCTAssertEqual(DeadlineSelection.hand(at: DeadlineSelection.endpoint(date: value, minutes: true), date: value), true)
        var current = value
        let binding = Binding(get: { current }, set: { current = $0 })
        let hours = DeadlineTextInput(due: binding, component: .hour)
        hours.apply("11")
        XCTAssertEqual(current, date(23, 37))
        current = DeadlineSelection.time(current, pm: false)
        hours.apply("11")
        XCTAssertEqual(current, date(11, 37), "An editing callback cannot restore the old PM value")
        DeadlineTextInput(due: binding, component: .day).apply("2026-10-31")
        XCTAssertEqual(current, date(11, 37, day: 31))
        DeadlineTextInput(due: binding, component: .minute).apply("99")
        XCTAssertEqual(current, date(11, 37, day: 31))
        let field = NSTextField()
        field.stringValue = "2026-10-19"
        let coordinator = DeadlineTextInput(due: binding, component: .day).makeCoordinator()
        coordinator.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        XCTAssertEqual(current, date(11, 37, day: 31), "Stale text must not undo a calendar click on blur")
        XCTAssertEqual(field.stringValue, "2026-10-31")
    }

    func testCalendarAndOptionalClockStayCompactAndKeepManualDateFields() throws {
        for timed in [false, true] {
            let view = DeadlineSelectionView(due: .constant(date(15, 37)), timed: .constant(timed))
                .environment(\.locale, Locale(identifier: "en_US"))
                .padding(14)
                .background(Palette.card)
            let host = NSHostingView(rootView: view)
            let window = QuietWindow(contentRect: NSRect(x: 0, y: 0, width: timed ? 438 : 252, height: 320), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.fittingSize.width, 308, accuracy: 1)
            XCTAssertLessThan(host.fittingSize.height, 460)
            func pickers(_ view: NSView) -> [NSDatePicker] {
                (view as? NSDatePicker).map { [$0] } ?? view.subviews.flatMap(pickers)
            }
            XCTAssertTrue(pickers(host).isEmpty, "No native date picker can open a duplicate calendar")
            func inputs(_ view: NSView) -> [NSTextField] {
                let fields = (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []
                return fields + view.subviews.flatMap(inputs)
            }
            XCTAssertEqual(inputs(host).count, timed ? 3 : 1)
            if let destination = ProcessInfo.processInfo.environment["TIMELINE_DEADLINE_SNAPSHOT"], let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destination + (timed ? "-clock" : "-date") + ".png"))
            }
            window.contentView = nil
            window.close()
        }
    }

    func testTwentyFourHourInputPreservesDayAndRejectsInvalidValues() {
        var current = date(15, 37)
        let binding = Binding(get: { current }, set: { current = $0 })
        let hours = DeadlineTextInput(due: binding, component: .hour24)
        hours.apply("00")
        XCTAssertEqual(current, date(0, 37))
        XCTAssertEqual(hours.display, "00")
        hours.apply("23")
        XCTAssertEqual(current, date(23, 37))
        hours.apply("24")
        hours.apply("-1")
        hours.apply("invalid")
        XCTAssertEqual(current, date(23, 37))
        DeadlineTextInput(due: binding, component: .minute).apply("59")
        XCTAssertEqual(current, date(23, 59))
        DeadlineTextInput(due: binding, component: .day).apply("2026-10-31")
        XCTAssertEqual(current, date(23, 59, day: 31))
        XCTAssertEqual(DeadlineSelection.initialDate(date(0), hasTime: false), date(9))
        XCTAssertEqual(DeadlineSelection.initialDate(date(0), hasTime: true), date(0))
    }

    func testDeadlineLabelsDistinguishAllDayUndatedAndMidnight() {
        var task = Todo(title: "Task")
        XCTAssertEqual(TaskDeadlineButton.label(for: task), AppLocalized("设置日期"))
        task.dueDate = date(0)
        XCTAssertEqual(TaskDeadlineButton.label(for: task, compact: true), AppLocalized("全天"))
        task.dueHasTime = true
        XCTAssertEqual(TaskDeadlineButton.label(for: task, compact: true), "00:00")
        task.dueDate = date(23, 59)
        XCTAssertEqual(TaskDeadlineButton.label(for: task, compact: true), "23:59")
        XCTAssertTrue(TaskDeadlineButton.label(for: task).contains("23:59"))
    }

    func testTimeToggleKeepsPanelDimensionsStable() {
        func size(timed: Bool) -> NSSize {
            NSHostingView(rootView: DeadlineSelectionView(due: .constant(date(15, 37)), timed: .constant(timed))).fittingSize
        }
        XCTAssertEqual(size(timed: false).width, size(timed: true).width, accuracy: 1)
        XCTAssertEqual(size(timed: false).height, size(timed: true).height, accuracy: 1)
    }

    func testDisclosureRowRespondsAcrossItsWidth() async throws {
        for identifier in ["task-tags-toggle", "task-alias-toggle"] {
            var expanded = false
            let row = TaskDisclosureRow(title: "标签", symbol: "tag", value: "", identifier: identifier,
                                        expanded: Binding(get: { expanded }, set: { expanded = $0 }))
            let host = NSHostingView(rootView: row.frame(width: 332))
            let window = QuietWindow(contentRect: NSRect(x: 0, y: 0, width: 332, height: 32),
                                     styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFront(nil)
            defer { window.contentView = nil; window.close() }
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThanOrEqual(host.bounds.height, 32)
            for point in [CGPoint(x: 10, y: 8), CGPoint(x: 166, y: 16), CGPoint(x: 321, y: 24)] {
                let before = expanded
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: host.convert(point, to: nil),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                    window.sendEvent(event)
                }
                try await Task.sleep(for: .milliseconds(50))
                XCTAssertNotEqual(before, expanded, "\(identifier) did not toggle at \(point)")
            }
        }
    }

    func testDirectClockInputAcceptsCompactTimesAndRejectsInvalidTimes() {
        var value = date(9)
        let input = DeadlineTextInput(due: Binding(get: { value }, set: { value = $0 }), component: .clock24)
        for (text, hour, minute) in [("930", 9, 30), ("1430", 14, 30), ("01:05", 1, 5), ("0：00", 0, 0)] {
            input.apply(text)
            XCTAssertEqual(value, date(hour, minute))
        }
        for invalid in ["2400", "08:60", "11111", "9:3", ""] {
            input.apply(invalid)
            XCTAssertEqual(value, date(0))
        }
    }

    func testIntervalRowsExposeBothClocksAndCommitTheLastInputOnBlur() {
        var task = Todo(title: "Meeting")
        task.dueDate = date(11)
        task.dueHasTime = true
        task.startDate = date(10)
        var timing = TaskTimeDraft(task: task)
        let binding = Binding(get: { timing }, set: { timing = $0 })
        let host = NSHostingView(rootView: TaskTimeSelectionView(timing: binding).frame(width: 332))
        let window = QuietWindow(contentRect: NSRect(x: 0, y: 0, width: 332, height: 240),
                                 styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        func fields(_ view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField, field.isEditable { return [field] }
            return view.subviews.flatMap(fields)
        }
        let inputs = fields(host)
        XCTAssertEqual(inputs.filter { $0.stringValue == "2026-10-19" }.count, 2)
        XCTAssertEqual(Set(inputs.map(\.stringValue)), Set(["2026-10-19", "10:00", "11:00"]))
        XCTAssertLessThanOrEqual(host.fittingSize.height, 240)
        for input in inputs {
            let frame = input.convert(input.bounds, to: host)
            XCTAssertGreaterThanOrEqual(frame.minX, 0)
            XCTAssertLessThanOrEqual(frame.maxX, 332)
        }
        let end = DeadlineTextInput(due: Binding(get: { timing.end }, set: { timing.edit(.end, to: $0) }), component: .clock24)
        let field = NSTextField()
        field.stringValue = "1130"
        end.makeCoordinator().controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        XCTAssertEqual(timing.start, date(10))
        XCTAssertEqual(timing.end, date(11, 30))
    }

    func testFullTaskSettingsKeepDateAndTimeInputsInsideThePanel() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JournalStore(directory: directory)
        let task = try XCTUnwrap(store.addParsedTodo("Meeting", on: date(15, 37)))
        store.updateTodo(task.id, scheduledDate: task.date, dueDate: date(15, 37), dueHasTime: true,
                         reminderMinutes: nil, repeatRule: .none)
        let current = try XCTUnwrap(store.locate(task.id))
        let host = NSHostingView(rootView: LocalizedRoot {
            TaskDetailsView(store: store, task: current.task, date: current.date)
                .environmentObject(ReminderScheduler(store: store))
        })
        let window = QuietWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 740),
                                 styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(host.fittingSize.width, 360)
        XCTAssertLessThan(host.fittingSize.height, 450)
        func fields(_ view: NSView) -> [NSTextField] {
            (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? view.subviews.flatMap(fields)
        }
        let timeFields = fields(host).filter { ["15", "37", "2026-10-19"].contains($0.stringValue) }
        XCTAssertEqual(timeFields.count, 3)
        for field in timeFields {
            let frame = field.convert(field.bounds, to: host)
            XCTAssertGreaterThanOrEqual(frame.minX, 0)
            XCTAssertLessThanOrEqual(frame.maxX, host.bounds.width)
        }
        if let destination = ProcessInfo.processInfo.environment["TIMELINE_DEADLINE_SNAPSHOT"],
           let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destination + "-settings.png"))
        }
    }
}
