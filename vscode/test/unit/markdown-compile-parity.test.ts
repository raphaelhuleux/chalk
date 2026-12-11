import { readFileSync } from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { compileIssues, type CompileIssue } from '../../src/extension/compile/compile-log';
import { planMarkdownJob, type MarkdownCompiler } from '../../src/extension/compile/markdown-plan';

/**
 * The cases in test/fixtures/markdown-compile.json also run against the Mac
 * app's Swift planner and log parser (mac/ChalkKit MarkdownCompileParityTests).
 * A rule change must land in both, and its case here.
 */
interface PlanCase {
  name: string;
  file: string;
  source: string;
  settings?: { compiler?: MarkdownCompiler; pdfEngine?: string; defaultHeader?: string | null };
  tools: string[];
  steps?: { tool: string; args: string[] }[];
  pdf?: string;
  staged?: { fileName: string; contents: string } | null;
  noteCount?: number;
  missingTool?: string;
  unsupported?: boolean;
}

interface LogCase {
  name: string;
  markdown: boolean;
  log: string;
  issues: CompileIssue[];
}

const fixture = JSON.parse(
  readFileSync(path.resolve(__dirname, '../fixtures/markdown-compile.json'), 'utf8'),
) as { plans: PlanCase[]; logs: LogCase[] };

describe('planMarkdownJob shared cases', () => {
  it.each(fixture.plans.map((c) => [c.name, c] as const))('%s', (_name, c) => {
    const plan = planMarkdownJob(
      c.file,
      c.source,
      {
        compiler: c.settings?.compiler ?? 'automatic',
        pdfEngine: c.settings?.pdfEngine ?? 'xelatex',
        defaultHeader: c.settings?.defaultHeader ?? null,
      },
      (tool) => c.tools.includes(tool),
    );
    if (c.unsupported) {
      expect(plan).toHaveProperty('unsupported');
      return;
    }
    if (c.missingTool) {
      expect(plan).toMatchObject({ missingTool: c.missingTool });
      return;
    }
    if (!('job' in plan)) throw new Error(`expected a job, got ${JSON.stringify(plan)}`);
    expect(plan.job.steps).toEqual(c.steps);
    expect(plan.job.pdf).toBe(c.pdf);
    expect(plan.job.staged && { fileName: plan.job.staged.fileName, contents: plan.job.staged.contents }).toEqual(c.staged);
    expect(plan.job.notes).toHaveLength(c.noteCount ?? 0);
  });
});

describe('compileIssues shared cases', () => {
  it.each(fixture.logs.map((c) => [c.name, c] as const))('%s', (_name, c) => {
    expect(compileIssues(c.log, c.markdown)).toEqual(c.issues);
  });
});
