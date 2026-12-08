import { describe, expect, it } from 'vitest';
import { EditorView } from '@codemirror/view';
import { mountEditor } from '../src/mount';
import { applyViewMode } from '../src/editor/view-mode';
import { defaultEditorConfig } from '../src/editor/theme';
import { mdView, mockPort, texView } from './helpers/views';

const code = { ...defaultEditorConfig, sourceStyle: 'code' as const };

function hasCodeLook(view: EditorView): boolean {
  return view.dom.classList.contains('cm-source-code') && view.dom.querySelector('.cm-lineNumbers') !== null;
}

describe('source look', () => {
  it('numbers the lines in source mode only when the style is code', () => {
    expect(hasCodeLook(mdView('# a\nb\n', { config: code, viewMode: 'source' }))).toBe(true);
    expect(hasCodeLook(texView('a\nb\n', { config: code, viewMode: 'source' }))).toBe(true);
    expect(hasCodeLook(mdView('# a\nb\n', { config: code, viewMode: 'preview' }))).toBe(false);
    expect(hasCodeLook(mdView('# a\nb\n', { viewMode: 'source' }))).toBe(false);
  });

  it('follows the editor’s own view mode (Cmd+:)', () => {
    const view = mdView('# a\nb\n', { config: code, viewMode: 'preview' });
    applyViewMode(view, 'source');
    expect(hasCodeLook(view)).toBe(true);
    expect(view.dom.querySelectorAll('.cm-lineNumbers .cm-gutterElement').length).toBeGreaterThan(1);
    applyViewMode(view, 'mixed');
    expect(hasCodeLook(view)).toBe(false);
  });

  it('turns on and off with an editor-config push, keeping the live mode', () => {
    document.body.innerHTML = '';
    const root = document.createElement('div');
    document.body.appendChild(root);
    const mock = mockPort();
    const handle = mountEditor({ root, port: mock.port });
    mock.push({ type: 'editor-config', config: { viewMode: 'source' } });
    mock.push({ type: 'init', text: 'a\nb\n', language: 'md' });
    const view = EditorView.findFromDOM(root)!;
    expect(hasCodeLook(view)).toBe(false);
    mock.push({ type: 'editor-config', config: { viewMode: 'source', sourceStyle: 'code' } });
    expect(hasCodeLook(view)).toBe(true);
    mock.push({ type: 'editor-config', config: { viewMode: 'source', sourceStyle: 'prose' } });
    expect(hasCodeLook(view)).toBe(false);
    handle?.destroy?.();
  });
});
