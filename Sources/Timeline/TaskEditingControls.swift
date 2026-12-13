import SwiftUI
import TimelineCore

/// 先定按钮标签的尺寸，再定义命中区域，整行空白也属于按钮。
enum TaskEditorMetrics {
    #if os(iOS)
    static let control: CGFloat = 44
    static let row: CGFloat = 48
    #else
    static let control: CGFloat = 30
    static let row: CGFloat = 32
    #endif
}

struct TaskDisclosureRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let value: String
    let identifier: String
    @Binding var expanded: Bool

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(Palette.accent)
                Text(title).foregroundStyle(Palette.ink).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                Text(verbatim: value).lineLimit(1).truncationMode(.tail).foregroundStyle(Palette.accent)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).frame(width: 16)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: TaskEditorMetrics.row)
            .background((expanded ? Palette.accent : Palette.muted).opacity(expanded ? 0.13 : 0.07),
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .raisedOnHover(radius: 8)
        #endif
        .accessibilityIdentifier(identifier)
        .accessibilityHint(expanded ? Text("收起") : Text("展开"))
    }
}

struct TaskTagEditor: View {
    let store: JournalStore
    @Binding var tags: [String]
    let title: String
    @Binding var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            TaskDisclosureRow(title: "标签", symbol: "tag", value: expanded ? "" : tags.map { "#" + $0 }.joined(separator: "  "),
                              identifier: "task-tags-toggle", expanded: $expanded)
            if expanded {
                #if os(macOS)
                SmartTagField(store: store, tags: $tags, title: title, autofocus: true, resultHeight: 144)
                #else
                SmartTagField(store: store, tags: $tags, title: title)
                #endif
            }
        }
    }
}

/// 统一图标、标题、右对齐的当前值和菜单提示，点击任何位置均可选择。
private struct TaskSettingMenu<Value: Hashable>: View {
    let title: LocalizedStringKey
    let symbol: String
    let values: [Value]
    @Binding var selection: Value
    let name: (Value) -> String

    #if os(macOS)
    @State private var choosing = false
    #endif

    private var row: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(Palette.muted)
            Text(title).foregroundStyle(Palette.ink)
            Spacer(minLength: 4)
            Text(LocalizedStringKey(name(selection))).lineLimit(1).foregroundStyle(Palette.accent)
            Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Palette.muted).frame(width: 16)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: TaskEditorMetrics.row)
        .contentShape(Rectangle())
    }

    var body: some View {
        #if os(macOS)
        Button { choosing = true } label: { row }
            .buttonStyle(.plain).raisedOnHover(radius: 7)
            .popover(isPresented: $choosing) {
                VStack(spacing: 2) {
                    ForEach(values, id: \.self) { value in
                        Button {
                            selection = value
                            choosing = false
                        } label: {
                            HStack {
                                Image(systemName: "checkmark").opacity(selection == value ? 1 : 0)
                                Text(LocalizedStringKey(name(value)))
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .frame(minWidth: 168, minHeight: TaskEditorMetrics.row)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).raisedOnHover(radius: 6)
                            .accessibilityAddTraits(selection == value ? .isSelected : [])
                    }
                }.padding(6)
            }
        #else
        Menu {
            ForEach(values, id: \.self) { value in
                Button { selection = value } label: {
                    if selection == value { Label(LocalizedStringKey(name(value)), systemImage: "checkmark") }
                    else { Text(LocalizedStringKey(name(value))) }
                }
            }
        } label: { row }
        .menuIndicator(.hidden).buttonStyle(.plain)
        #endif
    }
}

struct TaskSettingsRows: View {
    @Binding var draft: TaskEditDraft
    @State private var showAlias = false

