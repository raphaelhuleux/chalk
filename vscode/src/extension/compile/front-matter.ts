/**
 * The YAML header of a Markdown file, read only for what pandoc needs as
 * flags. Port of `MarkdownFrontMatter` (mac/ChalkKit CompilePlan.swift); the
 * shared cases in test/fixtures/markdown-compile.json run against both.
 */

const NUMBER_SECTIONS = /^\s*(?:number-sections|numbersections)\s*:\s*true\s*$/m;
const PDF_ENGINE = /^\s*pdf-engine\s*:\s*([A-Za-z]+)\s*$/m;
const BIBLIOGRAPHY = /^\s*(?:bibliography|references)\s*:/m;

/** The text between a leading `---` line and the next `---` or `...` line, or null. */
export function header(source: string): string | null {
  const lines = source.split(/\r\n|\r|\n/);
  if (lines[0]?.trim() !== '---') return null;
  const end = lines.findIndex((l, i) => i > 0 && (l.trim() === '---' || l.trim() === '...'));
  return end < 0 ? null : lines.slice(1, end).join('\n');
}

/** `yaml` as a front-matter block: trimmed, fenced with `---` unless it
 *  already is, empty when there is nothing in it. */
export function fenced(yaml: string): string {
  const body = yaml.trim();
  if (body === '') return '';
  return body.startsWith('---') ? `${body}\n` : `---\n${body}\n---\n`;
}

/** The header names a bibliography (or inline references) for citeproc. */
export function hasBibliography(source: string): boolean {
  const h = header(source);
  return h !== null && BIBLIOGRAPHY.test(h);
}

/** `pdf-engine:` from the header (Quarto reads it; pandoc only takes it as a flag), or null. */
export function pdfEngine(source: string): string | null {
  const h = header(source);
  return h === null ? null : (PDF_ENGINE.exec(h)?.[1] ?? null);
}

/** `number-sections: true` (Quarto's spelling, at any depth) or pandoc's `numbersections: true`. */
export function wantsNumberedSections(source: string): boolean {
  const h = header(source);
  return h !== null && NUMBER_SECTIONS.test(h);
}
