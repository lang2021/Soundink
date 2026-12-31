# Scratch document interaction map · V0.18.14

[Chinese review draft](Scratch-文档交互执行-V0.13.0.md)

The original comparison on 2026-12-27 used Scratch 9a0cf13 and SoundCanvas V0.12.1; the earlier checklist observed V0.11.7. Reuse includes TipTap extensions, code languages and block math. Swift owns files, recording and history.

## V0.21.0 local folder versions

Settings → Folders → Version control and the fixed Git footer expose manual text commits independently from automatic note history. [Feature map and regressions](Folder-Versions.en.md) cover init, Changes/Commits, safe per-note restore and per-library ownership.

## V0.19.0 production override

The default manuscript now uses the accepted original Scratch React editor. [Production integration](Reference-Editor.en.md) defines current entry points, checks and intentional reference behavior. The V0.18.14 rows below remain the previous renderer's baseline, not claims about the new default. ReferenceEditorTests checks the shipped original editor; native library, history and audio checks remain applicable.

## Verification map

As of V0.18.14, actual WebKit interactions are covered mainly by ReadingTests.testHybridEditorRoundTrip and ClipboardTests. JournalToolsTests covers independent file samples.

| ID | Implementation and verification |
| --- | --- |
| D01 | Find, highlight, replace and single undo inside tables. Readback compares link targets, alignment and pipes. testNativeTableFindAndSourceSyntax distinguishes visible text from source syntax. |
| D02 | Relative images move with manuscripts and history. Sharing is allowed inside the library; external attachments stay inside the source directory. testDocumentPreviewAndSharedPictureMove covers Unicode, spaces, collisions, sharing, restoration, symlink boundaries, conflicts and exports. |
| D03 | Prefer a valid H1 while retaining the filename. Preview skips YAML, cover, title and rules. Manual names take priority. Verified in isolated windows and testDocumentPreviewAndSharedPictureMove. |
| D04 | Blue underlined links show URL, copy, edit and remove in one hover row. Ordinary clicks preserve text selection; Cmd-K edits; Cmd-click asks the system to open HTTP/HTTPS. ClipboardTests checks table formatting, stale targets, undo and narrow layouts. |
| D05 | Reused nested task lists support checkbox clicks. WebKit checks state and saved content. |
| D06 | File picking and pasted screenshots create independent PNG files through asynchronous reads. WebKit checks displayed dimensions and disk decoding. |
| D07 | 5-by-5 insertion grid and cell context menus support row/column operations and header toggling. Verify third-column targeting, insertion below and undo. |
| D08 | Autosave after 500 ms in formatted view and 300 ms in source view; defer during IME composition. One editing session groups history. testCheckpointHistoryAndExternalConflict covers continuous saves and conflicts. |
| D09 | Monitor the current foreground file and prompt to reload external changes. Isolated-window and conflict tests preserve unsaved drafts. |
| D10 | Wikilink completion lists at most ten results and distinguishes duplicate titles by path. WebKit checks insertion and Enter. |
| D11 | Shift-Cmd-Enter focus mode preserves recording controls and reading width. testCommandPaletteAndFocusMode compares widths. |
| D12 | Line-start /todo and /任务 completion excludes code, frontmatter and composition. WebKit verifies task insertion. |
| D13 | Cmd-P filters notes and actions. testCommandPaletteAndFocusMode checks matches and disabled state. |
| D14 | Show title/preview matches before deduplicated full-text results. testHeadlineSearchBeforeFullText uses 200 notes. |
| D15 | TipTap reports selection state. WebKit checks toolbar state within a bold word. |
| D16 | Recent-file context menus save a copy. testCopyOutsideAndBatchMove checks collisions and untouched originals. |
| D17 | Code language selection and copy. WebKit checks the controls. |
| D18 | Offline Mermaid preview and source switching. WebKit checks local diagram pixel width. |
| D19 | KaTeX block math edits on click, applies with Cmd-Enter and cancels with Esc. WebKit checks rendering and application. |
| D20 | Ordinary selections copy Markdown; tables copy plain TSV plus HTML slices; code copies raw text; embedded inputs use their own selection. ClipboardTests checks ordering, cut acknowledgement and undo. Full-document HTML copy and WebKit/PDFKit checks cover eight-column print boundaries. |
| D21 | Copies share library audio and duplicate images independently. Cmd/Shift multiselection and drag move batches; failures list unfinished items. testBundledComponentsAndComposition and testCopyOutsideAndBatchMove cover these operations. |
| D22 | Source view hides the width handle, scrolls horizontally and follows the visible paragraph. testSourceSwitchKeepsScrolledParagraphInView checks returning from native paragraph 60. |

## Boundaries

Structured interactions use TipTap by default. The native fallback retains basic Markdown editing. Image migration covers standalone local references; remote images and external attachments retain existing read boundaries. File changes are detected by modification time and size. Printing creates a paginated PDF, splitting long paragraphs at printable height. Physical printing and real system permission prompts depend on the local environment.

Error-log review covers MD-01, MD-02, UI-01, UI-02, REF-01 and PRINT-01. Combined-document and printing incidents remain recorded. Samples are generated in isolated directories.

## Link and whitespace regressions · V0.18.14

The note must be displayed by the structured editor. Entry points are links in paragraphs or tables, the format-bar link button and Cmd-K. Hover displays a single row with the URL and three SVG buttons. Long addresses are ellipsized, with the complete value retained in the native title tooltip. Copy writes the URL; edit opens an address field, applies with its button or Enter, and cancels with Esc; remove drops only the link mark, retaining text, bold and code. Relative URLs use the same validation as the manuscript; script URLs are rejected. Each mutation can be undone individually. Moving into the toolbar retains it; leaving dismisses after a short delay. Scrolling, window blur, document changes and destruction dismiss immediately. Hover preserves the manuscript selection.

Scratch 9a0cf13 Editor.tsx anchors an interactive Tippy URL editor to a virtual selection; App.css provides a Cmd-click hint. This version adapts those editing semantics and adds the requested single-row hover toolbar. It does not claim that the reference already contains the three-button toolbar. Soundink continues to own the Swift clipboard bridge, original-source mapping and stale-target guards.

Verification entry points are ClipboardTests.testLinkHoverActionsTargetTableLinkAndPreserveMarks, testLinkPreviewDismissesStaleTargetsAndRejectsScriptEdits, testLinkInputClipboardPreservesBodyAndSupportsUndo and testTableWhitespaceKeepsStructuredEditingAndExactSource. For local acceptance, set SOUNDINK_TEST_TABLE_DOCUMENT to a private copy and run testLocalTableDocumentAcceptance. Only isolated copies are edited. The regular UI gate has no dependency on private files.

ClipboardTests.testAdjacentLinksWithSameURLKeepSeparateTitleRanges verifies that adjacent links sharing a URL but having different titles remain separate editing targets. ReadingTests inspects only visible popup controls, excluding hidden hover actions.

V0.18.15 presentation baseline and regression coverage: [Typography](Typography.en.md).

From V0.20.0, [local Git history](History-Storage.en.md) supplies the same automatic history/restore flow from application data. GitHistoryTests adds migration and failure coverage.

Continuous table search, editing, save and reopen are covered by ReferenceEditorTests.testContinuousTableSearchEditAndReopen. See [Large tables](Large-Tables.en.md).
