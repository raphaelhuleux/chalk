import XCTest
import ChalkKit
@testable import Chalk

/// docs/motion.md "Sidebar show/hide", the testable half. The slide itself is
/// visual; what a test can pin is the order of the covered flip (nothing
/// changes in the turn of the ask; the one reflow lands before the motion,
/// with the content held where the old text stood; the chips move only with
/// the slide), the guaranteed start under a dead snapshotter, that a rapid
/// re-toggle lands the slide in flight and discards its late answers, and
/// that the settled layout is the layout a fresh root shows.
///
/// These tests run the REAL animated lane (`motionPolicyForTesting` stays
/// `.system`), so each one waits out the `motionSidebar` clock plus the
/// gate's backstops; the injected snapshotter/paint-gate seams keep the async
/// half deterministic.
@MainActor
final class SidebarSlideContractTests: XCTestCase {
    private var host: ChromeMatrixHost!

    /// Same pin as the transition matrix: fresh comparisons need the same
    /// sidebar width on both roots (the host restores the real value).
    private static let pinnedSidebarWidth: CGFloat = 300

    override func setUp() {
        super.setUp()
        host = ChromeMatrixHost()
        Preferences.sidebarWidth = Self.pinnedSidebarWidth
    }

    override func tearDown() {
        host.restoreAndDismantle()
        host = nil
        super.tearDown()
    }

    private var hiddenState: UIState {
        UIState(window: .windowed, sidebar: .hidden, mode: .normal, appearance: .light)
    }

    private var shownState: UIState {
        UIState(window: .windowed, sidebar: .shown, mode: .normal, appearance: .light)
    }

    /// A settled root with the Library hidden, on the animated lane.
    private func makeRoot() -> RootSplitViewController {
        let root = host.makeRoot(for: hiddenState)
        host.settleToFixedPoint(root, state: hiddenState)
        return root
    }

    private func makeShownRoot() -> RootSplitViewController {
        let root = host.makeRoot(for: shownState)
        host.settleToFixedPoint(root, state: shownState)
        return root
    }

