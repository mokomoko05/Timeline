import AppKit
import SwiftUI
import TimelineCore

struct ManagedTaskRow: View {
    @Environment(\.typography) private var typography
    @ObservedObject var store: JournalStore
    @EnvironmentObject private var interaction: WorkspaceInteraction
    @Environment(\.focusSession) private var focus
    /// 主窗口的命令中心（搜索面板里的行没有它）。
    @Environment(\.appCommands) private var commands
    let date: Date
    let task: Todo
    var compact = false
    @Binding var requestedEdit: UUID?
    /// 截止日期正好是日历里选中的那一天时，左侧加一条强调线。
    var emphasized = false
    var timeline = false
    var next: () -> Void = {}
    var select: () -> Void = {}
    @State private var editor: TaskPopoverRequest.Kind?
    @State private var hovered = false

    private var selected: Bool { interaction.selectedTaskID == task.id }

    var body: some View {
        HStack(spacing: 6) {
            if timeline {
                dateLabel
                .frame(width: TaskTimelineLayout.timeWidth(typography), alignment: .trailing)
                priorityControl
                    .frame(width: 22).frame(maxHeight: .infinity)
                    .background {
                        if task.timeRange != nil {
                            VStack(spacing: 0) {
                                Circle().fill(Palette.accent).frame(width: 4, height: 4)
                                Rectangle().fill(Palette.accent.opacity(0.55)).frame(width: 2)
                                Circle().fill(Palette.accent).frame(width: 4, height: 4)
                            }.padding(.vertical, 5).allowsHitTesting(false)
                        }
                        // 悬停 / 选中时珠子外多一圈柔和的光晕。
                        Circle().fill(PriorityMark(priority: task.priority).color.opacity(0.16))
                            .frame(width: 22, height: 22)
                            .opacity(hovered || selected ? 1 : 0)
                            .animation(decorationAnimation, value: hovered || selected)
                            .allowsHitTesting(false)
                    }
            }
            rowContent
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .contextMenu { contextActions }
        .onHover { hovered = $0 }
        // 悬停、选中的过渡只作用在底色、描边、光晕这些装饰层上（见 decorationAnimation），
        // 整行（含原生文本）不进动画事务：拖动排序和选中时不再每帧重算整行。
        .animation(Motion.quick, value: task.completed)
    }

    private var decorationAnimation: Animation? { Motion.reduced ? nil : .easeOut(duration: 0.16) }

    private var priorityControl: some View {
        TaskPriorityButton(store: store, task: task, select: {
            if interaction.selectedTaskID != task.id { interaction.suppressNextTaskScroll = true }
            selectTask()
        }, rowMenu: { menuItems })
    }

    private var completedRow: some View {
        HStack(spacing: 6) {
            Text(String(TaskText.rendered(task.title).characters).replacingOccurrences(of: "\n", with: " "))
                .font(.system(size: typography.pt(compact ? 11 : 12)))
                .strikethrough(task.isDone)
                .foregroundStyle(Palette.muted)
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if task.isDropped {
                Text("已放弃").font(.system(size: typography.pt(10))).foregroundStyle(Palette.muted)
            }
            completionButton
        }
        .frame(minHeight: typography.pt(24))
        .padding(.horizontal, 8)
    }

    /// 任务行只显示日期，未安排时保留时间轴的列宽。
    private var dateLabel: some View {
        Text(task.dueDate == nil ? "" : TaskDeadlineButton.label(for: task, compact: timeline))
            .font(.system(size: timeline ? 10 : 11, weight: .medium)).monospacedDigit()
            .multilineTextAlignment(.trailing).fixedSize()
            .foregroundStyle(TaskDeadlineButton.tint(for: task))
            .padding(.horizontal, 2)
    }

    private var completionButton: some View {
        Button { selectTask(); withAnimation(Motion.quick) { store.toggleTodo(task.id, on: date) } } label: {
            Image(systemName: task.isDropped ? "xmark.circle.fill" : (task.completed ? "checkmark.circle.fill" : "circle"))
                .font(.system(size: typography.pt(compact ? 14 : 17), weight: .light))
                .foregroundStyle(task.isDone ? Palette.success : Palette.muted)
                .frame(width: 18, height: 22)
                .id(task.completed)
                .transition(Motion.reduced ? .identity : .scale(scale: 0.4).combined(with: .opacity))
                .animation(Motion.spring, value: task.completed)
        }
        .buttonStyle(HitAreaButtonStyle(compact: timeline && task.completed))
        .accessibilityLabel((task.isDropped ? "恢复已放弃的待办：" : (task.completed ? "标记未完成：" : "标记完成：")) + task.title)
        .help(task.isDropped ? "已放弃：点一下恢复成未完成" : "")
    }

    private var card: some View {
        HStack(alignment: .center, spacing: 4) {
            HStack(alignment: .center, spacing: 1) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 1) {
                        if !timeline {
                            priorityControl
                                .frame(width: 18, height: 26)
                        }
                        if let number = task.number, !timeline {
                            Text("#\(number)").font(.system(size: typography.pt(10), design: .monospaced))
                                .foregroundStyle(Palette.muted).fixedSize()
                        }
                        TaskTitleView(title: Binding(
                            get: { store.entry(for: date).todos.first(where: { $0.id == task.id })?.title ?? task.title },
                            set: { store.renameTodo(task.id, title: $0, on: date) }
                        ), completed: task.isDone, color: task.isDropped ? Palette.muted : Palette.ink, fontSize: compact ? 12 : 14,
                                      next: next, itemID: task.id, requestedEdit: $requestedEdit,
                                      prepare: selectTask, editDetails: { selectTask(); editor = .details }, menuItems: menuItems)
                    }
                    if task.reminderMinutes != nil || task.repeatRule != .none || !task.tags.isEmpty || store.pinnedTask?.id == task.id || task.isDropped || task.focusSeconds >= 1 || store.focusTaskID == task.id {
                        HStack(spacing: 4) {
                            if task.isDropped { Label("已放弃", systemImage: "nosign") }
                            if store.pinnedTask?.id == task.id {
                                Image(systemName: "pin.fill").foregroundStyle(Palette.accent).help("固定关联：新日志默认记到它名下")
                            }
                            if task.reminderMinutes != nil { Image(systemName: "bell") }
                            if task.repeatRule != .none { Image(systemName: "repeat") }
                            if let focus, store.focusTaskID == task.id {
                                Image(systemName: "timer").foregroundStyle(Palette.accent)
                                FocusRunningClock(session: focus, base: task.focusSeconds).monospacedDigit()
                            } else if task.focusSeconds >= 1 {
                                Label(FocusSession.brief(task.focusSeconds), systemImage: "timer")
                            }
                            TaskTagLine(tags: task.tags)
                        }
                        .font(.system(size: typography.pt(10))).lineLimit(1)
                        .foregroundStyle(overdue ? Palette.deadline : Palette.muted)
                        .padding(.horizontal, 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !timeline, task.dueDate != nil { dateLabel }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            completionButton.fixedSize()
        }
        .padding(.horizontal, 6).padding(.vertical, compact ? 4 : 7)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(timeline ? (selected ? Palette.accent.opacity(0.11) : (hovered ? Palette.soft.opacity(0.45) : .clear)) : Palette.card)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: [.white.opacity(timeline ? 0 : (hovered ? 0.055 : 0.025)), .clear],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .shadow(color: .black.opacity(timeline ? 0 : (hovered || selected ? 0.18 : 0.07)),
                        radius: hovered || selected ? 5 : 2, x: 0, y: hovered || selected ? 2 : 1)
                .animation(decorationAnimation, value: hovered)
                .animation(decorationAnimation, value: selected)
        }
        // 常驻一道很淡的细边（有质感但不花），悬停时浮起来：边变清晰、下面有一点阴影。
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line.opacity(timeline ? 0 : (hovered ? 0.9 : 0.35)), lineWidth: 0.75)
            .animation(decorationAnimation, value: hovered).allowsHitTesting(false))
        .overlay { TaskLandingFlash(id: task.id) }
        .overlay(alignment: .leading) {
            if emphasized && !timeline { Capsule().fill(Palette.accent).frame(width: 3).padding(.vertical, 6).allowsHitTesting(false) }
        }
        .overlay {
            // 时间轴里的选中是一层柔和的底色和极细的边，不再是一圈生硬的粗框；清单卡片保留描边。
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Palette.accent.opacity(timeline ? 0.35 : 1) : .clear, lineWidth: timeline ? Metrics.hairline : 1.5)
                .animation(decorationAnimation, value: selected)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .leading) {
            Capsule().fill(Palette.accent).frame(width: 2.5).padding(.vertical, 8)
                .opacity(timeline && selected ? 1 : 0)
                .scaleEffect(x: 1, y: timeline && selected ? 1 : 0.4, anchor: .center)
                .animation(Motion.reduced ? nil : Motion.spring, value: selected)
                .allowsHitTesting(false)
        }
    }

    private var rowContent: some View {
        Group {
            if timeline && task.completed {
                completedRow.transition(.opacity)
            } else {
                card.transition(.opacity)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .simultaneousGesture(TapGesture().onEnded { selectTask() })
        .popover(isPresented: Binding(get: { editor != nil }, set: { if !$0 { editor = nil } }), arrowEdge: .leading) {
            TaskDetailsView(store: store, task: task, openTime: editor == .deadline, openTags: editor == .tags)
        }
        // 键盘（D / T）或菜单请这一行打开面板。
        .onChange(of: interaction.taskPopover) { request in
            guard let request, request.id == task.id else { return }
            interaction.taskPopover = nil
            NotificationCenter.default.post(name: .timelineCommitEditing, object: nil)
            editor = request.kind
        }
        .disabled(store.isReadOnly)
    }

    /// SwiftUI 的行、AppKit 的标题和拖动圆点使用同一份菜单。
    private var contextActions: some View {
        ForEach(Array(menuItems.enumerated()), id: \.offset) { _, item in
            if item.separator {
                Divider()
            } else if !item.children.isEmpty {
                Menu {
                    ForEach(Array(item.children.enumerated()), id: \.offset) { _, child in
                        menuButton(child)
                    }
                } label: {
                    Label(LocalizedStringKey(item.title), systemImage: item.symbol ?? "flag")
                }
            } else {
                menuButton(item)
            }
        }
    }

    private func menuButton(_ item: TextMenuItem) -> some View {
        Button(role: item.destructive ? .destructive : nil, action: item.action) {
            if let symbol = item.symbol { Label(LocalizedStringKey(item.title), systemImage: symbol) }
            else { Text(LocalizedStringKey(item.title)) }
        }
    }

    private func edit(_ kind: TaskPopoverRequest.Kind) {
        selectTask()
        NotificationCenter.default.post(name: .timelineCommitEditing, object: nil)
        editor = kind
    }

    private var menuItems: [TextMenuItem] {
        guard !store.isReadOnly else { return [] }
        let priorities = TaskPriority.allCases.map { priority in
            TextMenuItem(title: priority.title, symbol: task.priority == priority ? "checkmark" : nil,
                         action: { store.setPriority(priority, for: task.id) })
        }
        var list: [TextMenuItem] = [
            TextMenuItem(title: "编辑待办", symbol: "slider.horizontal.3", action: { edit(.details) }),
            TextMenuItem(title: "截止日期与时间…（D）", symbol: "calendar.badge.clock", action: { edit(.deadline) }),
            TextMenuItem(title: "标签", symbol: "tag", action: { edit(.tags) }),
            TextMenuItem(title: "优先级", symbol: "flag", children: priorities),
            .divider
        ]
        if let focus, !task.completed {
            let running = focus.active?.taskID == task.id
            list.append(TextMenuItem(title: running ? "结束专注计时" : "开始专注", symbol: running ? "stop.circle" : "play.circle", action: {
                guard let current = store.locate(task.id), !current.task.completed else { return }
                if running {
                    if focus.active?.taskID == task.id { focus.stop(reason: "手动结束") }
                } else {
                    focus.start(task: current, url: FocusSession.link(in: current.task.title))
                }
            }))
        }
        if let commands {
            let count = store.noteCount(for: task.id)
            list.append(TextMenuItem(title: count > 0 ? AppLocalizedFormat("打开笔记（%lld 条）", count) : "写笔记",
                                     symbol: count > 0 ? "note.text" : "square.and.pencil", action: {
                selectTask()
                NotificationCenter.default.post(name: .timelineCommitEditing, object: nil)
                commands.send(.notesForTask(task.id))
            }))
        }
        list.append(TextMenuItem(title: "打开工作板", symbol: "list.bullet.rectangle", action: {
            selectTask()
            BoardWindowController.shared.show(store: store, owner: .task(task.id))
        }))
        if !task.completed {
            let pinned = store.pinnedTask?.id == task.id
            list.append(TextMenuItem(title: pinned ? "取消固定" : "固定为当前待办", symbol: pinned ? "pin.slash" : "pin",
                                     action: { store.pinTask(pinned ? nil : task.id) }))
        }
        list.append(.divider)
        if task.completed {
            list.append(TextMenuItem(title: task.isDropped ? "恢复" : "取消完成", symbol: "arrow.uturn.backward", action: {
                withAnimation(Motion.quick) { store.toggleTodo(task.id, on: date) }
            }))
        } else {
            list.append(TextMenuItem(title: "放弃（留着记录）", symbol: "nosign", action: {
                NotificationCenter.default.post(name: .timelineCommitEditing, object: nil)
                store.dropTodo(task.id, on: date)
            }))
        }
        list.append(TextMenuItem(title: "删除 · ⌘Z 撤销", symbol: "trash", destructive: true, action: {
            NotificationCenter.default.post(name: .timelineCommitEditing, object: nil)
            store.deleteTodo(task.id, on: date)
            if interaction.selectedTaskID == task.id { interaction.selectedTaskID = nil }
        }))
        return list
    }

    private var overdue: Bool { !task.completed && task.effectiveDeadline.map { $0 < Date() } == true }

    private func selectTask() {
        interaction.selectedTaskID = task.id
        select()
    }
}
