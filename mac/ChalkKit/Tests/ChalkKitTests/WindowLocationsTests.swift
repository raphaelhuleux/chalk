import XCTest
@testable import ChalkKit

final class WindowLocationsTests: XCTestCase {
    private var defaults: UserDefaults!
    private let legacy = try! JSONEncoder().encode(
        [LocationRecord(id: "old", name: "Notes", bookmark: Data([0x01]))])

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: "chalk-winloc-\(UUID().uuidString)"))
    }

    func testFirstWindowAfterUpdateInheritsTheLegacyList() {
        defaults.set(legacy, forKey: WindowLocations.legacyKey)
        let first = WindowLocations.store(forWindow: "A", isRestoredWindow: false, defaults: defaults)
        XCTAssertEqual(first.records().map(\.id), ["old"])
    }

    func testLaterNewWindowsStartEmpty() {
        defaults.set(legacy, forKey: WindowLocations.legacyKey)
        _ = WindowLocations.store(forWindow: "A", isRestoredWindow: false, defaults: defaults)
        let second = WindowLocations.store(forWindow: "B", isRestoredWindow: false, defaults: defaults)
        XCTAssertEqual(second.records(), [])
    }

    /// Every window open before the update keeps the folders it showed, whatever order they connect in.
    func testEveryRestoredWindowWithoutAListInheritsIt() {
        defaults.set(legacy, forKey: WindowLocations.legacyKey)
        _ = WindowLocations.store(forWindow: "A", isRestoredWindow: true, defaults: defaults)
        let b = WindowLocations.store(forWindow: "B", isRestoredWindow: true, defaults: defaults)
        XCTAssertEqual(b.records().map(\.id), ["old"])
    }

    func testAWindowKeepsItsOwnListAcrossRelaunch() throws {
        defaults.set(legacy, forKey: WindowLocations.legacyKey)
        let a = WindowLocations.store(forWindow: "A", isRestoredWindow: false, defaults: defaults)
        a.remove(id: "old")
        let again = WindowLocations.store(forWindow: "A", isRestoredWindow: true, defaults: defaults)
        XCTAssertEqual(again.records(), [], "an emptied list must not re-inherit the legacy one")
    }

    func testDiscardForgetsTheWindowsList() {
        _ = WindowLocations.store(forWindow: "A", isRestoredWindow: false, defaults: defaults)
        WindowLocations.discard(windows: ["A"], defaults: defaults)
        XCTAssertNil(defaults.object(forKey: WindowLocations.key(forWindow: "A")))
    }

    func testNoLegacyListMeansEmpty() {
        let a = WindowLocations.store(forWindow: "A", isRestoredWindow: true, defaults: defaults)
        XCTAssertEqual(a.records(), [])
    }

    /// A list no restorable window owns is a leak from a process that died before journaling it.
    /// Only the sweeping shell's own ids are swept: another shell's lists share the domain.
    func testDiscardAllKeepsTheNamedWindowsOtherShellsAndTheLegacyList() {
        defaults.set(legacy, forKey: WindowLocations.legacyKey)
        _ = WindowLocations.store(forWindow: "mac-live", isRestoredWindow: false, defaults: defaults)
        _ = WindowLocations.store(forWindow: "mac-dead", isRestoredWindow: false, defaults: defaults)
        _ = WindowLocations.store(forWindow: "scene-other", isRestoredWindow: false, defaults: defaults)
        WindowLocations.discardAll(except: ["mac-live"], idPrefix: "mac-", defaults: defaults)
        XCTAssertNotNil(defaults.object(forKey: WindowLocations.key(forWindow: "mac-live")))
        XCTAssertNil(defaults.object(forKey: WindowLocations.key(forWindow: "mac-dead")))
        XCTAssertNotNil(defaults.object(forKey: WindowLocations.key(forWindow: "scene-other")),
                        "another shell's list is not this shell's to sweep")
        XCTAssertNotNil(defaults.data(forKey: WindowLocations.legacyKey), "the legacy list is read-only")
    }

    /// The first AppKit launch over a Catalyst install: the Catalyst windows' lists, keyed by
    /// scene sessions no AppKit window can restore, seed the first window, once.
    func testTheOtherShellsListsSeedTheFirstWindowOnce() throws {
        let a=[LocationRecord(id: "one", name: "One", bookmark: Data([1]))]
        let b=[LocationRecord(id: "two", name: "Two", bookmark: Data([2])), LocationRecord(id: "one", name: "One", bookmark: Data([1]))]
        defaults.set(try JSONEncoder().encode(a), forKey: WindowLocations.key(forWindow: "scene-A"))
        defaults.set(try JSONEncoder().encode(b), forKey: WindowLocations.key(forWindow: "scene-B"))
        XCTAssertFalse(WindowLocations.hasAnyList(withIDPrefix: "mac-", defaults: defaults))
        let inherited = WindowLocations.records(ofWindowsNotPrefixed: "mac-", defaults: defaults)
        XCTAssertEqual(inherited.map(\.id), ["one", "two"], "deduplicated by id, in key order")
        WindowLocations.seedIfAbsent(window: "mac-first", with: inherited, defaults: defaults)
        let store = WindowLocations.store(forWindow: "mac-first", isRestoredWindow: false, defaults: defaults)
        XCTAssertEqual(store.records().map(\.id), ["one", "two"])
        XCTAssertTrue(WindowLocations.hasAnyList(withIDPrefix: "mac-", defaults: defaults))
        // Seeding never overwrites a list that exists.
        WindowLocations.seedIfAbsent(window: "mac-first", with: [], defaults: defaults)
        XCTAssertEqual(store.records().map(\.id), ["one", "two"])
    }

    /// Closing every window deletes this shell's lists but never the other shell's: the
    /// next new window must still start empty.
    func testOtherShellSeedDoesNotRerunAfterEveryWindowClosed() throws {
        let a = [LocationRecord(id: "one", name: "One", bookmark: Data([1]))]
        defaults.set(try JSONEncoder().encode(a), forKey: WindowLocations.key(forWindow: "scene-A"))
        WindowLocations.seedFromOtherShellOnce(window: "mac-first", idPrefix: "mac-", defaults: defaults)
        XCTAssertEqual(WindowLocations.store(forWindow: "mac-first", isRestoredWindow: false, defaults: defaults)
            .records().map(\.id), ["one"])
        WindowLocations.discard(windows: ["mac-first"], defaults: defaults)
        XCTAssertFalse(WindowLocations.hasAnyList(withIDPrefix: "mac-", defaults: defaults))
        WindowLocations.seedFromOtherShellOnce(window: "mac-second", idPrefix: "mac-", defaults: defaults)
        XCTAssertNil(defaults.object(forKey: WindowLocations.key(forWindow: "mac-second")))
    }

    /// An install whose AppKit windows were seeded before the flag existed is not seeded again.
    func testOtherShellSeedSkipsAnInstallThatAlreadyHasThisShellsLists() throws {
        let a = [LocationRecord(id: "one", name: "One", bookmark: Data([1]))]
        defaults.set(try JSONEncoder().encode(a), forKey: WindowLocations.key(forWindow: "scene-A"))
        defaults.set(Data("[]".utf8), forKey: WindowLocations.key(forWindow: "mac-old"))
        WindowLocations.seedFromOtherShellOnce(window: "mac-new", idPrefix: "mac-", defaults: defaults)
        XCTAssertNil(defaults.object(forKey: WindowLocations.key(forWindow: "mac-new")))
    }

    /// Closing the last window and opening a new one (Dock click, relaunch) keeps the folders.
    func testTheLastClosedWindowsListSeedsTheNextNewWindowOnce() {
        let a = WindowLocations.store(forWindow: "mac-A", isRestoredWindow: false, defaults: defaults)
        defaults.set(legacy, forKey: WindowLocations.key(forWindow: "mac-A"))
        XCTAssertEqual(a.records().map(\.id), ["old"])
        WindowLocations.retire(window: "mac-A", defaults: defaults)
        XCTAssertNil(defaults.object(forKey: WindowLocations.key(forWindow: "mac-A")))

        WindowLocations.seedFromLastClosed(window: "mac-B", defaults: defaults)
        let b = WindowLocations.store(forWindow: "mac-B", isRestoredWindow: false, defaults: defaults)
        XCTAssertEqual(b.records().map(\.id), ["old"])

        WindowLocations.seedFromLastClosed(window: "mac-C", defaults: defaults)
        let c = WindowLocations.store(forWindow: "mac-C", isRestoredWindow: false, defaults: defaults)
        XCTAssertEqual(c.records(), [], "the retired list is consumed by the first new window")
    }

    func testTheRetiredListSurvivesTheSweep() {
        defaults.set(legacy, forKey: WindowLocations.key(forWindow: "mac-A"))
        WindowLocations.retire(window: "mac-A", defaults: defaults)
        WindowLocations.discardAll(except: [], idPrefix: "mac-", defaults: defaults)
        XCTAssertNotNil(defaults.data(forKey: WindowLocations.lastClosedKey))
    }

    func testSeedingFromTheRetiredListNeverOverwritesAList() {
        defaults.set(legacy, forKey: WindowLocations.key(forWindow: "mac-A"))
        WindowLocations.retire(window: "mac-A", defaults: defaults)
        defaults.set(Data("[]".utf8), forKey: WindowLocations.key(forWindow: "mac-B"))
        WindowLocations.seedFromLastClosed(window: "mac-B", defaults: defaults)
        XCTAssertEqual(WindowLocations.store(forWindow: "mac-B", isRestoredWindow: true, defaults: defaults).records(), [])
    }
}

