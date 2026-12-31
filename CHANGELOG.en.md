# V0.21.7 · 2026-12-31

- Add PERF-02 tall-table snapshot and integrity checks to the local UI gate. Build 84.

# V0.21.6 · 2026-12-31

- Keep a consistent manuscript scrollbar and let tall tables wrap on the main scrolling surface. Keep selection overlays and all rows. Build 83.

# V0.21.5 · 2026-12-31

- Use WebKit scrollbar geometry for large manuscripts and retain the compact thumb on ordinary notes. Build 82.

# V0.21.4 · 2026-12-31

- Use the Scratch editor’s native scroll path. Resolve the visible anchor only when switching to Markdown source. Keep the existing scrollbar and continuous tables. Build 81.

# V0.21.3 · 2026-12-31

- Bound scroll anchors, process only changed image nodes and avoid full-note reads for title lookup. Keep the complete table in one editor. Build 80.

# V0.21.2 · 2026-12-31

- Restore continuous table editing, search and printing. Use the immutable editor document for change detection and check table cells during save. Build 79.

# V0.21.1 · 2026-12-31

- Segment oversized GFM tables into source-backed sections of up to 100 rows / approximately 32 KB; retain the original Scratch editor and normal-note styles. Build78.
- Merge edits into the full manuscript, preserve unseen rows and references, and print all sections. Add integrity, save/reopen and copy-only large-inventory performance regressions.

# V0.21.0 · 2026-12-31

- Add per-library version-control enable/init, fixed sidebar Git status/commit icons reused from Scratch, and a native right panel for manuscript differences, manual commits, history and individual-note restore. Build77.
- Keep manual checkpoints independent from automatic history and store text/references only. Preserve pre-restore content, library ownership, retry, deleted/moved-note and empty-manuscript recovery. Git stays in application data; note-folder .git is untouched.
- Add scoped storage/UI regressions, batch-read commit manifests and release closed-panel previews. No remote synchronization.

# V0.20.0 · 2026-12-31

- Move automatic revision history to an application-owned local Git repository, build76. Preserve grouped autosave, immutable historical reads, existing History/Restore controls, external conflicts and attachment relocation.
- Verify and resume migration of legacy copies, retain original raw bytes in Git, cover interrupted imports, publication rollback, Trash identity and packed storage. Add `soundcanvas history-migrate` for the batch pass.

# V0.19.2 · 2026-12-30

- Restore the former narrow body scrollbar and hover/drag feedback in the production host, preserving the original Scratch editor. Add production-body dimension/theme/native-drag regression coverage. Build 75.

# V0.19.1 · 2026-12-30

- Save inline code inside links normally, including nested emphasis, adjacent destinations/titles, backticks and code inside tables. Add a narrow code-aware link boundary adapter and ordered serialization outside the pinned Scratch sources. Preserve literal code spaces, pipes and entity text.
- Keep code and link marks when pasting into a linked code run. Add real save/readback/reopen and undo/redo regressions; keep injected-failure checks for genuine unsafe serialization. Build 73.

# V0.19.0 · Production Scratch editor · 2026-12-30

- Promote the accepted original Scratch manuscript into production, build 72: pinned React editor, original typography, Chinese FontFace, code controls, math and beautiful-mermaid. Preserve native library, audio, history and settings ownership.
- Adapt native ordered clipboard operations and template focus outside upstream sources. Block unsafe serializer writes, isolate undo across notes, replace duplicate format/width controls, and include production resources in local CD verification.
- Keep the standalone copy-only preview and provenance gate. See [production editor boundaries](docs/Reference-Editor.en.md).

# V0.18.15 · 2026-12-30

- Restore Scratch's pinned Typography foundation and editor classes. Align list indentation, quotes, page spacing, wrapping and code-block presentation; restore complete font stacks and Chinese-font priority. Keep existing typography preferences and blue link actions. Build 71.
- Add measured reference-style checks to the WebKit UI gate, including nested lists, ordered starts, quote metrics, code/table spacing, custom tracking and dark/RTL smoke checks. Record REF-01 occurrence 3.

# V0.18.14 · 2026-12-30

- Preserve original whitespace around Markdown blocks when the lexer normalizes a table's trailing blank lines, preventing an unnecessary whole-document fallback. Add table editing, undo and source-round-trip regressions and optional private-copy acceptance. Build 70.
- Show blue underlined links and a single-row hover toolbar with URL, copy, edit and remove actions. Link mutations target the hovered mark, preserve labels and formatting, and remain undoable. Cover narrow layouts, relative paths, stale targets, input clipboard operations and light/dark presentation.

# V0.18.13 · 2026-12-30

- Repair the four manuscript clipboard audit findings. Route embedded inputs to their own selections, serialize clipboard requests, commit cuts after clipboard writes, normalize full/partial table slices and copy selected code as raw text. Promote focused clipboard regressions into the local UI quality gate and retain audit evidence. Build 69.

