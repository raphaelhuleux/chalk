import AppKit
import ChalkKit

/// The full-window scrim behind a palette. A click on the dim area (outside
/// the card's content) dismisses; clicks on the card reach its field and rows.
final class PaletteBackdropView: ThemedView {
    var onTapOutside: (() -> Void)?
    weak var content: NSView?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        refreshColors()
    }

    override func refreshColors() {
        chalkSetLayerBackground(.chalkScrim)
    }

    override func mouseDown(with event: NSEvent) {
        guard let content else { return }
        let point = content.convert(event.locationInWindow, from: nil)
        if content.bounds.contains(point) { return }
        onTapOutside?()
    }
}

/// One palette overlay: dim backdrop, glass card, click-to-dismiss, and the
/// instant reveal and short fade-out. Quick Open (⌘O) and the outline palette (⌘P) each
/// own one. In-window overlays, not sheets, so opening is a view toggle with
/// no window animation. Nothing palette-specific lives here; exclusion, focus
/// return and the rest stay in `RootSplitViewController`.
final class PaletteOverlayHost {
    /// The full-window scrim, and the click-to-dismiss target.
    let backdrop = PaletteBackdropView()
    /// The glass card inside `backdrop`, animated independently of the scrim.
    private(set) var card: ChalkGlassView?
    private(set) var isVisible = false
    /// Set by `present(holdingReveal: true)` until `releaseReveal` runs the animation.
    private var revealHeld = false
    private weak var content: NSView?
    private var cardHeight: NSLayoutConstraint?

    /// Add the overlay to `root`, hidden, above everything the root holds at
    /// that moment. View controller containment stays with the caller.
    func mount(in root: NSView, content: NSView, onBackdropTap: @escaping () -> Void) {
        self.content = content
        backdrop.content = content
        backdrop.onTapOutside = onBackdropTap
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        backdrop.isHidden = true
        root.addSubview(backdrop, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: root.topAnchor),
            backdrop.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            backdrop.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        content.translatesAutoresizingMaskIntoConstraints = false
        let cardWrap = ChalkGlassView(style: .palette, cornerRadius: ChalkMetrics.paletteRadius)
        cardWrap.translatesAutoresizingMaskIntoConstraints = false
        cardWrap.wantsLayer = true
        card = cardWrap
        backdrop.addSubview(cardWrap)
        cardWrap.contentView.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: cardWrap.contentView.topAnchor),
            content.leadingAnchor.constraint(equalTo: cardWrap.contentView.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: cardWrap.contentView.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: cardWrap.contentView.bottomAnchor),
        ])

        let width = cardWrap.widthAnchor.constraint(equalToConstant: ChalkMetrics.paletteWidth)
        width.priority = .defaultHigh
        // The card hugs its results; the palette reports its natural height via setCardHeight.
        let height = cardWrap.heightAnchor.constraint(equalToConstant: 420)
        height.priority = .defaultHigh
        cardHeight = height
        NSLayoutConstraint.activate([
            // Centered on both axes in the window (the iA Writer Quick Search placement).
            cardWrap.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
            cardWrap.centerYAnchor.constraint(equalTo: backdrop.centerYAnchor),
            width,
            cardWrap.widthAnchor.constraint(lessThanOrEqualTo: backdrop.widthAnchor, constant: -80),
            height,
            // The height (defaultHigh) gives when the window is too short.
            cardWrap.topAnchor.constraint(greaterThanOrEqualTo: backdrop.topAnchor, constant: 40),
            cardWrap.bottomAnchor.constraint(lessThanOrEqualTo: backdrop.bottomAnchor, constant: -40),
        ])
    }

    /// The palette's reported natural height, ignored while it hasn't moved.
    func setCardHeight(_ newHeight: CGFloat) {
        guard let cardHeight, abs(cardHeight.constant - newHeight) > 0.5 else { return }
        cardHeight.constant = newHeight
    }

    /// Opening is instant (a palette is summoned to type into); only closing fades, briefly.
    private static let fadeOutDuration: TimeInterval = 0.06

    private var motionAllowed: Bool { backdrop.chalkMotionAllowed }

    /// Unhide, settle layout, run `beforeAnimating`, then show at once.
    /// `holdingReveal` keeps the overlay transparent, though live (its field can take the
    /// keyboard), until `releaseReveal`: a palette whose content arrives a frame later opens
    /// at its real height instead of growing out of its empty state.
    func present(holdingReveal: Bool = false, beforeAnimating: () -> Void = {}) {
        guard let root = backdrop.superview else { return }
        isVisible = true
        backdrop.isHidden = false
        root.layoutSubtreeIfNeeded()
        beforeAnimating()
        if holdingReveal {
            revealHeld = true
            backdrop.alphaValue = 0
            return
        }
        showNow()
    }

    /// Run the reveal `present(holdingReveal: true)` held back. A no-op once released or hidden.
    func releaseReveal() {
        guard revealHeld, isVisible, let root = backdrop.superview else { return }
        revealHeld = false
        root.layoutSubtreeIfNeeded()
        showNow()
    }

    /// Show at once. Cancels a fade-out still in flight from a quick close, which would
    /// otherwise play on to transparent before the model value shows.
    private func showNow() {
        backdrop.layer?.removeAllAnimations()
        card?.layer?.removeAllAnimations()
        backdrop.alphaValue = 1
        card?.alphaValue = 1
        card?.layer?.transform = CATransform3DIdentity
    }

    /// Fade out, then hide and reset. `beforeResigning` runs before the card
    /// gives up the keyboard. A reopen during the fade makes the completion
    /// skip hiding.
    func dismiss(beforeResigning: () -> Void = {}) {
        isVisible = false
        revealHeld = false
        beforeResigning()
        resignContentFocus()
        guard motionAllowed, let card else {
            backdrop.isHidden = true
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fadeOutDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            backdrop.animator().alphaValue = 0
            card.animator().alphaValue = 0
        }, completionHandler: { [weak self, backdrop, card] in
            guard !(self?.isVisible ?? false) else { return }
            backdrop.isHidden = true
            backdrop.alphaValue = 1
            card.alphaValue = 1
        })
    }

    /// Give up the keyboard if the card holds it (the search field's editor),
    /// so no keystroke lands in a hidden field.
    private func resignContentFocus() {
        guard let content, let window = content.window else { return }
        let responder = window.firstResponder
        let holder: NSView? = (responder as? NSTextView)?.delegate as? NSView ?? responder as? NSView
        if let holder, holder.isDescendant(of: content) {
            window.makeFirstResponder(nil)
        }
    }

    #if DEBUG
    /// The card's frame in the host root's coordinates; null while unmounted.
    var cardFrameForTesting: CGRect {
        guard let card, let root = backdrop.superview else { return .null }
        return root.convert(card.frame, from: backdrop)
    }
    #endif
}