    private func reminderTitle(_ minutes: Int) -> String {
        switch minutes {
        case -1: return "不提醒"
        case 0: return draft.timing.mode == .interval ? "开始时" : (draft.timing.hasTime ? "截止时" : "当天 09:00")
        case 15: return "提前 15 分钟"
        case 30: return "提前 30 分钟"
        case 60: return "提前 1 小时"
        case 1440: return "提前 1 天"
        default: return "\(minutes) min"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TaskSettingMenu(title: "优先级", symbol: "flag", values: TaskPriority.allCases, selection: $draft.priority) { $0.title }
            if draft.hasDue {
                Divider().padding(.leading, 36)
                TaskSettingMenu(title: "提醒", symbol: "bell", values: [-1, 0, 15, 30, 60, 1440],
                                selection: $draft.reminder, name: reminderTitle)
            }
            Divider().padding(.leading, 36)
            TaskSettingMenu(title: "重复", symbol: "repeat", values: RepeatRule.allCases, selection: $draft.recurrence) { $0.title }
            TaskDisclosureRow(title: "月历短名称", symbol: "text.alignleft", value: draft.calendarName,
                              identifier: "task-alias-toggle", expanded: $showAlias)
            if showAlias {
                TextField("留空使用原标题", text: $draft.calendarName).textFieldStyle(.roundedBorder)
                    .frame(minHeight: TaskEditorMetrics.control).padding(.top, 4)
            }
        }
    }
}

/// 未设日期和三种时间模式共用一排。单独的日期面板仍由外层提供清除操作。
struct TaskScheduleFields<Fields: View>: View {
    @Binding var timing: TaskTimeDraft
    var hasDue: Binding<Bool>?
    @ViewBuilder let fields: () -> Fields

    private var enabled: Bool { hasDue?.wrappedValue ?? true }
    private var mode: Binding<String> {
        Binding(get: { enabled ? timing.mode.rawValue : "" }, set: { value in
            #if os(macOS)
            NSApp.keyWindow?.makeFirstResponder(nil)
            #endif
            let selection = TaskTimeMode(rawValue: value)
            hasDue?.wrappedValue = selection != nil
            if let selection { timing.mode = selection }
        })
    }

    private func modeButton(_ title: LocalizedStringKey, value: String) -> some View {
        let selected = mode.wrappedValue == value
        return Button { mode.wrappedValue = value } label: {
            Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
                .minimumScaleFactor(0.78).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: TaskEditorMetrics.control)
                .foregroundStyle(selected ? Palette.accent : Palette.ink)
                .background(selected ? Palette.card : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                if hasDue != nil { modeButton("未设日期", value: "") }
                ForEach(TaskTimeMode.allCases) { item in
                    modeButton(LocalizedStringKey(item.title), value: item.rawValue)
                }
            }
            .padding(3).background(Palette.muted.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
            TaskDayShortcuts(selection: enabled ? (timing.startDate ?? timing.end) : nil) { day in
                timing.move(to: day)
                hasDue?.wrappedValue = true
            }
            if enabled {
                fields()
                if timing.mode == .interval {
                    if let next = timing.nextDayEnd {
                        HStack {
                            Text("结束时间必须晚于开始时间").font(.caption).foregroundStyle(Palette.danger)
                            Spacer()
                            Button { timing.end = next } label: {
                                Text("次日结束").padding(.horizontal, 8).frame(minHeight: TaskEditorMetrics.control)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).foregroundStyle(Palette.accent)
                        }
                    }
                    TaskDurationChoices(timing: $timing)
                }
            }
        }
    }
}

