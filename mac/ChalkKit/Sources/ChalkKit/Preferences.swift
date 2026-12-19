import Foundation

/// Editing mode, cycled by the pill's mode button. The raw value is editor-core's `editingMode` wire
/// value, and declaration order is the pill's cycle (`next`).
public enum EditingMode: String, CaseIterable, Sendable {
    case normal, zen, typewriter, focus

    public var title: String {
        switch self {
        case .normal: return "Normal"
        case .zen: return "Zen"
        case .typewriter: return "Typewriter"
        case .focus: return "Focus"
        }
    }

    /// SF Symbol shown on the pill button while this mode is active.
    public var symbol: String {
        switch self {
        case .normal: return "doc.plaintext"
        case .zen: return "arrow.up.left.and.arrow.down.right"
        case .typewriter: return "align.vertical.center"
        case .focus: return "scope"
        }
    }
}

/// The view mode every editor opens in. The raw value is editor-core's `viewMode` wire value; Cmd+:
/// cycles one editor inside editor-core without touching this default, in declaration order.
public enum ViewMode: String, CaseIterable, Sendable {
    case preview, mixed, source

    public var title: String {
        switch self {
        case .preview: return "Preview"
        case .mixed: return "Mixed"
        case .source: return "Source"
        }
    }
}

public extension CaseIterable where Self: Equatable {
    /// The case after this one in declaration order, wrapping to the first.
    var next: Self {
        let all = Self.allCases
        let after = all.index(after: all.firstIndex(of: self)!)
        return after == all.endIndex ? all[all.startIndex] : all[after]
    }
}

/// App appearance preference (Light/Dark/Auto). Each shell maps it to its own window appearance
/// override. The colour theme is separate: `Preferences.colorTheme`.
public enum ThemePreference: Int, CaseIterable, Sendable {
    case auto = 0
    case light
    case dark

