import AppKit
import ChalkKit

/// The Library's outline view. The key claims and the row context menu live on
/// the view because AppKit routes both to the view that is first responder or
/// under the pointer, never to the controller.
final class LibraryOutlineView: NSOutlineView {
    /// The keys the tree claims beyond the table's own (Up/Down, type-select).
    /// Return and keypad Enter are deliberately absent (decision 2026-08-15):
    /// activation is Space, so the sidebar never eats the editor's Return.
    enum KeyClaim: CaseIterable {
        case rename, activate, fold, unfold

        var input: String {
            switch self {
            case .rename: return String(UnicodeScalar(NSF2FunctionKey)!)
            case .activate: return " "
            case .fold: return String(UnicodeScalar(NSLeftArrowFunctionKey)!)
            case .unfold: return String(UnicodeScalar(NSRightArrowFunctionKey)!)
            }
        }
    }

    /// Handle a claimed key; false lets the table's own handling run.
    var onKeyClaim: ((KeyClaim) -> Bool)?
    /// The context menu for the row under the pointer (-1 for blank space).
    var onMenuForRow: ((Int) -> NSMenu?)?
    var onDraggingExited: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    /// The disclosure triangle is the cell's own chevron, so the table's is
    /// given no frame. Not `shouldShowOutlineCell`: an item whose outline cell
    /// is hidden that way is one AppKit refuses to collapse (`collapseItem`
    /// returns before asking the delegate).
    override func frameOfOutlineCell(atRow row: Int) -> NSRect { .zero }

    /// The cell spans the row from its leading edge; the cell indents itself
    /// (`LibraryCellView.configure`), so the table's own inset is removed.
    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        let frame = super.frameOfCell(atColumn: column, row: row)
        return NSRect(x: 0, y: frame.minY, width: bounds.width, height: frame.height)
    }

    static func claim(for event: NSEvent) -> KeyClaim? {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty, let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first
        else { return nil }
        return KeyClaim.allCases.first { $0.input.unicodeScalars.first == scalar }
    }

    override func keyDown(with event: NSEvent) {
        if let claim = Self.claim(for: event), onKeyClaim?(claim) == true { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenuForRow?(row(at: convert(event.locationInWindow, from: nil)))
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        super.draggingExited(sender)
        onDraggingExited?()
    }

    // MARK: Hover

    /// The one row the pointer rests on (-1 for none), read by `LibraryRowView`.
    /// Owned here, not by a tracking area per row: a row's exit is lost when the
    /// list scrolls or reloads under a still pointer, a menu tracks, or the window
    /// resigns key, and several rows stayed lit.
    private(set) var hoveredRow = -1
    private var hoverTrackingArea: NSTrackingArea?
    private var hoverObservers: [NSObjectProtocol] = []

    deinit { hoverObservers.forEach(NotificationCenter.default.removeObserver) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        chalkReplaceTrackingArea(&hoverTrackingArea, extra: .mouseMoved)
        refreshHover()
    }

    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); refreshHover() }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); refreshHover() }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); refreshHover() }

    override func layout() {
        super.layout()
        refreshHover()
    }

    override func reloadData() {
        super.reloadData()
        refreshHover()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hoverObservers.forEach(NotificationCenter.default.removeObserver)
        hoverObservers = []
        guard let window else { return }
        let center = NotificationCenter.default
        let refresh: (Notification) -> Void = { [weak self] _ in self?.refreshHover() }
        // Scrolls (wheel or programmatic) move rows under a still pointer.
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            hoverObservers.append(center.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clip, queue: .main, using: refresh))
        }
        for name in [NSWindow.didResignKeyNotification, NSWindow.didBecomeKeyNotification] {
            hoverObservers.append(center.addObserver(forName: name, object: window, queue: .main, using: refresh))
        }
        // A context menu swallows the exit when the pointer leaves while it is open.
        hoverObservers.append(center.addObserver(
            forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main, using: refresh))
    }

    /// Recompute the hovered row from where the pointer is now, not from events.
    func refreshHover() {
        var row = -1
        if let window, window.isKeyWindow {
            let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if visibleRect.contains(point) { row = self.row(at: point) }
        }
        guard row != hoveredRow else { return }
        let old = hoveredRow
        hoveredRow = row
        for index in [old, row] where index >= 0 && index < numberOfRows {
            rowView(atRow: index, makeIfNecessary: false)?.needsDisplay = true
        }
    }
}

