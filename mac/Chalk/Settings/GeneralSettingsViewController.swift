import AppKit
import ChalkKit

/// One row of a settings card: a title, an optional detail beside it, and a
/// control (or a disclosure chevron) at the trailing edge. Rows that open a
/// screen act on click.
final class SettingsRowView: FlippedView {
    let titleLabel = NSTextField(labelWithString: "")
    let detailLabel = NSTextField(labelWithString: "")
    private(set) var control: NSView?
    private let disclosure = NSImageView()
    var onClick: (() -> Void)?

    static let height: CGFloat = 44
    static let inset: CGFloat = 16

    init(title: String, detail: String? = nil, control: NSView? = nil, opensAScreen: Bool = false) {
        super.init(frame: .zero)
        self.control = control
        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: ChalkMetrics.sidebarRowFontSize)
        titleLabel.textColor = .chalkTextBody
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.stringValue = detail ?? ""
        detailLabel.font = .systemFont(ofSize: ChalkMetrics.sidebarRowFontSize)
        detailLabel.textColor = .chalkTextMuted
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.maximumNumberOfLines = 1
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        disclosure.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        disclosure.contentTintColor = .chalkTextFaint
        disclosure.imageScaling = .scaleNone
        disclosure.isHidden = !opensAScreen
        disclosure.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)
        addSubview(detailLabel)
        addSubview(disclosure)

        var constraints = [
            heightAnchor.constraint(equalToConstant: Self.height),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            disclosure.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            disclosure.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]
        // The trailing slot: the control, else the chevron, else the edge.
        let trailingEdge: NSLayoutXAxisAnchor
        if let control {
            control.translatesAutoresizingMaskIntoConstraints = false
            addSubview(control)
            constraints += [
                control.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
                control.centerYAnchor.constraint(equalTo: centerYAnchor),
            ]
            trailingEdge = control.leadingAnchor
        } else if opensAScreen {
            trailingEdge = disclosure.leadingAnchor
        } else {
            trailingEdge = trailingAnchor
        }
        constraints += [
            detailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8),
            detailLabel.trailingAnchor.constraint(equalTo: trailingEdge, constant: control == nil ? -Self.inset : -12),
            detailLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]
        NSLayoutConstraint.activate(constraints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseDown(with event: NSEvent) {
        guard let onClick else { super.mouseDown(with: event); return }
        onClick()
    }

    /// Readout rows rewrite the detail in place.
    func setDetail(_ text: String) { detailLabel.stringValue = text }
}

/// A titled card of rows, the inset-grouped look: a caption above a rounded
/// card with hairlines between the rows.
final class SettingsCardView: ThemedView {
    let caption = NSTextField(labelWithString: "")
    let card = FlippedView()
    private let stack = NSStackView()

    init(title: String, rows: [SettingsRowView]) {
        super.init(frame: .zero)
        caption.stringValue = title.uppercased()
        caption.font = .systemFont(ofSize: 11, weight: .semibold)
        caption.textColor = .chalkTextMuted
        caption.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let rule = FlippedView()
                rule.wantsLayer = true
                rule.translatesAutoresizingMaskIntoConstraints = false
                rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
                stack.addArrangedSubview(rule)
                rule.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -Self.ruleInset * 2).isActive = true
            }
            row.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        card.addSubview(stack)
        addSubview(caption)
        addSubview(card)
        NSLayoutConstraint.activate([
            caption.topAnchor.constraint(equalTo: topAnchor),
            caption.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsRowView.inset),
            card.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 8),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        refreshColors()
    }

    private static let ruleInset: CGFloat = 16

    override func refreshColors() {
        paint(card, background: .chalkCardBackground)
        for rule in stack.arrangedSubviews where !(rule is SettingsRowView) {
            paint(rule, background: .chalkCardSeparator)
        }
    }
}

/// The General pane of Settings: Appearance, Editor and About sections.
/// Window-wide chrome lives in `SettingsContainerViewController`.
final class GeneralSettingsViewController: NSViewController {
    /// The About section: which build this is, how to reach a person, and what the app does with data.
    enum AboutRow {
        case version, report, privacy, acknowledgements

        var title: String {
            switch self {
            case .version: return "Version"
            case .report: return "Report a Problem"
            case .privacy: return "Privacy"
            case .acknowledgements: return "Acknowledgements"
            }
        }

