import SwiftUI
import TimelineCore

/// 悬停才出现的行内按钮弹出浮窗时，告诉所在的行「浮窗还开着」：鼠标移进浮窗就离开了这一行，
/// 行如果因此收起按钮，浮窗会跟着它的锚点一起消失。
private struct HoverActionHoldKey: EnvironmentKey {
    static let defaultValue: (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    var holdHoverActions: (Bool) -> Void {
        get { self[HoverActionHoldKey.self] }
        set { self[HoverActionHoldKey.self] = newValue }
    }
}

extension View {
    /// 浮窗开着时让所在的行保留悬停按钮。
    func holdsHoverActions(while presented: Bool) -> some View { modifier(HoverActionHolder(presented: presented)) }
}

private struct HoverActionHolder: ViewModifier {
    let presented: Bool
    @Environment(\.holdHoverActions) private var hold

    func body(content: Content) -> some View {
        content
            .onChange(of: presented) { hold($0) }
            .onDisappear { if presented { hold(false) } }
    }
}

struct MetadataSymbol: View {
    @Environment(\.typography) private var typography
    let symbol: String
    var active = false

    var body: some View {
        Text(symbol).font(.system(size: typography.pt(13), weight: .semibold, design: .monospaced))
            .foregroundStyle(active ? Palette.accent : Palette.muted)
            .frame(width: 24, height: 22).contentShape(Rectangle())
    }
}

/// 沿用原来的圆角标签多选浮窗；保存后才写回，取消不改变草稿或条目。
struct TagSelectionPopover: View {
    @ObservedObject var store: JournalStore
    @Binding var tags: [String]
    var title: String?
    @Environment(\.dismiss) private var dismiss
    @State private var selected: [String]
    init(store: JournalStore, tags: Binding<[String]>, title: String? = nil) {
        self.store = store
        self._tags = tags
        self.title = title
        _selected = State(initialValue: tags.wrappedValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("标签").font(.headline)
            ScrollView {
                SmartTagField(store: store, tags: $selected, title: title ?? "", autofocus: true) { result in
                    tags = result
                    dismiss()
                }
            }.frame(height: 240)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { tags = selected; dismiss() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }.padding(18).frame(width: 360).disabled(store.isReadOnly)
        .onExitCommand { dismiss() }
    }
}

struct TagSelectionButton: View {
    var context = ""
    @ObservedObject var store: JournalStore
    @Binding var tags: [String]
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: { MetadataSymbol(symbol: "#", active: !tags.isEmpty) }
            .buttonStyle(.plain).raisedOnHover(radius: 5)
            .help("标签").accessibilityLabel("标签")
            .popover(isPresented: $showing, arrowEdge: .bottom) { TagSelectionPopover(store: store, tags: $tags, title: context) }
            .holdsHoverActions(while: showing)
            .disabled(store.isReadOnly)
    }
}

struct TodoDraftTagButton: View {
    @ObservedObject var store: JournalStore
    @Binding var text: String

    var body: some View {
        TagSelectionButton(context: text, store: store, tags: Binding(get: { TagText.inlineTags(in: text) }, set: {
            text = TagText.replacingTags(in: text, with: $0)
        }))
    }
}

struct EntryMetadataButtons: View {
    @ObservedObject var store: JournalStore
    let log: DailyLogEntry
    let date: Date

    private var live: DailyLogEntry { store.entry(for: date).logs.first { $0.id == log.id } ?? log }

    var body: some View {
        HStack(spacing: 0) {
            TagSelectionButton(context: live.text, store: store, tags: Binding(get: { live.tags }, set: { tags in
                store.updateLogTags(add: tags, remove: live.tags.filter { old in !tags.contains { TagText.key($0) == TagText.key(old) } }, forLogs: [log.id])
            }))
            LinkPickerButton(store: store, current: live.taskID, allowsNone: !live.focus, contextTags: live.tags, pick: {
                store.setLogTask($0, forLog: log.id, on: date)
            }) { MetadataSymbol(symbol: "@", active: live.taskID != nil) }
                .raisedOnHover(radius: 5).help("选择关联的待办").accessibilityLabel("选择关联的待办")
            Button(action: chooseImages) {
                Image(systemName: "photo.badge.plus").font(.system(size: 11)).frame(width: 24, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Palette.muted)
            .raisedOnHover(radius: 5).help("添加图片").accessibilityLabel("添加图片")
        }.fixedSize().disabled(store.isReadOnly)
    }

    private func chooseImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.begin { [store, id = log.id] response in
            guard response == .OK else { return }
            let datas = panel.urls.compactMap { try? Data(contentsOf: $0) }
            ImageTools.importImages(datas, in: store, queue: store.imageImports(for: "inline:" + id.uuidString)) { names in
                store.addImages(names, toLog: id)
            }
        }
    }
}