    public var title: String {
        switch self {
        case .auto: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// File type for new documents (Sidebar New File, first save of a Cmd+N draft). The raw value is
/// the file extension; detection for existing files lives in `EditorLanguage(fileExtension:)`.
public enum DefaultFileType: String, CaseIterable, Sendable {
    case md, tex

    public var title: String {
        switch self {
        case .md: return "Markdown"
        case .tex: return "LaTeX"
        }
    }

    /// Extension for a newly created file (no leading dot).
    public var fileExtension: String { rawValue }

    /// Language to seed a draft's editor with, so a LaTeX draft gets LaTeX
    /// snippets and syntax before it has a file on disk.
    public var language: EditorLanguage { EditorLanguage(fileExtension: rawValue) }
}

/// The user's editor faces: Settings' Text Font and Code Font. Nil means the theme's own face.
public enum EditorFont {
    /// Variable the page reads before each palette's text face (chalk-theme.css).
    public static let textVariable = "--chalk-font-pref"
    /// Variable editor-core reads before its monospace stack (code, inline code, math source).
    public static let codeVariable = "--chalk-code-font"

    /// `family` as a CSS `font-family` value, quoted and escaped (the name is the user's and may
    /// hold `"` or `\`), then `generic` for a family uninstalled since it was picked. Empty for
    /// nil, which removes the variable so the stylesheet's own stack applies.
    public static func cssValue(family: String?, generic: String) -> String {
        guard let family, !family.isEmpty else { return "" }
        let escaped = family
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\", \(generic)"
    }

    public static func textCSSValue(_ family: String?) -> String { cssValue(family: family, generic: "system-ui") }
    public static func codeCSSValue(_ family: String?) -> String { cssValue(family: family, generic: "monospace") }
}

/// Alignment of wrapped prose, pushed to the page as --chalk-text-align. `justified` works under
/// CodeMirror's `white-space: pre-wrap` in both WebKit and Chromium.
public enum EditorTextAlignment: String, CaseIterable, Sendable {
    case left, justified

    public var title: String {
        switch self {
        case .left: return "Left"
        case .justified: return "Justified"
        }
    }

    /// The CSS `text-align` value. `start` rather than `left` so an RTL
    /// document flips with the writing direction.
    public var cssValue: String {
        switch self {
        case .left: return "start"
        case .justified: return "justify"
        }
    }
}

/// App preferences (UserDefaults-backed), edited by the Settings screen. Shared by both shells, so
/// an upgrade between them keeps every setting: the keys here never change.
///
/// Column widths are NOT here: the shell owns them (`Preferences+AppKit.swift`), with the one-time
/// conversion from the Catalyst install's iPad-idiom points.
public enum Preferences {
    private static let fontScaleKey = "chalk.editorFontScale"
    private static let themeKey = "chalk.themePreference"
    private static let colorThemeKey = "chalk.colorTheme"
    private static let editingModeKey = "chalk.editingMode"
    private static let viewModeKey = "chalk.viewMode"
    private static let autoHideChromeKey = "chalk.autoHideChrome"
    private static let showAiMarksKey = "chalk.showAiMarks"
    private static let snippetHintsKey = "chalk.snippetHints"
    private static let sourceAsCodeKey = "chalk.sourceAsCode"
    private static let markOutsideWritesKey = "chalk.markOutsideWrites"
    private static let editorMeasureKey = "chalk.editorMeasure"
    private static let editorLineHeightKey = "chalk.editorLineHeight"
    private static let textAlignmentKey = "chalk.textAlignment"
    private static let editorTextFontKey = "chalk.editorFontFamily"
    private static let editorCodeFontKey = "chalk.editorCodeFontFamily"
    private static let defaultFileTypeKey = "chalk.defaultFileType"
    private static let colorHeadingsKey = "chalk.colorHeadings"
    private static let compileOnSaveKey = "chalk.compileOnSave"
    private static let latexEngineKey = "chalk.latexEngine"
    private static let pandocPdfEngineKey = "chalk.pandocPdfEngine"
    private static let extraToolDirectoryKey = "chalk.extraToolDirectory"
    private static let markdownCompilerKey = "chalk.markdownCompiler"
    private static let markdownDefaultHeaderKey = "chalk.markdownDefaultHeader"
    private static let usesMarkdownDefaultHeaderKey = "chalk.usesMarkdownDefaultHeader"

    /// Posted when `autoHideChrome` changes. Settings runs in its own window, so every open window
    /// re-applies from this notification.
    public static let autoHideChromeDidChange = Notification.Name("chalk.autoHideChromeDidChange")

    /// The editor's body text size at zoom 1.0, in points (a CSS px is one point in the
    /// webview). Must match `--vscode-editor-font-size` in web/src/chalk-theme.css.
    public static let editorBaseFontSize = 17.0

    /// Bounds for the editor text size in whole points. The Settings slider spans exactly this.
    public static let editorFontPointRange: ClosedRange<Double> = 10...42

    /// `editorFontPointRange` as a zoom factor, the unit `editorFontScale` is stored in.
    public static let editorFontScaleRange: ClosedRange<Double> =
        (editorFontPointRange.lowerBound / editorBaseFontSize)...(editorFontPointRange.upperBound / editorBaseFontSize)

    /// The zoom factor `points` away from the current size, snapped to a whole point first so
    /// a stored fraction (an older 0.1 step) lands back on the point grid.
    public static func editorFontScale(steppedBy points: Double) -> Double {
        ((editorFontScale * editorBaseFontSize).rounded() + points) / editorBaseFontSize
    }

    /// Editor text zoom, 1.0 = `editorBaseFontSize`. Clamped on write.
    public static var editorFontScale: Double {
        get {
            let value = UserDefaults.standard.double(forKey: fontScaleKey)
            return value == 0 ? 1.0 : value
        }
        set {
            UserDefaults.standard.set(clamp(newValue, to: editorFontScaleRange), forKey: fontScaleKey)
        }
    }

    /// Dark until the user picks otherwise.
    public static var themePreference: ThemePreference {
        get {
            guard UserDefaults.standard.object(forKey: themeKey) != nil else { return .dark }
            return ThemePreference(rawValue: UserDefaults.standard.integer(forKey: themeKey)) ?? .dark
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: themeKey) }
    }

    /// The colour theme, Atom by default. Unknown raw values (from a future build) fall back to it.
    public static var colorTheme: ChalkTheme {
        get {
            let raw = UserDefaults.standard.string(forKey: colorThemeKey) ?? ""
            return ChalkTheme(rawValue: raw) ?? .atom
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: colorThemeKey) }
    }

    /// Last-used editing mode. Unknown raw values (from a future build) fall back to normal.
    public static var editingMode: EditingMode {
        get {
            let raw = UserDefaults.standard.string(forKey: editingModeKey) ?? ""
            return EditingMode(rawValue: raw) ?? .normal
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: editingModeKey) }
    }

