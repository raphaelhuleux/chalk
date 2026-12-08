#!/usr/bin/env node
/**
 * Regenerates test/fixtures/vscode-keybindings.mac.json, the VS Code default
 * keybindings that test/unit/keybindings.test.ts checks Chalk's chords
 * against.
 *
 *   node vscode/scripts/dump-vscode-keybindings.mjs [path/to/Visual Studio Code.app]
 *
 * Launches that VS Code (a window opens for a second) on a throwaway profile
 * with `keyboard.dispatch: keyCode`, so keys print in US spelling whatever the
 * system layout, and with every extension disabled, so the dump is VS Code's
 * own defaults. macOS only: other platforms' defaults are not dumped.
 */
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/**
 * Context keys that are false while a Chalk webview has focus: text-editor,
 * terminal, chat, notebook, list and view focus, open widgets. A `when` is
 * dead in Chalk when every `||` branch requires one of them. A key missing
 * here only makes a binding count as live, which the test then asks about,
 * so the list errs short.
 */
const DEAD = new Set(
  `editorTextFocus editorFocus textInputFocus inputFocus inputBoxFocus editorHoverFocused
  terminalFocus terminalFocusInAny terminalFindFocused terminalChatFocus terminalIsOpen
  inChat inChatInput inChatSession inChatComposer chatInputHasFocus chatFindWidgetVisible chatAttachmentResource
  agentSessionsViewerFocused agentsVoiceWidgetFocused quickChatHasFocus inlineChatVisible inlineChatFocused
  inQuickOpen inQuickInput inSettingsEditor inKeybindings inDebugRepl inSearchEditor issueReporterOpen
  notebookEditorFocused notebookCellListFocused notebookCellFocused notebookCellEditorFocused notebookCellEditable
  notebookOutputFocused notebookFindWidgetFocused isCompositeNotebook
  listFocus sideBarFocus panelFocus auxiliaryBarFocus filesExplorerFocus explorerViewletFocus outlineFocused
  timelineFocused navigableContainerFocused breakpointsFocused watchExpressionsFocused
  searchViewletFocus searchInputBoxFocus fileMatchOrMatchFocus fileMatchFocus folderMatchFocus matchFocus
  firstMatchFocus folderMatchWithResourceFocus fileMatchOrFolderMatchWithResourceFocus hasSearchResult
  problemFocus problemsFilterFocus commentsFilterFocus commentEditorFocused historyNavigationWidgetFocus
  suggestWidgetVisible suggestWidgetDetailsFocused codeActionMenuVisible renameInputVisible findWidgetVisible
  findInputFocussed replaceInputFocussed parameterHintsVisible editorHoverVisible dropWidgetVisible pasteWidgetVisible
  terminalSuggestWidgetVisible simpleSuggestWidgetHasFocusedSuggestion inSnippetMode editorHasSelection
  editorHasMultipleSelections referenceSearchVisible inReferenceSearchEditor callHierarchyVisible typeHierarchyVisible
  testing.isPeekVisible textCompareEditorVisible isInDiffEditor isMergeEditor markdownEditorFocus
  accessibilityHelpIsShown accessibleViewIsShown breadcrumbsActive webviewFindWidgetEnabled browserFocused
  remoteFileDialogVisible scmRepository isDevelopment false
  notificationFocus treestickyScrollFocused tunnelViewFocus terminalTabsFocus inlineSuggestionVisible
  accessibleViewOnLastLine`.split(/\s+/),
);

function deadTerm(term) {
  const t = term.replace(/[()]/g, '').trim();
  if (DEAD.has(t)) return true;
  let m = t.match(/^activeEditor == '([^']+)'$/);
  if (m) return m[1] !== 'WebviewEditor';
  m = t.match(/^activeCustomEditorId == '([^']+)'$/);
  if (m) return !m[1].startsWith('chalk.');
  // A view or panel is focused, or a text editor's language decides.
  return /^(?:focusedView|editorLangId|resourceLangId) ==/.test(t);
}

/** Could this `when` hold while a Chalk webview has focus? Dumped `when`s
 *  are flat `a && b || c` with no nested parentheses. */
