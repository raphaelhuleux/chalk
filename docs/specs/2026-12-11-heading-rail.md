# Heading rail

A column of small ticks left of the text, one per heading, with the tick of the section you are reading in the accent colour.
Resting the pointer on it opens the list of headings; a click on one jumps there.
It sits between the Outline panel (persistent, keyboard and VoiceOver) and the outline palette (keyboard) as the quick way to skim and move.
Mac only.
Code: `web/src/heading-rail.ts`, styles in `web/src/chalk-theme.css`, the reading line in `MountedEditor.getReadingLine` (`packages/editor-core/src/mount.ts`).

## What it shows

- Headings only: Markdown `#` headings, LaTeX `\part` to `\subparagraph`. No callouts, figures or frames.
- One tick per heading, evenly spaced (6 px gaps), centred in the height below the chrome band.
- Tick length shows depth below the document's top heading level: 14, 10 and 7 px.
- Above 25 headings, only the top two levels get ticks. The list still shows every heading.
- No other markers (AI marks, compile errors): the rail is a table of contents, not a minimap.

## The current heading

- The last heading at or above the reading line.
- The reading line is the line 120 px below the top of the readable area (the jump margin, 100 px, plus 20), so a heading a jump just landed is current.
- Scrolled to the very end, the last heading is current, so a short last section can be reached.
- Above the first heading, no tick is current.

## When it shows

- At 0.45 opacity at rest; full opacity while the pointer is within 60 px or the list is open.
- Hidden with fewer than two headings.
- Hidden when the margin left of the column (after a palette's hung rules, `--chalk-callout-outdent`) cannot hold it: narrow windows, split groups, source mode with line numbers.
- Hidden while the Outline panel shows this tab: the page reads that from `setOutlineSubscription`, which Swift turns on exactly then.

## The list

- Opens after the pointer rests 150 ms on the rail, so a pointer passing on its way to the text does not open it. A click opens it at once.
- Opens over the rail, so moving into it never crosses a gap; it closes 200 ms after the pointer leaves both.
- Rows are indented by depth; the current row has an accent bar. A long list scrolls, with the current row centred.
- A click jumps through `gotoLine` (the glide and tint of "Jump to a line" in `docs/motion.md`), closes the list and returns focus to the text.
- Escape closes it, as does the window losing focus.
- Hidden from VoiceOver: the Outline panel is the accessible route.

## Updates

- Every scrolled frame: the current tick, and the outline (a cache hit unless the document changed, and a long Markdown file's headings arrive as its parse does).
- 150 ms after an edit or a host push: the outline. A LaTeX outline rescans the whole document, so not every keystroke.
- On any resize of the page or the column: placement and the current tick.

## Tests

`Tests/browser/run.mjs`, the "heading rail" scenarios: tick count and placement, the current tick at the top, after a jump and at the end, hover delay against a passing pointer, a row jump, Escape, a typed heading, the Outline panel, a narrow margin, and a one-heading document.
