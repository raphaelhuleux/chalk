import XCTest
import ChalkKit
@testable import Chalk

/// Cmd+Z reaches the Library's file undo the way the menu sends it: `undo:` up
/// the responder chain from whatever holds the keyboard.
@MainActor
final class SidebarUndoRoutingTests: XCTestCase {
    private var sidebar: SidebarViewController!
    private var window: NSWindow!
    private var root: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("chalk-undo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "hello".write(to: root.appendingPathComponent("draft.tex"), atomically: true, encoding: .utf8)
        let location = Location(id: "test", name: "Root", url: root)
        sidebar = SidebarViewController()
        sidebar.locationsProvider = { [location] }
        window = NSWindow.hostedForTesting(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        window.rootViewController = sidebar
        window.isHidden = false
        sidebar.reload()
    }

    override func tearDownWithError() throws {
        window.isHidden = true
        window = nil
        sidebar = nil
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    private func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path)
    }

    func testMenuUndoFromTheFocusedTreeRestoresATrashedFile() throws {
        try XCTSkipUnless(canTrash(in: root), "this sandbox refuses trashItem")
        let node = FileNode(url: root.appendingPathComponent("draft.tex"), name: "draft.tex", isDirectory: false)
        awaitFileWork(on: sidebar) { sidebar.moveToTrash(node) }
        XCTAssertFalse(exists("draft.tex"))
        XCTAssertTrue(window.firstResponder === sidebar.outlineView, "the trash focuses the tree")
        let responder = try XCTUnwrap(window.firstResponder)
        awaitFileWork(on: sidebar) {
            XCTAssertTrue(responder.tryToPerform(NSSelectorFromString("undo:"), with: nil), "something on the chain takes undo:")
        }
        XCTAssertTrue(exists("draft.tex"), "Cmd+Z from the tree brings it back")
    }

    func testMenuUndoTrashesANewFolder() throws {
        try XCTSkipUnless(canTrash(in: root), "this sandbox refuses trashItem")
        awaitFileWork(on: sidebar) { sidebar.createFolderForTesting(in: root) }
        XCTAssertTrue(exists("Untitled Folder"))
        let responder = try XCTUnwrap(window.firstResponder)
        awaitFileWork(on: sidebar) {
            XCTAssertTrue(responder.tryToPerform(NSSelectorFromString("undo:"), with: nil))
        }
        XCTAssertFalse(exists("Untitled Folder"), "Cmd+Z takes the new folder away")
        XCTAssertTrue(exists("draft.tex"))
    }
}
