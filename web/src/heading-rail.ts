/**
 * The heading rail (native shell only): one tick per heading left of the text
 * column, the current section's in the accent; hovering it opens the list of
 * headings to jump to. Behaviour: docs/specs/2026-12-11-heading-rail.md.
 *
 * It lives on `body`, as the scroll thumb does (overlay-scrollbar.ts): every
 * `init` replaces the scroller, and the shell translates `#root` for the
 * chrome-top glide.
 */
import type { MountedEditor, OutlineItem } from '@chalk/editor-core';
import { asEditorScroller } from './overlay-scrollbar';

/** One 2 px tick plus a 6 px gap. Mirrors `.chalk-rail` in chalk-theme.css. */
const tickPitch = 8;
const railPad = 8;
/** By depth below the document's top heading level. */
const tickLengths = [14, 10, 7];
const maxTicks = 25;
/** The hover target's width. */
const railWidth = 24;
/** Between the rail and the column, or the rules a palette hangs left of it. */
const railClearance = 16;
const openDelayMs = 150;
const closeGraceMs = 200;
const nearZone = 60;
const editDebounceMs = 150;
const inset = 3;

export interface HeadingRail {
  /** Re-read headings and geometry on the next frame. */
  schedule(): void;
  /** Re-read once edits or host pushes have settled: a tex outline rescans
   *  the whole document, so not every keystroke. */
  scheduleAfterEdit(): void;
  /** Hide while the shell shows the same list (its Outline panel). */
  setSuppressed(on: boolean): void;
}

/** Ticks to draw: every heading, or only the top two levels once there are too many. */
export function railTicks(headings: readonly OutlineItem[]): OutlineItem[] {
  if (headings.length <= maxTicks) return headings.slice();
  const top = Math.min(...headings.map((h) => h.level));
  return headings.filter((h) => h.level <= top + 1);
}

/** The last item at or before `line`; -1 before the first. */
export function currentIndex(items: readonly OutlineItem[], line: number): number {
  let found = -1;
  for (let i = 0; i < items.length && items[i].line <= line; i++) found = i;
  return found;
}

