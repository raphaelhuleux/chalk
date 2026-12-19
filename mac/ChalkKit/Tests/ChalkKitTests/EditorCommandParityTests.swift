import XCTest
@testable import ChalkKit

/// `EditorCommand` against packages/editor-core/test/fixtures/editor-commands.json,
/// the file editor-core's `EDITOR_COMMANDS` is also tested against
/// (editor-commands.test.ts): a command added on one side only fails here or there.
final class EditorCommandParityTests: XCTestCase {
    private struct Entry: Decodable {
        var name: String
        var languages: [String]
    }

    private struct Fixture: Decodable { var commands: [Entry] }

    private func loadEntries() throws -> [Entry] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../packages/editor-core/test/fixtures/editor-commands.json")
            .standardizedFileURL
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).commands
    }

    func testNamesAndOrderMatchTheFixture() throws {
        let entries = try loadEntries()
        XCTAssertGreaterThan(entries.count, 20)
        XCTAssertEqual(EditorCommand.allCases.map(\.rawValue), entries.map(\.name))
    }

    func testLanguagesMatchTheFixture() throws {
        for entry in try loadEntries() {
            let command = try XCTUnwrap(EditorCommand(rawValue: entry.name))
            XCTAssertEqual(command.languages, Set(entry.languages.compactMap(EditorLanguage.init(rawValue:))),
                           entry.name)
        }
    }

    func testLevelLookups() {
        XCTAssertEqual(EditorCommand.heading(0), .bodyText)
        XCTAssertEqual(EditorCommand.heading(3), .heading3)
        XCTAssertNil(EditorCommand.heading(7))
        XCTAssertEqual(EditorCommand.foldLevel(6), .foldLevel6)
        XCTAssertNil(EditorCommand.foldLevel(0))
    }
}

final class EditorCommandRouteTests: XCTestCase {
    func testAKeyPressOutsideTheEditorGoesBackWhateverTheLanguage() {
        XCTAssertEqual(EditorCommand.moveUp.route(keyPress: true, editorFocused: false, language: .md), .handBack)
        XCTAssertEqual(EditorCommand.zoomIn.route(keyPress: true, editorFocused: false, language: .tex), .handBack)
        XCTAssertEqual(EditorCommand.bold.route(keyPress: true, editorFocused: false, language: nil), .handBack)
    }

    func testAClickRunsInTheEditorWhenItsLanguageHasTheCommand() {
        XCTAssertEqual(EditorCommand.bold.route(keyPress: false, editorFocused: false, language: .tex), .run)
        XCTAssertEqual(EditorCommand.checklist.route(keyPress: false, editorFocused: true, language: .md), .run)
        XCTAssertEqual(EditorCommand.checklist.route(keyPress: false, editorFocused: true, language: .tex), .none)
        XCTAssertEqual(EditorCommand.bold.route(keyPress: false, editorFocused: false, language: nil), .none)
    }

    /// A key the focused page left alone reaches the menu: it runs (or greys) like a click.
    func testAKeyTheFocusedEditorLeftAloneRunsLikeAClick() {
        XCTAssertEqual(EditorCommand.fold.route(keyPress: true, editorFocused: true, language: .md), .run)
        XCTAssertEqual(EditorCommand.fold.route(keyPress: true, editorFocused: true, language: .tex), .none)
    }
}
