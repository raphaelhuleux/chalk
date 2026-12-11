/**
 * The editor's scroll thumb, drawn over the text instead of beside it
 * (native shell only). WebKit's own scrollbar takes its width out of the
 * scroller, so it moved the centred column and stood at the edge at rest; this
 * one takes no room, shows while the text scrolls or the pointer is at the
 * edge, and fades out.
 *
 * It lives on `body`, not in the editor: every `init` replaces the scroller,
 * and the shell translates `#root` for the chrome-top glide.
 */

const idleMs = 900;
const minThumb = 32;
const edgeZone = 16;
const inset = 3;

/** The editor's scroller, when a captured scroll event came from it. */
export function asEditorScroller(target: EventTarget | null): HTMLElement | null {
  return target instanceof HTMLElement && target.classList.contains('cm-scroller') ? target : null;
}

export function attachOverlayScrollbar(root: HTMLElement): void {
  const thumb = document.createElement('div');
  thumb.className = 'chalk-scroll-thumb';
  thumb.setAttribute('aria-hidden', 'true');
  document.body.appendChild(thumb);

  let scroller: HTMLElement | null = null;
  let hideTimer: number | undefined;
  let dragging: { startY: number; startTop: number } | null = null;
  let hovering = false;

  /** The track: below the tab band's reserve, where the shell's fade would feather the thumb. */
  function track(el: HTMLElement): { top: number; height: number } {
    const rect = el.getBoundingClientRect();
    const reserve = parseFloat(getComputedStyle(el).getPropertyValue('--chalk-chrome-top')) || 0;
    const top = rect.top + reserve + inset;
    return { top, height: Math.max(0, rect.bottom - inset - top) };
  }

  /** Place the thumb; false when the document fits and there is nothing to show. */
  function place(): boolean {
    const el = scroller;
    if (!el || !el.isConnected) return false;
    const range = el.scrollHeight - el.clientHeight;
    if (range <= 1) return false;
    const { top, height } = track(el);
    const size = Math.max(minThumb, (height * el.clientHeight) / el.scrollHeight);
    const travel = Math.max(0, height - size);
    thumb.style.height = `${size}px`;
    thumb.style.transform = `translateY(${top + (travel * el.scrollTop) / range}px)`;
    return true;
  }

  function show(): void {
    if (!place()) {
      thumb.classList.remove('is-visible');
      return;
    }
    thumb.classList.add('is-visible');
    window.clearTimeout(hideTimer);
    hideTimer = window.setTimeout(() => {
      if (dragging || hovering) return;
      thumb.classList.remove('is-visible');
    }, idleMs);
  }

  // One placement per frame: its layout reads would otherwise follow every scroll event.
  let queued = false;
  root.addEventListener(
    'scroll',
    (event) => {
      const target = asEditorScroller(event.target);
      if (!target) return;
      scroller = target;
      if (queued) return;
      queued = true;
      requestAnimationFrame(() => {
        queued = false;
        show();
      });
    },
    { passive: true, capture: true },
  );

  // The pointer at the trailing edge asks for the thumb, as a system scroller does.
  window.addEventListener(
    'pointermove',
    (event) => {
      if (dragging) return;
      const near = window.innerWidth - event.clientX <= edgeZone;
      if (near === hovering) return;
      hovering = near;
      if (near) scroller ??= root.querySelector<HTMLElement>('.cm-scroller');
      show(); // leaving the edge restarts the idle clock
    },
    { passive: true },
  );

  thumb.addEventListener('pointerdown', (event) => {
    if (!scroller) return;
    event.preventDefault();
    thumb.setPointerCapture(event.pointerId);
    dragging = { startY: event.clientY, startTop: scroller.scrollTop };
    thumb.classList.add('is-dragging');
  });
  thumb.addEventListener('pointermove', (event) => {
    const el = scroller;
    if (!dragging || !el) return;
    const { height } = track(el);
    const size = thumb.getBoundingClientRect().height;
    const travel = Math.max(1, height - size);
    const range = el.scrollHeight - el.clientHeight;
    el.scrollTop = dragging.startTop + ((event.clientY - dragging.startY) * range) / travel;
  });
  const endDrag = (event: PointerEvent) => {
    if (!dragging) return;
    dragging = null;
    thumb.classList.remove('is-dragging');
    if (thumb.hasPointerCapture(event.pointerId)) thumb.releasePointerCapture(event.pointerId);
    show();
  };
  thumb.addEventListener('pointerup', endDrag);
  thumb.addEventListener('pointercancel', endDrag);

  // A resize moves the track under a thumb that is showing.
  window.addEventListener('resize', () => {
    if (thumb.classList.contains('is-visible')) place();
  });
}
