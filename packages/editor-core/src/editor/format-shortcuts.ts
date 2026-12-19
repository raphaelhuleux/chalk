import { EditorSelection, Prec, type EditorState } from '@codemirror/state';
import { keymap, type Command } from '@codemirror/view';
import { insertSnippetBody } from './hsnips-plugin';

/**
 * Cmd+B / Cmd+I toggle: unwrap when the markers sit inside the selection
 * (`[**world**]`) or just outside it (`**[world]**`, or a caret in an empty
 * `**|**`), else wrap. `isMarked` must also hold to unwrap: markdown's bold
 * and italic share `*`, so the markers alone can't tell them apart.
 */
function wrapCommand(
  before: string,
  after: string,
  isMarked?: (state: EditorState, from: number, to: number) => boolean,
): Command {
  return (view) => {
    const { state } = view;
    const spec = state.changeByRange((range) => {
      const selected = state.sliceDoc(range.from, range.to);

      const marked = !isMarked || isMarked(state, range.from, range.to);
      const wrapped =
        marked &&
        !range.empty &&
        selected.length >= before.length + after.length &&
        selected.startsWith(before) &&
        selected.endsWith(after);

      if (wrapped) {
        const inner = selected.slice(before.length, selected.length - after.length);
        return {
          changes: { from: range.from, to: range.to, insert: inner },
          range: EditorSelection.range(range.from, range.from + inner.length),
        };
      }

      // Markers just OUTSIDE: re-pressing must toggle off, not nest. Peels
      // ONE layer: `***word***` un-bolds to `*word*`.
      const beforeStart = range.from - before.length;
      const afterEnd = range.to + after.length;
      if (
        marked &&
        beforeStart >= 0 &&
        afterEnd <= state.doc.length &&
        state.sliceDoc(beforeStart, range.from) === before &&
        state.sliceDoc(range.to, afterEnd) === after
      ) {
        return {
          changes: [
            { from: beforeStart, to: range.from },
            { from: range.to, to: afterEnd },
          ],
          range: range.empty
            ? EditorSelection.cursor(beforeStart)
            : EditorSelection.range(beforeStart, beforeStart + selected.length),
        };
      }

      // Two insertions, not a replace of the selection: a replace would read
      // as new text and clear the AI marks on it (provenance.ts).
      const anchor = range.from + before.length;
      return {
        changes: [
          { from: range.from, insert: before },
          { from: range.to, insert: after },
        ],
        range: range.empty
          ? EditorSelection.cursor(anchor)
          : EditorSelection.range(anchor, anchor + selected.length),
      };
    });

    view.dispatch(state.update(spec, { scrollIntoView: true, userEvent: 'input.format' }));
    return true;
  };
}

/** Cmd+Option+E: `\begin{|}…\end{}` around the selection, name first. */
const wrapEnvironment: Command = (view) => {
  const { from, to, empty } = view.state.selection.main;
  const selected = view.state.sliceDoc(from, to).replace(/[\\${}]/g, '\\$&');
  const body = empty ? '    $0' : selected;
  return insertSnippetBody(view, from, to, `\\begin{$1}\n${body}\n\\end{$1}${empty ? '' : '$0'}`);
};

/** The `*` run around `from..to` (counting any `*` at the range's own edges):
 *  the shorter of the runs on either side of the text it wraps. */
function starRun(state: EditorState, from: number, to: number): number {
  const at = (pos: number) => state.sliceDoc(pos, pos + 1) === '*';
  let a = from;
  while (a < to && at(a)) a++;
  let b = to;
  while (b > a && at(b - 1)) b--;
  let left = 0;
  while (a - left > 0 && at(a - left - 1)) left++;
  let right = 0;
  while (b + right < state.doc.length && at(b + right)) right++;
  return Math.min(left, right);
}

/** Wrap commands by name: the keymaps below and the host's Format menu
 *  (editor-commands.ts) run the same functions. */
export type FormatCommandName = 'bold' | 'italic' | 'inline-math' | 'display-math' | 'environment';

/** Markdown: `**bold**` / `*italic*`. A run of 1 or 3 `*` is italic and 2 or
 *  3 is bold, so the inner `*` of `**word**` doesn't read as italic. */
export const mdFormatCommands: Record<FormatCommandName, Command> = {
  bold: wrapCommand('**', '**', (s, f, t) => starRun(s, f, t) >= 2),
  italic: wrapCommand('*', '*', (s, f, t) => starRun(s, f, t) % 2 === 1),
  'inline-math': wrapCommand('$', '$'),
  'display-math': wrapCommand('$$\n', '\n$$'),
  environment: wrapEnvironment,
};

/** LaTeX: `\textbf{bold}` / `\textit{italic}`. */
export const texFormatCommands: Record<FormatCommandName, Command> = {
  bold: wrapCommand('\\textbf{', '}'),
  italic: wrapCommand('\\textit{', '}'),
  'inline-math': wrapCommand('$', '$'),
  'display-math': wrapCommand('\\[\n', '\n\\]'),
  environment: wrapEnvironment,
};

// Prec.high: defaultKeymap's Mod-i (selectParentSyntax) succeeds wherever a
// parse tree exists, so it would swallow Cmd+I in markdown.
function formatKeymap(c: Record<FormatCommandName, Command>) {
  return Prec.high(
    keymap.of([
      { key: 'Mod-b', run: c.bold },
      { key: 'Mod-i', run: c.italic },
      { key: 'Mod-e', run: c['inline-math'] },
      { key: 'Mod-Shift-e', run: c['display-math'] },
      { key: 'Mod-Alt-e', run: c.environment },
    ]),
  );
}

export const mdFormatKeymap = formatKeymap(mdFormatCommands);
export const texFormatKeymap = formatKeymap(texFormatCommands);
