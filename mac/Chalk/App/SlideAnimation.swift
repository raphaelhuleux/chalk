import AppKit

/// The translation a covered slide moves things by (docs/motion.md "The
/// covered flip"): the Library column, the trailing slot and the editor
/// content, on one clock and one curve. The frames are already final; only
/// the presentation travels.
extension CALayer {
    static let chalkSlideKey = "chalk.slide"

    /// Draw the layer `x` away from its frame until a slide or `chalkEndSlide`
    /// takes over. An animation, not a model transform: AppKit resets a
    /// layer-backed view's layer transform whenever it lays the view out.
    func chalkHoldSlide(atTranslationX x: CGFloat) {
        chalkSlide(fromTranslationX: x, toTranslationX: x, over: 3600)
    }

    /// Glide from a translation of `from` to `x` over `duration`. Without
    /// `from` it starts where the layer is on screen right now, so a slide
    /// that replaces another continues from its presentation.
    func chalkSlide(fromTranslationX from: CGFloat? = nil, toTranslationX x: CGFloat,
                    over duration: TimeInterval) {
        let start = from
            ?? ((presentation() ?? self).value(forKeyPath: "transform.translation.x") as? CGFloat) ?? 0
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = start
        animation.toValue = x
        animation.duration = duration
        animation.timingFunction = ChalkMetrics.motionSlideCurve
        // The presentation holds the end state until `chalkEndSlide`, whatever
        // the model says (see `chalkHoldSlide`): a layout pass in the slide's
        // completion must not snap the content for the frames before the end.
        animation.isRemovedOnCompletion = false
        animation.fillMode = .both
        add(animation, forKey: Self.chalkSlideKey)
    }

    /// Stop a slide where it is and land the identity.
    func chalkEndSlide() {
        removeAnimation(forKey: Self.chalkSlideKey)
        transform = CATransform3DIdentity
    }
}

extension CALayer {
    /// The shake of a refused rename (the Library's field and the tab's).
    func chalkShake() {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0, -5, 5, -3, 3, 0]
        shake.duration = ChalkMetrics.motionFast * 2
        add(shake, forKey: "chalk.shake")
    }
}

extension CATransaction {
    /// Layer geometry written from a layout pass: no implicit animation.
    static func chalkWithoutActions(_ body: () -> Void) {
        begin()
        setDisableActions(true)
        body()
        commit()
    }
}
