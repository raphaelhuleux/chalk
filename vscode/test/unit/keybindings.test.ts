import { readFileSync } from 'fs';
import path from 'path';
import { beforeAll, describe, expect, it } from 'vitest';
import { mountEditor, type HostToEditorMessage } from '@chalk/editor-core';
// editor-core's own copy, so the facet is the one its keymaps register on
// (vscode/ has no @codemirror dependency of its own).
import { keymap, type EditorView, type KeyBinding } from '../../../packages/editor-core/node_modules/@codemirror/view';

/**
 * Locks the contributed keybindings against editor-core's keymap and against
 * VS Code's own defaults.
 *
 * A VS Code webview does NOT consume the keys it handles. The preload's
 * `handleInnerKeydown` (workbench/contrib/webview/browser/pre/index.html)
 * forwards every keydown to the workbench as `did-keydown` without looking at
 * `defaultPrevented`, so one press runs CodeMirror's command AND any
 * workbench binding on that chord: Cmd+B bolded and toggled the sidebar,
 * Cmd+Z undid twice. Each such chord is claimed back with a binding to the
 * no-op CLAIM_COMMAND, scoped to a Chalk editor with focus in the editor area.
 *
 * The chords are harvested from mounted tex and Markdown editors, not listed
 * by hand, so a new editor-core key is checked the day it lands. VS Code's
 * defaults come from test/fixtures/vscode-keybindings.mac.json (macOS, US
 * spelling); regenerate it with scripts/dump-vscode-keybindings.mjs after a
 * VS Code update.
 */

interface Keybinding {
  command: string;
  key: string;
  mac?: string;
  when?: string;
}

interface WorkbenchBinding {
  key: string;
  command: string;
  when?: string;
}

const pkg = JSON.parse(
  readFileSync(path.resolve(__dirname, '../../package.json'), 'utf8'),
) as { contributes: { keybindings: Keybinding[]; commands?: { command: string }[] } };
const keybindings = pkg.contributes.keybindings;

const workbench = JSON.parse(
  readFileSync(path.resolve(__dirname, '../fixtures/vscode-keybindings.mac.json'), 'utf8'),
) as { liveInChalk: WorkbenchBinding[]; keys: string[] };

/** The no-op command that claims a chord back from the workbench. */
const CLAIM_COMMAND = 'chalk.editorHandledKey';

const VIEW_TYPES = ['chalk.texEditor', 'chalk.markdownEditor'];

/**
 * Chords editor-core binds that the workbench may keep, because both firing
 * is what the user wants. Keyed by macOS spelling.
 */
const LEFT_TO_WORKBENCH: Record<string, string> = {
  'cmd+p': 'Quick Open; editor-core swallows Mod-p only for the native shell',
  'cmd+a': "VS Code's Select All reaches the webview as a select-all of the editor, the same result",
};

/** Workbench defaults our own (non-claim) bindings may shadow in a focused
 *  Chalk editor, by macOS chord and command. */
const SHADOWED_ON_PURPOSE: Record<string, string> = {
  'shift+cmd+o workbench.action.gotoSymbol':
    'Go to Symbol finds nothing in a custom editor; chalk.gotoHeading stands in for it',
};

// --- Chords: CodeMirror spelling to VS Code spelling ---------------------------

/** US-layout characters typed with Shift, as the unshifted key VS Code names. */
const SHIFTED: Record<string, string> = {
  ':': ';', '<': ',', '>': '.', '?': '/', '{': '[', '}': ']', '|': '\\', '"': "'",
  '_': '-', '+': '=', '~': '`', '!': '1', '@': '2', '#': '3', $: '4', '%': '5',
  '^': '6', '&': '7', '*': '8', '(': '9', ')': '0',
};

const NAMED: Record<string, string> = {
  ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right',
  Backspace: 'backspace', Delete: 'delete', Enter: 'enter', Escape: 'escape',
  Tab: 'tab', Home: 'home', End: 'end', PageUp: 'pageup', PageDown: 'pagedown',
  Space: 'space', ' ': 'space',
};

