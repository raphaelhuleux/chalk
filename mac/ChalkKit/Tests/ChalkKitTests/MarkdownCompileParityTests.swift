import XCTest
@testable import ChalkKit

/// Runs `vscode/test/fixtures/markdown-compile.json`, the cases the VS Code
/// extension's Markdown planner and log parser also run
/// (`markdown-compile-parity.test.ts`). A rule change must land in both, and
/// its case there.
final class MarkdownCompileParityTests: XCTestCase {
    private struct Step: Decodable, Equatable {
        var tool: String
        var args: [String]
    }

    private struct Staged: Decodable, Equatable {
        var fileName: String
        var contents: String
    }

    private struct PlanCase: Decodable {
        struct Settings: Decodable {
            var compiler: String?
            var pdfEngine: String?
            var defaultHeader: String?
        }
        var name: String
        var file: String
        var source: String
        var settings: Settings?
        var tools: [String]
        var steps: [Step]?
        var pdf: String?
        var staged: Staged?
        var noteCount: Int?
        var missingTool: String?
        var unsupported: Bool?
    }

    private struct Issue: Decodable {
        var severity: String
        var file: String?
        var line: Int?
        var message: String
    }

    private struct LogCase: Decodable {
        var name: String
        var markdown: Bool
        var log: String
        var issues: [Issue]
    }

    private struct Fixture: Decodable {
        var plans: [PlanCase]
        var logs: [LogCase]
    }

    private func load() throws -> Fixture {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../vscode/test/fixtures/markdown-compile.json")
            .standardizedFileURL
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    func testSharedPlanCases() throws {
        let cases = try load().plans
        XCTAssertGreaterThan(cases.count, 10)
        for c in cases {
            let compiler = try XCTUnwrap(MarkdownCompilerChoice(rawValue: c.settings?.compiler ?? "automatic"), c.name)
            let settings = CompileSettings(pandocPdfEngine: c.settings?.pdfEngine ?? "xelatex",
                                           markdownCompiler: compiler,
                                           defaultMarkdownHeader: c.settings?.defaultHeader)
            let result = CompilePlanner.job(for: URL(fileURLWithPath: c.file), source: c.source,
                                            settings: settings, available: c.tools.contains)
            switch result {
            case let .failure(.unsupportedFile(name)):
                XCTAssertEqual(c.unsupported, true, "\(c.name): unsupported \(name)")
            case let .failure(.missingTool(tool, _)):
                XCTAssertEqual(tool, c.missingTool, c.name)
            case let .success(job):
                XCTAssertNil(c.missingTool, c.name)
                XCTAssertNil(c.unsupported, c.name)
                guard case let .steps(steps) = job.plan else { XCTFail("\(c.name): expected steps"); continue }
                XCTAssertEqual(steps.map { Step(tool: $0.tool, args: $0.arguments) }, c.steps, c.name)
                XCTAssertEqual(job.pdf.path, c.pdf, c.name)
                XCTAssertEqual(job.staged.map { Staged(fileName: $0.fileName, contents: $0.contents) }, c.staged, c.name)
                XCTAssertEqual(job.notes.count, c.noteCount ?? 0, "\(c.name): \(job.notes)")
            }
        }
    }

    func testSharedLogCases() throws {
        let cases = try load().logs
        XCTAssertGreaterThan(cases.count, 5)
        for c in cases {
            let expected = c.issues.map {
                CompileIssue(severity: $0.severity == "error" ? .error : .warning, file: $0.file, line: $0.line, message: $0.message)
            }
            XCTAssertEqual(CompileLog.issues(in: c.log, markdown: c.markdown), expected, c.name)
        }
    }
}
