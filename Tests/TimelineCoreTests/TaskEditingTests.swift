import XCTest
@testable import TimelineCore

@MainActor
final class TaskEditingTests: XCTestCase {
    private func store() -> JournalStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return JournalStore(directory: url)
    }

    func testDraftCommitsOnceAndPreservesConcurrentChanges() throws {
        let store = store()
        let item = try XCTUnwrap(store.addParsedTodo("Read #books", on: Date()))
        var draft = TaskEditDraft(item.task)
        draft.title = "Review #swift"
        draft.tags.append("Work")
        draft.priority = .urgent
        draft.recurrence = .weekly
        draft.hasDue = true
        draft.timing.mode = .interval
        draft.reminder = 30
        XCTAssertEqual(store.locate(item.id)?.task, item.task)
        XCTAssertTrue(draft.commit(to: store))
        let updated = try XCTUnwrap(store.locate(item.id)?.task)
        XCTAssertEqual(updated.title, "Review")
        XCTAssertEqual(updated.tags, ["books", "Work", "swift"])
        XCTAssertEqual(updated.reminderMinutes, 30)
        XCTAssertEqual(updated.repeatRule, .weekly)
        XCTAssertEqual(updated.priority, .urgent)
        XCTAssertEqual(updated.timeRange?.duration, 3600)
        store.undo()
        XCTAssertEqual(store.locate(item.id)?.task, item.task)
        var rename = TaskEditDraft(item.task)
        rename.title = "New title"
        store.setPriority(.low, for: item.id)
        XCTAssertTrue(rename.commit(to: store))
        XCTAssertEqual(store.locate(item.id)?.task.priority, .low)
        rename.title = "  "
        XCTAssertFalse(rename.commit(to: store))
        XCTAssertEqual(store.locate(item.id)?.task.title, "New title")
    }

    func testDirectStartPreservesDurationAndOvernightEndNeedsConfirmation() throws {
        let cal = JournalDates.calendar
        let day = cal.startOfDay(for: Date())
        var draft = TaskTimeDraft(task: Todo(title: "Night"))
        draft.mode = .interval
        let late = try XCTUnwrap(cal.date(bySettingHour: 23, minute: 30, second: 0, of: day))
        draft.edit(.start, to: late)
        XCTAssertEqual(draft.end.timeIntervalSince(late), 3600)
        draft.edit(.end, to: day)
        XCTAssertEqual(draft.start, late)
        XCTAssertFalse(draft.isValid)
        let next = try XCTUnwrap(draft.nextDayEnd)
        XCTAssertEqual(next, cal.date(byAdding: .day, value: 1, to: day))
        draft.edit(.end, to: next)
        XCTAssertTrue(draft.isValid)
        XCTAssertNil(draft.nextDayEnd)
    }

    func testShortcutsAndMovingCrossMidnight() throws {
        let cal = JournalDates.calendar
        let today = cal.startOfDay(for: Date())
        for index in 0..<7 {
            let day = try XCTUnwrap(cal.date(byAdding: .day, value: index, to: today))
            let choices = TaskTimeDraft.shortcuts(now: day).map(\.day)
            XCTAssertEqual(choices, Array(Set(choices)).sorted())
            XCTAssertEqual(choices.first, day)
            XCTAssertEqual(choices[1], cal.date(byAdding: .day, value: 1, to: day))
            XCTAssertEqual(cal.component(.weekday, from: try XCTUnwrap(choices.last)), 2)
        }
        var draft = TaskTimeDraft(task: Todo(title: "Night"))
        draft.mode = .interval
        draft.moveStart(to: try XCTUnwrap(cal.date(bySettingHour: 23, minute: 30, second: 0, of: today)))
        draft.setDuration(120)
        let tomorrow = TaskTimeDraft.shortcuts(now: today)[1].day
        draft.move(to: tomorrow)
        XCTAssertTrue(cal.isDate(draft.start, inSameDayAs: tomorrow))
        XCTAssertEqual(cal.component(.hour, from: draft.start), 23)
        XCTAssertEqual(draft.end.timeIntervalSince(draft.start), 7200)
        XCTAssertFalse(cal.isDate(draft.end, inSameDayAs: tomorrow))
    }

    func testSuggestionsAndNewTags() async throws {
        let store = store()
        _ = store.addParsedTodo("Read #论文 #阅读", on: Date())
        _ = store.addParsedTodo("Work #工作", on: Date())
        let index = TagSuggestions(store: store)
        let contextual = await index.matches(query: "", title: "写论文", selected: [])
        XCTAssertEqual(contextual.first, "论文")
        let related = await index.matches(query: "", title: "", selected: ["阅读"])
        XCTAssertEqual(related.first, "论文")
        XCTAssertFalse(related.contains("阅读"))
        let pinyin = await index.matches(query: "lw", title: "", selected: [])
        XCTAssertEqual(pinyin.first, "论文")
        XCTAssertEqual(index.newTags("#新建", selected: []), ["新建"])
        XCTAssertEqual(index.newTags("论文", selected: []), [])
        XCTAssertEqual(index.newTags("#12", selected: []), [])
        XCTAssertEqual(index.newTags("论文/", selected: []), [])
    }

    func testUndatedSuggestionsDoNotChangeTheList() throws {
        let store = store()
        for title in ["A", "B", "C", "D", "E", "F", "明天 G"] {
            _ = store.addParsedTodo(title, on: Date())
        }
        let tasks = store.tasks()
        let picks = UndatedPicks.choose(tasks)
        XCTAssertEqual(picks.count, 3)
        XCTAssertTrue(picks.allSatisfy { $0.task.dueDate == nil })
        XCTAssertEqual(picks, UndatedPicks.choose(tasks.reversed()))
        let more = UndatedPicks.choose(tasks, excluding: Set(picks.map(\.id)))
        XCTAssertEqual(more.count, 3)
        XCTAssertTrue(Set(picks.map(\.id)).isDisjoint(with: more.map(\.id)))
        XCTAssertEqual(store.tasks(), tasks)
        store.toggleTodo(picks[0].id, on: picks[0].date)
        XCTAssertFalse(UndatedPicks.choose(store.tasks()).contains { $0.id == picks[0].id })
    }
}
