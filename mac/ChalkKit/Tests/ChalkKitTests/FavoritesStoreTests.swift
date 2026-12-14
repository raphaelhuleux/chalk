import XCTest
@testable import ChalkKit

final class FavoritesStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var root: URL!
    private var notes: URL!
    private var papers: URL!

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: "chalk-favorites-\(UUID().uuidString)"))
        root = FileManager.default.temporaryDirectory.appendingPathComponent("chalk-fav-\(UUID().uuidString)")
        notes = root.appendingPathComponent("Notes")
        papers = root.appendingPathComponent("Papers")
        for url in [notes!, papers!] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func favorites() -> FavoritesStore { FavoritesStore(defaults: defaults) }

    func testFavoritesPersistAcrossStores() {
        XCTAssertTrue(favorites().add(url: notes))
        XCTAssertEqual(favorites().locations().map(\.name), ["Notes"])
    }

    func testAddingAFavoriteTwiceKeepsOne() {
        let store = favorites()
        store.add(url: notes)
        store.add(url: notes)
        XCTAssertEqual(store.locations().count, 1)
    }

    func testSaveDirectoryIsTheChosenFavorite() throws {
        let store = favorites()
        store.add(url: notes)
        store.add(url: papers)
        XCTAssertNil(store.saveDirectory)
        store.saveFolderID = try XCTUnwrap(store.favorite(matching: papers)?.id)
        XCTAssertEqual(favorites().saveDirectory?.fileIdentity, papers.fileIdentity, "persisted")
    }

    func testRemovingTheSaveFavoriteClearsTheChoice() throws {
        let store = favorites()
        store.add(url: notes)
        let id = try XCTUnwrap(store.favorite(matching: notes)?.id)
        store.saveFolderID = id
        store.remove(id: id)
        XCTAssertNil(store.saveFolderID)
        XCTAssertTrue(store.locations().isEmpty)
    }

    func testMergedListsFavoritesFirstAndHidesTheirWindowDuplicates() {
        let favorite = Location(id: "f", name: "Notes", url: notes)
        let sameFolder = Location(id: "w1", name: "Notes", url: notes)
        let other = Location(id: "w2", name: "Papers", url: papers)
        let merged = FavoritesStore.merged(favorites: [favorite], window: [sameFolder, other])
        XCTAssertEqual(merged.map(\.id), ["f", "w2"])
        XCTAssertEqual(merged.map(\.isFavorite), [true, false])
    }

    func testADetachedStoreNeverTouchesDefaults() {
        let store = FavoritesStore.detached()
        store.add(url: notes)
        store.saveFolderID = store.locations().first?.id
        XCTAssertNotNil(store.saveDirectory)
        XCTAssertTrue(favorites().locations().isEmpty)
        XCTAssertNil(favorites().saveFolderID)
    }
}