/// A Library row's surface: the pill (selection, keyboard focus, the open
/// document, hover, or the drop target) drawn by this view, never by the
/// table's own highlight. Flipped, like every chrome view.
final class LibraryRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("library-row-view")
    var isOpenDocument = false { didSet { if oldValue != isOpenDocument { needsDisplay = true } } }
    var isDropTarget = false { didSet { if oldValue != isDropTarget { needsDisplay = true } } }
    /// Headers fold on click and never hover or select.
    var isHeader = false
    /// Asked of the table, so at most one row is ever hovered.
    var isHovered: Bool {
        guard let table = superview as? LibraryOutlineView, table.hoveredRow >= 0 else { return false }
        return table.row(for: self) == table.hoveredRow
    }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The pill this row paints right now (nil when idle).
    var currentBackground: SidebarViewController.RowBackground {
        SidebarViewController.rowBackground(
            isDropTarget: isDropTarget,
            isSelected: (!isHeader && isSelected) || isOpenDocument,
            isFocused: false,
            isHoveredOrHighlighted: !isHeader && isHovered)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isOpenDocument = false
        isDropTarget = false
    }

    /// The table's selection paint is off (`selectionHighlightStyle = .none`);
    /// the pill is the only mark.
    override func drawSelection(in dirtyRect: NSRect) {}

    override func drawBackground(in dirtyRect: NSRect) {
        let background = currentBackground
        guard let color = background.backgroundColor else { return }
        fillChalkPill(color, insetY: 0.5, radius: background.cornerRadius)
    }

    override func drawSeparator(in dirtyRect: NSRect) {}
}

