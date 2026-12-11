import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

/**
 * Drives the real OutlineHub against a fake of the VS Code surface it uses:
 * a tree view whose visibility the test flips, a quick pick the test accepts,
 * and fake Chalk panels whose posted messages the test reads.
 */
const fake = vi.hoisted(() => {
  type Listener<T> = (e: T) => void;
  class EventEmitter<T> {
    private listeners = new Set<Listener<T>>();
    event = (l: Listener<T>) => {
      this.listeners.add(l);
      return { dispose: () => this.listeners.delete(l) };
    };
    fire(e: T): void {
      for (const l of [...this.listeners]) l(e);
    }
    dispose(): void {
      this.listeners.clear();
    }
  }

  const commands = new Map<string, (...args: unknown[]) => unknown>();
  const visibility = new EventEmitter<void>();
  const view = {
    visible: true,
    reveal: vi.fn(() => Promise.resolve()),
    onDidChangeVisibility: visibility.event,
    dispose: () => {},
    setVisible(v: boolean) {
      this.visible = v;
      visibility.fire();
    },
  };

  interface FakeQuickPick {
    items: { label: string; description?: string; line: number }[];
    activeItems: FakeQuickPick['items'];
    selectedItems: FakeQuickPick['items'];
    accept: () => void;
    hidden: boolean;
  }
  const quickPicks: FakeQuickPick[] = [];
  const infoMessages: string[] = [];

  const api = {
    EventEmitter,
    TreeItemCollapsibleState: { None: 0, Collapsed: 1, Expanded: 2 },
    TreeItem: class {
      id?: string;
      description?: string;
      iconPath?: unknown;
      tooltip?: string;
      command?: { command: string; arguments: unknown[] };
      constructor(
        public label: string,
        public collapsibleState: number,
      ) {}
    },
    ThemeIcon: class {
      constructor(public id: string) {}
    },
    window: {
      createTreeView: () => view,
      createQuickPick: () => {
        const accepted = new EventEmitter<void>();
        const hidden = new EventEmitter<void>();
        const qp = {
          items: [],
          activeItems: [],
          selectedItems: [],
          hidden: false,
          placeholder: '',
          matchOnDescription: false,
          onDidAccept: accepted.event,
          onDidHide: hidden.event,
          show: () => quickPicks.push(qp),
          hide: () => {
            qp.hidden = true;
            hidden.fire();
          },
          dispose: () => {},
          accept: () => accepted.fire(),
        };
        return qp;
      },
      showInformationMessage: (m: string) => {
        infoMessages.push(m);
        return Promise.resolve(undefined);
      },
    },
    commands: {
      registerCommand: (id: string, fn: (...args: unknown[]) => unknown) => {
        commands.set(id, fn);
        return { dispose: () => commands.delete(id) };
      },
    },
  };
  return { api, view, commands, quickPicks, infoMessages };
});

vi.mock('vscode', () => fake.api);

import { OutlineHub, REQUEST_TIMEOUT_MS, REVEAL_COMMAND } from '../../src/extension/outline/outline-view';
import type { OutlineNode } from '../../src/extension/outline/outline-model';

type FakeTreeItem = InstanceType<typeof fake.api.TreeItem>;

interface Msg {
  type: string;
  on?: boolean;
  line?: number;
}

function makePanel(active: boolean) {
  const posted: Msg[] = [];
  return {
    active,
    viewColumn: 1,
    reveal: vi.fn(),
    webview: {
      postMessage: (m: Msg) => {
        posted.push(m);
        return Promise.resolve(true);
      },
    },
    posted,
    sent: (type: string) => posted.filter((m) => m.type === type),
  };
}
type FakePanel = ReturnType<typeof makePanel>;

const SNAPSHOT = {
  type: 'outline',
  cursorLine: 6,
  items: [
    { kind: 'heading', level: 1, title: 'Intro', line: 1 },
    { kind: 'heading', level: 2, title: 'Setup', line: 5 },
    { kind: 'callout', level: 0, title: 'Pythagoras', line: 7, calloutType: 'theorem', number: 1 },
    { kind: 'heading', level: 1, title: 'Model', line: 20 },
  ],
};

let hub: OutlineHub;
/** A Chalk panel past its webview's `ready`. */
function open(active = true): FakePanel {
  const p = makePanel(active);
  hub.attach(p as never);
  return p;
}
const receive = (p: FakePanel, msg: unknown) => hub.receive(p as never, msg);
const titles = (nodes: OutlineNode[]) => nodes.map((n) => n.item.title);
/** Let the batched view-state sync run. */
const flush = () => Promise.resolve();

beforeEach(() => {
  fake.view.visible = true;
  fake.view.reveal.mockClear();
  fake.quickPicks.length = 0;
  fake.infoMessages.length = 0;
  hub = new OutlineHub();
});
afterEach(() => {
  hub.dispose();
  vi.useRealTimers();
});