function liveInChalk(when) {
  return !when || when.split('||').some((branch) => !branch.split('&&').some(deadTerm));
}

const here = path.dirname(fileURLToPath(import.meta.url));
const fixture = path.resolve(here, '../test/fixtures/vscode-keybindings.mac.json');

const app =
  process.argv[2] ??
  ['/Applications/Visual Studio Code.app', path.join(homedir(), 'Applications/Visual Studio Code.app')].find(existsSync);
if (!app || !existsSync(app)) {
  console.error('VS Code not found; pass the path to "Visual Studio Code.app".');
  process.exit(1);
}
const version = JSON.parse(readFileSync(path.join(app, 'Contents/Resources/app/package.json'), 'utf8')).version;

// Short on purpose: VS Code puts its IPC socket in the profile directory, and
// a socket path over 103 characters fails to bind.
const work = mkdtempSync(path.join(tmpdir(), 'kb-'));
try {
  const ext = path.join(work, 'ext');
  mkdirSync(ext);
  writeFileSync(
    path.join(ext, 'package.json'),
    JSON.stringify({ name: 'kbdump', publisher: 'local', version: '0.0.0', engines: { vscode: '*' }, main: './noop.js' }),
  );
  writeFileSync(path.join(ext, 'noop.js'), 'exports.activate = () => {};');
  writeFileSync(
    path.join(ext, 'run.js'),
    `const vscode = require('vscode');
exports.run = async () => {
  await vscode.commands.executeCommand('workbench.action.openDefaultKeybindingsFile');
  for (let i = 0; i < 50 && !vscode.window.activeTextEditor; i++) await new Promise((r) => setTimeout(r, 200));
  require('fs').writeFileSync(process.env.KB_OUT, vscode.window.activeTextEditor.document.getText());
};`,
  );
  const profile = path.join(work, 'u');
  mkdirSync(path.join(profile, 'User'), { recursive: true });
  writeFileSync(path.join(profile, 'User/settings.json'), JSON.stringify({ 'keyboard.dispatch': 'keyCode' }));

  const out = path.join(work, 'defaults.jsonc');
  const env = { ...process.env, KB_OUT: out };
  // Set when this runs from VS Code's own terminal; either one turns the
  // binary into plain node or hands the launch to the running instance.
  delete env.ELECTRON_RUN_AS_NODE;
  delete env.VSCODE_IPC_HOOK_CLI;
  execFileSync(
    path.join(app, 'Contents/MacOS/Code'),
    [
      `--user-data-dir=${profile}`,
      `--extensions-dir=${path.join(work, 'x')}`,
      '--disable-extensions',
      `--extensionDevelopmentPath=${ext}`,
      `--extensionTestsPath=${path.join(ext, 'run.js')}`,
    ],
    { env, stdio: 'ignore' },
  );

  /** @type {{ key: string; command: string; when?: string }[]} */
  const all = JSON.parse(readFileSync(out, 'utf8').replace(/^\s*\/\/.*$/gm, ''));
  const withModifier = all.filter((b) => /(?:cmd|ctrl|alt)\+/.test(b.key.split(' ')[0]));
  const live = withModifier
    .filter((b) => liveInChalk(b.when))
    .map(({ key, command, when }) => (when ? { key, command, when } : { key, command }));
  const keys = [...new Set(withModifier.map((b) => b.key))].sort();

  // One binding per line, so a regeneration diffs by binding.
  const lines = (items) => items.map((item) => `    ${JSON.stringify(item)}`).join(',\n');
  writeFileSync(
    fixture,
    [
      '{',
      '  "generatedBy": "vscode/scripts/dump-vscode-keybindings.mjs",',
      `  "vscode": ${JSON.stringify(version)},`,
      '  "platform": "darwin",',
      '  "liveInChalk": [',
      lines(live),
      '  ],',
      '  "keys": [',
      lines(keys),
      '  ]',
      '}',
      '',
    ].join('\n'),
  );
  console.log(`VS Code ${version}: ${live.length} bindings can fire in a Chalk tab, ${keys.length} chords bound in all.`);
} finally {
  rmSync(work, { recursive: true, force: true });
}