/// A file or folder row: chevron slot, then the name; no glyph. Files and folders
/// share the name column, the chevron hanging in the slot before it. The name is
/// one text field that turns editable for the inline rename, so the swap moves nothing.
final class LibraryCellView: NSView, NSTextFieldDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("library-row")

    /// One chevron view, reused across repaints: swapping views on a visible
    /// row reads as an accessory removal plus insertion.
    let chevron = NSImageView()
    let label = NSTextField(labelWithString: "")

    private var chevronLeading: NSLayoutConstraint!
    private var labelLeading: NSLayoutConstraint!
    private var isPlaceholder = false

    /// Rename lifecycle, bound while the row edits. `onCommit` answers whether
    /// the name was accepted; a refusal keeps the field, so the row re-takes
    /// focus with the typed text.
    private var onCommit: ((String) -> Bool)?
    private var onCancel: (() -> Void)?
    private(set) var isEditing = false
    /// The name when editing began: the field's own text is what the user typed.
    private var originalName = ""
    /// Set while a commit or cancel runs, so the end-editing callback that the
    /// focus change raises does not commit a second time.
    private var isFinishing = false

    /// Row insets: the chevron slot starts 8pt in, and every name 6pt past it.
    static let folderLeading: CGFloat = 8
    static let chevronSlotWidth: CGFloat = 8
    static let nameLeading: CGFloat = folderLeading + chevronSlotWidth + 6
    /// One nesting step.
    static let indentUnit: CGFloat = 15
    static let trailingInset: CGFloat = 8
    static let chevronConfiguration = NSImage.SymbolConfiguration(
        pointSize: 8, weight: .semibold)

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        chevron.imageScaling = .scaleNone
        chevron.contentTintColor = .chalkTextFaint
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.delegate = self
        label.focusRingType = .none
        addSubview(chevron)
        addSubview(label)
        chevronLeading = chevron.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.folderLeading)
        labelLeading = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.nameLeading)
        NSLayoutConstraint.activate([
            chevronLeading,
            chevron.widthAnchor.constraint(equalToConstant: Self.chevronSlotWidth),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelLeading,
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.trailingInset),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// The two chevron glyphs, built once: `configure` runs on every
    /// dequeue and selection repaint, and a symbol image is not free.
    private static var symbolImages: [String: NSImage] = [:]
    private static func symbolImage(_ name: String, configuration: NSImage.SymbolConfiguration) -> NSImage? {
        let key = name + "|" + String(describing: configuration.hashValue)
        if let image = symbolImages[key] { return image }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        symbolImages[key] = image
        return image
    }

    /// Paint one row. Idempotent: runs on dequeue and on every state change.
    /// `chevronSymbol` nil hides the slot (files, the sentinel).
    func configure(name: String, chevronSymbol: String?,
                   level: Int, prominent: Bool, isPlaceholder: Bool) {
        self.isPlaceholder = isPlaceholder
        let indent = CGFloat(max(0, level - 1)) * Self.indentUnit
        let isFolder = chevronSymbol != nil
        chevronLeading.constant = Self.folderLeading + indent
        labelLeading.constant = Self.nameLeading + indent
        chevron.isHidden = !isFolder
        if let chevronSymbol {
            chevron.image = Self.symbolImage(chevronSymbol, configuration: Self.chevronConfiguration)
        }
        label.font = .systemFont(ofSize: ChalkMetrics.sidebarRowFontSize)
        if isPlaceholder {
            // The "Empty" sentinel, on the name column like any row.
            label.textColor = .chalkTextFaint
        } else {
            // Quiet names at one weight; the open document and the selection
            // brighten to primary, the pill behind them marking the state.
            label.textColor = prominent ? .chalkTextPrimary : .chalkTextSecondary
        }
        // Never overwrite the text while the row edits: the field holds what
        // the user typed, which a refused name must keep.
        if !isEditing, label.stringValue != name { label.stringValue = name }
    }

    // MARK: - Inline rename

    /// Turn the name into a field, take the keyboard and preselect the base
    /// name. A row already editing keeps its text and only re-takes focus.
    func beginEditing(name: String, onCommit: @escaping (String) -> Bool, onCancel: @escaping () -> Void) {
        self.onCommit = onCommit
        self.onCancel = onCancel
        if !isEditing {
            isEditing = true
            originalName = name
            label.stringValue = name
            label.isEditable = true
            label.isSelectable = true
            label.textColor = .chalkChromeFg
            label.font = .systemFont(ofSize: ChalkMetrics.sidebarRowFontSize)
        }
        focusField()
    }

    /// Back to a label. `resign` hands focus to `next` (the table) so the
    /// keyboard does not go dark after a rename.
    func endEditing(focusReturningTo next: NSResponder?) {
        guard isEditing else { return }
        isEditing = false
        onCommit = nil
        onCancel = nil
        let hadFocus = label.currentEditor() != nil
        label.isEditable = false
        label.isSelectable = false
        if hadFocus, let window, let next {
            window.makeFirstResponder(next)
        }
    }

    private func focusField() {
        guard let window else { return }
        guard label.currentEditor() == nil else { return }
        window.makeFirstResponder(label)
        selectBaseName()
    }

    /// Select the name before its extension, so typing keeps ".tex".
    private func selectBaseName() {
        guard let editor = label.currentEditor() else { return }
        editor.selectedRange = FileNaming.stemRange(of: label.stringValue)
    }

    /// Esc cancels.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        finish { onCancel?() }
        return true
    }

    /// Return commits; a refused name keeps the field. Losing focus commits a
    /// valid name and cancels an invalid one, so the user is never trapped. A
    /// click in the Library tree cancels: picking another row discards the rename.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard isEditing, !isFinishing else { return }
        let movement = (notification.userInfo?["NSTextMovement"] as? Int) ?? NSOtherTextMovement
        let name = label.stringValue
        if movement == NSReturnTextMovement {
            var accepted = false
            finish { accepted = onCommit?(name) ?? true }
            if !accepted, isEditing {
                // The field editor has already resigned on Return; the row
                // keeps the typed text and takes the keyboard back.
                DispatchQueue.main.async { [weak self] in self?.focusField() }
            }
            return
        }
        finish {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !isClickInTree,
               FileNaming.validateRename(trimmed, current: originalName) == nil,
               onCommit?(name) == true {
                return
            }
            onCancel?()
        }
    }

    /// Whether the event ending the edit is a click inside this row's table.
    /// The table takes focus on mouse-down, before its row action runs.
    private var isClickInTree: Bool {
        guard let event = NSApp.currentEvent, event.window === window,
              [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type),
              let tree = enclosingScrollView else { return false }
        return tree.bounds.contains(tree.convert(event.locationInWindow, from: nil))
    }

    private func finish(_ body: () -> Void) {
        isFinishing = true
        body()
        isFinishing = false
    }

    #if DEBUG
    var isEditingForTesting: Bool { isEditing }
    #endif
}

