import * as vscode from 'vscode';

/**
 * PDFs open in LaTeX Workshop's viewer, a custom editor on `*.pdf` that
 * reloads itself when the file changes. VS Code has no PDF viewer of its own,
 * so without LW the system's PDF app opens instead.
 */

export const LW_EXTENSION_ID = 'James-Yu.latex-workshop';
/** LW's PDF viewer custom editor (its package.json `customEditors`). */
const LW_PDF_VIEW_TYPE = 'latex-workshop-pdf-hook';

export const sameUri = (a: vscode.Uri, b: vscode.Uri): boolean => a.toString() === b.toString();

export function isPdfViewerTab(tab: vscode.Tab | undefined): boolean {
  const input = tab?.input;
  if (input instanceof vscode.TabInputCustom) return input.viewType === LW_PDF_VIEW_TYPE;
  // LW's panel mode (`view.pdf.viewer: tab` on older setups) is a plain webview.
  return input instanceof vscode.TabInputWebview && input.viewType.includes('latex-workshop-pdf');
}

export function findTab(match: (tab: vscode.Tab) => boolean): vscode.Tab | undefined {
  for (const group of vscode.window.tabGroups.all) {
    const tab = group.tabs.find(match);
    if (tab) return tab;
  }
  return undefined;
}

const viewerTabFor = (pdf: vscode.Uri): vscode.Tab | undefined =>
  findTab((t) => isPdfViewerTab(t) && t.input instanceof vscode.TabInputCustom && sameUri(t.input.uri, pdf));

/** Whether LW's viewer shows `pdf` in some tab. */
export function isPdfOpen(pdf: vscode.Uri): boolean {
  return viewerTabFor(pdf) !== undefined;
}

export async function openPdf(pdf: vscode.Uri): Promise<void> {
  if (vscode.extensions.getExtension(LW_EXTENSION_ID) === undefined) {
    await vscode.env.openExternal(pdf);
    return;
  }
  await vscode.commands.executeCommand('vscode.openWith', pdf, LW_PDF_VIEW_TYPE, {
    viewColumn: viewerTabFor(pdf)?.group.viewColumn ?? vscode.ViewColumn.Beside,
    preserveFocus: true,
  });
}
