# Motion

The contract for every chrome transition: what moves, what never moves, on what clock, and what a test asserts.
Written 2026-08-23 (the polish night). Companion to [ui-correctness.md](ui-correctness.md); the transition matrix and the contract tests in `ChalkTests` enforce the testable half.

## Principles

- The text surface never reflows mid-motion and never shows stale tiles. The webview's bounds change exactly once per transition, BEFORE the visible motion, under a bitmap of its old pixels ("The covered flip" below).
- When the motion stops, the transition is over. Nothing settles, fades or shifts afterwards.
- One transition, one clock. Every element that moves in the same transition shares one duration token and one curve. The AppKit strip follows a duration carried in the notification payload; it never picks its own.
- Motion explains geometry: panels slide from their resting edge; nothing teleports; a canceled transition rewinds cleanly (`.beginFromCurrentState`, idempotent settle).
- Reduce Motion swaps slides for instant placement but keeps every correctness cover (a mismatch flash is a bug, not a motion).
- At rest, nothing animates.

## Tokens

| Token | Value | Curve | Used by |
| --- | --- | --- | --- |
| `motionTab` | 0.10 | ease-out | tab hover fills, dirty-dot/close swap, tab switch cross-fade |
| `motionFast` | 0.15 | ease-out | the active underline's slide (on `motionSlideCurve`), band fade-in after fullscreen, cover fades |
| `motionStandard` | 0.20 | ease-in-out | zen chrome fade, appearance cross-dissolve, sheets |
| `motionDropTarget` | 0.07 | ease-out | the tab-drag drop indicator moving between zones (VS Code's value) |
| `motionSidebar` | 0.26 | `motionSlideCurve` | every panel slide: the Library column, the trailing slot, the editor content translation, the chip inset |
| auto-hide | 0.22 | `motionSlideCurve` | band/pill auto-hide |
| `motionSlideCurve` | cubic-bezier(0.2, 0.9, 0.3, 1) | | everything that slides: most of the travel in the first third, then a long settle. The named ease-out is too flat for a slide and read as sluggish. |

No springs on anything that moves the webview or its cover; springs overshoot and the cover cannot overshoot a remote layer.

## The covered flip

How a panel that resizes the text column moves (the Library, the trailing slot). Since 2026-12-08; it replaces "slide the frozen old layout, then reflow under a cover", whose reflow came after the motion and showed as a 150 ms ghost at rest.

1. Ask: snapshot the page's old pixels and have the page say where its text column starts (`measureTextLeading`). Nothing on screen changes.
2. Reflow: the bitmap goes over the pixels it was taken from, inside the content view; the frames take their FINAL layout in one pass; the panel and the content are drawn back where they came from by a held translation (`chalkHoldSlide`). The page reflows once, hidden.
3. Motion, once the page has painted (two in-page rAFs): the panel and the content slide home on `motionSidebar`, the bitmap riding the content and fading over `motionFast`. The old and the new layout cross-fade while they travel, lined up on the text column, so only what really differs (a centred equation, a re-wrapped line) dissolves.
4. End: the held animations come off; the frames were already right.

What building it taught:

- The wait before the motion is latency on a key press: measured 30 to 65 ms. The gate's backstops are short there (`WebPaintGate.Timing.beforeMotion`: 0.08 s for the snapshot, 0.12 s for the paint); past them the slide runs uncovered rather than late.
- The offset between the two layouts cannot come from frames alone: the page centres its column by its own CSS, and a palette can narrow it with a rule only the page knows about. A 5 pt error doubles every line for the length of the fade, so the page is asked (before the reflow and right after it); the frame arithmetic is the fallback.
- A closing panel keeps its frame until its slide ends and parks afterwards. AppKit stops drawing the text of a view whose frame has left the window, so a panel parked up front slid out empty.
- The band's cut-out for the trailing slot covers the slot's whole open rect while it slides (`outlinePanelFrame`); following the frame painted the band over a panel still on screen.
- `chalkSlide` without an explicit start read the presentation layer, which had not yet seen a transform written in the same turn: the Library popped in at its place instead of sliding. A slide that has a known start passes it.
- A toggle mid-slide reverses the slide's TARGET (`isSidebarHeadedVisible`), not the placement it happens to have reached, and the slide in flight lands on its target at once.

## Transitions

### Sidebar show/hide

Moves: the Library column, the editor content (by the text column's own travel) and the tab chips' leading inset, all at the start of the motion, on one clock.
Never moves: the band frame, the pill. The webview's bounds change once, in the flip's reflow.
Showing snaps the whole placement in the reflow, with the column held off screen. Hiding gives the editor the column's room in the reflow and hides the column when its slide ends.
Test: `SidebarSlideContractTests` (nothing changes in the turn of the ask, the reflow lands before the motion with the content held, one reflow per transition, the slide still runs under a dead snapshotter or paint gate, a rapid re-toggle lands the first slide and discards its late answer), transition matrix equality with the fresh state.

The notes below predate the covered flip; the freeze and the post-slide settle they describe are gone, the cancel epoch and the strip's clock still hold.

Implemented 2026-08-24 (C1); what building it taught:

- The settle is `WebPaintGate` (mac/Chalk/App/WebPaintGate.swift). "Release armed before any async step" became TWO clocks funneling into two idempotent steps: a snapshot backstop (0.25 s) that runs the covered reflow without the bitmap, and a paint backstop (0.6 s) that fades a cover whose in-page rAF gate never answers. One armed release was not enough — the snapshot and the paint stall independently.
- "Target posted at slide START" needs two mechanisms, one per direction. Show: the snap's own layout pass emits the divider post, so the slide code runs that pass with the duration (`applyBandLayout(stripInsetOver:)`) rather than posting itself. Hide: the display mode only changes in the completion, so the slide start posts the TARGET inset (0) explicitly and the completion's layout pass dedupes to silence.
- A canceled slide's animation completion still fires (finished=false), and it used to run the settle into the NEXT slide — unfreezing mid-motion, the exact flicker the freeze prevents. The cancel bumps a slide epoch; a completion from a stale epoch does nothing. The contract test fires the canceled settle's held snapshot mid-new-slide to pin this.
- The strip applies the payload clock only to the slide's one big jump (>40 pt); the dense small deltas of a live divider drag stay instant, and an untagged post (bind replay) is instant too — a replayed inset is state restoration, not motion.

AppKit shell (2026-10-16), what porting it taught:

- AppKit resets a layer-backed view's layer `transform` when it lays the view out, and the hide re-lays the editor column out in the slide's completion. The slide animation therefore holds its end state itself (`fillMode = .forwards`, not removed on completion) until `chalkEndSlide`; with a removed-on-completion animation the content snapped to the untranslated frame for the frames before the settle's snapshot arrived.
- The settle cover's bitmap is placed from the PRESENTATION layers (`presentedTranslation`), not from `NSView.convert` (frames only) nor the model transform (reset, see above). Either placed the bitmap a sidebar's width from the content it covered, where it faded as a ghost.
- Recorded, not eyeballed: `scripts/screenshots/winrec.swift` records one window as a frame sequence through ScreenCaptureKit, and `CHALK_DEBUG_SCRIPT` drives the shell on a clock, so a one-frame ghost shows up as a number in a per-frame measurement.

### Tab switch

A tab CLOSE rebuilds the row in the same frame the surface swaps: the frames are final at once, the neighbours slide into the gap and the underline slides to the new active name. No name fades out first; that left a hole and an unmarked row for 150 ms.

Every rebuild is a FLIP (`HeaderTabStrip.slideNames`): a name that stays starts where its predecessor stood and slides home over `motionFast` on `motionSlideCurve`; a name with no predecessor (a new tab) fades in on the same clock. Layer animations only, so hit testing and the underline's target are never behind the model. Reduce Motion: none.

- Moves: an alpha cross-fade between the outgoing and incoming surface views over `motionTab`, with both views hosted for the duration of the fade; and, since Paper (2026-08-24), the accent underline SLIDES to the new name on the same clock, ease-out.
- Never moves: the geometry of either surface, and the incoming surface already carries the current theme and chrome-top inset before it becomes visible. The names move only as far as the rebuild moves them (the active name's reserved slot), by the FLIP above.
- Test: both views hosted during the fade and exactly one after it, plus the theme and inset ordering; `TabNameRowTests` pins the underline's placement and that it slides on a SWITCH and stays still on any other rebuild.

The underline belongs to the ROW, not to a tab, and that is what makes the slide possible: every model change rebuilds the names, so a per-tab accent could only ever blink. What building it taught:

- A rebuilt row is not measured when the row's own layout pass runs. The new active name reported 0x0, the underline hid itself, and nothing scheduled another pass — so it stayed hidden for the rest of the session. The placement now settles the row's subtree first, and treats an unmeasured name as "try again next pass" rather than as "no active tab": hiding on a transient zero is a flicker, not a state.
- Both hosts do the same thing in their own idiom (`UIView.animate` / `NSAnimationContext`), from one clock token, because the row exists twice.

Implemented 2026-08-24 (C2); what building it taught:

- A rapid A→B→A switch brings the fading-out view back as the ACTIVE surface while the A→B fade's completion is still pending — the completion must never remove the view the active tab currently owns (`TabSwitchContractTests` pins it by switching back mid-fade).
- AppKit (2026-10-16): a new tab's `WKWebView` composites one WHITE frame when its page process first paints, and alpha 0 on the web view did not stop it (the content is a remote layer). The surface keeps an opaque editor-toned cover over the web view until the page reports `ready` and has painted two frames (`PrePaintCoverView`, lifted on a double rAF with a 0.5 s backstop).
- AppKit (2026-10-16): for the same reason an alpha cross-fade between two surfaces cut in one frame. The fade is on a BITMAP of the outgoing page (`EditorSurface.captureSnapshot`): the incoming goes in under the outgoing, which keeps the screen until its snapshot lands (a 0.1 s backstop gives up on a page that is not up), then the bitmap replaces it on top and fades out over `motionFast`. A rapid switch back keeps the outgoing, as before.
- AppKit (2026-10-16): a tab reinstalled after the column widened behind it (a zen round trip hid the Library) showed WebKit's unpainted strip in the construction-time under-page colour for three frames. `underPageBackgroundColor` now follows every appearance push, in the theme's editor tone, so an exposed strip is invisible.
- Tab CLOSE keeps its instant surface swap: `performClose` tears the closing surface down before the neighbor activates, so there is no outgoing view to fade. The close's motion is the underline's slide.
- The ordering rule is pinned by a DEBUG event trail on the activate path (appearance, chrome-top, install), not by intercepting the webview — install is the moment a surface can first become visible, so "dressed before install" is the testable form of "dressed before visible".

### Zen / normal (focus and typewriter change only the writing surface)

Moves: the name row and the pill fade (`motionStandard`); Library leaves through the sidebar slide; the page's resting offset glides by FLIP (set `--chalk-chrome-top`, counter-translate, transition the transform to 0) so the caret keeps its screen position.
Never moves: the webview bounds; the editor column edges.
Mac windowed: default is the faded-strip lane (chrome fades, titlebar stays); the collapsed-titlebar lane resizes the window content and cannot glide (owner decision recorded in the night report).
Test: resting line identical through a round trip; transition matrix equality.

Implemented 2026-08-24 (C3); what building it taught:

- The fade lane did NOT cascade, so the collapse lane was later removed outright (it had survived as a never-selected `MacZenStripLane.collapse` fallback). The zen path posts the fade, `TabChromeOwnership` keeps the strip FADED through every ownership re-application ("reset to shown" would stand visible chips over a zen window) and `MacStripExpectation.forState`'s windowed-zen expectation is visible+faded.
- AppKit hit-tests `alphaValue`-0 views, so the glue HIDES the strip after the fade-out completes and un-hides before the fade-in; `setChromeVisible` (full-screen exit re-shows the toolbar unconditionally) also respects a standing chip fade. The fade's clock rides the `setFaded` payload (`duration`); an untagged post keeps the glue's auto-hide 0.22.
- On the fade lane, windowed-Mac zen does not move the resting offset at all: the transparent titlebar keeps its height and stays the reserving chrome, so `restingLineSitsOneLineBelowTheReserve` holds with no glide. The glide shows where a band is actually reclaimed: full screen (band → 0).
- The FLIP is really two mechanisms: a SCROLLED document absorbs the whole delta in `scrollTop` (the text under the caret does not move — pinned by a Playwright check that `coordsAtPos` is identical before and after), and only the residual a resting document cannot absorb is transform-glided. The transform rides `#root` (the host shell's mount element, an ancestor CM6 does not own); the padding itself never transitions (CM6 reflows per animated frame and the caret layer lags). Reduce Motion / `.instant` take the plain var set — placement, not motion — which also means a scrolled document keeps its (pre-C3) caret jump there; recorded, not fixed.
- Construction is placement: `ChromeMatrixHost.makeRoot` drives configuration under `.instant` and restores the caller's policy, because a zen cell built on `.system` returns mid-fade and poisons the fresh-layout cache.
- AppKit (2026-10-16): the band's fade-IN is an explicit opacity animation on its layer over a final model (visible, alpha 1): un-hiding and fading through the animator in the same turn popped the band in one frame. The presentation pass also writes the auto-hide state before the fade, since that write sets the alpha outright.
- The band presence has one seam (`setBandHidden(_:fadeOver:)`): zen passes a duration, every other presentation pass stays instant, and both lanes land `isHidden` set + alpha 1; a stale fade-out completion is epoch-discarded so a rapid re-toggle cannot hide the band it just re-showed. The H-6 no-glue Mac fallback keeps its snap outright — hiding that band resizes the columns through the safe area, a webview bounds change no fade can mask.
- Test: `ZenTransitionContractTests` (t=0 facts on the animated lane, fresh-layout equality for enter and round trip, instant-lane end-state identity, the strip decision against the oracle, the glide request with its clock).

### Appearance (light/dark)

Order: snapshot the webview (old colors) -> opaque cover -> in one turn: trait flip + `data-theme` push + per-chrome-view cross-dissolve (`motionStandard`) -> in-page paint gate -> cover fade (`motionFast`).
Never: a frame showing the new native chrome over the old page colors or the reverse.
Reduce Motion: same covers, zero-duration fades.
Test: ordering probe (cover before trait flip, gone after gate/backstop).

Implemented 2026-08-24 (C4); what building it taught:

- `WebPaintGate` was reused unchanged — the appearance transition is the sidebar settle with `reflow` = "the one covered turn" (override flip + `data-theme` push + the three chrome dissolves + the presented-sheet walk) and no geometry change.
- The dissolves run on headerBar, footerBar and the sidebar's view SEPARATELY, begun before the flip in the same turn: `UIView.transition` captures each view's old-theme presentation at call time and cross-fades to whatever the turn's trait flip restyles. The root view is never transitioned — its snapshot includes the webview's remote layer, which comes back empty.
- The SYSTEM route (Auto) cannot honor "cover before the trait flip": the OS has flipped the trait — and the native chrome — before `traitCollectionDidChange` fires. What the cover still owns there is the page's slower async repaint, the torn half; the container's own trait hook stands down while a root orchestrates (`hostOwnsAppearanceTransitions`), so the page can only flip UNDER the cover on either route. The honest system-route contract is "page flips only under the cover", and that is what the probe asserts.
- The cover's background is the DYNAMIC editor color on purpose: it resolves old at install and re-resolves new when the trait flips beneath it, so the frame around the old-pixels bitmap never disagrees with the incoming chrome (and a dead-snapshotter cover degrades to a plain new-color sheet).
- The preference route is guarded on a real override change — the Settings broadcast re-applies on every general change, and an unchanged preference must not flash a cover. A rapid re-toggle cancels the previous settle (its late gate answer is a no-op) so an old cover never fades over the newer transition's pixels. A root with no hosted surface (viewDidLoad, no tabs) applies directly; nothing can tear.
- Test: `AppearanceTransitionContractTests` (ordering probe on both routes, unchanged-preference no-op, `.instant` standing in for Reduce Motion with the cover kept, the paint backstop, the rapid-toggle cancel).

### Fullscreen (Mac)

The ownership swap (AppKit strip <-> UIKit band) happens at the will-transition edge so the system animation carries the final chrome; the incoming band fades in over `motionFast`.
Test: transition matrix equality windowed<->fullscreen; the screenshot diff lane for the visual half.

### Outline panel

Slides from the trailing edge over `motionSidebar`, the content column pushing or the panel overlaying per `outlinePanelPushMinimumEditorWidth`. Where it pushes it is a covered flip (`setSlotVisible`); an overlaying slot moves no text and just slides. Animating the layout instead let the page jump to its final wrap a few frames in, beside a blank gap the panel had not reached. AppKit (2026-10-16): the panel's view is layer-backed and laid out at its off-screen start before the slide; without the layer its own frame snapped to the final place while its layer-backed children slid in, a dark block one frame ahead of them.

A second panel arriving in an open slot whose column stays pushed is a covered flip too (`presentSlot`): the column is pinned ahead to the width the refitted slot will leave it, reflows hidden, and then the slot widens on the slide's clock. `isSlotRefitDeferred` keeps layout passes from refitting the slot before that.

The outline and the PDF share that slide when the slot is closed. In an open slot, the second panel arrives on the same clock: the slot widens against the editor and clips, so the outline slides in from the window edge pushing the PDF left, and the PDF is uncovered from under the slot's leading edge. Closing one runs it backwards.

### A tab shown at a new width

A background tab's page keeps the layout of the width it last had. Brought forward after the column changed (a panel opened, the window resized), it is covered in the editor's tone until it has painted (`EditorSurface.coverUntilNextPaint`, decided by `Tab.lastShownSize`), and on a switch the outgoing bitmap holds until then (0.15 s backstop), so the old layout never shows for a frame.

### Jump to a line

Outline, Quick Open and SyncTeX jumps (`revealJump` in editor-core, both hosts). The jump itself is CodeMirror's instant scroll; the text then glides the last 96 px into place over 220 ms (cubic ease-out) and the target line carries a tint that fades over 0.9 s. Only the last stretch is travelled, so a far jump never scrolls through unmeasured text. The glide steps are relative, so typewriter recentring composes with it, and any wheel, pointer or key input stops it. The landing is read off the scroll event: CodeMirror applies a scroll target after every measure request has run. Reduce Motion: no glide, no tint animation.

### Editor scroll thumb (Mac)

WebKit's scrollbar is off in the native shell: it took its width out of the scroller, so it shifted the centred column and jumped across the page in every panel slide. `web/src/overlay-scrollbar.ts` draws a thumb over the text that fades in on scroll or when the pointer is at the trailing edge and out 0.9 s later.

### Heading rail (Mac)

`web/src/heading-rail.ts` ([spec](specs/2026-12-11-heading-rail.md)). The rail fades between 0.45 and full opacity over 120 ms as the pointer nears it. The list opens after a 150 ms rest on the rail and fades in over 120 ms; it closes 200 ms after the pointer leaves, so the move from rail to list never drops it. A row's jump is "Jump to a line". Reduce Motion: no fades.

### Library folders

A folder row's click expands or collapses through the outline view's animator over `motionFast`: the rows below slide, the children fade.

### Tab drag between groups

The drop indicator (an accent wash at 0.12 with a 0.45 border, `GroupDropOverlay`) fades in over `motionFast` and glides between zones over `motionDropTarget`, both ease-out, as VS Code's `editordroptarget.css`. Leaving every zone fades it out. The dragged name stays dimmed in its starting slot while the pointer is outside its row; another row shows a 2 pt marker with no motion. The drop itself moves no chrome: the groups re-lay at once. Reduce Motion snaps the indicator.
Test: `TabDragSessionTests` (indicator shown, cleared on drop and on cancel).

### Palettes (Quick Open, outline)

Opening is instant: no fade, rise or scale, because a palette is summoned to type into and any entrance reads as lag on a quick toggle.
Closing fades out over 0.06 s, ease-in; a reopen during that fade cancels it.
The outline palette holds its reveal until its snapshot lands (at most `outlineRevealHoldLimit`, 0.15 s), so it opens at its real height.
Reduce Motion skips the fade-out.

### Auto-hide chrome

Existing 0.22 translate+fade is kept; zen stands the band down, so auto-hide never slides it there (`applyChromeAutoHideState`). Only wheel and trackpad scrolling hides the chrome. Scrolling back up reveals it when it is quick (`ChromeAutoHidePolicy.flickDistance` within `flickWindow`, 100 pt in 0.25 s) or long (`revealDistance`, 300 pt); a pause of `pauseReset` (0.4 s) starts a new gesture, so the slow drift of re-reading never adds up to a reveal.

## Verification

- Recorded, frame by frame: `scripts/screenshots/winrec.swift` with `CHALK_DEBUG_SCRIPT` and `CHALK_DEBUG_TRACE`. Lay the frames of one transition side by side and read them; a jump, a ghost or a panel sliding empty is plain there and invisible in any still. The window must be unobscured: an occluded window stops painting and the page's rAF gate never answers.

- Contract tests: `ChalkTests/SidebarSlideContractTests`, the ordering probes, and `ChromeTransitionMatrixTests` equality with fresh layouts.
- Real pixels: `scripts/ui-transition-diff.sh` (fresh state vs same state reached through a path; zero-diff oracle).
- Smoothness: the DEBUG jank probe logs `CHALK_MOTION <name> frames=<n> hitches=<m>` around each transition; watched, not gated, until the numbers are stable.