/// 快捷日期不受当前选中的起止端点影响。
struct TaskDayShortcuts: View {
    let selection: Date?
    let choose: (Date) -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 5) {
            ForEach(TaskTimeDraft.shortcuts(), id: \.day) { shortcut in
                let active = selection.map { JournalDates.calendar.isDate($0, inSameDayAs: shortcut.day) } ?? false
                Button {
                    #if os(macOS)
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    #endif
                    choose(shortcut.day)
                } label: {
                    VStack(spacing: 3) {
                        Text(LocalizedStringKey(shortcut.title)).font(.caption.weight(.medium))
                        Text(shortcut.day, format: .dateTime.month(.defaultDigits).day().weekday(.abbreviated)
                            .locale(locale))
                            .font(.caption2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(active ? Palette.accent : Palette.ink)
                    .background((active ? Palette.accent : Palette.muted).opacity(active ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.environment(\.timeZone, JournalDates.calendar.timeZone)
    }
}

struct TaskDurationChoices: View {
    @Binding var timing: TaskTimeDraft

    var body: some View {
        HStack(spacing: 5) {
            ForEach(TaskTimeDraft.durations, id: \.self) { minutes in
                let active = timing.end.timeIntervalSince(timing.start) == TimeInterval(minutes * 60)
                Button {
                    #if os(macOS)
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    #endif
                    timing.setDuration(minutes)
                } label: {
                    Text(verbatim: minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h")
                        .font(.subheadline.monospacedDigit()).frame(maxWidth: .infinity, minHeight: TaskEditorMetrics.control)
                        .foregroundStyle(active ? Palette.accent : Palette.ink)
                        .background((active ? Palette.accent : Palette.muted).opacity(0.12), in: Capsule())
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}

struct SmartTagField: View {
    let store: JournalStore
    @Binding var tags: [String]
    let title: String
    var autofocus = false
    var resultHeight: CGFloat? = nil
    var submit: (([String]) -> Void)?
    @State private var snapshot: TagSuggestions?
    @State private var query = ""
    @State private var expanded = false
    @State private var matches: [String] = []
    @State private var additions: [String] = []
    @FocusState private var typing: Bool

    private struct Search: Equatable {
        let query: String
        let title: String
        let tags: [String]
        let expanded: Bool
    }

    private func add(_ names: [String]) {
        tags = TagText.merge(tags, names)
        query = ""
        expanded = false
    }

    private func chips(_ names: [String], selected: Bool) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(names, id: \.self) { name in
                Button {
                    if selected { tags.removeAll { $0 == name } }
                    else { add([name]) }
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: "#" + name).lineLimit(1).truncationMode(.middle)
                        if selected { Image(systemName: "xmark").font(.caption2) }
                    }
                    .font(.subheadline).foregroundStyle(selected ? Palette.accent : Palette.ink)
                    .padding(.horizontal, 11).frame(minWidth: TaskEditorMetrics.control, minHeight: TaskEditorMetrics.control)
                    .contentShape(Rectangle())
                    .background((selected ? Palette.accent : Palette.muted).opacity(0.12), in: Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 6) {
            if query.isEmpty, !tags.isEmpty { chips(tags, selected: true) }
            if !additions.isEmpty {
                Button { add(additions) } label: {
                    HStack {
                        Label("添加", systemImage: "plus")
                        Text(verbatim: additions.map { "#" + $0 }.joined(separator: " ")).lineLimit(1)
                    }.frame(maxWidth: .infinity, minHeight: TaskEditorMetrics.control, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Palette.accent)
            }
            if !matches.isEmpty {
                HStack {
                    Text(query.isEmpty ? "建议标签" : "匹配标签").foregroundStyle(Palette.muted)
                    Spacer()
                    if expanded || matches.count == 6 {
                        Button { expanded.toggle() } label: {
                            Text(expanded ? "收起" : "全部标签").padding(.horizontal, 6)
                                .frame(minHeight: TaskEditorMetrics.control).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(Palette.accent)
                    }
                }.font(.caption)
                chips(matches, selected: false)
            }
        }
    }

    var body: some View {
        let search = Search(query: query, title: String(title.prefix(300)), tags: tags, expanded: expanded)
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
                TextField("搜索或创建标签…", text: $query)
                    .textFieldStyle(.plain).focused($typing)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    #endif
                    .onSubmit {
                        guard !query.isEmpty else { submit?(tags); return }
                        let names = matches.first.map { [$0] } ?? TagText.parseList(query)
                        guard !names.isEmpty else { return }
                        if let submit { submit(TagText.merge(tags, names)) }
                        else { add(names) }
                    }
                if !query.isEmpty {
                    Button { query = ""; typing = true } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: TaskEditorMetrics.control, height: TaskEditorMetrics.control).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("清除")
                }
            }
            .padding(.leading, 10).frame(minHeight: TaskEditorMetrics.control)
            .background(Palette.muted.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle()).onTapGesture { typing = true }
            if let resultHeight {
                ScrollView { results }.frame(height: resultHeight)
            } else {
                results
            }
        }
        .onAppear { typing = autofocus }
        #if os(iOS)
        .onChange(of: query) { matches = []; additions = []; expanded = false }
        #else
        .onChange(of: query) { _ in matches = []; additions = []; expanded = false }
        #endif
        .task(id: search) {
            let index = snapshot ?? TagSuggestions(store: store)
            snapshot = index
            let result = await index.matches(query: search.query, title: search.title, selected: search.tags, expanded: search.expanded)
            guard !Task.isCancelled else { return }
            matches = result
            additions = index.newTags(search.query, selected: search.tags)
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.action)) { note in
            switch note.object as? String {
            case "tagLetter": query = "s"
            case "tagSearch": query = "sh"
            case "tagPick":
                let previous = tags.count
                if let first = matches.first ?? additions.first { add([first]) }
                print("[perf] TASK_TAG \(tags.count > previous ? "PASS" : "FAIL")")
            default: break
            }
        }
        #endif
    }
}

struct UndatedChoices: View {
    @ObservedObject var store: JournalStore
    @Binding var skipped: Set<UUID>
    let canFocus: Bool
    var close: (() -> Void)? = nil
    let start: (ScheduledTask) -> Void
    @Environment(\.dismiss) private var dismiss

    private func finish() {
        if let close { close() } else { dismiss() }
    }

    var body: some View {
        let pending = store.tasks().filter { !$0.task.completed && $0.task.dueDate == nil }
        let picks = UndatedPicks.choose(pending, excluding: skipped)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("未设日期").font(.headline)
                Spacer()
                Button("关闭") { finish() }.buttonStyle(.plain)
            }
            if picks.isEmpty { Text("这一轮看完了").foregroundStyle(Palette.muted) }
            ForEach(picks) { item in
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    Text(TaskText.rendered(item.task.title)).font(.body.weight(.medium)).lineLimit(2)
                    HStack {
                        if item.task.focusSeconds >= 60 {
                            Label("\(Int(item.task.focusSeconds / 60)) 分钟", systemImage: "timer")
                        }
                        Text(verbatim: item.task.tags.map { "#" + $0 }.joined(separator: " ")).lineLimit(1)
                    }.font(.caption).foregroundStyle(Palette.muted)
                    HStack {
                        Button {
                            guard canFocus, let current = store.locate(item.id), !current.task.completed else { return }
                            start(current)
                            finish()
                        } label: { Label("先做 5 分钟", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent).disabled(!canFocus)
                        Button("今天") {
                            store.setDeadline(item.id, to: Date())
                        }.buttonStyle(.bordered)
                    }.disabled(store.isReadOnly)
                }
            }
            if !canFocus { Text("专注中").foregroundStyle(Palette.muted).font(.caption) }
            if pending.count > 3 || !skipped.isEmpty {
                Button {
                    if picks.isEmpty { skipped.removeAll() }
                    else { skipped.formUnion(picks.map(\.id)) }
                } label: { Label(picks.isEmpty ? "再看一轮" : "换一批", systemImage: "arrow.triangle.2.circlepath") }
                .buttonStyle(.plain).foregroundStyle(Palette.accent)
            }
        }.padding(18).tint(Palette.accent)
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.action)) { note in
            if note.object as? String == "rotateUndated" {
                skipped.formUnion(picks.map(\.id))
                print("[perf] UNDATED \(picks.isEmpty ? "FAIL" : "PASS")")
            }
        }
        #endif
    }
}