export function attachHeadingRail(root: HTMLElement, editor: MountedEditor): HeadingRail {
  // aria-hidden: keyboard and VoiceOver users have the Outline panel and palette.
  const rail = document.createElement('div');
  rail.className = 'chalk-rail';
  rail.setAttribute('aria-hidden', 'true');
  const panel = document.createElement('div');
  panel.className = 'chalk-rail-panel';
  panel.setAttribute('aria-hidden', 'true');
  // Measures --chalk-callout-outdent: a custom property computes to its
  // unresolved text, so only a box sized by it gives the length.
  const probe = document.createElement('div');
  probe.className = 'chalk-rail-probe';
  document.body.append(rail, panel, probe);

  let source: readonly OutlineItem[] | null = null;
  let sourceKey = '';
  let headings: OutlineItem[] = [];
  let ticks: OutlineItem[] = [];
  let tickEls: HTMLElement[] = [];
  let rowEls: HTMLElement[] = [];
  let currentTick = -1;
  let currentRow = -1;
  let suppressed = false;
  let shown = false;
  let open = false;
  let railBox = { left: 0, top: 0, right: 0, bottom: 0 };
  let track = { top: 0, bottom: 0 };
  let openTimer: number | undefined;
  let closeTimer: number | undefined;

  // Window resizes, panel slides and a new measure or palette all resize the
  // column. Typing resizes it too, hence geometry only: the outline waits for
  // the edit debounce.
  let observed: HTMLElement | null = null;
  const resizes = new ResizeObserver(() => schedule(false));
  resizes.observe(root);

  function rebuild(outline: readonly OutlineItem[]): void {
    source = outline;
    const next = outline.filter((i) => i.kind === 'heading');
    // Each edit gives a new array; redraw only when the headings themselves moved.
    const key = next.map((h) => `${h.level}:${h.line}:${h.title}`).join('\n');
    if (key === sourceKey) return;
    sourceKey = key;
    headings = next;
    ticks = railTicks(headings);
    const top = headings.length ? Math.min(...headings.map((h) => h.level)) : 1;
    const depth = (h: OutlineItem) => Math.min(2, h.level - top);
    tickEls = ticks.map((h) => {
      const tick = document.createElement('div');
      tick.className = 'chalk-rail__tick';
      tick.style.width = `${tickLengths[depth(h)]}px`;
      return tick;
    });
    rail.replaceChildren(...tickEls);
    rowEls = headings.map((h, i) => {
      const row = document.createElement('div');
      row.className = 'chalk-rail-panel__row';
      row.dataset.index = String(i);
      row.style.paddingLeft = `${12 + 12 * depth(h)}px`;
      row.textContent = h.title || 'Untitled';
      return row;
    });
    panel.replaceChildren(...rowEls);
    currentTick = currentRow = -1;
  }

  /** Place the rail left of the column; false when the margin can't hold it. */
  function place(scroller: HTMLElement, content: HTMLElement): boolean {
    const s = scroller.getBoundingClientRect();
    const c = content.getBoundingClientRect();
    const right = c.left - probe.offsetWidth - railClearance;
    const left = Math.round(right - railWidth);
    if (left < s.left + inset) return false;
    const reserve = parseFloat(getComputedStyle(scroller).getPropertyValue('--chalk-chrome-top')) || 0;
    track = { top: s.top + reserve + inset, bottom: s.bottom - inset };
    const height = ticks.length * tickPitch + 2 * railPad;
    if (height > track.bottom - track.top) return false;
    const top = Math.round(track.top + (track.bottom - track.top - height) / 2);
    rail.style.height = `${height}px`;
    rail.style.transform = `translate(${left}px, ${top}px)`;
    railBox = { left, top, right: left + railWidth, bottom: top + height };
    return true;
  }

  function markCurrent(): void {
    const line = editor.getReadingLine();
    const tick = currentIndex(ticks, line);
    if (tick !== currentTick) {
      tickEls[currentTick]?.classList.remove('is-current');
      tickEls[tick]?.classList.add('is-current');
      currentTick = tick;
    }
    const row = currentIndex(headings, line);
    if (row !== currentRow) {
      rowEls[currentRow]?.classList.remove('is-current');
      rowEls[row]?.classList.add('is-current');
      currentRow = row;
    }
  }

  function setShown(on: boolean): void {
    if (on === shown) return;
    shown = on;
    rail.classList.toggle('is-shown', on);
    if (!on) closePanel();
  }

  /** `readOutline` false: geometry and the current tick only (a resize). */
  function refresh(readOutline: boolean): void {
    if (readOutline || !source) {
      const outline = editor.getOutline();
      if (outline !== source) rebuild(outline);
    }
    const scroller = root.querySelector<HTMLElement>('.cm-scroller');
    const content = root.querySelector<HTMLElement>('.cm-content');
    if (content && content !== observed) {
      if (observed) resizes.unobserve(observed);
      resizes.observe(content, { box: 'border-box' });
      observed = content;
    }
    const fits = !!scroller && !!content && headings.length >= 2 && place(scroller, content);
    setShown(!suppressed && fits);
    if (shown) markCurrent();
  }

  let frame = 0;
  let frameReadsOutline = false;
  function schedule(readOutline = true): void {
    frameReadsOutline ||= readOutline;
    if (frame) return;
    frame = requestAnimationFrame(() => {
      frame = 0;
      const read = frameReadsOutline;
      frameReadsOutline = false;
      refresh(read);
    });
  }

  let editTimer: number | undefined;
  function scheduleAfterEdit(): void {
    window.clearTimeout(editTimer);
    editTimer = window.setTimeout(() => schedule(), editDebounceMs);
  }

  // Scrolling reads the outline too: it is a cache hit for an unchanged
  // document, and a long Markdown file's headings arrive as its parse does.
  root.addEventListener(
    'scroll',
    (event) => {
      if (asEditorScroller(event.target)) schedule();
    },
    { passive: true, capture: true },
  );

  // --- The panel -------------------------------------------------------------

  function openPanel(): void {
    window.clearTimeout(openTimer);
    window.clearTimeout(closeTimer);
    if (open || !shown) return;
    refresh(true);
    if (!shown) return;
    open = true;
    const room = track.bottom - track.top;
    panel.style.maxHeight = `${room}px`;
    panel.style.maxWidth = `${Math.max(160, Math.min(320, window.innerWidth - railBox.left - 16))}px`;
    const height = Math.min(panel.scrollHeight, room);
    const middle = (railBox.top + railBox.bottom) / 2;
    const top = Math.round(Math.max(track.top, Math.min(track.bottom - height, middle - height / 2)));
    // Over the rail, so the pointer never crosses a gap between the two.
    panel.style.transform = `translate(${railBox.left - 4}px, ${top}px)`;
    const row = rowEls[currentRow];
    panel.scrollTop = row ? row.offsetTop - (room - row.offsetHeight) / 2 : 0;
    panel.classList.add('is-open');
    rail.classList.add('is-open');
  }

  function closePanel(): void {
    window.clearTimeout(openTimer);
    window.clearTimeout(closeTimer);
    if (!open) return;
    open = false;
    panel.classList.remove('is-open');
    rail.classList.remove('is-open');
  }

  rail.addEventListener('pointerenter', () => {
    window.clearTimeout(closeTimer);
    if (!open) openTimer = window.setTimeout(openPanel, openDelayMs);
  });
  rail.addEventListener('pointerleave', () => {
    window.clearTimeout(openTimer);
    if (open) closeTimer = window.setTimeout(closePanel, closeGraceMs);
  });
  rail.addEventListener('click', () => (open ? closePanel() : openPanel()));
  panel.addEventListener('pointerenter', () => window.clearTimeout(closeTimer));
  panel.addEventListener('pointerleave', () => {
    if (open) closeTimer = window.setTimeout(closePanel, closeGraceMs);
  });
  // Keep the editor's focus and selection until the jump moves them.
  panel.addEventListener('mousedown', (event) => event.preventDefault());
  panel.addEventListener('click', (event) => {
    const row = (event.target as Element).closest<HTMLElement>('.chalk-rail-panel__row');
    const heading = row ? headings[Number(row.dataset.index)] : undefined;
    if (!heading) return;
    closePanel();
    editor.gotoLine(heading.line);
  });

  window.addEventListener(
    'keydown',
    (event) => {
      if (!open || event.key !== 'Escape') return;
      event.preventDefault();
      event.stopImmediatePropagation();
      closePanel();
    },
    true,
  );
  window.addEventListener('blur', closePanel);

  // The rail brightens as the pointer nears it.
  let near = false;
  window.addEventListener(
    'pointermove',
    (event) => {
      const next =
        shown &&
        event.clientX >= railBox.left - nearZone &&
        event.clientX <= railBox.right + nearZone &&
        event.clientY >= railBox.top - nearZone &&
        event.clientY <= railBox.bottom + nearZone;
      if (next === near) return;
      near = next;
      rail.classList.toggle('is-near', near);
    },
    { passive: true },
  );

  return {
    schedule: () => schedule(),
    scheduleAfterEdit,
    setSuppressed(on: boolean): void {
      suppressed = on;
      schedule();
    },
  };
}
