import XCTest
import ChalkKit
@testable import Chalk

/// M-8: the tab-close fade completion must rebuild from the NEWEST model
/// (`latestItems`), not from the `items` array the animating update captured.
/// A second update landing inside the 0.15s fade window used to be reverted
/// by the completion — closed tab resurrected, freshly opened tab hidden
/// until the next unrelated update.
final class HeaderTabStripTests: XCTestCase {
    private var window: NSWindow!
    private var strip: HeaderTabStrip!

    override func setUp() {
        super.setUp()
        // The animated close path is gated on `window != nil`, so the strip
        // must live in a real (hosted-test) window.
        window = NSWindow.hostedForTesting(frame: CGRect(x: 0, y: 0, width: 600, height: 44))
        strip = HeaderTabStrip(frame: CGRect(x: 0, y: 0, width: 600, height: 44))
        window.addSubview(strip)
        window.isHidden = false
    }

    override func tearDown() {
        strip.removeFromSuperview()
        window.isHidden = true
        window = nil
        strip = nil
        super.tearDown()
    }

    private func item(_ name: String, active: Bool = false) -> TabItem {
        TabItem(id: UUID(), name: name, isDirty: false, isActive: active, isPreview: false)
    }

    /// A close rebuilds the row in the same turn (docs/motion.md "Tab switch"): no fade stands
    /// between the model and the names on screen.
    func testCloseRebuildsTheRowAtOnce() {
        let a = item("a", active: true), b = item("b")
        strip.update([a, b])
        strip.update([a])
        XCTAssertEqual(strip.renderedTabIDsForTesting, [a.id])
    }

    func testAnUpdateRightAfterACloseIsTheOneRendered() {
        let a = item("a", active: true), b = item("b"), c = item("c")
        strip.update([a, b, c])
        strip.update([a, b])
        let d = item("d")
        strip.update([a, b, d])
        XCTAssertEqual(strip.renderedTabIDsForTesting, [a.id, b.id, d.id])
        // Nothing deferred may bring an older model back.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(strip.renderedTabIDsForTesting, [a.id, b.id, d.id])
    }

    func testTwoClosesInARowConvergeToTheLatest() {
        let a = item("a", active: true), b = item("b"), c = item("c")
        strip.update([a, b, c])
        strip.update([a, b])
        strip.update([a])
        XCTAssertEqual(strip.renderedTabIDsForTesting, [a.id])
    }
}