/// An area header's trailing slot: the entry count at rest, the fold chevron
/// while the area is collapsed, never both. Cross-faded in a fixed frame so
/// folding never shifts the header's text.
final class HeaderTrailingSlot: NSView {
    private let count = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private var isCollapsed = false
    private var widthConstraint: NSLayoutConstraint!

    override init(frame: NSRect) {
        super.init(frame: frame)
        count.font = .systemFont(ofSize: ChalkMetrics.sidebarCountFontSize)
        count.textColor = .chalkTextFaint
        count.alignment = .right
        count.translatesAutoresizingMaskIntoConstraints = false
        chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        chevron.imageScaling = .scaleNone
        chevron.contentTintColor = .chalkTextFaint
        chevron.alphaValue = 0
        chevron.translatesAutoresizingMaskIntoConstraints = false
        addSubview(count)
        addSubview(chevron)
        widthConstraint = widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            widthConstraint,
            count.trailingAnchor.constraint(equalTo: trailingAnchor),
            count.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// A zero count shows nothing at all: an empty area already says so with
    /// its "Empty" row, and "0" reads as a defect.
    func apply(count value: Int, collapsed: Bool) {
        count.stringValue = value > 0 ? "\(value)" : ""
        let changed = collapsed != isCollapsed
        isCollapsed = collapsed
        widthConstraint.constant = max(count.intrinsicContentSize.width,
                                       chevron.intrinsicContentSize.width)
        let show = { [self] in
            chevron.alphaValue = collapsed ? 1 : 0
            count.alphaValue = collapsed ? 0 : 1
        }
        guard changed else {
            show()
            return
        }
        chalkAnimateStyle(over: ChalkMetrics.motionFast, show)
    }

    #if DEBUG
    var stateForTesting: (count: String, showsChevron: Bool) {
        (count.alphaValue > 0.5 ? count.stringValue : "", chevron.alphaValue > 0.5)
    }
    #endif
}

/// A Location header: the area's name, a second line when the folder lost
/// sandbox access, and the trailing slot. Its row folds on click and carries
/// the Location's menu.
final class LibraryHeaderCellView: NSView {
    static let identifier = NSUserInterfaceItemIdentifier("library-header")

    let nameLabel = NSTextField(labelWithString: "")
    let secondaryLabel = NSTextField(labelWithString: "")
    let slot = HeaderTrailingSlot()
    /// Marks a favorite. Zero-width when hidden, so other headers keep their full name width.
    let favoriteMark = NSImageView()
    private var nameTop: NSLayoutConstraint!
    private var markWidth: NSLayoutConstraint!
    private var markGap: NSLayoutConstraint!
    private static let favoriteMarkSize: CGFloat = 9
    private static let favoriteMarkGap: CGFloat = 4

