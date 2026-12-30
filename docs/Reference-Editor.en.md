# Production Scratch manuscript · V0.19.0

[Chinese review draft](Reference-Editor.md)

The accepted standalone preview becomes the default Soundink manuscript in build 72. It uses the same 38 byte-identical sources pinned to Scratch 9a0cf13: React TipTap Editor, App.css, runtime typography, Sans/Serif/Mono, Unicode-range Chinese FontFace, code NodeViews, link editor, math and beautiful-mermaid. `ScratchPreview/verify.py` checks the provenance manifest. Host adaptations remain outside `upstream/`.

## Ownership and user flow

`ScratchPreview/Production.tsx` hosts the original Editor through its original previewMode data interface. Swift `HybridEditor` sends the currently selected note and appearance; `ReferenceServices` provides offline resources, selected image imports, fonts, menus and clipboard access. The original format bar and width handles replace their old Soundink counterparts. The duplicate reference title bar is hidden because Soundink retains its native save status, window pin, find, source and export controls. Settings still use the existing Soundink preference domain, mapped to the original ThemeProvider. No preview settings or note copies are migrated into the library.

Editing publishes guarded Markdown drafts immediately to JournalEditor. Native checkpoints, revisions, external-conflict detection, source mode and audio-reference projection remain authoritative. The reference frontend has no unrestricted manuscript-write RPC. Switching the note path creates a new editor/history stack. Old-generation drafts and clipboard requests are ignored. Native focus after a template targets the following paragraph. Focus mode hides the original format bar.

## Saving and clipboard boundaries

Merely opening a note does not rewrite its source. Edited documents use the original block serializer with code-aware nbsp cleanup; Markdown whitespace can normalize. Before publishing rich edits, the host compares ordered nonempty text blocks and unique link destinations with a reparse. From V0.19.1, [mixed inline-code/link serialization is repaired](Code-Links.en.md) by the shared host adapter and saves normally; unexpected representation failures still block writes visibly. JournalEditor also blocks saves/checkpoints/navigation/quit while this representation error exists. Undo returns to a safe state; explicit discard uses the existing confirmation flow. Source editing remains the native escape hatch after undo or discard. This protects checked text and URLs, not a proof of exact byte or all-attribute round trips.

The native FIFO editing bridge remains in use for Copy/Cut/Paste/Undo/Redo/Select All. Table selections expose TSV plain text plus HTML; code selections expose raw text; nested input fields keep their own selection/history. A cut is committed only after successful clipboard writing and matching document/selection. This adapter is outside original source.

The original manuscript deliberately replaces former custom blue-link hover/highlight/color controls. Reference link editing, slash commands and table operations use the original behavior. The previous `Manuscript.html` is retained as an explicit test baseline, not the default; native Markdown remains the runtime fallback.

## Verification and rollback

Run `./script/quality_gate.sh --plan` then the scoped gate. Shared frontend changes run provenance/copy tests and both standalone preview and production WebKit tests. `ReferenceEditorTests` covers clipboard ordering, rectangular tables, raw code, save/reopen, blocked unsafe writes, post-template focus, note-switch isolation, fonts and local images. Set `SOUNDINK_TEST_REFERENCE_DOCUMENT` to a local Markdown path for optional copy-only acceptance, checking the original bytes afterward. Private content and paths stay out of version control. Production acceptance includes the user-selected December 22 note.

`script/build_sidebar.sh` builds both frontend packages and places the original editor under Sidebar/dist/reference. Packaging installs it under Resources/ReferenceWeb and bundles attribution. Local CD verifies the resource and includes every reference file in checked-tree asset hashes. Keep one production installer and application. Rollback restores the preceding production package through existing local CD.

Local acceptance on 2026-12-30: 17 gate-selection tests, 4 copy/provenance tests, standalone native preview acceptance, 112 Swift tests (2 optional private-file cases skipped), and 12 isolated local-CD tests passed. The user-selected December 22 article passed the optional production copy/edit/save/readback path separately; the original bytes were unchanged. No speech-model inference or remote CI was run for this frontend integration.

From V0.19.2 the host restores the [former narrow body scrollbar](Body-Scrollbar.en.md), including hover/drag feedback. The original editor sources remain unchanged.
