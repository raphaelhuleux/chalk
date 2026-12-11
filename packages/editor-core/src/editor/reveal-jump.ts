/**
 * The motion of a jump to a line (outline, Quick Open, SyncTeX): the text
 * glides the last stretch into place and the target line is tinted for a
 * moment, so the eye lands on it. The jump itself stays CodeMirror's instant
 * `scrollIntoView`; only the last `glidePx` are travelled, so a far jump never
 * scrolls through unmeasured text.
 */
import { StateEffect, StateField, type Extension } from '@codemirror/state';
import { Decoration, EditorView, type DecorationSet } from '@codemirror/view';

const glidePx = 96;
const glideMs = 220;
const flashMs = 900;
/** How far below the scroller's top a jump lands its line; it clears the
 *  translucent chrome band. `MountedEditor.getReadingLine` reads past it. */
export const revealMargin = 100;

const setFlash = StateEffect.define<number | null>();

const flashLine = Decoration.line({ class: 'cm-reveal-flash' });

const flashField = StateField.define<DecorationSet>({
  create: () => Decoration.none,
  update(deco, tr) {
    deco = deco.map(tr.changes);
    for (const effect of tr.effects) {
      if (!effect.is(setFlash)) continue;
      deco =
        effect.value === null
          ? Decoration.none
          : Decoration.set([flashLine.range(tr.state.doc.lineAt(effect.value).from)]);
    }
    return deco;
  },
  provide: (field) => EditorView.decorations.from(field),
});

export function revealJumpExtension(): Extension {
  return flashField;
}

function motionAllowed(): boolean {
  return typeof matchMedia !== 'function' || !matchMedia('(prefers-reduced-motion: reduce)').matches;
}

const flashTimers = new WeakMap<EditorView, number>();
const glides = new WeakMap<EditorView, () => void>();

/** Jump to `pos` with the line at the top, then glide and tint it. */
export function revealJump(view: EditorView, pos: number): void {
  glides.get(view)?.();
  const scroller = view.scrollDOM;
  const before = scroller.scrollTop;
  view.dispatch({
    selection: { anchor: pos },
    // y:'start' puts the line at the top (a plain scrollIntoView only nudges
    // to the nearest edge).
    effects: [EditorView.scrollIntoView(pos, { y: 'start', yMargin: revealMargin }), setFlash.of(pos)],
  });
  window.clearTimeout(flashTimers.get(view));
  flashTimers.set(
    view,
    window.setTimeout(() => {
      if (view.dom.isConnected) view.dispatch({ effects: setFlash.of(null) });
    }, flashMs),
  );
  if (!motionAllowed()) return;
  // CodeMirror applies the scroll at the end of its next measure, after every
  // measure request has run, so the landing is read off the scroll event:
  // it fires before that frame paints, and the glide backs up from there.
  const landed = () => {
    window.clearTimeout(giveUp);
    const travel = Math.max(-glidePx, Math.min(glidePx, scroller.scrollTop - before));
    if (Math.abs(travel) >= 2) glide(view, travel);
  };
  // No scroll event: the line was already in place.
  const giveUp = window.setTimeout(() => scroller.removeEventListener('scroll', landed), 200);
  scroller.addEventListener('scroll', landed, { once: true, passive: true });
}

function glide(view: EditorView, travel: number): void {
  const scroller = view.scrollDOM;
  let frame = 0;
  const stop = () => {
    cancelAnimationFrame(frame);
    scroller.removeEventListener('wheel', stop);
    scroller.removeEventListener('pointerdown', stop);
    scroller.removeEventListener('keydown', stop);
    glides.delete(view);
  };
  // The reader's own input takes the scroll back at once.
  scroller.addEventListener('wheel', stop, { passive: true });
  scroller.addEventListener('pointerdown', stop, { passive: true });
  scroller.addEventListener('keydown', stop);
  glides.set(view, stop);
  // Relative steps: another scroll in the same frames (typewriter mode
  // recentring, CM6 swapping estimated heights for measured ones) composes
  // with the glide instead of being overwritten by it.
  scroller.scrollTop -= travel;
  const start = performance.now();
  let done = 0;
  const step = (now: number) => {
    const t = Math.min(1, (now - start) / glideMs);
    const eased = 1 - Math.pow(1 - t, 3);
    // Whole pixels: scrollTop rounds, and rounded fractions would not sum to `travel`.
    const reached = Math.round(travel * eased);
    scroller.scrollTop += reached - done;
    done = reached;
    if (t < 1) frame = requestAnimationFrame(step);
    else stop();
  };
  frame = requestAnimationFrame(step);
}