/**
 * One CodeMirror key name (`Mod-Shift-e`, `Shift-Mod-z`, `Mod-:`) in VS Code
 * spelling for `platform`, modifiers in the order VS Code prints them.
 * Null for a chord VS Code can't bind on its own (no modifier besides Shift).
 */
export function toVsCodeChord(name: string, platform: 'mac' | 'other'): string | null {
  const parts = name.split(/-(?!$)/);
  let key = parts.pop() as string;
  const mods = new Set<string>();
  for (const part of parts) {
    if (part === 'Mod') mods.add(platform === 'mac' ? 'cmd' : 'ctrl');
    else if (/^(?:Cmd|Meta|M)$/.test(part)) mods.add(platform === 'mac' ? 'cmd' : 'meta');
    else if (/^(?:Ctrl|Control|c)$/.test(part)) mods.add('ctrl');
    else if (/^(?:Alt|a)$/.test(part)) mods.add('alt');
    else if (/^(?:Shift|s)$/.test(part)) mods.add('shift');
  }
  if (key in SHIFTED) {
    mods.add('shift');
    key = SHIFTED[key];
  } else if (/^[A-Z]$/.test(key)) {
    mods.add('shift');
    key = key.toLowerCase();
  } else {
    key = NAMED[key] ?? key.toLowerCase();
  }
  if (!['cmd', 'ctrl', 'alt', 'meta'].some((m) => mods.has(m))) return null;
  const order = platform === 'mac' ? ['ctrl', 'shift', 'alt', 'cmd'] : ['ctrl', 'shift', 'alt', 'meta'];
  return [...order.filter((m) => mods.has(m)), key].join('+');
}

/** A chord in a canonical modifier order, so `cmd+shift+e` and
 *  `shift+cmd+e` compare equal. */
function canonical(chord: string): string {
  return chord
    .split(' ')
    .map((step) => {
      const parts = step.split(/\+(?!$)/);
      const key = parts.pop() as string;
      const order = ['ctrl', 'shift', 'alt', 'cmd', 'meta'];
      return [...parts.sort((a, b) => order.indexOf(a) - order.indexOf(b)), key].join('+');
    })
    .join(' ');
}

// --- What the editor binds -------------------------------------------------------

/** Every chord a mounted tex and Markdown editor binds, per platform, with the
 *  CodeMirror name that produced it. */
const owned = { mac: new Map<string, string>(), other: new Map<string, string>() };

function harvest(language: 'tex' | 'md'): void {
  document.body.innerHTML = '<div id="root"></div>';
  let deliver: ((msg: HostToEditorMessage) => void) | undefined;
  mountEditor({
    root: document.getElementById('root') as HTMLElement,
    port: {
      send: () => {},
      onMessage: (handler) => {
        deliver = handler;
        return () => {};
      },
    },
  });
  deliver?.({ type: 'init', text: 'x', language });
  const view = (globalThis as Record<string, unknown>).__chalkDebugView as EditorView;
  for (const group of view.state.facet(keymap) as readonly (readonly KeyBinding[])[]) {
    for (const binding of group) {
      const mac = binding.mac ?? binding.key;
      if (mac) {
        const chord = toVsCodeChord(mac, 'mac');
        if (chord) owned.mac.set(chord, mac);
      }
      for (const name of new Set([binding.win ?? binding.key, binding.linux ?? binding.key])) {
        const chord = name ? toVsCodeChord(name, 'other') : null;
        if (chord) owned.other.set(chord, name as string);
      }
    }
  }
}

beforeAll(() => {
  // jsdom has no layout; CM's selection layer measures ranges on mount.
  Range.prototype.getClientRects = () => [] as unknown as DOMRectList;
  Range.prototype.getBoundingClientRect = () => new DOMRect();
  // mount.ts publishes the view as __chalkDebugView only with this flag.
  (globalThis as Record<string, unknown>).__chalkDebug = true;
  harvest('tex');
  harvest('md');
});

// --- `when` clauses ----------------------------------------------------------------

/** Holds only while a Chalk editor is active AND focus is in the editor area.
 *  The focus half matters: `activeCustomEditorId` stays set while focus is in
 *  the Explorer, the terminal or the SCM input, whose own keys must keep
 *  working. */