        var opensAScreen: Bool {
            switch self {
            case .version: return false
            case .report, .privacy, .acknowledgements: return true
            }
        }
    }

    /// Lets AboutSectionTests drive a stamped build without the real preferences.
    var alphaSessionForTesting: AlphaSession?
    private var alpha: AlphaSession { alphaSessionForTesting ?? .shared }

    var aboutRows: [AboutRow] { [.version, .report, .privacy, .acknowledgements] }

    private func detail(for row: AboutRow) -> String? {
        switch row {
        case .version:
            let build = alpha.build
            return "\(build.appVersion) (\(build.build), \(build.commit))"
        case .report, .privacy, .acknowledgements:
            return nil
        }
    }

    /// The screen a row leads to, or nil for a row that only states a fact. Also the tests' seam.
    func destination(section: Int, row: Int) -> NSViewController? {
        guard section == Self.sectionTitles.firstIndex(of: "About"), row < aboutRows.count else { return nil }
        switch aboutRows[row] {
        case .version: return nil
        case .report: return ReportProblemViewController(alpha: alpha)
        case .privacy: return PrivacyViewController(alpha: alpha)
        case .acknowledgements: return AcknowledgementsViewController()
        }
    }

    /// Called after any setting changes so the coordinator can apply it live.
    var onChange: (() -> Void)?

    private let scrollView = OverlayScrollView()
    private let document = FlippedView()
    /// The rows per section, in display order, so the tests read the real screen.
    private var sectionRows: [[SettingsRowView]] = []

    /// Slider readouts are rewritten in place on every tick.
    private weak var fontRow: SettingsRowView?
    private weak var measureRow: SettingsRowView?
    private weak var lineHeightRow: SettingsRowView?

    static let sectionTitles = ["Appearance", "Editor", "Compile", "About"]

