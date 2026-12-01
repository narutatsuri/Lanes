# Changelog

All releases of Lanes. Versions follow semver; each is a git tag and a GitHub release.

## 1.1.2 — 2026-12-01

- Closing the window or quitting no longer reverts lanes you edited in another editor: nothing unchanged is rewritten, a file changed on disk is never overwritten (Lanes' text goes to a "(conflict …)" copy beside it instead), and coming back to Lanes shows the outside edit.
- Opening and closing Lanes no longer strips blank lines from the start and end of your files.
- Lane and thread names can no longer start with `_`, which made a lane vanish from the board or a thread collide with a project's `_below.md`.
- Splitting a lane into threads, and folding it back, now rewrites relative picture links (`_assets/…` ↔ `../_assets/…`) so other markdown viewers still find the pictures.
- ⌘E is inline code again; Export Day as PDF moves to ⌘⇧E.
- The editor no longer rewrites markdown you did not touch (`~b~`, `[**a**](u)`, `#  Two spaces`), and lines inside a ``` code block are no longer treated as headings or lists.

## 1.1.1 — 2026-12-01

- Lanes no longer needs Jot checked out beside it to build: it carries its own copy of Jot's editor and of the KaTeX + marked bundle.

## 1.1.0 — 2026-10-11

- Lanes: movable thread area, drops that stay in their bullet

## 1.0.0 — 2026-09-23

- Add Lanes
- Lanes: a day's report, as a PDF
