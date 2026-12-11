import * as vscode from 'vscode';
import type { OutlineItem, OutlineSnapshot } from '@chalk/editor-core';
import { badge, buildTree, currentIndex, parseSnapshot, rowText, type OutlineNode } from './outline-model';

/**
 * The Chalk Outline view (Explorer sidebar) and Go to Heading. VS Code's own
 * Outline only serves text and notebook editors, never a custom editor, so
 * Chalk feeds its own tree from the engine's outline.
 *
 * Messages to the webview are transport glue like `goto-line` (handled in
 * webview-entry.ts), outside the HostPort protocol:
 *   `outline-subscribe {on}`  turn the engine's debounced `outline` push on/off
 *   `outline-request`         reply once with an `outline` snapshot now
 */

/** Runs from a row's `TreeItem.command`; never contributed, so it stays out
 *  of the Command Palette. */
export const REVEAL_COMMAND = 'chalk.outline.reveal';
/** How long Go to Heading waits for the webview's snapshot. */
export const REQUEST_TIMEOUT_MS = 1000;

const ICONS: Record<OutlineItem['kind'], string> = {
  // VS Code's Markdown outline draws headings with this icon too.
  heading: 'symbol-string',
  callout: 'symbol-class',
  figure: 'file-media',
  frame: 'preview',
};

interface PanelState {
  snapshot: OutlineSnapshot | null;
  /** Last subscription state sent; a fresh page starts off. */
  subscribed: boolean;
  waiters: ((snapshot: OutlineSnapshot | null) => void)[];
}

interface HeadingPick extends vscode.QuickPickItem {
  line: number;
}

export class OutlineHub implements vscode.TreeDataProvider<OutlineNode>, vscode.Disposable {
  private readonly panels = new Map<vscode.WebviewPanel, PanelState>();
  private active: vscode.WebviewPanel | undefined;
  /** The tree's rows in document order; the roots have no parent. */
  private nodes: OutlineNode[] = [];
  /** Items the tree was last built from, to skip rebuilds on caret moves. */
  private renderedKey = '';
  /** Row last revealed by follow-cursor. */
  private revealedId: string | undefined;
  private syncQueued = false;
  private readonly changed = new vscode.EventEmitter<void>();
  readonly onDidChangeTreeData = this.changed.event;
  private readonly view: vscode.TreeView<OutlineNode>;
  private readonly disposables: vscode.Disposable[];

  constructor() {
    this.view = vscode.window.createTreeView('chalk.outline', { treeDataProvider: this, showCollapseAll: true });
    this.disposables = [
      this.view,
      this.changed,
      this.view.onDidChangeVisibility(() => {
        this.revealedId = undefined;
        this.sync();
      }),
      vscode.commands.registerCommand(REVEAL_COMMAND, (line: unknown) => {
        if (typeof line === 'number') this.revealLine(line);
      }),
      vscode.commands.registerCommand('chalk.gotoHeading', () => this.gotoHeading()),
    ];
  }

  dispose(): void {
    for (const state of this.panels.values()) this.settle(state, null);
    this.panels.clear();
    for (const d of this.disposables) d.dispose();
  }

  // --- Panel feed (ChalkEditorProvider) --------------------------------------

  /** On every `ready`: a first boot or a watchdog reload, whose fresh page
   *  starts unsubscribed. */
  attach(panel: vscode.WebviewPanel): void {
    const prev = this.panels.get(panel);
    this.panels.set(panel, { snapshot: prev?.snapshot ?? null, subscribed: false, waiters: prev?.waiters ?? [] });
    this.sync();
  }

  detach(panel: vscode.WebviewPanel): void {
    const state = this.panels.get(panel);
    if (!state) return;
    this.settle(state, null);
    this.panels.delete(panel);
    this.sync();
  }

  /** The webview's `outline` message. */
  receive(panel: vscode.WebviewPanel, msg: unknown): void {
    const state = this.panels.get(panel);
    const snapshot = parseSnapshot(msg);
    if (!state || !snapshot) return;
    state.snapshot = snapshot;
    this.settle(state, snapshot);
    if (panel === this.active) this.render();
  }

  viewStateChanged(): void {
    // A tab switch arrives as one view-state event per panel, the newly
    // active one last; syncing once after the batch skips an empty tree.
    if (this.syncQueued) return;
    this.syncQueued = true;
    queueMicrotask(() => {
      this.syncQueued = false;
      this.sync();
    });
  }

  // --- TreeDataProvider ------------------------------------------------------

  getChildren(node?: OutlineNode): OutlineNode[] {
    return node ? node.children : this.nodes.filter((n) => !n.parent);
  }

  getParent(node: OutlineNode): OutlineNode | undefined {
    return node.parent;
  }

