import * as path from 'node:path';
import { fenced, hasBibliography, header, pdfEngine, wantsNumberedSections } from './front-matter';

/**
 * What a Markdown or Quarto compile runs. Port of the Markdown branch of
 * `CompilePlanner.job` (mac/ChalkKit CompilePlan.swift); a rule change must
 * land in both, with its case in test/fixtures/markdown-compile.json. Notes
 * and hints are worded for each host, so the fixture does not compare them.
 */

export type MarkdownCompiler = 'automatic' | 'quarto' | 'pandoc';

export interface MarkdownCompileSettings {
  compiler: MarkdownCompiler;
  /** pandoc's `--pdf-engine` when the header names none. */
  pdfEngine: string;
  /** YAML given to a file that has no header of its own; null when off. */
  defaultHeader: string | null;
}

export interface CompileStep {
  tool: string;
  args: string[];
}

/** A copy of the source written beside it before the steps and removed after:
 *  a file without a YAML header, with the default header prepended. The
 *  user's file is never touched. */
export interface StagedSource {
  fileName: string;
  contents: string;
  /** Lines the default header adds above the file's first line. */
  addedLines: number;
}

export interface MarkdownJob {
  cwd: string;
  pdf: string;
  steps: CompileStep[];
  staged: StagedSource | null;
  /** Shown in the compile log before the output (a fallback that was taken). */
  notes: string[];
}

export type MarkdownPlan = { job: MarkdownJob } | { missingTool: string; hint: string } | { unsupported: string };

const TEX_HINT = 'Install a TeX distribution (TeX Live, MacTeX or MiKTeX), or add its folder in the chalk.markdown.toolDirectory setting.';
const PANDOC_HINT = 'Install pandoc (pandoc.org), or add its folder in the chalk.markdown.toolDirectory setting.';
const QUARTO_HINT = 'Install Quarto (quarto.org), or set chalk.markdown.compiler to pandoc.';
const PDF_ENGINES = ['xelatex', 'lualatex', 'pdflatex', 'tectonic'];

/** What a file compiles as, from its extension (with or without the dot). */
export function compileSource(ext: string): 'latex' | 'markdown' | 'quarto' | null {
  switch (ext.replace(/^\./, '').toLowerCase()) {
    case 'tex':
      return 'latex';
    case 'md':
    case 'markdown':
    case 'mdown':
      return 'markdown';
    case 'qmd':
      return 'quarto';
    default:
      return null;
  }
}

/** `file` is absolute; `source` is its text; `available` says whether a tool resolves. */
export function planMarkdownJob(
  file: string,
  source: string,
  settings: MarkdownCompileSettings,
  available: (tool: string) => boolean,
): MarkdownPlan {
  const ext = path.extname(file);
  const kind = compileSource(ext);
  const name = path.basename(file);
  if (kind !== 'markdown' && kind !== 'quarto') return { unsupported: name };
  const stem = path.basename(file, ext);
  const pdfName = `${stem}.pdf`;
  const notes: string[] = [];

  let input = name;
  let text = source;
  let staged: StagedSource | null = null;
  const defaultHeader = settings.defaultHeader === null ? '' : fenced(settings.defaultHeader);
  if (header(source) === null && defaultHeader !== '') {
    input = `${stem}.chalk-render${ext}`;
    text = `${defaultHeader}\n${source}`;
    staged = { fileName: input, contents: text, addedLines: defaultHeader.split('\n').length };
    notes.push('No YAML header: compiled with the chalk.markdown.defaultHeader setting.');
  }
  const job = (steps: CompileStep[]): MarkdownPlan => ({
    job: { cwd: path.dirname(file), pdf: path.join(path.dirname(file), pdfName), steps, staged, notes },
  });

  // Quarto names the PDF after its input; a staged copy must still produce the file's own.
  const quarto: CompileStep = {
    tool: 'quarto',
    args: ['render', input, '--to', 'pdf', ...(staged ? ['--output', pdfName] : [])],
  };
  if (settings.compiler === 'quarto') {
    return available('quarto') ? job([quarto]) : { missingTool: 'quarto', hint: QUARTO_HINT };
  }
  if (settings.compiler === 'automatic') {
    if (available('quarto')) return job([quarto]);
    if (kind === 'quarto') {
      notes.push('quarto not found: compiled with pandoc, so Quarto cross-references and code cells were not processed.');
    }
  } else if (kind === 'quarto') {
    notes.push('Compiled with pandoc (chalk.markdown.compiler): Quarto cross-references and code cells are not processed.');
  }
  if (!available('pandoc')) return { missingTool: 'pandoc', hint: PANDOC_HINT };
  // pandoc's PDF path needs a TeX engine of its own: the header's `pdf-engine:`
  // first (a header built on a pdflatex font package breaks under xelatex), then the setting.
  const wanted = pdfEngine(text) ?? settings.pdfEngine;
  const engine = [wanted, ...PDF_ENGINES].find(available);
  if (!engine) return { missingTool: wanted, hint: TEX_HINT };
  if (engine !== wanted) notes.push(`${wanted} not found: pandoc uses ${engine}.`);
  // citeproc only with a bibliography: without one it takes Quarto's `@eq-…`
  // references for citations. pandoc ignores Quarto's nested `number-sections`.
  const args = [input, '-s', '-o', pdfName, `--pdf-engine=${engine}`];
  if (hasBibliography(text)) args.push('--citeproc');
  if (wantsNumberedSections(text)) args.push('--number-sections');
  return job([{ tool: 'pandoc', args }]);
}
