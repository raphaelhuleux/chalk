import * as vscode from 'vscode';
import { accessSync, constants, existsSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import * as path from 'node:path';
import { BuildQueue } from '../latex/build-queue';
import { markdownProfile } from '../languages/markdown';
import { compileIssues } from './compile-log';
import { compilesOnSave, locateIssue, type LocatedIssue } from './markdown-issues';
import { compileSource, planMarkdownJob, type MarkdownCompiler } from './markdown-plan';
import { findTab, isPdfOpen, openPdf, sameUri } from './pdf-open';
import { runStep } from './run-step';
import { ToolLocator, searchPath } from './tool-locator';

/**
 * Markdown and Quarto compiles to PDF, as on the Mac (CompileController):
 * the command compiles and opens the PDF; a save compiles once the file was
 * compiled this session or its PDF is open. The plan and the log parser are
 * pure ports shared with the Mac through test/fixtures/markdown-compile.json.
 */

/** package.json's `chalk.markdown.defaultHeader` default (Preferences.suggestedMarkdownHeader). */
const SUGGESTED_HEADER = 'format:\n  pdf:\n    number-sections: true\n    colorlinks: true\n    geometry: margin=1in';

const isMarkdownFile = (file: string): boolean => {
  const kind = compileSource(path.extname(file));
  return kind === 'markdown' || kind === 'quarto';
};

const pdfOf = (file: string): string => path.join(path.dirname(file), `${path.parse(file).name}.pdf`);

function isExecutable(file: string): boolean {
  try {
    if (!statSync(file).isFile()) return false;
    if (process.platform !== 'win32') accessSync(file, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function isOpenInChalkMarkdownEditor(uri: vscode.Uri): boolean {
  return (
    findTab(
      (t) => t.input instanceof vscode.TabInputCustom && t.input.viewType === markdownProfile.viewType && sameUri(t.input.uri, uri),
    ) !== undefined
  );
}

/** The Markdown document the user is looking at: the active Chalk tab, else a Markdown text editor. */
function activeMarkdownUri(): vscode.Uri | undefined {
  const input = vscode.window.tabGroups.activeTabGroup.activeTab?.input;
  if (input instanceof vscode.TabInputCustom && input.viewType === markdownProfile.viewType) return input.uri;
  const doc = vscode.window.activeTextEditor?.document;
  return doc && isMarkdownFile(doc.fileName) ? doc.uri : undefined;
}

export class MarkdownBuilder implements vscode.Disposable {
  readonly channel = vscode.window.createOutputChannel('Chalk Markdown');
  private readonly diagnostics = vscode.languages.createDiagnosticCollection('chalk-markdown');
  private readonly queue = new BuildQueue((file) => this.runBuild(file));
  /** Files compiled this session: their saves compile from then on. */
  private readonly compiled = new Set<string>();
  /** Files whose next run was asked for by a command: a failure there gets a notification. */
  private readonly explicit = new Set<string>();
  /** Documents `compileNow` is saving itself; their save must not compile twice. */
  private readonly manualSaves = new Set<string>();
  /** Source file → the files its last run put diagnostics on. */
  private readonly diagnosed = new Map<string, vscode.Uri[]>();
  private readonly saveSub: vscode.Disposable;

  constructor() {
    this.saveSub = vscode.workspace.onDidSaveTextDocument((doc) => this.onSave(doc));
  }

  dispose(): void {
    this.saveSub.dispose();
    this.diagnostics.dispose();
    this.channel.dispose();
  }

  private onSave(doc: vscode.TextDocument): void {
    if (doc.uri.scheme !== 'file' || !isMarkdownFile(doc.fileName)) return;
    if (this.manualSaves.has(doc.uri.toString()) || !isOpenInChalkMarkdownEditor(doc.uri)) return;
    const file = path.resolve(doc.fileName);
    const compile = compilesOnSave({
      enabled: vscode.workspace.getConfiguration('chalk.markdown', doc.uri).get<boolean>('compileOnSave', true),
      compiledThisSession: this.compiled.has(file),
      pdfOpen: isPdfOpen(vscode.Uri.file(pdfOf(file))),
    });
    if (compile) this.request(file);
  }

  private request(file: string): void {
    this.compiled.add(file);
    const state = this.queue.request(file);
    if (state === 'queued') {
      this.channel.appendLine(`[chalk] ${path.basename(file)} is compiling — queued one more run.`);
    }
  }

  /** Save if dirty, compile, and wait for the run (and any rerun it queued). */
  private async compileNow(uri: vscode.Uri): Promise<string> {
    const doc = await vscode.workspace.openTextDocument(uri);
    if (doc.isDirty) {
      const key = doc.uri.toString();
      this.manualSaves.add(key);
      try {
        await doc.save();
      } finally {
        this.manualSaves.delete(key);
      }
    }
    const file = path.resolve(doc.fileName);
    this.explicit.add(file);
    this.request(file);
    await this.queue.idle(file);
    return file;
  }

  /** `chalk.markdown.compile`: compile, then show the PDF beside the editor. */
  async compileCommand(): Promise<void> {
    const uri = this.activeFileOrTell('compile it');
    if (!uri) return;
    const pdf = pdfOf(await this.compileNow(uri));
    if (existsSync(pdf)) await openPdf(vscode.Uri.file(pdf));
  }

  /** `chalk.markdown.viewPdf`: show the PDF, compiling first when there is none. */
  async viewPdfCommand(): Promise<void> {
    const uri = this.activeFileOrTell('view its PDF');
    if (!uri) return;
    const pdf = pdfOf(path.resolve(uri.fsPath));
    if (!existsSync(pdf)) await this.compileNow(uri);
    if (existsSync(pdf)) await openPdf(vscode.Uri.file(pdf));
  }

  private activeFileOrTell(what: string): vscode.Uri | undefined {
    const uri = activeMarkdownUri();
    if (!uri || uri.scheme !== 'file') {
      void vscode.window.showInformationMessage(`Chalk: open a .md or .qmd file to ${what}.`);
      return undefined;
    }
    return uri;
  }

  private setDiagnostics(file: string, issues: LocatedIssue[]): void {
    for (const uri of this.diagnosed.get(file) ?? []) this.diagnostics.delete(uri);
    const byFile = new Map<string, vscode.Diagnostic[]>();
    for (const issue of issues) {
      const line = Math.max(0, (issue.line ?? 1) - 1);
      const diag = new vscode.Diagnostic(
        new vscode.Range(line, 0, line, Number.MAX_SAFE_INTEGER),
        issue.message,
        issue.severity === 'error' ? vscode.DiagnosticSeverity.Error : vscode.DiagnosticSeverity.Warning,
      );
      diag.source = 'Chalk';
      byFile.set(issue.file, [...(byFile.get(issue.file) ?? []), diag]);
    }
    const uris = [...byFile].map(([f, diags]) => {
      const uri = vscode.Uri.file(f);
      this.diagnostics.set(uri, diags);
      return uri;
    });
    this.diagnosed.set(file, uris);
  }

  /** One run. Settings are re-read per run, so a queued rerun picks up edits. */
  private async runBuild(file: string): Promise<void> {
    const explicit = this.explicit.delete(file);
    const name = path.basename(file);
    const cfg = vscode.workspace.getConfiguration('chalk.markdown', vscode.Uri.file(file));
    const locator = new ToolLocator(
      searchPath({ extra: cfg.get<string>('toolDirectory', ''), envPath: process.env.PATH ?? '', platform: process.platform }),
      isExecutable,
    );
    let source: string;
    try {
      source = readFileSync(file, 'utf8');
    } catch (e) {
      this.channel.appendLine(`[chalk] cannot read ${file}: ${e instanceof Error ? e.message : String(e)}`);
      return;
    }
    const plan = planMarkdownJob(
      file,
      source,
      {
        compiler: cfg.get<MarkdownCompiler>('compiler', 'automatic'),
        pdfEngine: cfg.get<string>('pdfEngine', 'xelatex') || 'xelatex',
        defaultHeader: cfg.get<string>('defaultHeader', SUGGESTED_HEADER),
      },
      (tool) => locator.locate(tool) !== null,
    );
    if ('unsupported' in plan) return;
    if ('missingTool' in plan) {
      const message = `${plan.missingTool} was not found. ${plan.hint}`;
      this.channel.appendLine(`[chalk] ${name}: ${message}`);
      this.setDiagnostics(file, []);
      void vscode.window.showErrorMessage(`Chalk: ${message}`);
      return;
    }

    const { job } = plan;
    const start = Date.now();
    let log = '';
    const append = (text: string): void => {
      log += text;
      this.channel.append(text);
    };
    append(`[chalk] compiling ${file}\n`);
    for (const note of job.notes) append(`[chalk] ${note}\n`);
    const stagedPath = job.staged && path.join(job.cwd, job.staged.fileName);
    let ok = true;
    const spinner = vscode.window.setStatusBarMessage(`$(sync~spin) Chalk: compiling ${name}…`);
    try {
      if (stagedPath && job.staged) writeFileSync(stagedPath, job.staged.contents, 'utf8');
      for (const step of job.steps) {
        const command = locator.locate(step.tool);
        if (!command) {
          append(`[chalk] ${step.tool} not found on ${locator.environmentPath}\n`);
          ok = false;
          break;
        }
        const code = await runStep({
          name: step.tool,
          command,
          args: step.args,
          cwd: job.cwd,
          // Quarto colours its ERROR/WARN lines even into a pipe; the Output panel shows raw codes.
          env: { PATH: locator.environmentPath, NO_COLOR: '1' },
          log: append,
        });
        if (code !== 0) {
          append(`[chalk] ${step.tool} exited with ${code}\n`);
          ok = false;
          break;
        }
      }
    } catch (e) {
      append(`[chalk] ${e instanceof Error ? e.message : String(e)}\n`);
      ok = false;
    } finally {
      spinner.dispose();
      if (stagedPath) {
        rmSync(stagedPath, { force: true });
        // Quarto's supporting folder, left behind when a render fails.
        rmSync(path.join(job.cwd, `${path.parse(stagedPath).name}_files`), { recursive: true, force: true });
      }
    }

    let fresh = false;
    try {
      fresh = statSync(job.pdf).mtimeMs >= start - 1000;
    } catch {
      // No PDF at all.
    }
    const issues = compileIssues(log, true).map((issue) => locateIssue(issue, file, job.staged, existsSync));
    this.setDiagnostics(file, issues);
    const firstError = issues.find((i) => i.severity === 'error');

    if (ok && fresh) {
      append(`[chalk] compiled ${path.basename(job.pdf)}\n`);
      void vscode.window.setStatusBarMessage(`$(check) Chalk: compiled ${name}`, 5000);
      return;
    }
    const summary = ok ? `${name} produced no PDF` : `compiling ${name} failed${firstError ? `: ${firstError.message}` : ''}`;
    append(`[chalk] ${summary}\n`);
    void vscode.window.setStatusBarMessage(`$(error) Chalk: ${summary} (see Chalk Markdown log)`, 8000);
    if (explicit) {
      void vscode.window.showErrorMessage(`Chalk: ${summary}`, 'Show Log').then((choice) => {
        if (choice) this.channel.show(true);
      });
    }
  }
}

export function installMarkdownCommands(builder: MarkdownBuilder): vscode.Disposable {
  return vscode.Disposable.from(
    vscode.commands.registerCommand('chalk.markdown.compile', () => builder.compileCommand()),
    vscode.commands.registerCommand('chalk.markdown.viewPdf', () => builder.viewPdfCommand()),
  );
}
