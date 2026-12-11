import { describe, expect, it } from 'vitest';
import { compilesOnSave, locateIssue } from '../../src/extension/compile/markdown-issues';
import { planMarkdownJob } from '../../src/extension/compile/markdown-plan';
import { ToolLocator, searchPath } from '../../src/extension/compile/tool-locator';

describe('searchPath', () => {
  it('puts the tool directory first, then PATH, then the Mac folders, without duplicates', () => {
    const dirs = searchPath({ extra: '/tools', envPath: '/usr/bin::/opt/homebrew/bin', platform: 'darwin' });
    expect(dirs[0]).toBe('/tools');
    expect(dirs.slice(1, 3)).toEqual(['/usr/bin', '/opt/homebrew/bin']);
    expect(dirs).toContain('/Library/TeX/texbin');
    expect(dirs.filter((d) => d === '/opt/homebrew/bin')).toHaveLength(1);
    expect(dirs).not.toContain('');
  });

  it('splits PATH on ; and adds no Mac folders on Windows', () => {
    const dirs = searchPath({ extra: '', envPath: 'C:\\TeX\\bin;C:\\pandoc', platform: 'win32' });
    expect(dirs).toEqual(['C:\\TeX\\bin', 'C:\\pandoc']);
  });
});

describe('ToolLocator', () => {
  it('returns the first executable hit', () => {
    const locator = new ToolLocator(['/a', '/b'], (f) => f === '/b/pandoc' || f === '/a/xelatex', 'darwin');
    expect(locator.locate('pandoc')).toBe('/b/pandoc');
    expect(locator.locate('xelatex')).toBe('/a/xelatex');
    expect(locator.locate('quarto')).toBeNull();
    expect(locator.environmentPath).toBe('/a:/b');
  });

  it('tries PATHEXT suffixes on Windows, never the bare name', () => {
    const files = ['C:\\q\\quarto', 'C:\\q\\quarto.cmd', 'C:\\p\\pandoc.exe'];
    const locator = new ToolLocator(['C:\\q', 'C:\\p'], (f) => files.includes(f), 'win32', '.EXE;.CMD');
    expect(locator.locate('quarto')).toBe('C:\\q\\quarto.cmd');
    expect(locator.locate('pandoc')).toBe('C:\\p\\pandoc.exe');
    expect(locator.environmentPath).toBe('C:\\q;C:\\p');
  });
});

describe('locateIssue', () => {
  const settings = { compiler: 'pandoc' as const, pdfEngine: 'xelatex', defaultHeader: 'title: x\nauthor: y' };
  const plan = planMarkdownJob('/n/note.md', '# A\nbody\n', settings, () => true);
  if (!('job' in plan)) throw new Error('expected a job');
  const staged = plan.job.staged;

  it('counts the lines the default header adds', () => {
    // ---, title, author, ---, blank line: the file's line 1 is the copy's line 6.
    expect(staged?.addedLines).toBe(5);
    expect(staged?.contents.split('\n')[5]).toBe('# A');
  });

  it('moves an issue in the staged copy back to the file', () => {
    const issue = { severity: 'error' as const, file: 'note.chalk-render.md', line: 7, message: 'bad' };
    expect(locateIssue(issue, '/n/note.md', staged, () => true)).toEqual({ severity: 'error', file: '/n/note.md', line: 2, message: 'bad' });
  });

  it('blames the default header when the issue is above the file', () => {
    const issue = { severity: 'error' as const, file: 'note.chalk-render.md', line: 1, message: 'YAML' };
    const located = locateIssue(issue, '/n/note.md', staged, () => true);
    expect(located.line).toBeNull();
    expect(located.message).toContain('chalk.markdown.defaultHeader');
  });

  it('puts file-less issues and issues in missing files on the Markdown file', () => {
    expect(locateIssue({ severity: 'warning', file: null, line: null, message: 'w' }, '/n/note.md', null, () => true)).toEqual({
      severity: 'warning',
      file: '/n/note.md',
      line: null,
      message: 'w',
    });
    const gone = locateIssue({ severity: 'error', file: 'tmp.tex', line: 3, message: 'e' }, '/n/note.md', null, () => false);
    expect(gone).toEqual({ severity: 'error', file: '/n/note.md', line: null, message: 'tmp.tex:3: e' });
  });

  it('keeps issues in real files where they are', () => {
    const issue = { severity: 'error' as const, file: 'note.md', line: 1, message: 'YAML' };
    expect(locateIssue(issue, '/n/note.md', null, () => true)).toEqual({ severity: 'error', file: '/n/note.md', line: 1, message: 'YAML' });
  });
});

describe('compilesOnSave', () => {
  it('compiles once compiled this session or while the PDF is open, and never when off', () => {
    expect(compilesOnSave({ enabled: true, compiledThisSession: false, pdfOpen: false })).toBe(false);
    expect(compilesOnSave({ enabled: true, compiledThisSession: true, pdfOpen: false })).toBe(true);
    expect(compilesOnSave({ enabled: true, compiledThisSession: false, pdfOpen: true })).toBe(true);
    expect(compilesOnSave({ enabled: false, compiledThisSession: true, pdfOpen: true })).toBe(false);
  });
});
