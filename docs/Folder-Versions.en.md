# Local folder versions · V0.21.0

[Chinese review draft](Folder-Versions.md)

Settings → Folders → Version control uses the Scratch Off/On segmented controls. Each notes library keeps its own state across switching and restart. New libraries start Off. Turn On, initialize local versions, return to Notes and use the Git status entry in the fixed sidebar footer. Initialization does not create a manual commit or replace existing automatic history.

The footer reuses Scratch 9a0cf13's GitBranchIcon and GitCommitIcon, dimensions, hints and grouped separator layout. Its Git status entry opens the native right-hand panel; the commit icon opens the same flow when changes exist. The sidebar remains usable. Wide windows dock the panel; narrow windows use a drawer below the document controls so the toolbar stays reachable. The panel adds Changes and Commits tabs, a line comparison, an optional commit message and individual-note preview/restore. This panel is a Soundink addition: Scratch's existing branch icon only reports status and its quick-commit action does not provide a commit-history browser.

## Two independent histories

| Action | Automatic note history | Manual folder versions |
| --- | --- | --- |
| Edit and autosave | Existing session checkpoints continue | Changes remain pending against the last manual commit |
| Commit changes | No automatic ref is changed by the commit | Capture all listed saved note manuscripts, with the message or a timestamped default |
| Turn Off | Autosave and per-note History continue | Hide Git controls and stop folder-status work; retain commits |
| Restore a note | Preserve the pre-restore text and append a new revision | Existing commits remain immutable; restoration is pending when it differs from the latest manual commit |

Manual versions contain Markdown text and reference strings only. A recording is one logical note using its current manuscript. Original/corrected source manuscripts are not separate notes in the panel. Images, audio, models, hidden app metadata, ignored folders, symlinks and library-external files are not collected. Restoring a link does not recover a deleted image or recording. Attachments continue to use their current storage and missing-file behavior.

Choose a commit, then a note, inspect its text and click Restore this note. A themed confirmation identifies the note. Managed moves restore to the note's current location and rebase references. Deleted notes can be recreated as Markdown; an occupied destination requires another filename or cancellation. No other note or shared attachment is overwritten. Empty historical manuscripts are valid restore targets; ordinary accidental empty-save protection remains.

## Ownership, publication and performance

`FolderVersions` uses the existing application-owned `History/history.git`, with `refs/heads/libraries/<uuid>/manual` independent from the per-note automatic refs. A separate versioned `libraries.json` stores each canonical library path, identity and enable/initialize state; older automatic-history writers do not erase this registry. The Git commit owns a versioned manifest with logical note identity, display path, source origin, move position, checksum and changed-note count. File content is addressed by UUID in the Git tree, so spaces, Unicode, quotes and newlines in display paths never become Git commands. Other tools' note-folder `.git`, configuration and index remain untouched; no remotes, credentials or network operations are added.

The scanner reads every eligible subtree strictly. An unreadable note or directory stops the operation rather than becoming a false deletion. macOS `/var` and `/private/var` aliases are normalized through one canonical-path boundary before containment and identity checks. Recording manuscript paths must be regular, non-symlink files inside the library. In-progress recordings must finish before a complete library checkpoint can be captured.

The main editor flushes through its existing save guards before a commit or restore preview. Background work captures the library root and identity; generation checks reject stale UI results after switching. Captured text is immutable: edits made afterward remain pending. Publishing verifies all blobs, then atomically advances the manual ref with an expected old head. A pending ref protects prepared objects on failure; retry can replace that private pending ref without rewriting published history. No store lock is held while calling `Entry.revise`, preserving note-lock → history-lock order.

Only the active enabled library is scanned after debounced document/library events or explicit refresh. Off does not run Git status scans. Closing the panel releases preview bodies and commit lists; footer refreshes omit historical bodies. Older commits can be loaded in additional pages. History manifests are batch-read with `git cat-file --batch` and commit summaries are cached by head. Large unrelated text comparisons use bounded linear fallback. Manual commits reuse idle Git packing. No speech model, global allocator switch or system setting is changed by this feature.

Back up the entire application History directory together with notes and audio. Program rollback leaves these data intact; older versions do not expose the new folder UI. The existing V0.20.0 automatic-history migration is not rerun or reversed.

## Feature and verification map

| Entry or behavior | Implementation | Regression |
| --- | --- | --- |
| Per-library settings and stale-root protection | SettingsPage, FolderSettings, FolderVersionModel | FolderVersionUITests.testSettingsExposePerLibraryToggleAndRejectStaleRoot |
| Fixed footer and command guards | Sidebar main.tsx, SidebarState | FolderVersionUITests.testSidebarGitFooterVisibilityBoundsAndCommandGuards |
| Independent manual refs and binary exclusion | FolderVersions | FolderVersionsTests.testAutosaveDoesNotCommitAndCapturedEditsStayPending; testOnlyLogicalTextAndReferencesEnterGitWithSpecialNames |
| Native commit/preview/restore | FolderVersionPanel and model | FolderVersionUITests.testNativePanelAndModelCompleteCommitPreviewRestoreWithoutWebRenderer |
| Conflicts, empty text, deletion and moves | FolderVersions plus Entry.revise | FolderVersionsTests restore, deletion, move and empty-manuscript cases |
| Interrupted publication and aliases | Shared Git process and canonical path boundary | FolderVersionsTests.testPublicationFailureKeepsLastCommitAndPendingChanges; testPathAliasesShareLibraryAndNoteIdentity |

`script/quality_gate.sh` includes FolderVersionsTests in journal and FolderVersionUITests in UI. `Tests/quality_plan_test.py` maps these modules explicitly. Changes to shared Diary/GitHistory writes retain the existing audio/CLI checks. Delivery uses local gates and copy-only mutable acceptance; no remote Actions are needed.