# V0.18.12 · 2026-12-30

- Restyle code-block controls using Scratch’s compact top-right layout, a custom language-select surface and an SVG copy button. Show copy confirmation after macOS clipboard acknowledgement, preserve custom language labels and cover narrow-view layout and real WebKit copy. Build 68.

# V0.18.11 · 2026-12-30

- Keep collision suffixes in filenames while new-note headings and sidebar titles retain the template title. Focus the blank body below the heading on creation in both editors, including requests made before WebKit loads. Build 67.

# V0.18.10 · 2026-12-30

- Copy table text as cell values, with tabs between columns and newlines between rows. Preserve HTML table slices for structured paste and verify exact plain-text output for 北极星. Build 66.

# V0.18.9 · 2026-12-30

- Restore structured table clipboard data for copy and paste. Keep Markdown plain text through the clipboard serializer and add table-selection regressions for DOM clipboard events and the native clipboard route. Build 65.

# V0.18.8 · 2026-12-29

- Remove the retired web visualizer, root npm toolchain, obsolete document-toolbar bridge and superseded planning/UI snapshots. Preserve historical evidence through versioned links, migrate toolbar regressions to production components and enforce frontend ownership/unused-code checks. Build 64.
- Acceptance passed the frontend build, 14 quality-plan checks and 77 Swift UI, WebKit, journal and revision regressions. Empty retired directories are accepted, while a revived source entry is rejected.

# V0.18.7 · 2026-12-29

- Refresh the repository homepage for the Soundink macOS application with matching English and Chinese documentation, setup, local review, storage, CLI and development entry points. Documentation revision for desktop V0.18.6, build 63.

# V0.18.6 · 2026-12-29

- Return freed large model allocations through a pre-launch allocator configuration and bound autoreleased Whisper objects. Add repeated-release and package regressions. Build 63.

# V0.18.5 · 2026-12-29

- Use native note-header controls to remove one ordinary-use WebKit page. Build 62.

# V0.18.4 · 2026-12-29

- Adapt idle model retention to memory use and reclaim heavy manuscript hosts on note switches. Build 61.

# V0.18.3 · 2026-12-29

- Load Whisper for recording, retain it while paused and release after 60 seconds idle. Build 60.

# V0.18.2 · 2026-12-28

- Style Mermaid diagrams with gray nodes, rounded groups, lighter connectors and consistent spacing. Build 59.

# V0.18.1 · 2026-12-28

- Load the offline Mermaid engine only when a diagram is present. Include it in package and check-stamp verification. Build 58.

# V0.18.0 · 2026-12-28

- Render Mermaid diagrams automatically with the offline Mermaid engine, source toggle and inline syntax errors. Build 57.

# V0.17.7 · 2026-12-28

- Keep filenames, dates and summaries inside the selected sidebar row. Build 56.

# V0.17.6 · 2026-12-28

- Reuse parsed headings and paragraphs and defer Whisper warmup until the first screen. Build 55.

# V0.17.5 · 2026-12-28

- Preserve inline code inside bold, italic and strikethrough text and keep nested delimiters in order after edits. Build 54.

# V0.17.4 · 2026-12-28

- Reuse WebKit across notes with separate undo, search and image state. Split manuscript and toolbar resources to reduce repeated loading. Build 53.

# V0.17.3 · 2026-12-28

- Preserved angle brackets in inline code and fenced blocks. Actual HTML still uses the native editor. Build 52.

# V0.17.2 · 2026-12-28

- Fixed whole-document fallback for links containing inline code in paragraphs and tables. Preserved relative directory targets and code styling. Build 51.

# V0.17.1 · 2026-12-27

- Unified [button hints](docs/Button-Hints.en.md) with a 150 ms first delay and immediate switching between nearby controls. Added missing sidebar hints for creation and settings. Build 50.

# V0.17.0 · 2026-12-27

- Added [local review](docs/Local-Proofreading.en.md) with the 0.6B model and a personal glossary after transcription. Add selected terms, manage settings, approve passages, restore revisions and inspect accepted edits. Build 49.

# V0.16.1 · 2026-12-27

- Settings dropdowns now open five points below the left edge of the trigger. Long lists scroll within the menu. Escape dismisses the menu. Build 48.

# V0.16.0 · 2026-12-27

- Settings → Folder now offers note sorting by modified date, creation date or filename in either direction. The default is most recently modified first. Pinned notes come first. Folder view sorts notes within each folder. Recent retains opening order. Build 47.

# V0.15.0 · 2026-12-27

- Renamed the app to Soundink. Existing note locations, the bundle identifier and the soundcanvas command remain in use.
- Added folder, text document and waveform document icons to the sidebar, recent notes and search results.
- Publish a single Soundink.zip from the primary main checkout. Replace the previous package after verification and store rollback data as a regular file. Build 46.

Earlier releases are recorded in the [historical changelog](CHANGELOG.md).
