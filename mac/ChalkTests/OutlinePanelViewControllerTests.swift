import XCTest
import ChalkKit
@testable import Chalk

@MainActor
final class OutlinePanelViewControllerTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        for window in windows { dismantleHostedSidebar(window) }
        windows = []
        super.tearDown()
    }

    private func heading(_ title: String, level: Int = 1, line: Int) -> OutlineItem {
        OutlineItem(kind: .heading, level: level, title: title, line: line, calloutType: nil, number: nil)
    }

    private func hosted(_ existing: OutlinePanelViewController? = nil)
        -> (NSWindow, OutlinePanelViewController) {
        let vc = existing ?? OutlinePanelViewController()
        let window = NSWindow.hostedForTesting(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        window.rootViewController = vc
        window.isHidden = false
        vc.view.layoutSubtreeIfNeeded()
        windows.append(window)
        return (window, vc)
    }

    private var three: [OutlineItem] { [heading("A", line: 1), heading("B", line: 10), heading("C", line: 20)] }

    /// The document-header artboard's sample: a level-1 title, level-2
    /// sections, level-3 subsections.
    private var tree: [OutlineItem] {
        [heading("Outline demo", level: 1, line: 1),
         heading("Setup", level: 2, line: 5),
         heading("Requirements", level: 3, line: 9),
         heading("Method", level: 2, line: 13)]
    }

    // MARK: - Stats footer

    func testFooterShowsWordsAndCharacters() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1,
                                       stats: DocumentStats(words: 12, characters: 40)))
        XCTAssertEqual(vc.statsTextForTesting, "12 words\n40 characters")
    }

    func testFooterCountsTheSelectionAgainstTheTotal() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1,
                                       stats: DocumentStats(words: 12, characters: 40, selectionWords: 3)))
        XCTAssertEqual(vc.statsTextForTesting, "3 of 12 words\n40 characters")
    }

    func testFooterSingularAndHiddenWithoutStats() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: [], cursorLine: 1,
                                       stats: DocumentStats(words: 1, characters: 1)))
        XCTAssertEqual(vc.statsTextForTesting, "1 word\n1 character")
        vc.setSnapshot(OutlineSnapshot(items: [], cursorLine: 1))
        XCTAssertNil(vc.statsTextForTesting, "no document, no footer")
    }

    func testSnapshotSelectsTheCaretsSection() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 12))
        XCTAssertEqual(vc.selectedRowForTesting, 1)
    }

    func testCaretMoveAloneMovesTheSelectionWithoutReloading() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 12))
        let reloads = vc.reloadCountForTesting
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 25))
        XCTAssertEqual(vc.reloadCountForTesting, reloads)
        XCTAssertEqual(vc.selectedRowForTesting, 2)
    }

    func testChangedItemsReload() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1))
        let reloads = vc.reloadCountForTesting
        vc.setSnapshot(OutlineSnapshot(items: three + [heading("D", line: 30)], cursorLine: 1))
        XCTAssertEqual(vc.reloadCountForTesting, reloads + 1)
    }

    func testClickJumpsToTheRowsLine() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1))
        var jumped: [Int] = []
        vc.onJump = { jumped.append($0) }
        vc.jumpToRowForTesting(2)
        XCTAssertEqual(jumped, [20])
    }

    func testEmptySnapshotShowsTheEmptyState() {
        let (_, vc) = hosted()
        vc.setSnapshot(.empty)
        XCTAssertTrue(vc.isEmptyStateVisibleForTesting)
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1))
        XCTAssertFalse(vc.isEmptyStateVisibleForTesting)
    }

    /// The panel is chrome, like the Library: it paints the chrome tone, not
    /// the editor's paper, so the two side columns read as one system.
    func testPanelPaintsTheChromeBackground() {
        let (_, vc) = hosted()
        XCTAssertTrue(vc.view is ChromeToneView)
    }

    /// The panel keeps the document it outlines (the fold key), and keeps a
    /// name set before the view loads.
    func testPanelKeepsTheDocumentName() {
        let vc = OutlinePanelViewController()
        vc.setDocumentName("outline-demo.md")
        let (_, hostedVC) = hosted(vc)
        XCTAssertEqual(hostedVC.documentNameForTesting, "outline-demo.md")
        hostedVC.setDocumentName("notes.tex")
        XCTAssertEqual(hostedVC.documentNameForTesting, "notes.tex")
    }

    /// No header: the list starts on the floor its host reports, and never
    /// above the Library's fallback padding (full screen reports 0).
    func testListStartsOnTheReportedFloor() {
        let (window, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1))
        vc.listTopProvider = { 52 }
        vc.view.needsLayout = true
        window.layoutIfNeeded()
        vc.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(vc.listTopForTesting, 52, accuracy: 0.5)

        vc.listTopProvider = { 0 }
        vc.view.needsLayout = true
        vc.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(vc.listTopForTesting, SidebarViewController.treeTopPadding, accuracy: 0.5)
    }

    /// Windowed, the strip above the list carries the panel's title, wholly
    /// above the list. In full screen the list rises into the band, and the
    /// title stands down rather than sit on the first row.
    func testTitleFillsTheStripAboveTheList() throws {
        let (window, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1))
        vc.listTopProvider = { 52 }
        vc.view.needsLayout = true
        window.layoutIfNeeded()
        vc.view.layoutSubtreeIfNeeded()
        let title = try XCTUnwrap(vc.titleFrameForTesting, "windowed, the title shows")
        XCTAssertLessThanOrEqual(title.maxY, vc.listTopForTesting)

        vc.listTopProvider = { 0 }
        vc.view.needsLayout = true
        vc.view.layoutSubtreeIfNeeded()
        XCTAssertNil(vc.titleFrameForTesting, "full screen, the title stands down")
    }

    /// Nesting shows as tree guides: one hairline per ancestor level, so a
    /// level-3 heading carries two, a level-2 one, the title none.
    func testRowsCarryOneGuidePerAncestorLevel() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 1))
        vc.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(vc.guideCountForTesting(row: 0), 0)
        XCTAssertEqual(vc.guideCountForTesting(row: 1), 1)
        XCTAssertEqual(vc.guideCountForTesting(row: 2), 2)
        XCTAssertEqual(vc.guideCountForTesting(row: 3), 1)
    }

    /// Rows match the Library's, so the two side lists share one rhythm.
    func testRowsMatchTheLibraryRowHeight() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: three, cursorLine: 1))
        XCTAssertEqual(vc.tableViewForTesting.rowHeight, ChalkMetrics.sidebarRowHeight, accuracy: 0.5)
    }

    // MARK: - Folding

    /// tree = Outline demo / Setup / Requirements / Method: the title and
    /// Setup have nested items, so only they carry a chevron.
    func testOnlyRowsWithNestedItemsFold() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 1))
        vc.view.layoutSubtreeIfNeeded()
        XCTAssertEqual((0..<4).map { vc.isFoldableForTesting(row: $0) }, [true, true, false, false])
    }

    func testFoldingHidesTheSubtreeAndUnfoldingBringsItBack() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 1))
        vc.toggleFoldForTesting(row: 1)
        XCTAssertEqual(vc.rowCountForTesting, 3, "Requirements folds into Setup")
        var jumped: [Int] = []
        vc.onJump = { jumped.append($0) }
        vc.jumpToRowForTesting(2)
        XCTAssertEqual(jumped, [13], "row 2 is now Method")
        vc.toggleFoldForTesting(row: 1)
        XCTAssertEqual(vc.rowCountForTesting, 4)
    }

    /// The caret inside a folded section selects the folded heading.
    func testACaretInAFoldedSectionSelectsTheFold() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 1))
        vc.toggleFoldForTesting(row: 1)
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 10))
        XCTAssertEqual(vc.selectedRowForTesting, 1)
    }

    /// Folds survive an edit that moves every line, and belong to their
    /// document: another tab starts unfolded, and coming back restores them.
    func testFoldsSurviveEditsAndFollowTheDocument() {
        let (_, vc) = hosted()
        vc.setDocumentName("a.md", key: "/a.md")
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 1))
        vc.toggleFoldForTesting(row: 0)
        XCTAssertEqual(vc.rowCountForTesting, 1)

        let shifted = tree.map {
            OutlineItem(kind: $0.kind, level: $0.level, title: $0.title, line: $0.line + 3,
                        calloutType: nil, number: nil)
        }
        vc.setSnapshot(OutlineSnapshot(items: shifted, cursorLine: 1))
        XCTAssertEqual(vc.rowCountForTesting, 1, "typing above the fold keeps it")

        vc.setDocumentName("b.md", key: "/b.md")
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 1))
        XCTAssertEqual(vc.rowCountForTesting, 4)

        vc.setDocumentName("a.md", key: "/a.md")
        vc.setSnapshot(OutlineSnapshot(items: shifted, cursorLine: 1))
        XCTAssertEqual(vc.rowCountForTesting, 1)
    }

    /// ⌥-click folds the whole branch, so unfolding the top later shows
    /// Setup still folded.
    func testOptionClickFoldsTheBranch() {
        let (_, vc) = hosted()
        vc.setSnapshot(OutlineSnapshot(items: tree, cursorLine: 1))
        vc.toggleFoldForTesting(row: 0, recursive: true)
        XCTAssertEqual(vc.rowCountForTesting, 1)
        vc.toggleFoldForTesting(row: 0)
        XCTAssertEqual(vc.rowCountForTesting, 3, "Setup stays folded over Requirements")
    }
}
