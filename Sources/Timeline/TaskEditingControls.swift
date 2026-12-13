import SwiftUI
import TimelineCore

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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("任务时间", selection: mode) {
                if hasDue != nil { Text("未设日期").tag("") }
                ForEach(TaskTimeMode.allCases) { Text(LocalizedStringKey($0.title)).tag($0.rawValue) }
            }.pickerStyle(.segmented).labelsHidden()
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
                            Button("次日结束") { timing.end = next }.buttonStyle(.borderless)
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
                        .font(.subheadline.monospacedDigit()).frame(maxWidth: .infinity, minHeight: 32)
                        .foregroundStyle(active ? Palette.accent : Palette.ink)
                        .background((active ? Palette.accent : Palette.muted).opacity(0.12), in: Capsule())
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
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background((selected ? Palette.accent : Palette.muted).opacity(0.12), in: Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let search = Search(query: query, title: String(title.prefix(300)), tags: tags, expanded: expanded)
        VStack(alignment: .leading, spacing: 9) {
            if !tags.isEmpty { chips(tags, selected: true) }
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
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("清除")
                }
            }.padding(8).background(Palette.muted.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            if !additions.isEmpty {
                Button { add(additions) } label: {
                    Label("添加", systemImage: "plus")
                    Text(verbatim: additions.map { "#" + $0 }.joined(separator: " ")).lineLimit(1)
                }.buttonStyle(.plain).foregroundStyle(Palette.accent)
            }
            if !matches.isEmpty {
                HStack {
                    Text(query.isEmpty ? "建议标签" : "匹配标签").foregroundStyle(Palette.muted)
                    Spacer()
                    if expanded || matches.count == 6 {
                        Button(expanded ? "收起" : "全部标签") { expanded.toggle() }.buttonStyle(.plain).foregroundStyle(Palette.accent)
                    }
                }.font(.caption)
                chips(matches, selected: false)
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
            case "tagLetter": query = "x"
            case "tagSearch": query = "xx"
            case "tagPick":
                if let first = matches.first ?? additions.first { add([first]); print("[perf] TASK_TAG PASS") }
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
