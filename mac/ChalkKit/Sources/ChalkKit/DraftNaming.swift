import Foundation

/// Session-only titles for unsaved draft tabs. Numbers come from open drafts
/// only, so closing one reclaims its number; the filename is chosen at save.
public enum DraftNaming {
    /// The lowest free title given the titles of the drafts already open.
    public static func nextUntitledTitle(existing: [String]) -> String {
        let taken = Set(existing)
        return FileNaming.uniqueName(base: "Untitled", ext: nil, isTaken: taken.contains)
    }

    /// The draft title a typed name sets, or nil when it is unusable. The
    /// draft's own extension is dropped, since the save panel adds it back.
    public static func title(fromTyped typed: String, fileExtension: String) -> String? {
        var name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = "." + fileExtension
        if name.count > suffix.count, name.lowercased().hasSuffix(suffix.lowercased()) {
            name = String(name.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
        }
        switch FileNaming.validateRename(name, current: "") {
        case nil: return name
        case .unchanged?: return name // unreachable with an empty `current`
        case .empty?, .containsSlash?, .hidden?: return nil
        }
    }
}
