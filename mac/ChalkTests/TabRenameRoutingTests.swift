import XCTest
import ChalkKit
@testable import Chalk

/// What a name typed into a tab does: a draft takes it as its title (and the save panel proposes
/// it), a Library file moves on disk through the Library's own `moveFile`, and a file outside the
/// window's folders is never offered for renaming.
@MainActor
final class TabRenameRoutingTests: XCTestCase {
    private var window: NSWindow!
    private var root: RootSplitViewController!
    private var dir: URL!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TabRenameRouting-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        window = NSWindow.hostedForTesting(frame: CGRect(x: 0, y: 0, width: 1200, height: 800))
        root = RootSplitViewController()
        root.motionPolicyForTesting = .instant
        window.rootViewController = root
        window.isHidden = false
        root.setLibraryLocationsForTesting([dir])
        settle()
    }

    override func tearDown() {
        window.isHidden = true
        window.rootViewController = nil
        window = nil
        root = nil
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func settle() {
        for _ in 0..<3 {
            window.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
    }

    private func items() -> [TabItem] { root.tabStripsForTesting.flatMap(\.currentItems) }

    private func write(_ name: String, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? dir).appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    // MARK: Drafts

    func testADraftTakesTheTypedNameWithoutItsExtension() throws {
        let id = root.editor.newFile(focusingEditor: false)
        XCTAssertTrue(root.renameTabForTesting(id: id, to: "Chapter 1.\(Preferences.defaultFileType.fileExtension)"))
        XCTAssertEqual(items().first { $0.id == id }?.name, "Chapter 1")
    }

    func testADraftRefusesAnUnusableName() {
        let id = root.editor.newFile(focusingEditor: false)
        let before = items().first { $0.id == id }?.name
        XCTAssertFalse(root.renameTabForTesting(id: id, to: "a/b"))
        XCTAssertFalse(root.renameTabForTesting(id: id, to: ".hidden"))
        XCTAssertEqual(items().first { $0.id == id }?.name, before)
    }

    func testDraftsAreRenamable() {
        let id = root.editor.newFile(focusingEditor: false)
        XCTAssertEqual(items().first { $0.id == id }?.isRenamable, true)
    }

    /// Cmd+N opens the new draft's name for typing in its row.
    func testNewFileOpensTheNameField() {
        root.cmdNewFile()
        settle()
        let strip = root.tabStripsForTesting.first { $0.editingTabID != nil }
        XCTAssertNotNil(strip, "a row has its name field open")
        let id = strip?.editingTabID
        XCTAssertEqual(items().first { $0.id == id }?.isActive, true, "on the new draft")
        if let strip, let id { strip.renameFieldForTesting(id)?.abortEditing() }
    }

    // MARK: Files

    func testALibraryFileMovesOnDiskAndTheTabFollows() throws {
        let url = try write("draft.md")
        root.editor.open(url: url)
        settle()
        let id = try XCTUnwrap(items().first { $0.name == "draft.md" }?.id)
        XCTAssertEqual(items().first { $0.id == id }?.isRenamable, true)

        awaitFileWork(on: root.sidebarForTesting) {
            XCTAssertTrue(root.renameTabForTesting(id: id, to: "notes.md"))
        }
        settle()

        let moved = dir.appendingPathComponent("notes.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        guard case .file(let now)? = root.editor.renameTarget(id: id) else {
            return XCTFail("the tab still shows a file")
        }
        XCTAssertEqual(now.lastPathComponent, "notes.md")
        XCTAssertEqual(items().first { $0.id == id }?.name, "notes.md")
        XCTAssertEqual(items().first { $0.id == id }?.isPreview, false, "naming a file keeps it")
    }

    func testATakenNameIsRefusedAndNothingMoves() throws {
        let url = try write("draft.md")
        _ = try write("taken.md")
        root.editor.open(url: url)
        settle()
        let id = try XCTUnwrap(items().first { $0.name == "draft.md" }?.id)
        XCTAssertFalse(root.renameTabForTesting(id: id, to: "taken.md"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testTheUnchangedNameIsAcceptedAsANoOp() throws {
        let url = try write("draft.md")
        root.editor.open(url: url)
        settle()
        let id = try XCTUnwrap(items().first { $0.name == "draft.md" }?.id)
        XCTAssertTrue(root.renameTabForTesting(id: id, to: " draft.md "))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    /// The sandbox holds no write access to the folder of a file opened from Finder.
    func testAFileOutsideTheWindowsFoldersIsNotRenamable() throws {
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("TabRenameOutside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let url = try write("loose.md", in: outside)
        root.editor.open(url: url)
        settle()
        XCTAssertEqual(items().first { $0.name == "loose.md" }?.isRenamable, false)
    }
}

/// The save panel proposes a renamed draft's name. Unhosted, so no panel is presented
/// (as in `DraftSaveFileTypeTests`).
final class RenamedDraftSaveTests: XCTestCase {
    func testTheSavePanelProposesTheTypedName() throws {
        let editor = EditorContainerViewController()
        editor.loadViewIfNeeded()
        let id = editor.newFile()
        XCTAssertTrue(editor.renameDraft(id: id, to: "Chapter 1"))
        editor.save()
        let file = try XCTUnwrap(editor.pendingDraftSaveFileForTesting)
        XCTAssertEqual(file.deletingPathExtension().lastPathComponent, "Chapter 1")
    }
}