    /// Default view mode, persisted. Unknown raw values fall back to preview.
    public static var viewMode: ViewMode {
        get {
            let raw = UserDefaults.standard.string(forKey: viewModeKey) ?? ""
            return ViewMode(rawValue: raw) ?? .preview
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: viewModeKey) }
    }

    /// The `editor-config` payload. editor-core resets any field left out to its default, so every
    /// shell-owned field must travel in one message.
    ///
    /// `editingMode` is per window: a broadcast to one window must pass that window's mode, or a
    /// zen window's editors would take another window's mode while its chrome stays in zen. The
    /// default argument is only for callers with no window.
    public static func editorConfigPayload(editingMode: EditingMode = Preferences.editingMode) -> JSONValue {
        .object([
            "editingMode": .string(editingMode.rawValue),
            "viewMode": .string(viewMode.rawValue),
            "markdownStyle": .string(colorTheme.markdownStyle),
            "aiMarks": .string(showAiMarks ? "show" : "hide"),
            "snippetHints": .string(showSnippetHints ? "on" : "off"),
            "sourceStyle": .string(sourceAsCode ? "code" : "prose"),
        ])
    }

    /// Source view mode as a code editor: line numbers, the code font, a left-aligned column
    /// (editor-core source-look.ts). On by default.
    public static var sourceAsCode: Bool {
        get { storedBool(sourceAsCodeKey, default: true) }
        set { UserDefaults.standard.set(newValue, forKey: sourceAsCodeKey) }
    }

    /// Shortcut hints under the caret while typing math (editor-core snippet-hints.ts).
    public static var showSnippetHints: Bool {
        get { storedBool(snippetHintsKey, default: false) }
        set { UserDefaults.standard.set(newValue, forKey: snippetHintsKey) }
    }

    /// Paint AI marks. Off only hides them: they stay tracked, for reading without the tint.
    public static var showAiMarks: Bool {
        get { storedBool(showAiMarksKey, default: true) }
        set { UserDefaults.standard.set(newValue, forKey: showAiMarksKey) }
    }

    /// Mark text that arrives from outside Chalk. All writers count, git and sync included: the
    /// app can't tell who wrote a file. Off leaves existing marks in place and adds none.
    public static var markOutsideWrites: Bool {
        get { storedBool(markOutsideWritesKey, default: true) }
        set { UserDefaults.standard.set(newValue, forKey: markOutsideWritesKey) }
    }

    /// Scrolling down slides the tab band and the utility pill away, scrolling up returns them.
    /// On by default.
    public static var autoHideChrome: Bool {
        get {
            guard UserDefaults.standard.object(forKey: autoHideChromeKey) != nil
            else { return true }
            return UserDefaults.standard.bool(forKey: autoHideChromeKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: autoHideChromeKey) }
    }

    /// Color Markdown headings per level with the baked `MarkdownHeadingPalette`, like the VS Code
    /// extension. Off by default: the shell's type system styles headings by weight, not hue.
    public static var colorHeadings: Bool {
        get { UserDefaults.standard.bool(forKey: colorHeadingsKey) }
        set { UserDefaults.standard.set(newValue, forKey: colorHeadingsKey) }
    }

    /// Bounds for the text column. The upper end is wider than any default window, so it
    /// effectively means "no column limit".
    public static let editorMeasureRange: ClosedRange<Double> = 480...1400

    /// Width of the centered text column in CSS px, including side padding (border-box). Clamped on
    /// read and write. The 960 default matches chalk-theme.css, which stays the pre-`ready` fallback.
    public static var editorMeasure: Double {
        get { storedDouble(editorMeasureKey, default: 960, in: editorMeasureRange) }
        set { setStoredDouble(newValue, editorMeasureKey, in: editorMeasureRange) }
    }

    /// Bounds for the unitless CSS line-height multiplier.
    public static let editorLineHeightRange: ClosedRange<Double> = 1.1...2.4

    /// Line spacing, pushed to the page as --chalk-line-height-pref. Clamped on read and write. The
    /// 1.6 default matches chalk-theme.css, which stays the pre-`ready` fallback.
    public static var editorLineHeight: Double {
        get { storedDouble(editorLineHeightKey, default: 1.6, in: editorLineHeightRange) }
        set { setStoredDouble(newValue, editorLineHeightKey, in: editorLineHeightRange) }
    }

    /// Wrapped-prose alignment. Unknown raw values fall back to left.
    public static var textAlignment: EditorTextAlignment {
        get {
            let raw = UserDefaults.standard.string(forKey: textAlignmentKey) ?? ""
            return EditorTextAlignment(rawValue: raw) ?? .left
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: textAlignmentKey) }
    }

    /// Settings' Text Font: a font family name, or nil for the theme's face. Empty reads as nil.
    public static var editorTextFont: String? {
        get { storedFontFamily(editorTextFontKey) }
        set { setStoredFontFamily(newValue, editorTextFontKey) }
    }

    /// Settings' Code Font, for code, inline code and math source. Nil is the bundled IBM Plex Mono.
    public static var editorCodeFont: String? {
        get { storedFontFamily(editorCodeFontKey) }
        set { setStoredFontFamily(newValue, editorCodeFontKey) }
    }

    private static func storedFontFamily(_ key: String) -> String? {
        guard let name = UserDefaults.standard.string(forKey: key), !name.isEmpty else { return nil }
        return name
    }

    private static func setStoredFontFamily(_ name: String?, _ key: String) {
        if let name, !name.isEmpty {
            UserDefaults.standard.set(name, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// File type for new documents. Unknown raw values fall back to Markdown.
    public static var defaultFileType: DefaultFileType {
        get {
            let raw = UserDefaults.standard.string(forKey: defaultFileTypeKey) ?? ""
            return DefaultFileType(rawValue: raw) ?? .md
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultFileTypeKey) }
    }

    // MARK: - Compile

    /// Cmd+S also compiles: a .tex file always, a .md/.qmd file once its PDF
    /// panel is open or it was compiled this session. Default on.
    public static var compileOnSave: Bool {
        get { UserDefaults.standard.object(forKey: compileOnSaveKey) == nil || UserDefaults.standard.bool(forKey: compileOnSaveKey) }
        set { UserDefaults.standard.set(newValue, forKey: compileOnSaveKey) }
    }

    public static var latexEngine: LatexEngineChoice {
        get { LatexEngineChoice(rawValue: UserDefaults.standard.string(forKey: latexEngineKey) ?? "") ?? .automatic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: latexEngineKey) }
    }

    /// pandoc's `--pdf-engine` for Markdown. xelatex by default: pdflatex
    /// fails on the Unicode that Markdown notes are full of.
    public static var pandocPdfEngine: String {
        get { UserDefaults.standard.string(forKey: pandocPdfEngineKey).flatMap { $0.isEmpty ? nil : $0 } ?? "xelatex" }
        set { UserDefaults.standard.set(newValue, forKey: pandocPdfEngineKey) }
    }

    public static var markdownCompiler: MarkdownCompilerChoice {
        get { MarkdownCompilerChoice(rawValue: UserDefaults.standard.string(forKey: markdownCompilerKey) ?? "") ?? .automatic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: markdownCompilerKey) }
    }

    /// The header Settings starts from: Quarto's spelling, which the pandoc route also reads
    /// for `number-sections`.
    public static let suggestedMarkdownHeader = """
    format:
      pdf:
        number-sections: true
        colorlinks: true
        geometry: margin=1in
    """

    /// YAML a .md/.qmd file without a header compiles with (Settings > Compile).
    public static var markdownDefaultHeader: String {
        get { UserDefaults.standard.string(forKey: markdownDefaultHeaderKey) ?? suggestedMarkdownHeader }
        set { UserDefaults.standard.set(newValue, forKey: markdownDefaultHeaderKey) }
    }

    /// Whether `markdownDefaultHeader` applies. Default on.
    public static var usesMarkdownDefaultHeader: Bool {
        get { UserDefaults.standard.object(forKey: usesMarkdownDefaultHeaderKey) == nil || UserDefaults.standard.bool(forKey: usesMarkdownDefaultHeaderKey) }
        set { UserDefaults.standard.set(newValue, forKey: usesMarkdownDefaultHeaderKey) }
    }

    /// A folder searched before the standard ones, for tools installed
    /// somewhere unusual. Empty when unset.
    public static var extraToolDirectory: String {
        get { UserDefaults.standard.string(forKey: extraToolDirectoryKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: extraToolDirectoryKey) }
    }

    public static var compileSettings: CompileSettings {
        CompileSettings(latexEngine: latexEngine, pandocPdfEngine: pandocPdfEngine, markdownCompiler: markdownCompiler,
                        defaultMarkdownHeader: usesMarkdownDefaultHeader ? markdownDefaultHeader : nil)
    }

    // MARK: - Clamped numbers

    /// A stored flag, `fallback` when unset (UserDefaults reads a missing Bool as false).
    private static func storedBool(_ key: String, default fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil ? fallback : UserDefaults.standard.bool(forKey: key)
    }

    /// A stored number, `fallback` when unset (UserDefaults reads a missing
    /// Double as 0), clamped into `range` so a stale or out-of-range value from
    /// another build can never wedge the UI. Public for the shells' own
    /// clamped preferences (the column widths).
    public static func storedDouble(
        _ key: String, default fallback: Double, in range: ClosedRange<Double>
    ) -> Double {
        let value = UserDefaults.standard.double(forKey: key)
        return clamp(value == 0 ? fallback : value, to: range)
    }

    public static func setStoredDouble(_ value: Double, _ key: String, in range: ClosedRange<Double>) {
        UserDefaults.standard.set(clamp(value, to: range), forKey: key)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