    override func loadView() {
        view = ChromeToneView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.documentView = document
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        document.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
        ])
        buildSections()
    }

    private func buildSections() {
        sectionRows = [appearanceRows(), editorRows(), compileRows(), aboutRowViews()]
        let cards = zip(Self.sectionTitles, sectionRows).map { SettingsCardView(title: $0, rows: $1) }
        let stack = NSStackView(views: cards)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 22
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let margin: CGFloat = 20
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: margin),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -margin),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -margin),
        ])
        for card in cards { card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }

    // MARK: - Compile

    private weak var toolsRow: SettingsRowView?
    private weak var toolFolderRow: SettingsRowView?
    private static let pandocEngines = ["xelatex", "lualatex", "pdflatex", "tectonic"]

    private func compileRows() -> [SettingsRowView] {
        let onSave = makeSwitch(isOn: Preferences.compileOnSave, action: #selector(compileOnSaveToggled))
        let engine = NSPopUpButton(frame: .zero, pullsDown: false)
        for choice in LatexEngineChoice.allCases {
            engine.addItem(withTitle: choice.title)
            engine.lastItem?.representedObject = choice.rawValue
        }
        engine.selectItem(at: LatexEngineChoice.allCases.firstIndex(of: Preferences.latexEngine) ?? 0)
        engine.target = self
        engine.action = #selector(latexEngineChanged)
        let markdown = NSPopUpButton(frame: .zero, pullsDown: false)
        for choice in MarkdownCompilerChoice.allCases {
            markdown.addItem(withTitle: choice.title)
            markdown.lastItem?.representedObject = choice.rawValue
        }
        markdown.selectItem(at: MarkdownCompilerChoice.allCases.firstIndex(of: Preferences.markdownCompiler) ?? 0)
        markdown.target = self
        markdown.action = #selector(markdownCompilerChanged)
        let pandoc = NSPopUpButton(frame: .zero, pullsDown: false)
        pandoc.addItems(withTitles: Self.pandocEngines)
        pandoc.selectItem(withTitle: Preferences.pandocPdfEngine)
        pandoc.target = self
        pandoc.action = #selector(pandocEngineChanged)
        let choose = NSButton(title: "Choose\u{2026}", target: self, action: #selector(chooseToolFolder))
        choose.bezelStyle = .rounded
        let folder = SettingsRowView(title: "Extra Tool Folder", detail: toolFolderDetail, control: choose)
        toolFolderRow = folder
        let useHeader = makeSwitch(isOn: Preferences.usesMarkdownDefaultHeader, action: #selector(markdownHeaderToggled))
        let editHeader = NSButton(title: "Edit\u{2026}", target: self, action: #selector(editMarkdownHeader))
        editHeader.bezelStyle = .rounded
        let headerControls = NSStackView(views: [editHeader, useHeader])
        headerControls.spacing = 10
        let tools = SettingsRowView(title: "Found", detail: "Looking\u{2026}")
        toolsRow = tools
        refreshFoundTools()
        return [
            SettingsRowView(title: "Compile on Save", detail: ".tex always, .md once its PDF is open", control: onSave),
            SettingsRowView(title: "LaTeX Engine", control: engine),
            SettingsRowView(title: "Markdown Compiler", detail: "Automatic uses Quarto when installed", control: markdown),
            SettingsRowView(title: "pandoc PDF Engine", detail: "--pdf-engine", control: pandoc),
            SettingsRowView(title: "Default YAML Header", detail: "For .md and .qmd files without one", control: headerControls),
            folder,
            tools,
        ]
    }

    private var toolFolderDetail: String {
        Preferences.extraToolDirectory.isEmpty ? "None" : (Preferences.extraToolDirectory as NSString).abbreviatingWithTildeInPath
    }

    /// Which tools this Mac has, as a compile would find them (login shell PATH included).
    private func refreshFoundTools() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let locator = CompileController.makeLocator()
            let names = ["latexmk", "pdflatex", "xelatex", "lualatex", "biber", "synctex", "tectonic", "pandoc", "quarto"]
            let found = names.filter { locator.locate($0) != nil }
            DispatchQueue.main.async {
                self?.toolsRow?.detailLabel.stringValue = found.isEmpty ? "No TeX, pandoc or quarto found" : found.joined(separator: ", ")
                self?.toolsRow?.detailLabel.toolTip = found.compactMap { locator.locate($0) }.joined(separator: "\n")
            }
        }
    }

    @objc private func compileOnSaveToggled(_ toggle: NSSwitch) {
        Preferences.compileOnSave = toggle.state == .on
    }

    @objc private func latexEngineChanged(_ button: NSPopUpButton) {
        let raw = button.selectedItem?.representedObject as? String ?? ""
        Preferences.latexEngine = LatexEngineChoice(rawValue: raw) ?? .automatic
    }

    @objc private func markdownCompilerChanged(_ button: NSPopUpButton) {
        let raw = button.selectedItem?.representedObject as? String ?? ""
        Preferences.markdownCompiler = MarkdownCompilerChoice(rawValue: raw) ?? .automatic
    }

    @objc private func markdownHeaderToggled(_ toggle: NSSwitch) {
        Preferences.usesMarkdownDefaultHeader = toggle.state == .on
    }

    @objc private func editMarkdownHeader() {
        presentAsSheet(MarkdownHeaderEditorViewController())
    }

    @objc private func pandocEngineChanged(_ button: NSPopUpButton) {
        Preferences.pandocPdfEngine = button.titleOfSelectedItem ?? "xelatex"
    }

    @objc private func chooseToolFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Folder"
        panel.message = "A folder with latexmk, pandoc or quarto, searched before the usual places."
        let apply = { [weak self] (response: NSApplication.ModalResponse) in
            guard let self else { return }
            // Cancel clears the folder: the only way back to "None".
            Preferences.extraToolDirectory = response == .OK ? (panel.url?.path ?? "") : ""
            self.toolFolderRow?.detailLabel.stringValue = self.toolFolderDetail
            self.refreshFoundTools()
        }
        if let window = view.window {
            panel.beginSheetModal(for: window, completionHandler: apply)
        } else {
            apply(panel.runModal())
        }
    }

    // MARK: - Appearance

    private func appearanceRows() -> [SettingsRowView] {
        let appearance = makeSegmented(
            titles: ThemePreference.allCases.map(\.title),
            selected: Preferences.themePreference.rawValue,
            action: #selector(themeChanged))
        appearanceControl = appearance
        let theme = makeThemeMenu()
        let autoHide = makeSwitch(isOn: Preferences.autoHideChrome, action: #selector(autoHideChromeToggled))
        let markWrites = makeSwitch(isOn: Preferences.markOutsideWrites, action: #selector(markOutsideWritesToggled))
        return [
            SettingsRowView(title: "Appearance", control: appearance),
            SettingsRowView(title: "Theme", control: theme),
            SettingsRowView(title: "Auto-hide Tabs", detail: "While scrolling", control: autoHide),
            SettingsRowView(title: "Mark Outside Writes", detail: "Tint text from AI agents, git and other apps",
                            control: markWrites),
        ]
    }

    @objc private func themeChanged(_ control: NSSegmentedControl) {
        Preferences.themePreference = ThemePreference(rawValue: control.selectedSegment) ?? .auto
        onChange?()
    }

    #if DEBUG
    /// The Appearance segment as a click would set it, through the control's own action.
    func selectAppearanceForTesting(_ preference: ThemePreference) {
        loadViewIfNeeded()
        appearanceControl?.selectedSegment = preference.rawValue
        appearanceControl.map(themeChanged)
    }
    #endif
    private weak var appearanceControl: NSSegmentedControl?

    /// A pop-up rather than segments: theme names are long and the list will grow.
    private func makeThemeMenu() -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        for theme in ChalkTheme.allCases {
            button.addItem(withTitle: theme.title)
            button.lastItem?.representedObject = theme.rawValue
        }
        if let index = ChalkTheme.allCases.firstIndex(of: Preferences.colorTheme) {
            button.selectItem(at: index)
        }
        button.target = self
        button.action = #selector(themeMenuChanged)
        return button
    }

    @objc private func themeMenuChanged(_ button: NSPopUpButton) {
        let cases = ChalkTheme.allCases
        guard cases.indices.contains(button.indexOfSelectedItem) else { return }
        Preferences.colorTheme = cases[button.indexOfSelectedItem]
        onChange?()
    }

    /// Also broadcast: every window's chrome must hear it.
    @objc private func markOutsideWritesToggled(_ toggle: NSSwitch) {
        Preferences.markOutsideWrites = toggle.state == .on
    }

    @objc private func autoHideChromeToggled(_ toggle: NSSwitch) {
        Preferences.autoHideChrome = toggle.state == .on
        NotificationCenter.default.post(name: Preferences.autoHideChromeDidChange, object: nil)
        onChange?()
    }

    // MARK: - Editor

    private func editorRows() -> [SettingsRowView] {
        let font = SettingsRowView(
            title: "Text Size", detail: Self.fontReadout(Preferences.editorFontScale),
            control: makeSlider(range: Preferences.editorFontPointRange,
                                value: Preferences.editorFontScale * Preferences.editorBaseFontSize,
                                action: #selector(fontSlid)))
        fontRow = font
        let textFace = SettingsRowView(
            title: "Text Font",
            control: makeFontMenu(families: FontFamilies.all, selected: Preferences.editorTextFont,
                                  action: #selector(textFontChanged)))
        let codeFace = SettingsRowView(
            title: "Code Font", detail: "Code and math source",
            control: makeFontMenu(families: FontFamilies.monospaced, selected: Preferences.editorCodeFont,
                                  action: #selector(codeFontChanged)))
        let measure = SettingsRowView(
            title: "Text Width", detail: Self.measureReadout(Preferences.editorMeasure),
            control: makeSlider(range: Preferences.editorMeasureRange, value: Preferences.editorMeasure,
                                action: #selector(measureSlid)))
        measureRow = measure
        let lineHeight = SettingsRowView(
            title: "Line Spacing", detail: Self.lineHeightReadout(Preferences.editorLineHeight),
            control: makeSlider(range: Preferences.editorLineHeightRange, value: Preferences.editorLineHeight,
                                action: #selector(lineHeightSlid)))
        lineHeightRow = lineHeight
        let alignmentCases = EditorTextAlignment.allCases
        let alignment = SettingsRowView(
            title: "Alignment",
            control: makeSegmented(titles: alignmentCases.map(\.title),
                                   selected: alignmentCases.firstIndex(of: Preferences.textAlignment) ?? 0,
                                   action: #selector(alignmentChanged)))
        let headings = SettingsRowView(
            title: "Color Markdown Headings", detail: "A hue per level",
            control: makeSwitch(isOn: Preferences.colorHeadings, action: #selector(colorHeadingsToggled)))
        let fileCases = DefaultFileType.allCases
        let newDocuments = SettingsRowView(
            title: "New Documents",
            control: makeSegmented(titles: fileCases.map(\.title),
                                   selected: fileCases.firstIndex(of: Preferences.defaultFileType) ?? 0,
                                   action: #selector(defaultFileTypeChanged)))
        let viewCases = ViewMode.allCases
        let viewMode = SettingsRowView(
            title: "View Mode", detail: "What documents open in; \u{2318}: cycles one",
            control: makeSegmented(titles: viewCases.map(\.title),
                                   selected: viewCases.firstIndex(of: Preferences.viewMode) ?? 0,
                                   action: #selector(viewModeChanged)))
        let hints = SettingsRowView(
            title: "Shortcut Hints", detail: "Suggest snippets while typing math",
            control: makeSwitch(isOn: Preferences.showSnippetHints, action: #selector(snippetHintsToggled)))
        let sourceAsCode = SettingsRowView(
            title: "Source as Code", detail: "Line numbers and the code font in Source mode",
            control: makeSwitch(isOn: Preferences.sourceAsCode, action: #selector(sourceAsCodeToggled)))
        return [font, textFace, codeFace, measure, lineHeight, alignment, headings, newDocuments, viewMode,
                sourceAsCode, hints]
    }

    /// "Theme Default" (no represented family), then the installed families. A stored family
    /// that is no longer installed stays listed and selected, so opening Settings doesn't drop it.
    private func makeFontMenu(families: [String], selected: String?, action: Selector) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.addItem(withTitle: "Theme Default")
        button.menu?.addItem(.separator())
        var names = families
        if let selected, !names.contains(selected) { names.insert(selected, at: 0) }
        for name in names {
            button.addItem(withTitle: name)
            button.lastItem?.representedObject = name
        }
        if let selected, let item = button.itemArray.first(where: { $0.representedObject as? String == selected }) {
            button.select(item)
        } else {
            button.selectItem(at: 0)
        }
        button.target = self
        button.action = action
        return button
    }

    @objc private func textFontChanged(_ button: NSPopUpButton) {
        Preferences.editorTextFont = button.selectedItem?.representedObject as? String
        onChange?()
    }

    @objc private func codeFontChanged(_ button: NSPopUpButton) {
        Preferences.editorCodeFont = button.selectedItem?.representedObject as? String
        onChange?()
    }

    @objc private func sourceAsCodeToggled(_ toggle: NSSwitch) {
        Preferences.sourceAsCode = toggle.state == .on
        onChange?()
    }

    @objc private func snippetHintsToggled(_ toggle: NSSwitch) {
        Preferences.showSnippetHints = toggle.state == .on
        onChange?()
    }

    /// `onChange` is enough: the broadcast already reaches every window's editors.
    @objc private func colorHeadingsToggled(_ toggle: NSSwitch) {
        Preferences.colorHeadings = toggle.state == .on
        onChange?()
    }

    /// The slider runs in points, snapped to whole ones like the 1 pt Cmd+/Cmd- step. Applies live.
    @objc private func fontSlid(_ slider: NSSlider) {
        Preferences.editorFontScale = slider.doubleValue.rounded() / Preferences.editorBaseFontSize
        fontRow?.setDetail(Self.fontReadout(Preferences.editorFontScale))
        onChange?()
    }

    @objc private func measureSlid(_ slider: NSSlider) {
        let snapped = (slider.doubleValue / 10).rounded() * 10
        Preferences.editorMeasure = snapped
        measureRow?.setDetail(Self.measureReadout(Preferences.editorMeasure))
        onChange?()
    }

    /// Snapped to 0.05 so the readout never shows noise like 1.63. Applies live.
    @objc private func lineHeightSlid(_ slider: NSSlider) {
        let snapped = (slider.doubleValue / 0.05).rounded() * 0.05
        Preferences.editorLineHeight = snapped
        lineHeightRow?.setDetail(Self.lineHeightReadout(Preferences.editorLineHeight))
        onChange?()
    }

    @objc private func alignmentChanged(_ control: NSSegmentedControl) {
        let cases = EditorTextAlignment.allCases
        Preferences.textAlignment = cases.indices.contains(control.selectedSegment)
            ? cases[control.selectedSegment] : .left
        onChange?()
    }

    @objc private func defaultFileTypeChanged(_ control: NSSegmentedControl) {
        let cases = DefaultFileType.allCases
        Preferences.defaultFileType = cases.indices.contains(control.selectedSegment)
            ? cases[control.selectedSegment] : .md
        onChange?()
    }

    @objc private func viewModeChanged(_ control: NSSegmentedControl) {
        let cases = ViewMode.allCases
        Preferences.viewMode = cases.indices.contains(control.selectedSegment)
            ? cases[control.selectedSegment] : .preview
        onChange?()
    }

    static func fontReadout(_ scale: Double) -> String {
        "\(Int((scale * Preferences.editorBaseFontSize).rounded())) pt"
    }

    static func measureReadout(_ px: Double) -> String {
        "\(Int(px.rounded())) px"
    }

    /// Shown as a multiplier, not points: the line height tracks the text size.
    static func lineHeightReadout(_ multiplier: Double) -> String {
        String(format: "%.2fx", multiplier)
    }

    // MARK: - About

    private func aboutRowViews() -> [SettingsRowView] {
        aboutRows.enumerated().map { index, row in
            let view = SettingsRowView(title: row.title, detail: detail(for: row), opensAScreen: row.opensAScreen)
            if row.opensAScreen {
                view.onClick = { [weak self] in self?.openAboutRow(index) }
            }
            return view
        }
    }

    /// The About screens are sheets on the Settings window, as they are on
    /// an editor window from the Help menu.
    private func openAboutRow(_ index: Int) {
        guard let destination = destination(section: 2, row: index),
              let window = view.window, window.attachedSheet == nil else { return }
        HelpSheet.present(destination, over: window) {}
    }

    // MARK: - Controls

    /// One accent for the selected segment.
    private func makeSegmented(titles: [String], selected: Int, action: Selector) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: titles, trackingMode: .selectOne, target: self, action: action)
        control.selectedSegment = selected
        control.selectedSegmentBezelColor = .chalkAccent
        control.font = .systemFont(ofSize: 12)
        return control
    }

    private func makeSwitch(isOn: Bool, action: Selector) -> NSSwitch {
        let toggle = NSSwitch()
        toggle.state = isOn ? .on : .off
        toggle.target = self
        toggle.action = action
        return toggle
    }

    /// An NSSlider has no intrinsic width, so it carries an explicit one.
    private func makeSlider(range: ClosedRange<Double>, value: Double, action: Selector) -> NSSlider {
        let slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: self, action: action)
        slider.isContinuous = true
        slider.widthAnchor.constraint(equalToConstant: 160).isActive = true
        return slider
    }

    #if DEBUG
    /// Row titles of one section, read through the real rows.
    func rowTitlesForTesting(section: Int) -> [String] {
        loadViewIfNeeded()
        return sectionRows[section].map(\.titleLabel.stringValue)
    }

    func rowDetailForTesting(section: Int, row: Int) -> String {
        loadViewIfNeeded()
        return sectionRows[section][row].detailLabel.stringValue
    }

    func rowHasDisclosureForTesting(section: Int, row: Int) -> Bool {
        loadViewIfNeeded()
        return sectionRows[section][row].onClick != nil
    }

    /// The Editor section's row, for the layout assertions.
    func editorRowForTesting(_ row: Int) -> SettingsRowView {
        loadViewIfNeeded()
        return sectionRows[1][row]
    }
    #endif
}

/// Scrollable plain-text view of the bundled THIRD-PARTY-NOTICES.
final class AcknowledgementsViewController: NSViewController {
    override func loadView() {
        view = ChromeToneView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Acknowledgements"
        let scroll = OverlayScrollView()
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = .chalkTextMuted
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textContainerInset = NSSize(width: 16, height: 16)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        if let url = Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: nil),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            textView.string = text
        } else {
            textView.string = "Third-party notices are unavailable in this build."
        }
        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    #if DEBUG
    var textForTesting: String {
        loadViewIfNeeded()
        return ((view.subviews.first as? NSScrollView)?.documentView as? NSTextView)?.string ?? ""
    }
    #endif
}

/// Installed font families for the font pickers, read once per launch: the scan touches every
/// face, and a font installed while Chalk runs shows after a relaunch.
private enum FontFamilies {
    static let all: [String] = NSFontManager.shared.availableFontFamilies
        .filter { !$0.hasPrefix(".") }
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

    /// Families with at least one fixed-pitch face.
    static let monospaced: [String] = all.filter { family in
        let members = NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []
        return members.contains { member in
            guard member.count > 3, let traits = member[3] as? NSNumber else { return false }
            return NSFontTraitMask(rawValue: traits.uintValue).contains(.fixedPitchFontMask)
        }
    }
}
