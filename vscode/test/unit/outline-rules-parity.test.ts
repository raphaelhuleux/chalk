import { readFileSync } from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import type { OutlineItem } from '@chalk/editor-core';
import { badge, currentIndex, foldKeys, indentLevels } from '../../src/extension/outline/outline-model';

/**
 * The cases in test/fixtures/outline-rules.json also run against the Mac
 * app's Swift rules (mac/ChalkKit OutlineRulesParityTests), so both hosts
 * label, nest and preselect outline rows alike. A rule change must land in
 * both, and its case here.
 */
interface Case {
  name: string;
  items: OutlineItem[];
  badges: (string | null)[];
  indents: number[];
  keys: string[];
  current: [number, number][];
}

const { cases } = JSON.parse(
  readFileSync(path.resolve(__dirname, '../fixtures/outline-rules.json'), 'utf8'),
) as { cases: Case[] };

describe('outline rules shared with the Mac app', () => {
  it.each(cases.map((c) => [c.name, c] as const))('%s', (_name, c) => {
    expect(c.items.map((i) => badge(i) ?? null)).toEqual(c.badges);
    expect(indentLevels(c.items)).toEqual(c.indents);
    expect(foldKeys(c.items)).toEqual(c.keys);
    for (const [cursorLine, index] of c.current) {
      expect(currentIndex(c.items, cursorLine), `cursor line ${cursorLine}`).toBe(index);
    }
  });
});
