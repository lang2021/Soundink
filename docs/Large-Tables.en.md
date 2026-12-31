# Large-table sections · V0.21.1

[Chinese review](Large-Tables.md)

Ordinary notes retain the pinned Scratch editor, fonts and styles. A top-level GFM table with more than 200 data rows or roughly 128K UTF-16 units activates source-backed sections. Each table section contains up to 100 rows or approximately 32K units, plus the repeated header. An indivisible row may exceed the size budget. The document controls show section navigation and an explicit scope hint. Introductory and trailing text remain reachable as sections.

## Data and editing contract

The complete original Markdown remains the source of truth. Navigation never publishes a shortened document. No-op loads/navigation preserve original bytes. Rich edits are validated by the existing text/link round-trip guard, then merged into the current source slice; unseen rows and references are retained. Header edits update the shared table header. A changed table section must still be one valid table; transformations spanning its boundary fail visibly and retain the draft. The top native Markdown source control provides whole-document editing. Selection, editing, search and undo in the rich editor apply to the current section, as stated in the navigation hint. Switching sections starts a fresh local undo stack; it never deletes saved history.

Tables in fences, indented containers, HTML blocks or documents with cross-block reference definitions keep the existing full-document path. Ragged row/header column counts are also excluded, avoiding edits that normalize away unseen cells. This is bounded rendering for supported tables, not a new Markdown parser. Source, ordinary-copy and Markdown-export controls still use the full native manuscript. HTML copying produces the full document without mounting it. Printing visits every section, collects every PDF page and restores the selected section; failure returns an error instead of silently printing one segment.

## Verification and performance

`ScratchPreview/production/pages.test.mjs` checks source integrity, no-op paging, first/middle edit and undo, protected fences/HTML and multiple tables. The UI gate runs it. `ReferenceEditorTests.testSegmentedTablesKeepUnseenRowsAcrossEditSaveAndSwitch` checks bounded DOM rows, full save/reopen, ordinary-note controls and full print output. Optional `testLargeTablePrivatePagesPreserveOriginalAndFullSavedManuscript` traverses an actual inventory copy and verifies editing keeps the unseen source and original unchanged. Set `SOUNDINK_TABLE_BENCH` to the local original's path; it is read only and copied into the test fixture. Never commit private documents.

The controlled native host benchmark uses `testLargeTablePrivatePerformanceProbe`, without accessibility traversal. Compare the same input and host against the baseline and changed production resource. Its elapsed time includes native fixture setup, readiness polling and a fixed 600ms focus settling interval, so it is not pure parser time. WebContent RSS is sampled externally every100ms; this is an observed process peak, not total application physical footprint. Record exact version/input/hash beside results. Copy-only benchmark artifacts remain under `.build/large-table`.

An earlier diagnostic overstated normal opening latency by including deep AX visible-character-range work. A diagnostic print wait using animation frames also hung when frames were not delivered; use WebKit readiness plus a synchronous layout query before PDF capture, and test the real print path. Keep these measurements distinct from runtime parser/layout costs.

On 2026-12-31, the current inventory (1,889,380 bytes, SHA recorded only in local evidence) passed 59-section traversal and copy-only edit/save acceptance. Same-host readiness fell from2.861s to1.085s (including600ms fixture settling); observed body-process peak RSS fell from632.5MiB to146.2MiB. These are single-run observations, not guarantees. Original hash unchanged; real preview first/next section and normal-note layout verified. Evidence: `.build/large-table/{before.log,after.log,before-memory.json,after-memory.json,acceptance-final.log,acceptance-summary.json}`.