final class ExternalOpenRoutingTests: XCTestCase {
    func testFolderAlreadyShownComesForward() {
        let roots = [["/a"], ["/b", "/c"]]
        XCTAssertEqual(ExternalOpenRouting.windowShowing(folder: "/c", windowRoots: roots), 1)
        XCTAssertNil(ExternalOpenRouting.windowShowing(folder: "/c/sub", windowRoots: roots))
    }

    func testFileGoesToTheWindowWhoseFolderContainsIt() {
        let roots = [["/notes"], ["/papers"]]
        XCTAssertEqual(ExternalOpenRouting.windowContaining(file: "/papers/x.tex", windowRoots: roots), 1)
        XCTAssertNil(ExternalOpenRouting.windowContaining(file: "/other/x.md", windowRoots: roots))
    }

    func testDeepestRootWins() {
        let roots = [["/work"], ["/work/paper"]]
        XCTAssertEqual(
            ExternalOpenRouting.windowContaining(file: "/work/paper/main.tex", windowRoots: roots), 1)
    }

    func testTiesGoToTheFrontmostWindow() {
        let roots = [["/work"], ["/work"]]
        XCTAssertEqual(ExternalOpenRouting.windowContaining(file: "/work/a.md", windowRoots: roots), 0)
    }

    func testSiblingWithSharedPrefixIsNotInside() {
        XCTAssertNil(ExternalOpenRouting.windowContaining(file: "/notes2/a.md", windowRoots: [["/notes"]]))
    }

}
