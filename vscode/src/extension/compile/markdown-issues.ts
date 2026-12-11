import * as path from 'node:path';
import type { CompileIssue } from './compile-log';
import type { StagedSource } from './markdown-plan';

/** Where a Markdown compile issue is shown: an absolute file and a 1-based line, or no line. */
export interface LocatedIssue {
  severity: CompileIssue['severity'];
  file: string;
  line: number | null;
  message: string;
}

/**
 * Places `issue` for the Problems panel. File-less issues go on the Markdown
 * file; issues in the staged copy move back to the user's file, shifted by
 * the default header's lines; issues in a file that is not on disk (TeX's
 * temporary files) go on the Markdown file with their place in the message.
 */
export function locateIssue(
  issue: CompileIssue,
  source: string,
  staged: StagedSource | null,
  exists: (file: string) => boolean,
): LocatedIssue {
  const { severity, message } = issue;
  if (issue.file === null) return { severity, file: source, line: null, message };
  const cwd = path.dirname(source);
  const file = path.resolve(cwd, issue.file);
  if (staged && file === path.join(cwd, staged.fileName)) {
    const line = issue.line === null ? null : issue.line - staged.addedLines;
    if (line !== null && line < 1) {
      return { severity, file: source, line: null, message: `In the default header (chalk.markdown.defaultHeader): ${message}` };
    }
    return { severity, file: source, line, message };
  }
  if (!exists(file)) {
    const place = issue.line === null ? issue.file : `${issue.file}:${issue.line}`;
    return { severity, file: source, line: null, message: `${place}: ${message}` };
  }
  return { severity, file, line: issue.line, message };
}

/** A Markdown save compiles once the file was compiled this session or its
 *  PDF is open, as on the Mac (CompileController.compilesOnSave). */
export function compilesOnSave(opts: { enabled: boolean; compiledThisSession: boolean; pdfOpen: boolean }): boolean {
  return opts.enabled && (opts.compiledThisSession || opts.pdfOpen);
}
