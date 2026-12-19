import { describe, it, expect, afterEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { EditorSelection } from '@codemirror/state';
import { foldedRanges } from '@codemirror/language';
import type { EditorView } from '@codemirror/view';
import { mdView, texView, destroyViews } from './helpers/views';
import { EDITOR_COMMANDS, runEditorCommand } from '../src/editor/editor-commands';

/** The commands behind the Mac Format and Folding menus. */

afterEach(() => destroyViews());

function at(view: EditorView, line: number): void {
  view.dispatch({ selection: EditorSelection.cursor(view.state.doc.line(line).to) });
}

describe('command list', () => {
  it('matches the fixture the Swift mirror (EditorCommand) tests against', () => {
    const file = join(__dirname, 'fixtures/editor-commands.json');
    const fixture = JSON.parse(readFileSync(file, 'utf8')) as {
      commands: { name: string; languages: string[] }[];
    };
    expect(EDITOR_COMMANDS.map((c) => ({ name: c.name, languages: [...c.languages] }))).toEqual(
      fixture.commands,
    );
  });

  it('every listed command runs in each of its languages without throwing', () => {
    for (const { name, languages } of EDITOR_COMMANDS) {
      for (const lang of languages) {
        const view = lang === 'md' ? mdView('# A\n- a\n    - b\n\ntext') : texView('text');
        at(view, 1);
        expect(() => runEditorCommand(view, lang, name), `${lang}:${name}`).not.toThrow();
        destroyViews();
      }
    }
  });

  it('refuses an unknown name and one the language lacks', () => {
    const view = texView('text');
    expect(runEditorCommand(view, 'tex', 'nope')).toBe(false);
    expect(runEditorCommand(view, 'tex', 'bullet-list')).toBe(false);
    expect(view.state.doc.toString()).toBe('text');
  });
});

describe('headings', () => {
  it('sets a level, and the same level again returns to body text', () => {
    const view = mdView('Title');
    at(view, 1);
    runEditorCommand(view, 'md', 'heading-2');
    expect(view.state.doc.toString()).toBe('## Title');
    runEditorCommand(view, 'md', 'heading-1');
    expect(view.state.doc.toString()).toBe('# Title');
    runEditorCommand(view, 'md', 'heading-1');
    expect(view.state.doc.toString()).toBe('Title');
  });

  it('replaces a list marker, and body text strips the #s', () => {
    const view = mdView('- [ ] item\n### Sub');
    view.dispatch({ selection: EditorSelection.range(0, view.state.doc.length) });
    runEditorCommand(view, 'md', 'heading-3');
    expect(view.state.doc.toString()).toBe('### item\n### Sub');
    runEditorCommand(view, 'md', 'body-text');
    expect(view.state.doc.toString()).toBe('item\nSub');
  });

  it('puts the marker on a blank line and the caret after it', () => {
    const view = mdView('a\n\nb');
    at(view, 2);
    runEditorCommand(view, 'md', 'heading-2');
    expect(view.state.doc.toString()).toBe('a\n## \nb');
    expect(view.state.selection.main.head).toBe(5);
  });
});

describe('the rest', () => {
  it('wraps per language', () => {
    const tex = texView('word');
    tex.dispatch({ selection: EditorSelection.range(0, 4) });
    runEditorCommand(tex, 'tex', 'bold');
    expect(tex.state.doc.toString()).toBe('\\textbf{word}');
    const md = mdView('word');
    md.dispatch({ selection: EditorSelection.range(0, 4) });
    runEditorCommand(md, 'md', 'bold');
    expect(md.state.doc.toString()).toBe('**word**');
  });

  it('indent falls back to the plain line indent off a list', () => {
    const view = mdView('text');
    at(view, 1);
    expect(runEditorCommand(view, 'md', 'indent')).toBe(true);
    expect(view.state.doc.toString()).not.toBe('text');
  });

  it('folds and unfolds at the caret', () => {
    const view = mdView('- a\n    - b');
    at(view, 1);
    expect(runEditorCommand(view, 'md', 'fold')).toBe(true);
    let n = 0;
    foldedRanges(view.state).between(0, view.state.doc.length, () => void n++);
    expect(n).toBe(1);
    expect(runEditorCommand(view, 'md', 'unfold-all')).toBe(true);
  });
});
