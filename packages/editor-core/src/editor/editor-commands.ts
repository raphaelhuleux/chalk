import { indentLess, indentMore, moveLineDown, moveLineUp } from '@codemirror/commands';
import { unfoldAll, unfoldCode } from '@codemirror/language';
import type { Command, EditorView } from '@codemirror/view';
import { mdFormatCommands, texFormatCommands } from './format-shortcuts';
import { foldAtCaret, foldToLevel } from './md-fold';
import { isInMathContextMd } from './md-math-plugin';
import { mdOutlinerCommands } from './md-outliner-keys';
import { zoomIn, zoomOut } from './md-zoom';
import type { Language } from './setup';

/**
 * Editor commands a host can run by name (the Mac shell's Format menu and
 * View → Folding). MIRRORED by `EditorCommand` in
 * mac/ChalkKit/Sources/ChalkKit/EditorCommand.swift through
 * test/fixtures/editor-commands.json: same names, order and languages; both
 * sides test against that file.
 */
export const EDITOR_COMMANDS = [
  { name: 'bold', languages: ['md', 'tex'] },
  { name: 'italic', languages: ['md', 'tex'] },
  { name: 'inline-math', languages: ['md', 'tex'] },
  { name: 'display-math', languages: ['md', 'tex'] },
  { name: 'environment', languages: ['md', 'tex'] },
  { name: 'body-text', languages: ['md'] },
  { name: 'heading-1', languages: ['md'] },
  { name: 'heading-2', languages: ['md'] },
  { name: 'heading-3', languages: ['md'] },
  { name: 'heading-4', languages: ['md'] },
  { name: 'heading-5', languages: ['md'] },
  { name: 'heading-6', languages: ['md'] },
  { name: 'bullet-list', languages: ['md'] },
  { name: 'numbered-list', languages: ['md'] },
  { name: 'checklist', languages: ['md'] },
  { name: 'toggle-task', languages: ['md'] },
  { name: 'indent', languages: ['md', 'tex'] },
  { name: 'outdent', languages: ['md', 'tex'] },
  { name: 'move-up', languages: ['md', 'tex'] },
  { name: 'move-down', languages: ['md', 'tex'] },
  { name: 'fold', languages: ['md'] },
  { name: 'unfold', languages: ['md'] },
  { name: 'unfold-all', languages: ['md'] },
  { name: 'fold-level-1', languages: ['md'] },
  { name: 'fold-level-2', languages: ['md'] },
  { name: 'fold-level-3', languages: ['md'] },
  { name: 'fold-level-4', languages: ['md'] },
  { name: 'fold-level-5', languages: ['md'] },
  { name: 'fold-level-6', languages: ['md'] },
  { name: 'zoom-in', languages: ['md'] },
  { name: 'zoom-out', languages: ['md'] },
] as const satisfies readonly { name: string; languages: readonly Language[] }[];

export type EditorCommandName = (typeof EDITOR_COMMANDS)[number]['name'];

/** Where a structural command finds nothing, the menu still does the plain
 *  line edit its key would have fallen through to. */
const or =
  (...commands: Command[]): Command =>
  (view) =>
    commands.some((c) => c(view));

let mdTable: Record<string, Command> | null = null;
let texTable: Record<string, Command> | null = null;

function table(language: Language): Record<string, Command> {
  if (language === 'tex') {
    texTable ??= {
      ...texFormatCommands,
      indent: indentMore,
      outdent: indentLess,
      'move-up': moveLineUp,
      'move-down': moveLineDown,
    };
    return texTable;
  }
  if (!mdTable) {
    const outliner = mdOutlinerCommands(isInMathContextMd);
    mdTable = {
      ...mdFormatCommands,
      ...outliner,
      indent: or(outliner.indent, indentMore),
      outdent: or(outliner.outdent, indentLess),
      'move-up': or(outliner['move-up'], moveLineUp),
      'move-down': or(outliner['move-down'], moveLineDown),
      fold: foldAtCaret,
      unfold: unfoldCode,
      'unfold-all': unfoldAll,
      'zoom-in': zoomIn,
      'zoom-out': zoomOut,
    };
    for (let n = 1; n <= 6; n++) mdTable[`fold-level-${n}`] = (v) => foldToLevel(v, n);
  }
  return mdTable;
}

/** Run `name` in `view`. False for an unknown name, one this language lacks,
 *  or a command that found nothing to act on. */
export function runEditorCommand(view: EditorView, language: Language, name: string): boolean {
  const spec = EDITOR_COMMANDS.find((c) => c.name === name);
  if (!spec || !(spec.languages as readonly Language[]).includes(language)) return false;
  const command = table(language)[name];
  return command ? command(view) : false;
}
