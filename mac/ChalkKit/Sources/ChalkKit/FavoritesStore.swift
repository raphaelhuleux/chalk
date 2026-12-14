import Foundation

/// The app-wide Favorites: folders every window's Library lists first, plus the one new files are
/// saved into. One instance per process; keys sit outside `WindowLocations.keyPrefix`, so no
/// per-window sweep touches them.
public final class FavoritesStore {
    static let key = "chalk.favorites"
    static let saveFolderKey = "chalk.favorites.saveFolderID"

    private let store: LocationStore
    /// nil: held in memory only (`detached()`).
    private let defaults: UserDefaults?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        store = LocationStore(bookmarks: BookmarkStore(defaults: defaults, key: Self.key))
        saveFolderID = defaults.string(forKey: Self.saveFolderKey)
    }

    private init() {
        defaults = nil
        store = .detached()
    }

    /// For windows built outside the app (tests): nothing is read from or written to UserDefaults.
    public static func detached() -> FavoritesStore { FavoritesStore() }

    public func locations() -> [Location] { store.locations() }

    @discardableResult
    public func add(url: URL) -> Bool { store.add(url: url) }

    public func favorite(matching url: URL) -> Location? { store.location(matching: url) }

    /// Record ids are UUIDs, unique across this store and every window's, so a host can route a
    /// Location action by id alone.
    public func owns(id: String) -> Bool { locations().contains { $0.id == id } }

    public func reauthorize(id: String, with url: URL) { store.reauthorize(id: id, with: url) }

    /// Remove a favorite, and with it the save-folder choice when it pointed there.
    public func remove(id: String) {
        if saveFolderID == id { saveFolderID = nil }
        store.remove(id: id)
    }

    /// The record id of the favorite new files are saved into. Read live by the menus that show
    /// it, so a change needs no broadcast.
    public var saveFolderID: String? {
        didSet {
            guard let defaults else { return }
            if let saveFolderID { defaults.set(saveFolderID, forKey: Self.saveFolderKey) }
            else { defaults.removeObject(forKey: Self.saveFolderKey) }
        }
    }

    /// The folder new files are saved into: the save favorite while it grants access.
    public var saveDirectory: URL? {
        guard let id = saveFolderID,
              let location = locations().first(where: { $0.id == id }),
              !location.needsReauthorization else { return nil }
        return location.url
    }

    /// What a window's Library lists: favorites first (marked), then the window's own Locations
    /// that are not also favorites.
    public static func merged(favorites: [Location], window: [Location]) -> [Location] {
        let marked = favorites.map { location -> Location in
            var location = location
            location.isFavorite = true
            return location
        }
        let taken = Set(marked.filter { !$0.needsReauthorization }.map(\.url.fileIdentity))
        let rest = window.filter { $0.needsReauthorization || !taken.contains($0.url.fileIdentity) }
        return marked + rest
    }
}