  getTreeItem(node: OutlineNode): vscode.TreeItem {
    const { item } = node;
    const { label, description } = rowText(item);
    const row = new vscode.TreeItem(
      label,
      node.children.length ? vscode.TreeItemCollapsibleState.Expanded : vscode.TreeItemCollapsibleState.None,
    );
    row.id = node.id;
    row.description = description;
    row.iconPath = new vscode.ThemeIcon(ICONS[item.kind]);
    row.tooltip = `Line ${item.line}`;
    // Navigation is the row's command, never a selection listener, so
    // follow-cursor's `reveal({select})` can't trigger a jump.
    row.command = { command: REVEAL_COMMAND, title: 'Go to', arguments: [item.line] };
    return row;
  }

  // --- Commands --------------------------------------------------------------

  /** Focus the active Chalk editor and move its caret to `line` (1-based). */
  revealLine(line: number): void {
    const panel = this.active;
    if (!panel) return;
    // The click left focus in the sidebar; the jump should land the caret
    // where the user can type.
    panel.reveal(panel.viewColumn, false);
    void panel.webview.postMessage({ type: 'goto-line', line });
  }

  async gotoHeading(): Promise<void> {
    const panel = this.active;
    const state = panel && this.panels.get(panel);
    if (!panel || !state) return;
    const snapshot = await this.request(panel, state);
    if (!snapshot) return;
    if (snapshot.items.length === 0) {
      void vscode.window.showInformationMessage('Chalk: no headings in this document.');
      return;
    }
    const picks: HeadingPick[] = snapshot.items.map((item) => {
      const { label, description } = rowText(item, badge(item, 'Figure'));
      return { label: `$(${ICONS[item.kind]}) ${label}`, description, line: item.line };
    });
    const quickPick = vscode.window.createQuickPick<HeadingPick>();
    quickPick.placeholder = 'Go to heading';
    quickPick.matchOnDescription = true;
    quickPick.items = picks;
    quickPick.activeItems = [picks[currentIndex(snapshot.items, snapshot.cursorLine)]];
    quickPick.onDidAccept(() => {
      const pick = quickPick.selectedItems[0] ?? quickPick.activeItems[0];
      quickPick.hide();
      if (pick && this.active === panel) this.revealLine(pick.line);
    });
    quickPick.onDidHide(() => quickPick.dispose());
    quickPick.show();
  }

  // --- Internals -------------------------------------------------------------

  /** Track the active Chalk panel and subscribe only it, only while the view
   *  is visible: an unsubscribed engine adds no work to keystrokes. */
  private sync(): void {
    const active = [...this.panels.keys()].find((p) => p.active);
    if (active !== this.active) {
      this.active = active;
      this.revealedId = undefined;
      this.render();
    }
    for (const [panel, state] of this.panels) {
      const want = panel === this.active && this.view.visible;
      if (state.subscribed === want) continue;
      state.subscribed = want;
      void panel.webview.postMessage({ type: 'outline-subscribe', on: want });
    }
  }

  private render(): void {
    const snapshot = this.active && this.panels.get(this.active)?.snapshot;
    const items = snapshot?.items ?? [];
    const key = JSON.stringify(items);
    if (key !== this.renderedKey) {
      this.renderedKey = key;
      this.nodes = buildTree(items);
      this.changed.fire();
    }
    if (snapshot) this.followCursor(snapshot);
  }

  /** Select the row the caret is in, as VS Code's Outline does. */
  private followCursor(snapshot: OutlineSnapshot): void {
    if (!this.view.visible) return;
    const node = this.nodes[currentIndex(snapshot.items, snapshot.cursorLine)];
    // currentIndex falls back to the first item (the Mac palette's rule);
    // above it, nothing is current.
    if (!node || node.item.line > snapshot.cursorLine || node.id === this.revealedId) return;
    this.revealedId = node.id;
    Promise.resolve(this.view.reveal(node, { select: true, focus: false })).catch(() => {});
  }

  private request(panel: vscode.WebviewPanel, state: PanelState): Promise<OutlineSnapshot | null> {
    return new Promise((resolve) => {
      const waiter = (snapshot: OutlineSnapshot | null): void => {
        clearTimeout(timer);
        resolve(snapshot);
      };
      const timer = setTimeout(() => {
        state.waiters = state.waiters.filter((w) => w !== waiter);
        resolve(null);
      }, REQUEST_TIMEOUT_MS);
      state.waiters.push(waiter);
      void panel.webview.postMessage({ type: 'outline-request' });
    });
  }

  private settle(state: PanelState, snapshot: OutlineSnapshot | null): void {
    const waiters = state.waiters;
    state.waiters = [];
    for (const w of waiters) w(snapshot);
  }
}