    static let leading: CGFloat = 8
    static let trailing: CGFloat = 8
    /// The first area sits against the chrome floor, which already separates
    /// it; the 22pt block of air belongs BETWEEN areas.
    static let firstTopMargin: CGFloat = 8
    static let topMargin: CGFloat = ChalkMetrics.sidebarSectionTopMargin
    static let bottomMargin: CGFloat = ChalkMetrics.sidebarSectionBottomMargin
    static let nameFont = NSFont.systemFont(ofSize: ChalkMetrics.sectionHeaderFontSize, weight: .semibold)
    static let secondaryFont = NSFont.systemFont(ofSize: ChalkMetrics.sidebarCountFontSize)
    static let secondaryGap: CGFloat = 2

    /// The row height for a header: margins plus its one or two lines, so the
    /// table never self-sizes a row.
    static func height(isFirst: Bool, needsReauthorization: Bool) -> CGFloat {
        let top = isFirst ? firstTopMargin : topMargin
        var height = top + lineHeight(nameFont) + bottomMargin
        if needsReauthorization { height += secondaryGap + lineHeight(secondaryFont) }
        return ceil(height)
    }

    private static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        nameLabel.font = Self.nameFont
        nameLabel.textColor = .chalkTextPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.maximumNumberOfLines = 1
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        secondaryLabel.font = Self.secondaryFont
        secondaryLabel.textColor = .chalkTextMuted
        secondaryLabel.maximumNumberOfLines = 1
        secondaryLabel.lineBreakMode = .byTruncatingTail
        secondaryLabel.translatesAutoresizingMaskIntoConstraints = false
        secondaryLabel.isHidden = true
        slot.translatesAutoresizingMaskIntoConstraints = false
        favoriteMark.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: "Favorite")?
            .withSymbolConfiguration(.init(pointSize: Self.favoriteMarkSize, weight: .semibold))
        favoriteMark.contentTintColor = .chalkTextMuted
        favoriteMark.translatesAutoresizingMaskIntoConstraints = false
        favoriteMark.isHidden = true
        addSubview(favoriteMark)
        addSubview(nameLabel)
        addSubview(secondaryLabel)
        addSubview(slot)
        nameTop = nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: Self.firstTopMargin)
        markWidth = favoriteMark.widthAnchor.constraint(equalToConstant: 0)
        markGap = favoriteMark.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 0)
        NSLayoutConstraint.activate([
            markWidth,
            markGap,
            nameTop,
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.leading),
            favoriteMark.trailingAnchor.constraint(lessThanOrEqualTo: slot.leadingAnchor, constant: -6),
            favoriteMark.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            secondaryLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            secondaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.trailing),
            secondaryLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: Self.secondaryGap),
            slot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailing),
            slot.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            slot.heightAnchor.constraint(equalTo: nameLabel.heightAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func configure(location: Location, isFirst: Bool, count: Int, collapsed: Bool) {
        nameLabel.stringValue = location.name
        nameTop.constant = isFirst ? Self.firstTopMargin : Self.topMargin
        if location.needsReauthorization {
            // Sandbox lost this folder (moved, deleted, or a pre-sandbox
            // bookmark): dim it and name the re-grant gesture.
            nameLabel.textColor = .chalkTextMuted
            secondaryLabel.stringValue = "No access \u{2014} right-click to grant"
            secondaryLabel.isHidden = false
        } else {
            nameLabel.textColor = .chalkTextPrimary
            secondaryLabel.isHidden = true
        }
        favoriteMark.isHidden = !location.isFavorite
        markWidth.constant = location.isFavorite ? Self.favoriteMarkSize + 2 : 0
        markGap.constant = location.isFavorite ? Self.favoriteMarkGap : 0
        slot.apply(count: count, collapsed: collapsed)
    }
}
