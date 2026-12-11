import { afterEach, describe, expect, it } from 'vitest';
import { mountEditor, type HostToEditorMessage, type MountedEditor, type OutlineItem } from '@chalk/editor-core';
import { badge, buildTree, foldKeys, parseSnapshot, rowText, type OutlineNode } from '../../src/extension/outline/outline-model';

/**
 * The Chalk Outline's pure rules against the outlines editor-core itself
 * extracts, so a change to extractOutline's levels shows up here. The rules
 * shared with the Mac app run from a fixture in outline-rules-parity.test.ts.
 */

let mounted: MountedEditor | null = null;
afterEach(() => {
  mounted?.destroy();
  mounted = null;
});

/** The outline the engine itself extracts from `text`. */
function engineOutline(text: string, language: 'tex' | 'md'): OutlineItem[] {
  document.body.innerHTML = '<div id="root"></div>';
  let deliver: ((msg: HostToEditorMessage) => void) | undefined;
  mounted = mountEditor({
    root: document.getElementById('root') as HTMLElement,
    port: {
      send: () => {},
      onMessage: (handler) => {
        deliver = handler;
        return () => {};
      },
    },
  });
  deliver?.({ type: 'init', text, language });
  return mounted.getOutlineSnapshot().items;
}

/** Each node as "indent + label", depth-first, to read nesting at a glance. */
function shape(nodes: OutlineNode[], depth = 0): string[] {
  return nodes.flatMap((n) => [`${'  '.repeat(depth)}${rowText(n.item).label}`, ...shape(n.children, depth + 1)]);
}

/** The tree of `items`, read from its roots. */
const tree = (items: OutlineItem[]) => shape(buildTree(items).filter((n) => !n.parent));

const item = (over: Partial<OutlineItem>): OutlineItem => ({ kind: 'heading', level: 1, title: '', line: 1, ...over });

describe('buildTree', () => {
  it('nests Markdown headings by level', () => {
    const items = engineOutline('# A\n## A.1\n### A.1.a\n## A.2\n# B\n', 'md');
    expect(tree(items)).toEqual(['A', '  A.1', '    A.1.a', '  A.2', 'B']);
  });

  it('counts tex levels from the shallowest heading, so \\section sits at the root', () => {
    const items = engineOutline(
      '\\documentclass{article}\n\\begin{document}\n\\section{Intro}\n\\subsection{Setup}\n\\section{Model}\n\\end{document}\n',
      'tex',
    );
    expect(items[0].level).toBeGreaterThan(1);
    expect(tree(items)).toEqual(['Intro', '  Setup', 'Model']);
  });

  it('puts callouts and figures one step under the preceding heading', () => {
    const items = engineOutline(
      [
        '\\documentclass{article}',
        '\\begin{document}',
        '\\section{Results}',
        '\\subsection{Main}',
        '\\begin{theorem}[Pythagoras]',
        'x',
        '\\end{theorem}',
        '\\section{Proofs}',
        '\\begin{lemma}',
        'y',
        '\\end{lemma}',
        '\\end{document}',
        '',
      ].join('\n'),
      'tex',
    );
    expect(tree(items)).toEqual(['Results', '  Main', '    Pythagoras', 'Proofs', '  Lemma 1']);
  });

  it('keeps items before the first heading at the root', () => {
    const items = [item({ kind: 'figure', level: 0, number: 1, line: 1 }), item({ title: 'A', line: 3 })];
    expect(tree(items)).toEqual(['Fig. 1', 'A']);
  });

  it('links every node to its parent and lists nodes in document order', () => {
    const nodes = buildTree(engineOutline('# A\n## B\n', 'md'));
    expect(nodes.map((n) => n.item.title)).toEqual(['A', 'B']);
    expect(nodes[1].parent).toBe(nodes[0]);
    expect(nodes[0].parent).toBeUndefined();
  });
});

describe('foldKeys', () => {
  it('keeps ids when text above shifts every line', () => {
    const before = foldKeys(engineOutline('# A\n## B\n', 'md'));
    const after = foldKeys(engineOutline('intro\n\nmore\n\n# A\n## B\n', 'md'));
    expect(after).toEqual(before);
  });
});

describe('rowText', () => {
  it('shows the badge beside a title, or alone for an untitled item', () => {
    const theorem = item({ kind: 'callout', level: 0, calloutType: 'theorem', number: 2, title: 'Key' });
    expect(rowText(theorem)).toEqual({ label: 'Key', description: 'Theorem 2' });
    expect(rowText(item({ kind: 'figure', level: 0, number: 3 }))).toEqual({ label: 'Fig. 3' });
    expect(rowText(item({ title: 'Intro' }))).toEqual({ label: 'Intro', description: undefined });
  });

  it('spells the figure word out for Go to Heading, so "figure" matches', () => {
    const fig = item({ kind: 'figure', level: 0, number: 3, title: 'Prices' });
    expect(rowText(fig, badge(fig, 'Figure'))).toEqual({ label: 'Prices', description: 'Figure 3' });
  });
});

describe('parseSnapshot', () => {
  it('drops items of unknown kind or bad shape and keeps the rest', () => {
    const snapshot = parseSnapshot({
      type: 'outline',
      cursorLine: 4,
      items: [
        { kind: 'heading', level: 1, title: 'A', line: 1 },
        { kind: 'table', level: 0, title: 'New kind', line: 2 },
        { kind: 'heading', level: 1, title: 7, line: 3 },
        null,
      ],
    });
    expect(snapshot).toEqual({ cursorLine: 4, items: [{ kind: 'heading', level: 1, title: 'A', line: 1 }] });
  });

  it('rejects a message without an item list', () => {
    expect(parseSnapshot({ type: 'outline' })).toBeNull();
    expect(parseSnapshot(null)).toBeNull();
  });
});
