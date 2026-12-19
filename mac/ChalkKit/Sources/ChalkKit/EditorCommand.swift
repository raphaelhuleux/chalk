import Foundation

/// An editor command the shell runs by name: the Format menu and View → Folding.
///
/// Mirrors `EDITOR_COMMANDS` in packages/editor-core/src/editor/editor-commands.ts
/// (same raw values, order and languages); both sides test against
/// packages/editor-core/test/fixtures/editor-commands.json.
public enum EditorCommand: String, CaseIterable, Codable, Sendable, Equatable {
    case bold
    case italic
    case inlineMath = "inline-math"
    case displayMath = "display-math"
    case environment
    case bodyText = "body-text"
    case heading1 = "heading-1"
    case heading2 = "heading-2"
    case heading3 = "heading-3"
    case heading4 = "heading-4"
    case heading5 = "heading-5"
    case heading6 = "heading-6"
    case bulletList = "bullet-list"
    case numberedList = "numbered-list"
    case checklist
    case toggleTask = "toggle-task"
    case indent
    case outdent
    case moveUp = "move-up"
    case moveDown = "move-down"
    case fold
    case unfold
    case unfoldAll = "unfold-all"
    case foldLevel1 = "fold-level-1"
    case foldLevel2 = "fold-level-2"
    case foldLevel3 = "fold-level-3"
    case foldLevel4 = "fold-level-4"
    case foldLevel5 = "fold-level-5"
    case foldLevel6 = "fold-level-6"
    case zoomIn = "zoom-in"
    case zoomOut = "zoom-out"

    /// The languages whose editor runs it; the menu greys it out elsewhere.
    public var languages: Set<EditorLanguage> {
        switch self {
        case .bold, .italic, .inlineMath, .displayMath, .environment,
             .indent, .outdent, .moveUp, .moveDown:
            return [.md, .tex]
        default:
            return [.md]
        }
    }

    public static func heading(_ level: Int) -> EditorCommand? {
        level == 0 ? .bodyText : EditorCommand(rawValue: "heading-\(level)")
    }

    public static func foldLevel(_ level: Int) -> EditorCommand? {
        EditorCommand(rawValue: "fold-level-\(level)")
    }
}

/// What the shell does with an `EditorCommand` menu item.
public enum EditorCommandRoute: Equatable, Sendable {
    /// A key press while focus is outside the editor: replay it to the focused responder. A
    /// greyed item would swallow the key instead, so the item must stay enabled for it.
    case handBack
    /// Run it in the active editor.
    case run
    /// Grey the item out: no editor, or one in a language without the command.
    case none
}

extension EditorCommand {
    public func route(keyPress: Bool, editorFocused: Bool, language: EditorLanguage?) -> EditorCommandRoute {
        if keyPress && !editorFocused { return .handBack }
        guard let language, languages.contains(language) else { return .none }
        return .run
    }
}
