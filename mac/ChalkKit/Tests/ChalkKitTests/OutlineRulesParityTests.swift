import XCTest
@testable import ChalkKit

/// Runs `vscode/test/fixtures/outline-rules.json`, the cases the VS Code
/// extension's Chalk Outline also runs (`outline-rules-parity.test.ts`). A
/// badge, indent, fold-key or preselection change must land in both hosts,
/// and its case there.
final class OutlineRulesParityTests: XCTestCase {
    private struct Case: Decodable {
        var name: String
        var items: [OutlineItem]
        var badges: [String?]
        var indents: [Int]
        var keys: [String]
        var current: [[Int]]
    }

    private struct Fixture: Decodable { var cases: [Case] }

    private func loadCases() throws -> [Case] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../vscode/test/fixtures/outline-rules.json")
            .standardizedFileURL
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).cases
    }

    func testSharedCases() throws {
        let cases = try loadCases()
        XCTAssertGreaterThan(cases.count, 2)
        for c in cases {
            XCTAssertEqual(c.items.map(\.badge), c.badges, c.name)
            XCTAssertEqual(OutlinePalettePolicy.indentLevels(for: c.items), c.indents, c.name)
            XCTAssertEqual(OutlineFolding.keys(for: c.items), c.keys, c.name)
            for pair in c.current {
                XCTAssertEqual(
                    OutlinePalettePolicy.preselectedIndex(items: c.items, cursorLine: pair[0]), pair[1],
                    "\(c.name), cursor line \(pair[0])")
            }
        }
    }
}