function requiresFocusedChalkEditor(when: string | undefined): boolean {
  if (!when) return false;
  const m = when.match(/^\((.*)\)\s*&&\s*editorAreaFocus$/) ?? when.match(/^(.*?)\s*&&\s*editorAreaFocus$/);
  if (!m) return false;
  const views = m[1].split('||').map((t) => t.trim().match(/^activeCustomEditorId == (\S+)$/)?.[1]);
  return views.length > 0 && views.every((v) => v !== undefined && VIEW_TYPES.includes(v));
}

/** Rules out every Chalk custom editor being the active one. */
function excludesChalkEditors(when: string | undefined): boolean {
  if (!when) return false;
  return VIEW_TYPES.every((v) => when.includes(`activeCustomEditorId != ${v}`));
}

const claims = keybindings.filter((b) => b.command === CLAIM_COMMAND);
const claimedMac = new Set(claims.map((b) => canonical(b.mac ?? b.key)));
const claimedOther = new Set(claims.map((b) => canonical(b.key)));

describe('editor chords against VS Code defaults', () => {
  it('harvests the chords editor-core binds', () => {
    // A broken harvest would make every check below vacuous.
    for (const chord of ['cmd+b', 'cmd+z', 'shift+cmd+;', 'alt+cmd+0', 'cmd+.']) {
      expect(owned.mac.has(chord), chord).toBe(true);
    }
  });

  it('claims every editor chord a VS Code default would also run', () => {
    const unclaimed: string[] = [];
    for (const binding of workbench.liveInChalk) {
      const chord = canonical(binding.key);
      if (chord.includes(' ')) continue; // a chord sequence; the editor binds single chords
      const name = owned.mac.get(chord);
      if (!name || claimedMac.has(chord) || chord in LEFT_TO_WORKBENCH) continue;
      unclaimed.push(`${chord} (${name}) also runs ${binding.command}${binding.when ? ` when ${binding.when}` : ''}`);
    }
    expect(unclaimed).toEqual([]);
  });

  it('starts no VS Code chord sequence with a key the editor binds', () => {
    // `cmd+k cmd+i` would leave the workbench waiting for a second key after
    // the editor ran Mod-k.
    const prefixes = new Set(
      workbench.liveInChalk.filter((b) => b.key.includes(' ')).map((b) => canonical(b.key.split(' ')[0])),
    );
    const clashes = [...prefixes].filter((p) => owned.mac.has(p) && !claimedMac.has(p));
    expect(clashes).toEqual([]);
  });

  it('claims only chords editor-core owns, on every platform, and only while a Chalk editor has focus', () => {
    for (const claim of claims) {
      expect(requiresFocusedChalkEditor(claim.when), claim.when).toBe(true);
      expect(owned.mac.has(canonical(claim.mac ?? claim.key)), `mac ${claim.mac ?? claim.key}`).toBe(true);
      expect(owned.other.has(canonical(claim.key)), `other ${claim.key}`).toBe(true);
    }
  });

  it('claims the Windows and Linux twin of every macOS claim', () => {
    // Undo and redo differ by platform (Mod-y vs Shift-Mod-z), so pair by the
    // CodeMirror name, not by the VS Code chord.
    for (const chord of claimedMac) {
      const name = owned.mac.get(chord) as string;
      const twin = toVsCodeChord(name.replace(/\bCmd\b/, 'Mod'), 'other');
      if (twin && owned.other.has(twin)) expect(claimedOther, `${chord} -> ${twin}`).toContain(twin);
    }
  });

  it('keeps the left-to-workbench list honest', () => {
    for (const chord of Object.keys(LEFT_TO_WORKBENCH)) {
      expect(owned.mac.has(chord), chord).toBe(true);
      expect(claimedMac.has(chord), chord).toBe(false);
    }
  });
});

