/**
 * Errors and warnings from a compile's output. Port of `CompileLog.issues`
 * (mac/ChalkKit CompileLog.swift); the shared cases in
 * test/fixtures/markdown-compile.json run against both.
 */

export interface CompileIssue {
  severity: 'error' | 'warning';
  /** As the tool printed it, `./` stripped; relative to the working directory. */
  file: string | null;
  line: number | null;
  message: string;
}

const FILE_LINE_ERROR = /^(.+?\.(?:tex|sty|cls|ltx|bib|dtx)):(\d+): (.+)$/;
const TECTONIC = /^(error|warning): (.+?\.(?:tex|sty|cls|ltx|bib)):(\d+): (.+)$/;
const LATEX_WARNING = /^(?:LaTeX|Package \w+) Warning: (.+?)(?: on input line (\d+))?\.?$/;
const BARE_ERROR = /^! (.+)$/;
const LINE_MARKER = /^l\.(\d+)/;
const PANDOC_YAML = /^Error parsing YAML metadata at "(.+?)" \(line (\d+), column \d+\):?$/;
const PANDOC_WARNING = /^\[WARNING\] (.+)$/;
const PANDOC_ERROR = /^pandoc: (.+)$/;
const QUARTO_ERROR = /^ERROR:(.*)$/;
const QUARTO_WARNING = /^WARN(?:ING)?: (.+)$/;
/** Colour codes, should a tool ignore NO_COLOR. */
const ANSI_ESCAPE = /\x1b\[[0-9;]*[A-Za-z]/g;

const cleanFile = (f: string): string => (f.startsWith('./') ? f.slice(2) : f);

/**
 * Errors first, then warnings, each in output order, without the duplicates
 * latexmk prints when it repeats a pass. With `markdown`, TeX's own line
 * numbers are dropped: they count lines of the LaTeX that pandoc generated,
 * not of the Markdown file.
 */
export function compileIssues(output: string, markdown = false): CompileIssue[] {
  const lines = output.replace(ANSI_ESCAPE, '').split(/\r\n|\r|\n/);
  const errors: CompileIssue[] = [];
  const warnings: CompileIssue[] = [];
  const seen = new Set<string>();
  const add = (issue: CompileIssue): void => {
    const key = `${issue.severity}|${issue.file ?? ''}|${issue.line ?? 0}|${issue.message}`;
    if (seen.has(key)) return;
    seen.add(key);
    (issue.severity === 'error' ? errors : warnings).push(issue);
  };
  /** Up to three lines after `i`, trimmed, ending at a blank line or TeX's `l.N`. */
  const continuation = (i: number): string[] => {
    const out: string[] = [];
    for (const next of lines.slice(i + 1, i + 4)) {
      const t = next.trim();
      if (t === '' || LINE_MARKER.test(next)) break;
      out.push(t);
    }
    return out;
  };

  lines.forEach((line, i) => {
    let g: RegExpExecArray | null;
    if ((g = TECTONIC.exec(line))) {
      add({ severity: g[1] === 'error' ? 'error' : 'warning', file: cleanFile(g[2]), line: Number(g[3]), message: g[4] });
    } else if ((g = FILE_LINE_ERROR.exec(line))) {
      add({ severity: 'error', file: cleanFile(g[1]), line: Number(g[2]), message: g[3] });
    } else if ((g = BARE_ERROR.exec(line))) {
      // Without -file-line-error TeX names the line a few lines later as `l.42`.
      const marker = lines.slice(i + 1, i + 8).map((l) => LINE_MARKER.exec(l)).find((m) => m !== null);
      add({ severity: 'error', file: null, line: markdown || !marker ? null : Number(marker[1]), message: g[1] });
    } else if ((g = LATEX_WARNING.exec(line))) {
      add({ severity: 'warning', file: null, line: markdown || !g[2] ? null : Number(g[2]), message: g[1] });
    } else if (!markdown) {
      return;
    } else if ((g = PANDOC_YAML.exec(line))) {
      const detail = continuation(i);
      add({
        severity: 'error',
        file: cleanFile(g[1]),
        line: Number(g[2]),
        message: detail.length === 0 ? 'Error parsing YAML metadata' : detail.join(' '),
      });
    } else if ((g = PANDOC_WARNING.exec(line))) {
      add({ severity: 'warning', file: null, line: null, message: g[1] });
    } else if ((g = PANDOC_ERROR.exec(line))) {
      add({ severity: 'error', file: null, line: null, message: g[1] });
    } else if ((g = QUARTO_ERROR.exec(line))) {
      const inline = g[1].trim();
      // A failed LaTeX run prints a bare `ERROR:`, Quarto's "compilation failed- …", then TeX's message.
      const detail = inline === '' ? continuation(i) : [inline];
      if (detail.length > 1 && detail[0].startsWith('compilation failed')) detail.shift();
      add({
        severity: 'error',
        file: null,
        line: null,
        message: detail.length === 0 ? 'Quarto reported an error' : detail.join(' '),
      });
    } else if ((g = QUARTO_WARNING.exec(line))) {
      add({ severity: 'warning', file: null, line: null, message: g[1] });
    }
  });
  return [...errors, ...warnings];
}
