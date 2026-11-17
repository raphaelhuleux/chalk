import XCTest
import ChalkKit
@testable import Chalk

/// A tab's name opens as a text field (double-click, the context menu, Cmd+N): Return and Tab
/// commit, a refused name stays open, Esc and an empty field keep the old name, and a click
/// away keeps a valid name. The field lies exactly over the label, so opening it moves no text.
///
/// The keys are sent as the field editor's commands, which is where AppKit routes them.
@MainActor
final class TabInlineRenameTests: XCTestCase {
    private var window: NSWindow!
    private var strip: HeaderTabStrip!
    private var renames: [(UUID, String)] = []
    private var accepts = true
    private var ended: [Bool] = []

    override func setUp() {
        super.setUp()
        window = NSWindow.hostedForTesting(frame: CGRect(x: 0, y: 0, width: 800, height: 46))
        strip = HeaderTabStrip(frame: CGRect(x: 0, y: 0, width: 800, height: 46))
        strip.onRename = { [weak self] id, name in
            self?.renames.append((id, name))
            return self?.accepts ?? false
        }
        strip.onRenameEnded = { [weak self] returnsFocus in self?.ended.append(returnsFocus) }
        window.addSubview(strip)
        window.isHidden = false
    }

    override func tearDown() {
        strip.removeFromSuperview()
        window.isHidden = true
        window = nil
        strip = nil
        renames = []
        ended = []
        accepts = true
        super.tearDown()
    }

    private func item(_ name: String, active: Bool = false, renamable: Bool = true) -> TabItem {
        TabItem(id: UUID(), name: name, isDirty: false, isActive: active, isPreview: false,
                isRenamable: renamable)
    }

    private func show(_ items: [TabItem]) {
        strip.update(items)
        window.layoutIfNeeded()
        strip.layoutSubtreeIfNeeded()
    }

    private func editor(_ id: UUID) throws -> NSTextView {
        let field = try XCTUnwrap(strip.renameFieldForTesting(id), "the field is open")
        return try XCTUnwrap(field.currentEditor() as? NSTextView, "the field has the keyboard")
    }