describe('contributed keybindings', () => {
  const own = keybindings.filter((b) => b.command !== CLAIM_COMMAND);

  it('never uses a chord editor-core owns while a Chalk editor is focused', () => {
    const collisions: string[] = [];
    for (const binding of own) {
      if (excludesChalkEditors(binding.when)) continue;
      for (const [key, map] of [
        [binding.mac ?? binding.key, owned.mac],
        [binding.key, owned.other],
      ] as const) {
        const name = map.get(canonical(key));
        if (name) collisions.push(`${binding.command} on "${key}" collides with ${name}`);
      }
    }
    expect(collisions).toEqual([]);
  });

  it('shadows no VS Code default', () => {
    // Scoped to a focused Chalk editor: only what can fire there counts.
    // Anywhere else (the way into Chalk from a text editor): the chord must be
    // free in VS Code altogether.
    const shadowed: string[] = [];
    for (const binding of own) {
      const chord = canonical(binding.mac ?? binding.key);
      if (requiresFocusedChalkEditor(binding.when) || /^activeCustomEditorId == chalk\.\w+ && editorAreaFocus$/.test(binding.when ?? '')) {
        for (const b of workbench.liveInChalk) {
          if (canonical(b.key) !== chord && !canonical(b.key).startsWith(`${chord} `)) continue;
          if (SHADOWED_ON_PURPOSE[`${chord} ${b.command}`]) continue;
          shadowed.push(`${binding.command} on ${chord} shadows ${b.command}`);
        }
      } else if (workbench.keys.some((k) => canonical(k) === chord || canonical(k).startsWith(`${chord} `))) {
        shadowed.push(`${binding.command} on ${chord} shadows a VS Code default outside Chalk`);
      }
    }
    expect(shadowed).toEqual([]);
  });

  it('scopes every Chalk command binding to a focused Chalk editor', () => {
    // Unscoped, Cmd+R would build from the terminal while a Chalk tab is open.
    for (const binding of own.filter((b) => b.command.startsWith('chalk.'))) {
      expect(binding.when, binding.command).toMatch(/activeCustomEditorId == chalk\.\w+.*&& editorAreaFocus$/);
    }
  });

  it('keeps both reopen directions reachable on one chord', () => {
    const reopen = own.filter((b) => b.command === 'workbench.action.reopenWithEditor');
    // "I am in a text editor, open this in Chalk"…
    const intoChalk = reopen.filter((b) => excludesChalkEditors(b.when));
    // …and the way back out, scoped to Chalk editors so it can't fire from an
    // unrelated editor.
    const fromChalk = reopen.filter((b) =>
      VIEW_TYPES.every((v) => b.when?.includes(`activeCustomEditorId == ${v}`)),
    );
    expect(intoChalk).toHaveLength(1);
    expect(fromChalk).toHaveLength(1);
    expect(intoChalk[0].mac).toBe(fromChalk[0].mac);
  });

  it('uses the Mac app shortcuts for compiling and the PDF', () => {
    // mac/Chalk/App/MainMenu.swift typesetMenu(): Compile ⌘R, PDF Panel ⌥⌘P.
    const macOf = (command: string) => own.find((b) => b.command === command)?.mac;
    expect(macOf('chalk.latex.build')).toBe('cmd+r');
    expect(macOf('chalk.latex.viewPdf')).toBe('cmd+alt+p');
    expect(macOf('chalk.markdown.compile')).toBe('cmd+r');
    expect(macOf('chalk.markdown.viewPdf')).toBe('cmd+alt+p');
  });

  it('registers the claim command and hides it from the Command Palette', () => {
    const index = readFileSync(path.resolve(__dirname, '../../src/extension/index.ts'), 'utf8');
    expect(index).toContain(`registerCommand('${CLAIM_COMMAND}'`);
    const palette = (pkg.contributes as { menus?: { commandPalette?: { command: string; when?: string }[] } }).menus
      ?.commandPalette;
    expect(palette).toContainEqual({ command: CLAIM_COMMAND, when: 'false' });
  });

  it('binds every contributed keybinding to a real command', () => {
    const declared = new Set(pkg.contributes.commands?.map((c) => c.command) ?? []);
    for (const binding of keybindings) {
      // Built-in workbench commands are not declared by this extension.
      if (binding.command.startsWith('workbench.')) continue;
      expect(declared).toContain(binding.command);
    }
  });
});
