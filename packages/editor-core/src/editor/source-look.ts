import { Compartment, Facet, type EditorState, type Extension } from '@codemirror/state';
import { EditorView, highlightActiveLineGutter, lineNumbers } from '@codemirror/view';
import type { EditorConfig, ViewMode } from './theme';

// Source mode as a code editor (`editor-config.sourceStyle: 'code'`): a line
// number gutter and the `cm-source-code` class, which editor.css turns into a
// monospace, left-aligned column. It follows each editor's OWN view mode, so
// view-mode.ts reconfigures the compartment on every switch and mount.ts on a
// sourceStyle push. No active-line background: a line background paints over
// CM6's selection layer, which sits behind the text.

export type SourceStyle = EditorConfig['sourceStyle'];

const sourceStyleFacet = Facet.define<SourceStyle, SourceStyle>({
  combine: (values) => values[0] ?? 'prose',
});

export const sourceLookCompartment = new Compartment();

/** The host's sourceStyle, as this editor last received it. */
export function sourceStyleOf(state: EditorState): SourceStyle {
  return state.facet(sourceStyleFacet);
}

// A host's own `lineNumbers()` (VS Code) shares CM6's one number gutter, so
// the two never stack.
const codeLook: Extension = [
  lineNumbers(),
  highlightActiveLineGutter(),
  EditorView.editorAttributes.of({ class: 'cm-source-code' }),
];

/** The compartment's content for one style and view mode. */
export function sourceLook(style: SourceStyle, mode: ViewMode): Extension {
  return [sourceStyleFacet.of(style), style === 'code' && mode === 'source' ? codeLook : []];
}
