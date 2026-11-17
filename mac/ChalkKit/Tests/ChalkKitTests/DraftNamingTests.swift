import XCTest
@testable import ChalkKit

/// Session-only draft titles: lowest free "Untitled" / "Untitled N", numbers
/// reclaimed when a draft closes (nothing ever consulted on disk).
final class DraftNamingTests: XCTestCase {
    func testFirstDraftIsUntitled() {
        XCTAssertEqual(DraftNaming.nextUntitledTitle(existing: []), "Untitled")
    }

    func testSecondDraftIsUntitled2() {
        XCTAssertEqual(DraftNaming.nextUntitledTitle(existing: ["Untitled"]), "Untitled 2")
    }

    func testThirdDraftIsUntitled3() {
        XCTAssertEqual(DraftNaming.nextUntitledTitle(existing: ["Untitled", "Untitled 2"]),
                       "Untitled 3")
    }

    func testClosedDraftNumberIsReclaimed() {
        // "Untitled" was closed while "Untitled 2" stayed open.
        XCTAssertEqual(DraftNaming.nextUntitledTitle(existing: ["Untitled 2"]), "Untitled")
    }

    func testGapIsFilledBeforeExtending() {
        XCTAssertEqual(DraftNaming.nextUntitledTitle(existing: ["Untitled", "Untitled 3"]),
                       "Untitled 2")
    }

    func testUnrelatedTitlesAreIgnored() {
        XCTAssertEqual(DraftNaming.nextUntitledTitle(existing: ["Notes.md", "Untitled.md"]),
                       "Untitled")
    }
}

/// A name typed into a draft tab's inline field.
final class DraftTitleFromTypedTests: XCTestCase {
    func testPlainNameIsKept() {
        XCTAssertEqual(DraftNaming.title(fromTyped: "  notes ", fileExtension: "md"), "notes")
    }

    func testOwnExtensionIsDropped() {
        XCTAssertEqual(DraftNaming.title(fromTyped: "notes.md", fileExtension: "md"), "notes")
        XCTAssertEqual(DraftNaming.title(fromTyped: "Paper.TEX", fileExtension: "tex"), "Paper")
    }

    func testOtherDotsStay() {
        XCTAssertEqual(DraftNaming.title(fromTyped: "v1.2", fileExtension: "md"), "v1.2")
        XCTAssertEqual(DraftNaming.title(fromTyped: "a.tex", fileExtension: "md"), "a.tex")
    }

    func testBareExtensionIsRefused() {
        XCTAssertNil(DraftNaming.title(fromTyped: ".md", fileExtension: "md"))
    }

    func testInvalidNamesAreRefused() {
        XCTAssertNil(DraftNaming.title(fromTyped: "   ", fileExtension: "md"))
        XCTAssertNil(DraftNaming.title(fromTyped: "a/b", fileExtension: "md"))
        XCTAssertNil(DraftNaming.title(fromTyped: ".hidden", fileExtension: "md"))
    }
}
