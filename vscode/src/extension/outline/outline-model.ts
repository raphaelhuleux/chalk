import type { OutlineItem, OutlineSnapshot } from '@chalk/editor-core';

/**
 * Pure outline logic behind the Chalk Outline view and Go to Heading. The
 * labels, nesting and preselection port the Mac app's rules
 * (ChalkKit `OutlineItem.badge`, `OutlinePalettePolicy`, `OutlineFolding.keys`)
 * so both hosts show the same outline; change them together.
 */

const KINDS: ReadonlySet<string> = new Set(['heading', 'callout', 'figure', 'frame']);

/** One row of the tree. `id` survives edits elsewhere in the document, so
 *  VS Code keeps a row's expansion state while the user types. */
export interface OutlineNode {
  item: OutlineItem;
  id: string;
  children: OutlineNode[];
  parent: OutlineNode | undefined;
}

function isItem(raw: unknown): raw is OutlineItem {
  if (!raw || typeof raw !== 'object') return false;
  const r = raw as Record<string, unknown>;
  return (
    typeof r.kind === 'string' &&
    KINDS.has(r.kind) &&
    typeof r.level === 'number' &&
    typeof r.title === 'string' &&
    typeof r.line === 'number' &&
    (r.calloutType === undefined || typeof r.calloutType === 'string') &&
    (r.number === undefined || typeof r.number === 'number')
  );
}

/** The webview's `outline` message, validated. Items of unknown kind or bad
 *  shape are dropped rather than failing the whole snapshot (a newer engine
 *  may add kinds). Null when the message has no item list at all. */
export function parseSnapshot(msg: unknown): OutlineSnapshot | null {
  if (!msg || typeof msg !== 'object') return null;
  const m = msg as Record<string, unknown>;
  if (!Array.isArray(m.items)) return null;
  return {
    items: m.items.filter(isItem),
    cursorLine: typeof m.cursorLine === 'number' ? m.cursorLine : 1,
  };
}

function capitalized(s: string): string {
  return s.charAt(0).toUpperCase() + s.slice(1);
}

/** Row badge ("Theorem 2", "Fig. 3", "Slide 4"); undefined for headings and
 *  for a callout without a type. `figure` is the figure word: Go to Heading
 *  spells it out, since a QuickPick only matches the text it shows. */
export function badge(item: OutlineItem, figure = 'Fig.'): string | undefined {
  let word: string | undefined;
  switch (item.kind) {
    case 'heading':
      return undefined;
    case 'callout':
      word = item.calloutType && capitalized(item.calloutType);
      break;
    case 'figure':
      word = figure;
      break;
    case 'frame':
      word = 'Slide';
      break;
  }
  if (!word) return undefined;
  return item.number === undefined ? word : `${word} ${item.number}`;
}

/** A row's text: the title with its badge beside it, or the badge alone for
 *  an untitled item. */
export function rowText(item: OutlineItem, kind = badge(item)): { label: string; description?: string } {
  return item.title ? { label: item.title, description: kind } : { label: kind ?? '' };
}

/** Indent step per item. Heading levels count from the document's shallowest
 *  heading (a .tex `\section` is level 3); other items sit one step under the
 *  preceding heading. */
export function indentLevels(items: readonly OutlineItem[]): number[] {
  const levels = items.filter((i) => i.kind === 'heading').map((i) => i.level);
  const min = levels.length ? Math.min(...levels) : 1;
  let current = -1;
  return items.map((item) => {
    if (item.kind === 'heading') {
      current = Math.max(0, item.level - min);
      return current;
    }
    return current + 1;
  });
}

/** One key per item from kind, level and title plus which repeat of that
 *  triple it is. No line number, so typing above a section keeps its key. */
export function foldKeys(items: readonly OutlineItem[]): string[] {
  const seen = new Map<string, number>();
  return items.map((item) => {
    const base = `${item.kind}|${item.level}|${item.title}`;
    const n = seen.get(base) ?? 0;
    seen.set(base, n + 1);
    return `${base}#${n}`;
  });
}

/** Nest items by `indentLevels`: each one goes under the nearest earlier
 *  item with a smaller indent. Returns every node in document order
 *  (`nodes[i]` is `items[i]`); the roots are those without a parent. */
export function buildTree(items: readonly OutlineItem[]): OutlineNode[] {
  const indents = indentLevels(items);
  const ids = foldKeys(items);
  const nodes: OutlineNode[] = [];
  const stack: { node: OutlineNode; indent: number }[] = [];
  items.forEach((item, i) => {
    while (stack.length && stack[stack.length - 1].indent >= indents[i]) stack.pop();
    const parent = stack[stack.length - 1]?.node;
    const node: OutlineNode = { item, id: ids[i], children: [], parent };
    parent?.children.push(node);
    nodes.push(node);
    stack.push({ node, indent: indents[i] });
  });
  return nodes;
}

/** The item the cursor is in: the last one at or before `cursorLine`, else
 *  the first. -1 for an empty outline. */
export function currentIndex(items: readonly OutlineItem[], cursorLine: number): number {
  if (items.length === 0) return -1;
  let index = 0;
  items.forEach((item, i) => {
    if (item.line <= cursorLine) index = i;
  });
  return index;
}
