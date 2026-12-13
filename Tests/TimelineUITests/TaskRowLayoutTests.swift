import AppKit
import SwiftUI
import XCTest
import TimelineCore
@testable import Timeline

@MainActor
final class TaskRowLayoutTests: XCTestCase {
    func testTitleAndDragHandleShareTaskMenuWithoutShowingIt() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JournalStore(directory: directory)
        let item = try XCTUnwrap(store.addParsedTodo("Read #books", on: Date()))
        let focus = FocusSession()
        focus.store = store
        let host = NSHostingView(rootView:
            ManagedTaskRow(store: store, date: item.date, task: item.task, requestedEdit: .constant(nil), timeline: true)
                .environmentObject(WorkspaceInteraction())
                .environment(\.focusSession, focus)
                .frame(width: 400))
        let window = QuietWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 140),
                                 styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        window.contentView = host
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
            if let target = view as? T { return target }
            for child in view.subviews {
                if let target = find(type, in: child) { return target }
            }
            return nil
        }
        let title = try XCTUnwrap(find(InteractiveTaskText.self, in: host))
        let handle = try XCTUnwrap(find(TaskHandleView.self, in: host))
        let actions = title.menuItems
        XCTAssertEqual(actions.map(\.title), handle.rowMenu?().map(\.title))
        XCTAssertEqual(actions.first?.title, "编辑待办")
        XCTAssertTrue(actions.contains { $0.title == "开始专注" })
        XCTAssertTrue(actions.contains { $0.title == "打开工作板" })
        XCTAssertTrue(actions.last?.destructive == true)
        let priority = try XCTUnwrap(actions.firstIndex { $0.title == "优先级" })
        let submenu = try XCTUnwrap(NSMenu.make(actions).item(at: priority)?.submenu)
        XCTAssertEqual(submenu.numberOfItems, TaskPriority.allCases.count)
        let high = try XCTUnwrap(TaskPriority.allCases.firstIndex(of: .high))
        actions[priority].children[high].action()
        XCTAssertEqual(store.locate(item.id)?.task.priority, .high)
        XCTAssertFalse(RadialMenuController.shared.isOpen)
    }

    func testTaskRowLeavesRoomForTheTitle() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JournalStore(directory: directory)
        let day = Date()
        let focus = FocusSession()
        focus.store = store
        for (variant, text) in [
            ("tagged", "Read the paper #reading"),
            ("plain", "Read the paper"),
            ("multiline", "Read the paper and compare the results with the previous experiments #reading")
        ] {
            let task = try XCTUnwrap(store.addParsedTodo(text, on: day))
            for (width, scale) in [(400.0, 1.0), (400.0, 1.2), (520.0, 1.5)] {
                let view = ManagedTaskRow(store: store, date: task.date, task: task.task, requestedEdit: .constant(nil))
                    .environmentObject(WorkspaceInteraction())
                    .environment(\.focusSession, focus)
                    .environment(\.typography, AppTypography(scale: scale))
                    .frame(width: width)
                let host = NSHostingView(rootView: view)
                let window = QuietWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 140), styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                window.setContentSize(NSSize(width: width, height: host.fittingSize.height))
                host.layoutSubtreeIfNeeded()
                func titles(_ root: NSView) -> [InteractiveTaskText] {
                    (root as? InteractiveTaskText).map { [$0] } ?? root.subviews.flatMap(titles)
                }
                let title = try XCTUnwrap(titles(host).first)
                XCTAssertGreaterThan(title.bounds.width, 80)
                XCTAssertLessThan(host.fittingSize.height, variant == "multiline" ? 160 : 120)
                if variant == "plain" {
                    let titleFrame = title.convert(title.bounds, to: host)
                    XCTAssertEqual(titleFrame.midY, host.bounds.midY, accuracy: 1, "Untagged titles should be vertically centered")
                }
                if let destination = ProcessInfo.processInfo.environment["TIMELINE_ROW_SNAPSHOT"],
                   let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destination + "-\(variant)-\(Int(width))-\(Int(scale * 100)).png"))
                }
                window.contentView = nil
                window.close()
            }
        }
    }
}