    /// Pump the runloop until `done`, or fail past `seconds`.
    private func pump(upTo seconds: TimeInterval, until done: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: seconds)
        while !done(), Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
    }

    private func pumpUntilSettled(_ root: RootSplitViewController, seconds: TimeInterval = 3.0) {
        pump(upTo: seconds) {
            !root.isSidebarTransitionInFlightForTesting
                && !root.editorForTesting.isContentFlipInFlightForTesting
        }
    }

    /// Wait for the flip's reflow: the frames final, the content held.
    private func pumpUntilPlaced(_ root: RootSplitViewController) {
        pump(upTo: 2.0) { root.editorForTesting.isContentSlidingForTesting }
    }

    private func isSliding(_ view: NSView) -> Bool {
        view.layer?.animation(forKey: CALayer.chalkSlideKey) != nil
    }

    /// Instant snapshot/paint seams: the gate runs in full, with no
    /// dependency on a real web process's timing.
    private func injectFastSettle(on root: RootSplitViewController) {
        root.sidebarSnapshotterForTesting = { done in
            DispatchQueue.main.async { done(nil) }
        }
        root.sidebarPaintGateForTesting = { ready in
            DispatchQueue.main.async { ready() }
        }
    }

    // MARK: - the slide must move the Library, and only the Library

    /// The transform that slides the Library must not stand on a view that
    /// also hosts the editor.
    func testTheSlideTransformDoesNotStandOnTheEditor() throws {
        let root = makeShownRoot()
        let editorView = root.editorForTesting.view
        XCTAssertFalse(editorView.isDescendant(of: root.sidebarColumnForTesting),
                       "the slide transforms this view; the editor must not be inside it")
        XCTAssertTrue(root.sidebarForTesting.view.isDescendant(of: root.sidebarColumnForTesting))
    }

    /// The chips move with the slide, not before it: a layout pass between
    /// the ask and the motion measures a divider that has not moved yet, and
    /// one mid-slide measures a still-tiled column. Neither may post.
    func testALayoutPassMidHideDoesNotRepostTheDivider() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled,
                      "Reduce Motion routes to the instant branch")
        let root = makeShownRoot()
        injectFastSettle(on: root)
        let resting = root.stripLeadingInsetForTesting
        XCTAssertGreaterThan(resting, 0, "precondition: the chips sit past the divider")

        root.cmdToggleSidebar()
        root.view.needsLayout = true
        root.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(root.stripLeadingInsetForTesting, resting, accuracy: 0.5,
                       "nothing moves in the turn of the ask")

        pump(upTo: 2.0) { root.stripLeadingInsetForTesting < 0.5 }
        XCTAssertEqual(root.stripLeadingInsetForTesting, 0, accuracy: 0.5,
                       "the target is posted when the slide starts")
        XCTAssertTrue(root.isSidebarTransitionInFlightForTesting, "posted at the START of the motion")
        root.view.needsLayout = true
        root.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(root.stripLeadingInsetForTesting, 0, accuracy: 0.5,
                       "a layout pass the slide owns re-posted the divider")

        pumpUntilSettled(root)
        XCTAssertEqual(root.stripLeadingInsetForTesting, 0, accuracy: 0.5)
    }

    /// During an animated hide the Library keeps its frame and slides on its
    /// layer, while the editor has already taken the column's room.
    func testAnimatedHideSlidesTheLibraryOverTheWidenedEditor() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled,
                      "Reduce Motion routes to the instant branch")
        let root = makeShownRoot()
        injectFastSettle(on: root)
        let editorView = root.editorForTesting.view
        let before = root.view.convert(editorView.bounds, from: editorView)
        XCTAssertGreaterThan(before.minX, 0, "precondition: the editor starts past the Library")

        root.cmdToggleSidebar()
        pumpUntilPlaced(root)
        let during = root.view.convert(editorView.bounds, from: editorView)
        XCTAssertEqual(during.minX, 0, accuracy: 0.5,
                       "the reflow gives the editor the Library's room before the motion")
        XCTAssertTrue(root.isSidebarVisible, "the Library stays up for its slide out")
        XCTAssertFalse(root.sidebarColumnForTesting.isHidden)
        XCTAssertTrue(isSliding(root.sidebarColumnForTesting), "the Library column is what slides")

        pumpUntilSettled(root)
    }

    // MARK: - the hide lane's end state

    /// The ANIMATED hide must land in the same state the instant hide does.
    func testAnimatedHideLeavesTheSameStateTheInstantHideDoes() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled,
                      "Reduce Motion routes to the instant branch")
        let root = makeShownRoot()
        injectFastSettle(on: root)
        XCTAssertTrue(root.isSidebarVisible, "precondition: the Library is showing")

        root.cmdToggleSidebar()
        pumpUntilSettled(root)

        XCTAssertFalse(root.isSidebarVisible, "the animated hide must actually hide the Library")
        XCTAssertNil(root.chromeLayout(for: hiddenState).libraryPanel)
        XCTAssertFalse(isSliding(root.sidebarColumnForTesting), "the slide leaves nothing on the column")
        XCTAssertFalse(root.editorForTesting.isContentSlidingForTesting,
                       "the slide leaves nothing on the content")
    }

    /// And the Library must come back afterwards.
    func testShowAfterAnAnimatedHideBringsTheLibraryBack() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled,
                      "Reduce Motion routes to the instant branch")
        let root = makeShownRoot()
        injectFastSettle(on: root)

        root.cmdToggleSidebar()          // hide
        pumpUntilSettled(root)
        root.cmdToggleSidebar()          // show again
        pumpUntilSettled(root)

        XCTAssertTrue(root.isSidebarVisible, "the Library must come back after an animated hide")
        XCTAssertNotNil(root.chromeLayout(for: shownState).libraryPanel)
    }

    // MARK: - The order of the flip

    func testTheReflowLandsBeforeTheMotionWithTheContentHeld() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled,
                      "Reduce Motion routes to the instant branch; the order is about the animated lane")
        let root = makeRoot()
        injectFastSettle(on: root)
        let boundsBefore = root.editorForTesting.contentViewBoundsForTesting

        root.applyTransitionForTesting(.sidebar(true))

        // Same turn: the old pixels are still being asked for, so nothing on
        // screen may have changed yet.
        XCTAssertFalse(root.isSidebarVisible, "the placement waits for the cover")
        XCTAssertEqual(root.editorForTesting.contentViewBoundsForTesting.size.width,
                       boundsBefore.size.width, accuracy: 0.5,
                       "the surface must not reflow before its pixels are captured")
        XCTAssertEqual(root.stripLeadingInsetForTesting, 0, accuracy: 0.5,
                       "the chips wait for the slide")
        XCTAssertTrue(root.isSidebarTransitionInFlightForTesting)

        // The reflow: frames final, the Library and the text drawn back where
        // they came from.
        pumpUntilPlaced(root)
        XCTAssertTrue(root.isSidebarVisible, "the placement snaps in the reflow, before the motion")
        XCTAssertLessThan(root.editorForTesting.contentViewBoundsForTesting.size.width,
                          boundsBefore.size.width - 1,
                          "the one reflow is the surface taking its final width")
        XCTAssertLessThan(root.editorForTesting.contentFlipOffsetForTesting, 0,
                          "the narrower layout starts where the old text stood, leading of its place")
        XCTAssertTrue(isSliding(root.sidebarColumnForTesting), "the Library starts off screen and slides in")

        pumpUntilSettled(root)
        XCTAssertFalse(root.editorForTesting.isContentFlipInFlightForTesting,
                       "the slide must end released")
        XCTAssertFalse(root.editorForTesting.isContentSlidingForTesting)
        XCTAssertGreaterThan(root.stripLeadingInsetForTesting, 0, "the chips rode the slide to the divider")
    }

    // MARK: - One reflow, onto the fresh layout

    func testTheFlipReflowsExactlyOnceOntoTheFreshLayout() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled)
        let shown = hiddenState.applying(.sidebar(true))
        // Fresh oracle FIRST: building it re-points the host window's root.
        let freshRoot = host.makeRoot(for: shown)
        freshRoot.motionPolicyForTesting = .instant
        host.settleToFixedPoint(freshRoot, state: shown)
        let fresh = freshRoot.chromeLayout(for: shown)

        let root = makeRoot()
        injectFastSettle(on: root)
        let flipsBefore = root.editorForTesting.contentFlipCountForTesting

        root.applyTransitionForTesting(.sidebar(true))
        pumpUntilSettled(root)
        host.settleToFixedPoint(root, state: shown)

        XCTAssertEqual(root.editorForTesting.contentFlipCountForTesting, flipsBefore + 1,
                       "one transition, one reflow")

        let reached = root.chromeLayout(for: shown)
        func expectClose(_ name: String, _ a: CGRect, _ b: CGRect) {
            XCTAssertTrue(abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1
                            && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1,
                          "\(name): reached=\(a) fresh=\(b); the slide must land on the fresh layout")
        }
        expectClose("editorContent", reached.editorContent, fresh.editorContent)
        expectClose("band", reached.band, fresh.band)
        expectClose("tabStrip", reached.tabStrip, fresh.tabStrip)
        expectClose("footerPill", reached.footerPill, fresh.footerPill)
        switch (reached.libraryPanel, fresh.libraryPanel) {
        case let (a?, b?): expectClose("libraryPanel", a, b)
        case (nil, nil): XCTFail("the shown state must have a Library panel")
        default: XCTFail("libraryPanel: reached=\(String(describing: reached.libraryPanel)) fresh=\(String(describing: fresh.libraryPanel))")
        }
        XCTAssertEqual(reached.reserveTop, fresh.reserveTop, accuracy: 1.0)
        XCTAssertEqual(reached.editorRestingTop, fresh.editorRestingTop, accuracy: 1.0)
    }

    // MARK: - Guaranteed start

    func testDeadSnapshotterStillSlidesOnTheBackstop() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled)
        let root = makeRoot()
        // A snapshotter that never answers: the pre-armed backstop must still
        // run the reflow and the slide, uncovered.
        root.sidebarSnapshotterForTesting = { _ in }
        root.sidebarPaintGateForTesting = { ready in
            DispatchQueue.main.async { ready() }
        }

        root.applyTransitionForTesting(.sidebar(true))
        pumpUntilSettled(root)

        XCTAssertTrue(root.isSidebarVisible,
                      "a dead snapshotter must degrade to an uncovered slide, never a stuck toggle")
        XCTAssertFalse(root.isSidebarTransitionInFlightForTesting,
                       "the transition must fully wind down on its backstops")
        XCTAssertFalse(root.editorForTesting.isContentSlidingForTesting)
    }

    func testDeadPaintGateStillSlidesOnTheBackstop() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled)
        let root = makeRoot()
        root.sidebarSnapshotterForTesting = { done in DispatchQueue.main.async { done(nil) } }
        root.sidebarPaintGateForTesting = { _ in }

        root.applyTransitionForTesting(.sidebar(true))
        pumpUntilSettled(root)

        XCTAssertTrue(root.isSidebarVisible)
        XCTAssertFalse(root.isSidebarTransitionInFlightForTesting)
    }

    // MARK: - Rapid re-toggle

    func testRapidReToggleLandsTheFirstSlideAndDiscardsItsLateAnswer() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled)
        let root = makeRoot()
        var held: [(NSImage?) -> Void] = []
        root.sidebarSnapshotterForTesting = { done in held.append(done) }
        root.sidebarPaintGateForTesting = { ready in
            DispatchQueue.main.async { ready() }
        }
        let flipsBefore = root.editorForTesting.contentFlipCountForTesting

        // Slide 1 (show) has asked for its snapshot, which we hold hostage.
        root.applyTransitionForTesting(.sidebar(true))
        XCTAssertEqual(held.count, 1, "slide 1 must have asked for its snapshot")
        XCTAssertFalse(root.isSidebarVisible, "nothing is placed while the snapshot is out")

        // Slide 2 (hide) lands slide 1 on its target at once and owns the
        // surface from here.
        root.applyTransitionForTesting(.sidebar(false))
        XCTAssertTrue(root.isSidebarVisible, "the canceled show lands shown; the hide starts from there")
        XCTAssertEqual(held.count, 2, "slide 2 asks for its own snapshot")

        // The hostage answers LATE: the canceled gate must discard it rather
        // than reflow into slide 2.
        held[0](nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        XCTAssertEqual(root.editorForTesting.contentFlipCountForTesting, flipsBefore,
                       "a stale snapshot answer must not run a reflow")

        pumpUntilSettled(root)
        XCTAssertFalse(root.isSidebarTransitionInFlightForTesting)
        XCTAssertFalse(root.editorForTesting.isContentFlipInFlightForTesting)
        XCTAssertFalse(root.isSidebarVisible)
        XCTAssertEqual(root.editorForTesting.contentFlipCountForTesting, flipsBefore + 1,
                       "slide 2 reflows once, on its backstop; nothing else may")
    }

    /// A second press mid-slide reverses the slide's target, whatever
    /// placement it has reached.
    func testTogglingTwiceInARowEndsWhereItStarted() throws {
        try XCTSkipIf(TestAccessibility.isReduceMotionEnabled)
        let root = makeRoot()
        injectFastSettle(on: root)

        root.cmdToggleSidebar()
        root.cmdToggleSidebar()
        pumpUntilSettled(root)

        XCTAssertFalse(root.isSidebarVisible, "show then hide is hidden")
        XCTAssertNil(root.chromeLayout(for: hiddenState).libraryPanel)
    }

    // MARK: - The divider drag

    /// Dragging the divider resizes the column live and persists the width on
    /// release, within the resizable range.
    func testDraggingTheDividerPersistsTheWidth() throws {
        let root = makeShownRoot()
        XCTAssertFalse(root.sidebarResizeGripIsHiddenForTesting, "the grip shows with the Library")
        XCTAssertEqual(root.sidebarResizeGripFrameForTesting.midX, Self.pinnedSidebarWidth, accuracy: 1,
                       "the grip straddles the divider")
        root.resizeSidebarForTesting(to: 340)
        XCTAssertEqual(root.chromeLayout(for: shownState).libraryPanel?.width ?? -1, 340, accuracy: 1)
        XCTAssertEqual(Preferences.sidebarWidth, 340, accuracy: 1)
        root.resizeSidebarForTesting(to: 10)
        XCTAssertEqual(Preferences.sidebarWidth, Preferences.sidebarWidthRange.lowerBound, accuracy: 1,
                       "the drag clamps to the range")
        root.applyTransitionForTesting(.sidebar(false))
        pumpUntilSettled(root)
        XCTAssertTrue(root.sidebarResizeGripIsHiddenForTesting, "no Library, no grip")
    }
}
