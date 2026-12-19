import XCTest
import ChalkKit
@testable import Chalk

/// A palette whose content lands a frame after it opens (the outline palette's
/// bridge round trip) holds its reveal: the overlay is live, so the field takes
/// the keyboard at once, but it stays transparent until the content is in, so
/// the card never grows out of its empty state mid-fade.
@MainActor
final class PaletteRevealHoldTests: XCTestCase {
    private func pump(_ seconds: TimeInterval = 0.3) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private func mountedHost() -> (PaletteOverlayHost, NSTextField, NSWindow) {
        let window = NSWindow.hostedForTesting(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let root = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView = root
        window.isHidden = false
        let content = FlippedView()
        let field = NSTextField()
        field.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(field)
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            field.widthAnchor.constraint(equalToConstant: 200),
        ])
        let host = PaletteOverlayHost()
        host.mount(in: root, content: content, onBackdropTap: {})
        return (host, field, window)
    }

    func testAHeldRevealTakesTheKeyboardButStaysTransparentUntilReleased() {
        let (host, field, window) = mountedHost()
        defer { dismantleHostedSidebar(window) }

        host.present(holdingReveal: true)
        pump()
        XCTAssertTrue(host.isVisible)
        XCTAssertEqual(host.backdrop.alphaValue, 0, "nothing shows before the content is in")
        XCTAssertTrue(window.makeFirstResponder(field), "the held overlay still takes the keyboard")

        host.releaseReveal()
        pump()
        XCTAssertEqual(host.backdrop.alphaValue, 1, "released, the overlay shows")
    }

    func testAReleaseAfterDismissalShowsNothing() {
        let (host, _, window) = mountedHost()
        defer { dismantleHostedSidebar(window) }

        host.present(holdingReveal: true)
        host.dismiss()
        host.releaseReveal() // a fetch or the hold limit landing late
        pump()
        XCTAssertFalse(host.isVisible)
        XCTAssertTrue(host.backdrop.isHidden, "a late release must not resurrect a closed palette")
    }

    /// Hosted: the outline palette opens even when no snapshot ever lands.
    func testTheOutlinePaletteRevealsWithinTheHoldLimitWithoutASnapshot() {
        let host = ChromeMatrixHost()
        defer { host.restoreAndDismantle() }
        let state = UIState(window: .windowed, sidebar: .hidden, mode: .normal, appearance: .light)
        let root = host.makeRoot(for: state)
        host.settleToFixedPoint(root, state: state)

        root.cmdToggleOutline()
        pump(RootSplitViewController.outlineRevealHoldLimit + 0.3)
        XCTAssertTrue(root.isOutlineVisibleForTesting)
        XCTAssertEqual(root.outlineBackdropAlphaForTesting, 1, "the hold limit reveals the palette")
    }

    /// A reopen during the close's fade-out shows at once and stays shown: the fade
    /// still in flight must not play on to transparent.
    func testAReopenDuringTheFadeOutStaysVisible() {
        let (host, _, window) = mountedHost()
        defer { dismantleHostedSidebar(window) }

        host.present()
        host.dismiss()
        host.present()
        XCTAssertEqual(host.backdrop.alphaValue, 1)
        XCTAssertNil(host.backdrop.layer?.animationKeys(), "the fade-out is cancelled")
        pump()
        XCTAssertFalse(host.backdrop.isHidden)
        XCTAssertEqual(host.backdrop.alphaValue, 1)
    }

    /// A quick toggle, well under a third of a second, is a real close, not a duplicate.
    func testAQuickSecondPressClosesEitherPalette() {
        let host = ChromeMatrixHost()
        defer { host.restoreAndDismantle() }
        let state = UIState(window: .windowed, sidebar: .hidden, mode: .normal, appearance: .light)
        let root = host.makeRoot(for: state)
        host.settleToFixedPoint(root, state: state)

        root.cmdQuickOpen()
        pump(0.15)
        root.cmdQuickOpen()
        XCTAssertFalse(root.isQuickOpenVisibleForTesting, "a second ⌘O 150 ms later closes Quick Open")

        pump(0.15)
        root.cmdToggleOutline()
        pump(0.15)
        root.cmdToggleOutline()
        XCTAssertFalse(root.isOutlineVisibleForTesting, "a second ⌘P 150 ms later closes the outline")
    }
}
