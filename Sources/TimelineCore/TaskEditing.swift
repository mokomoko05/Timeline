import Foundation

/// 两端的编辑器只改草稿。保存时按字段合并，保留编辑期间其他入口对未改字段的修改。
public struct TaskEditDraft {
    let original: Todo
    let initialTiming: TaskTimeDraft
    public var title: String
    public var calendarName: String
    public var tags: [String]
    public var priority: TaskPriority
    public var recurrence: RepeatRule
    public var reminder: Int
    public var hasDue: Bool
    public var timing: TaskTimeDraft

    public init(_ task: Todo) {
        original = task
        title = task.title
        calendarName = task.calendarName
        tags = task.tags
        priority = task.priority
        recurrence = task.repeatRule
        reminder = task.reminderMinutes ?? -1
        hasDue = task.dueDate != nil
        initialTiming = TaskTimeDraft(task: task)
        timing = initialTiming
    }

    public var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!hasDue || timing.isValid)
    }

    @MainActor @discardableResult
    public func commit(to store: JournalStore) -> Bool {
        guard isValid, !store.isReadOnly, let item = store.locate(original.id) else { return false }
        let latest = item.task
        let rescheduled = hasDue != (original.dueDate != nil) || (hasDue && timing != initialTiming)
        let due = rescheduled ? (hasDue ? timing.end : nil) : latest.dueDate
        let start = rescheduled ? (hasDue ? timing.startDate : nil) : latest.startDate
        let minutes = reminder == (original.reminderMinutes ?? -1) ? latest.reminderMinutes : (reminder < 0 ? nil : reminder)
        store.updateTodo(item.id, scheduledDate: item.date, dueDate: due,
                         dueHasTime: rescheduled ? timing.hasTime : latest.dueHasTime, reminderMinutes: minutes,
                         repeatRule: recurrence == original.repeatRule ? latest.repeatRule : recurrence,
                         calendarName: calendarName == original.calendarName ? nil : calendarName,
                         tags: tags == original.tags ? nil : tags, priority: priority == original.priority ? nil : priority,
                         startDate: .some(start), title: title == original.title ? nil : title)
        return true
    }
}

extension TaskTimeDraft {
    public static let durations = [15, 30, 60, 120]

    public static func shortcuts(now: Date = Date()) -> [(title: String, day: Date)] {
        let cal = JournalDates.calendar
        let today = cal.startOfDay(for: now)
        let weekday = (cal.component(.weekday, from: today) + 5) % 7
        var result = [("今天", today)]
        for (title, offset) in [("明天", 1), ("周末", 5 - weekday), ("下周一", 7 - weekday)] where offset > 0 {
            if let day = cal.date(byAdding: .day, value: offset, to: today), day != result.last?.1 {
                result.append((title, day))
            }
        }
        return result
    }

    /// 快捷日期总是移动整段。精调结束时间才会改变时长。
    public mutating func move(to day: Date) {
        let cal = JournalDates.calendar
        let base = startDate ?? end
        let offset = cal.dateComponents([.day], from: cal.startOfDay(for: base), to: cal.startOfDay(for: day)).day ?? 0
        if let date = cal.date(byAdding: .day, value: offset, to: base) {
            if mode == .interval { moveStart(to: date) }
            else { moveEnd(to: date) }
        }
    }

    /// 开始行移动整段，结束行只改结束时间。两端的日期和时钟都走同一条路径。
    public mutating func edit(_ endpoint: TaskTimeEndpoint, to value: Date) {
        if mode != .interval { moveEnd(to: value) }
        else if endpoint == .start { moveStart(to: value) }
        else { end = value }
    }

    public var nextDayEnd: Date? {
        guard mode == .interval, !isValid else { return nil }
        let cal = JournalDates.calendar
        guard let day = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        return cal.date(bySettingHour: cal.component(.hour, from: end), minute: cal.component(.minute, from: end),
                        second: 0, of: day)
    }

    public mutating func moveStart(to date: Date) {
        let duration = isValid ? end.timeIntervalSince(start) : 3600
        start = date
        end = date.addingTimeInterval(duration)
    }

    public mutating func moveEnd(to date: Date) {
        start = start.addingTimeInterval(date.timeIntervalSince(end))
        end = date
    }

    public mutating func setDuration(_ minutes: Int) {
        guard minutes > 0 else { return }
        end = start.addingTimeInterval(TimeInterval(minutes * 60))
    }
}

/// 每天固定轮换一个位置，同时照顾有进度和高优先级的条目。只在用户打开建议时计算。
public enum UndatedPicks {
    public static func choose(_ tasks: [ScheduledTask], excluding: Set<UUID> = [], now: Date = Date()) -> [ScheduledTask] {
        let pool = tasks.filter { !$0.task.completed && $0.task.dueDate == nil && !excluding.contains($0.id) }
            .sorted { ($0.task.number ?? 0, $0.id.uuidString) < ($1.task.number ?? 0, $1.id.uuidString) }
        guard !pool.isEmpty else { return [] }
        let day = JournalDates.calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        let pivot = day % pool.count
        let ordered = Array(pool[pivot...]) + pool[..<pivot]
        var result = [ScheduledTask]()
        if let resume = ordered.first(where: { $0.task.focusSeconds > 0 }) { result.append(resume) }
        if let important = ordered.filter({ $0.id != result.first?.id }).min(by: { $0.task.priority.rank < $1.task.priority.rank }) {
            result.append(important)
        }
        for item in ordered where !result.contains(where: { $0.id == item.id }) {
            result.append(item)
            if result.count == 3 { break }
        }
        return result
    }
}
