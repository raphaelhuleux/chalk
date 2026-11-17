import XCTest
@testable import ChalkKit

/// The font pickers' CSS values: the family is the user's, so it is quoted and
/// escaped for a CSS string, and nil (Theme Default) is empty, which removes the
/// page's variable.
final class EditorFontTests: XCTestCase {
    func testNilAndEmptyAreThemeDefault() {
        XCTAssertEqual(EditorFont.textCSSValue(nil), "")
        XCTAssertEqual(EditorFont.codeCSSValue(""), "")
    }

    func testFamilyIsQuotedWithAGenericFallback() {
        XCTAssertEqual(EditorFont.textCSSValue("Iowan Old Style"), #""Iowan Old Style", system-ui"#)
        XCTAssertEqual(EditorFont.codeCSSValue("JetBrains Mono"), #""JetBrains Mono", monospace"#)
    }

    func testQuotesAndBackslashesAreEscaped() {
        XCTAssertEqual(EditorFont.textCSSValue(#"A "B" \C"#), #""A \"B\" \\C", system-ui"#)
    }
}
