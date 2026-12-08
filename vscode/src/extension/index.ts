import * as vscode from 'vscode';
import { ChalkEditorProvider } from './chalk-editor-provider';
import { diagnoseThemeResolution } from './theme-reader';
import { LatexBuilder } from './latex/build-on-save';
import { installLatexCommands } from './latex/pdf-view';
import { texProfile } from './languages/tex';
import { markdownProfile } from './languages/markdown';

export function activate(context: vscode.ExtensionContext): void {
  const diagChannel = vscode.window.createOutputChannel('Chalk');

  const editorOptions = {
    webviewOptions: {
      // CM6 state survives tab switches (undo, cursor, scroll).
      retainContextWhenHidden: true,
    },
    supportsMultipleEditorsPerDocument: false,
  };

  const texProvider = new ChalkEditorProvider(context, texProfile, diagChannel);
  const latexBuilder = new LatexBuilder(diagChannel);

  context.subscriptions.push(
    vscode.window.registerCustomEditorProvider(
      texProfile.viewType,
      texProvider,
      editorOptions,
    ),
    vscode.window.registerCustomEditorProvider(
      markdownProfile.viewType,
      new ChalkEditorProvider(context, markdownProfile, diagChannel),
      editorOptions,
    ),
    vscode.commands.registerCommand('chalk.diagnoseTheme', async () => {
      // Pick the profile that matches the currently-focused custom editor;
      // fall back to tex.
      const tab = vscode.window.tabGroups.activeTabGroup.activeTab;
      const profile =
        tab?.input instanceof vscode.TabInputCustom &&
        tab.input.viewType === markdownProfile.viewType
          ? markdownProfile
          : texProfile;
      const diag = await diagnoseThemeResolution(profile.themeScopeCandidates);
      diagChannel.clear();
      diagChannel.appendLine(JSON.stringify(diag, null, 2));
      diagChannel.show(true);
    }),
    // No-op target of the keybindings that claim editor chords back from the
    // workbench. VS Code's preload forwards every webview keydown to the
    // workbench, so Cmd+Z would also undo the TextDocument and Cmd+B also
    // toggle the sidebar (test/unit/keybindings.test.ts).
    vscode.commands.registerCommand('chalk.editorHandledKey', () => {}),
    latexBuilder,
    installLatexCommands(latexBuilder, (uri, line) => texProvider.revealLine(uri, line)),
    diagChannel,
  );
}

export function deactivate(): void {
  // Provider subscriptions are disposed via context.subscriptions.
}