describe('OutlineHub: subscription gating', () => {
  it('subscribes only the active panel, only while the view is visible', () => {
    const a = open();
    const b = open(false);
    expect(a.sent('outline-subscribe')).toEqual([{ type: 'outline-subscribe', on: true }]);
    expect(b.sent('outline-subscribe')).toEqual([]);

    fake.view.setVisible(false);
    expect(a.sent('outline-subscribe').at(-1)).toEqual({ type: 'outline-subscribe', on: false });
    fake.view.setVisible(true);
    expect(a.sent('outline-subscribe').at(-1)).toEqual({ type: 'outline-subscribe', on: true });
    expect(b.sent('outline-subscribe')).toEqual([]);
  });

  it('subscribes nothing while the view is hidden', () => {
    fake.view.visible = false;
    expect(open().posted).toEqual([]);
  });

  it('moves the subscription and the tree when another Chalk editor becomes active', async () => {
    const a = open();
    const b = open(false);
    receive(a, SNAPSHOT);
    receive(b, { type: 'outline', cursorLine: 1, items: [{ kind: 'heading', level: 1, title: 'Other', line: 1 }] });
    expect(titles(hub.getChildren())).toEqual(['Intro', 'Model']);

    // VS Code's order for a tab switch: the old panel's event, then the new one's.
    let refreshes = 0;
    hub.onDidChangeTreeData(() => refreshes++);
    a.active = false;
    hub.viewStateChanged();
    b.active = true;
    hub.viewStateChanged();
    await flush();
    // One refresh, straight to B's outline: no empty tree in between.
    expect(refreshes).toBe(1);
    expect(a.sent('outline-subscribe').at(-1)).toEqual({ type: 'outline-subscribe', on: false });
    expect(b.sent('outline-subscribe')).toEqual([{ type: 'outline-subscribe', on: true }]);
    expect(titles(hub.getChildren())).toEqual(['Other']);
  });

  it('empties the tree when no Chalk editor is active', async () => {
    const a = open();
    receive(a, SNAPSHOT);
    a.active = false;
    hub.viewStateChanged();
    await flush();
    expect(hub.getChildren()).toEqual([]);
  });

  it('subscribes a reloaded page again: its fresh engine starts unsubscribed', () => {
    const a = open();
    hub.attach(a as never);
    expect(a.sent('outline-subscribe')).toEqual([
      { type: 'outline-subscribe', on: true },
      { type: 'outline-subscribe', on: true },
    ]);
  });

  it('ignores outline messages from panels it does not know', () => {
    open();
    receive(makePanel(true), SNAPSHOT);
    expect(hub.getChildren()).toEqual([]);
  });
});

describe('OutlineHub: tree', () => {
  it('builds rows that jump through the reveal command', () => {
    const a = open();
    receive(a, SNAPSHOT);
    const [intro] = hub.getChildren();
    const [setup] = hub.getChildren(intro);
    const [theorem] = hub.getChildren(setup);
    expect(hub.getParent(theorem)).toBe(setup);

    const row = hub.getTreeItem(theorem) as unknown as FakeTreeItem;
    expect(row.label).toBe('Pythagoras');
    expect(row.description).toBe('Theorem 1');
    expect(row.command).toMatchObject({ command: REVEAL_COMMAND, arguments: [7] });
    expect((hub.getTreeItem(intro) as unknown as FakeTreeItem).collapsibleState).toBe(
      fake.api.TreeItemCollapsibleState.Expanded,
    );

    fake.commands.get(REVEAL_COMMAND)?.(7);
    expect(a.reveal).toHaveBeenCalledWith(1, false);
    expect(a.sent('goto-line')).toEqual([{ type: 'goto-line', line: 7 }]);
  });

  it('selects the row the caret is in, once per row', () => {
    const a = open();
    receive(a, SNAPSHOT);
    expect(fake.view.reveal).toHaveBeenCalledTimes(1);
    const [[node, options]] = fake.view.reveal.mock.calls as unknown as [OutlineNode, unknown][];
    expect(node.item.title).toBe('Setup');
    expect(options).toEqual({ select: true, focus: false });

    receive(a, { ...SNAPSHOT, cursorLine: 6 });
    expect(fake.view.reveal).toHaveBeenCalledTimes(1);
    receive(a, { ...SNAPSHOT, cursorLine: 21 });
    expect(fake.view.reveal).toHaveBeenCalledTimes(2);
  });

  it('selects nothing while the caret is above the first item', () => {
    receive(open(), { type: 'outline', cursorLine: 1, items: [{ kind: 'heading', level: 1, title: 'A', line: 4 }] });
    expect(fake.view.reveal).not.toHaveBeenCalled();
  });
});

describe('OutlineHub: Go to Heading', () => {
  it('asks the active editor for a fresh outline, preselects the current section, and jumps on accept', async () => {
    const a = open();
    const done = hub.gotoHeading();
    expect(a.sent('outline-request')).toHaveLength(1);
    receive(a, SNAPSHOT);
    await done;

    const [qp] = fake.quickPicks;
    expect(qp.items.map((i) => i.label)).toEqual([
      '$(symbol-string) Intro',
      '$(symbol-string) Setup',
      '$(symbol-class) Pythagoras',
      '$(symbol-string) Model',
    ]);
    expect(qp.items[2].description).toBe('Theorem 1');
    expect(qp.activeItems).toEqual([qp.items[1]]);

    qp.selectedItems = [qp.items[3]];
    qp.accept();
    expect(qp.hidden).toBe(true);
    expect(a.sent('goto-line')).toEqual([{ type: 'goto-line', line: 20 }]);
  });

  it('shows nothing when the editor does not answer in time', async () => {
    vi.useFakeTimers();
    open();
    const done = hub.gotoHeading();
    vi.advanceTimersByTime(REQUEST_TIMEOUT_MS);
    await done;
    expect(fake.quickPicks).toEqual([]);
  });

  it('says so when the document has no headings', async () => {
    const a = open();
    const done = hub.gotoHeading();
    receive(a, { type: 'outline', cursorLine: 1, items: [] });
    await done;
    expect(fake.quickPicks).toEqual([]);
    expect(fake.infoMessages).toEqual(['Chalk: no headings in this document.']);
  });

  it('gives up at once when the editor closes mid-request', async () => {
    const a = open();
    const done = hub.gotoHeading();
    hub.detach(a as never);
    await done;
    expect(fake.quickPicks).toEqual([]);
  });
});