    private func type(_ text: String, in id: UUID) throws {
        let editor = try editor(id)
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    private func press(_ command: Selector, in id: UUID) throws {
        try editor(id).doCommand(by: command)
    }

    // MARK: Opening

    func testOpensWithTheBaseNameSelected() throws {
        let a = item("draft.tex", active: true)
        show([a])
        XCTAssertTrue(strip.beginRename(a.id))
        XCTAssertEqual(strip.editingTabID, a.id)
        XCTAssertEqual(strip.renameFieldForTesting(a.id)?.stringValue, "draft.tex")
        XCTAssertEqual(try editor(a.id).selectedRange(), NSRange(location: 0, length: 5))
    }

    func testATabThatCannotBeRenamedNeverOpens() {
        let a = item("outside.md", active: true, renamable: false)
        show([a])
        XCTAssertFalse(strip.beginRename(a.id))
        XCTAssertNil(strip.renameFieldForTesting(a.id))
        XCTAssertNil(strip.editingTabID)
    }

    /// The field's text lands on the label's: opening it moves nothing.
    func testTheFieldTextSitsOnTheLabelText() throws {
        for active in [true, false] {
            let a = item("notes.md", active: active), b = item("other.md", active: !active)
            show([a, b])
            XCTAssertTrue(strip.beginRename(a.id))
            window.layoutIfNeeded()
            strip.layoutSubtreeIfNeeded()
            let label = try XCTUnwrap(strip.labelViewForTesting(a.id) as? TabLabelView)
            let fieldGlyph = try XCTUnwrap(firstGlyphInWindow(of: editor(a.id)))
            let labelGlyph = try XCTUnwrap(firstGlyphInWindow(of: label))
            XCTAssertEqual(fieldGlyph.minX, labelGlyph.minX, accuracy: 0.5, "active: \(active)")
            XCTAssertEqual(fieldGlyph.minY, labelGlyph.minY, accuracy: 0.5, "active: \(active)")
            try press(#selector(NSResponder.cancelOperation(_:)), in: a.id)
        }
    }

    // MARK: Committing

    func testReturnCommitsAndHandsTheKeyboardBack() throws {
        let a = item("draft.tex", active: true)
        show([a])
        strip.beginRename(a.id)
        try type("paper.tex", in: a.id)
        try press(#selector(NSResponder.insertNewline(_:)), in: a.id)
        XCTAssertEqual(renames.map(\.1), ["paper.tex"])
        XCTAssertEqual(renames.first?.0, a.id)
        XCTAssertNil(strip.renameFieldForTesting(a.id))
        XCTAssertNil(strip.editingTabID)
        XCTAssertEqual(ended, [true])
    }

    func testTabCommitsLikeReturn() throws {
        let a = item("Untitled", active: true)
        show([a])
        strip.beginRename(a.id)
        try type("notes", in: a.id)
        try press(#selector(NSResponder.insertTab(_:)), in: a.id)
        XCTAssertEqual(renames.map(\.1), ["notes"])
        XCTAssertNil(strip.renameFieldForTesting(a.id))
        XCTAssertEqual(ended, [true])
    }

    func testARefusedNameKeepsTheFieldAndItsText() throws {
        let a = item("draft.tex", active: true)
        show([a])
        strip.beginRename(a.id)
        accepts = false
        try type("taken.tex", in: a.id)
        try press(#selector(NSResponder.insertNewline(_:)), in: a.id)
        XCTAssertEqual(renames.count, 1)
        XCTAssertEqual(strip.renameFieldForTesting(a.id)?.stringValue, "taken.tex")
        XCTAssertEqual(strip.editingTabID, a.id)
        XCTAssertEqual(ended, [])
    }

    func testEscapeKeepsTheOldName() throws {
        let a = item("draft.tex", active: true)
        show([a])
        strip.beginRename(a.id)
        try type("paper.tex", in: a.id)
        try press(#selector(NSResponder.cancelOperation(_:)), in: a.id)
        XCTAssertTrue(renames.isEmpty)
        XCTAssertNil(strip.renameFieldForTesting(a.id))
        XCTAssertEqual(ended, [true])
    }

    /// An emptied field means "no name": the old one stays, nothing is refused.
    func testReturnOnAnEmptyFieldKeepsTheOldName() throws {
        let a = item("Untitled 2", active: true)
        show([a])
        strip.beginRename(a.id)
        try type("", in: a.id)
        try press(#selector(NSResponder.insertNewline(_:)), in: a.id)
        XCTAssertTrue(renames.isEmpty)
        XCTAssertNil(strip.renameFieldForTesting(a.id))
    }

    func testLosingTheKeyboardCommitsAValidName() throws {
        let a = item("draft.tex", active: true)
        show([a])
        strip.beginRename(a.id)
        try type("paper.tex", in: a.id)
        window.makeFirstResponder(nil)
        XCTAssertEqual(renames.map(\.1), ["paper.tex"])
        XCTAssertNil(strip.renameFieldForTesting(a.id))
        XCTAssertEqual(ended, [false], "a click away already moved the keyboard")
    }

    func testLosingTheKeyboardDropsARefusedName() throws {
        let a = item("draft.tex", active: true)
        show([a])
        strip.beginRename(a.id)
        accepts = false
        try type("taken.tex", in: a.id)
        window.makeFirstResponder(nil)
        XCTAssertNil(strip.renameFieldForTesting(a.id), "never trapped in the field")
        XCTAssertEqual(ended, [false])
    }

    /// A press on another tab ends the edit as a click away does.
    func testPressingAnotherTabCommits() throws {
        let a = item("draft.tex", active: true), b = item("other.md")
        show([a, b])
        strip.beginRename(a.id)
        try type("paper.tex", in: a.id)
        strip.tabPressDidBegin(b.id)
        strip.tabPressDidEnd()
        XCTAssertEqual(renames.map(\.1), ["paper.tex"])
        XCTAssertNil(strip.editingTabID)
    }

    // MARK: Model updates while typing

    /// A rebuild would destroy the field: updates wait for it to close.
    func testUpdatesWhileTypingWaitForTheFieldToClose() throws {
        let a = item("draft.tex", active: true)
        show([a])
        strip.beginRename(a.id)
        try type("pap", in: a.id)
        let dirty = TabItem(id: a.id, name: "draft.tex", isDirty: true, isActive: true,
                            isPreview: false, isRenamable: true)
        let b = item("new.md")
        strip.update([dirty, b])
        XCTAssertEqual(strip.renderedTabIDsForTesting, [a.id], "parked while the field is open")
        XCTAssertEqual(strip.renameFieldForTesting(a.id)?.stringValue, "pap")

        try press(#selector(NSResponder.cancelOperation(_:)), in: a.id)
        XCTAssertEqual(strip.renderedTabIDsForTesting, [a.id, b.id], "replayed on close")
    }

    func testOpeningAnotherFieldClosesTheFirst() throws {
        let a = item("a.md", active: true), b = item("b.md")
        show([a, b])
        strip.beginRename(a.id)
        try type("c.md", in: a.id)
        XCTAssertTrue(strip.beginRename(b.id))
        XCTAssertEqual(renames.map(\.1), ["c.md"])
        XCTAssertEqual(strip.editingTabID, b.id)
    }

    // MARK: Geometry

    /// Where the first glyph is drawn, in window coordinates. The label draws its string from
    /// its own origin with no padding; the field editor lays out through its own text container.
    private func firstGlyphInWindow(of view: NSView) -> CGRect? {
        if let text = view as? NSTextView,
           let layout = text.layoutManager, let container = text.textContainer {
            layout.ensureLayout(for: container)
            let rect = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: container)
                .offsetBy(dx: text.textContainerOrigin.x, dy: text.textContainerOrigin.y)
            return text.convert(rect, to: nil)
        }
        guard let label = view as? TabLabelView, label.attributedText.length > 0 else { return nil }
        let storage = NSTextStorage(attributedString: label.attributedText)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 10_000, height: 1_000))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: container)
        return label.convert(rect, to: nil)
    }
}
