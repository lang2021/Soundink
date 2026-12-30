# Local Git history · V0.20.0

[Chinese review draft](History-Storage.md)

Soundink keeps automatic saving, grouped editing sessions, the existing History window and Restore action. History now lives in `~/Library/Application Support/SoundCanvas/History`, outside the note library. A single application-owned bare Git repository uses separate UUID namespaces for each note. The catalog maps paths and moves to those identities; `catalog.previous.json` retains the preceding metadata index. Git contains revision text, labels, origins and original legacy bytes. The app uses the local `/usr/bin/git`; there are no remotes or network operations, and the user's Git identity/configuration and existing note-folder repository are not used.

## Editing and recovery

`Entry.revise` remains the guarded write boundary. The note lock, current document token and expected text are checked before committing. The storage transaction checks token/text again under a process-shared history lock. It publishes a reachable initial baseline before replacing the first working file, writes the new Git snapshot, atomically updates the working document and publishes the catalog. A catalog failure restores the previous working file and keeps the editor draft. A pending Git ref keeps prepared objects reachable after interruption; the previous published ref remains available until publication succeeds.

The current Markdown remains a normal file. A recording bundle keeps immutable `original.md`/`corrected.md` plus one `current.md` for the latest edited text. Historical versions are Git objects, not a directory of full Markdown copies. Current revisions retain a real file URL for native attachments, editor generations and external-change watching, while their snapshot token binds historical reads to immutable content. Continuous autosaves replace the current session's latest checkpoint; a new editing session creates another visible version. Restore adds a new version instead of rewriting old history.

Managed note/folder moves update the stable identity and a move log. Historical attachment references are rebased when read, while original stored bytes stay unchanged. Trash keeps Git history detached; a different file recreated at the same path starts fresh. Restoring the same filesystem object to the same path reconnects it. Arbitrary external moves across filesystems are not automatically inferred.

After 20 seconds without a history update, background Git maintenance packs objects using Git's two-week grace period for recent unreachable checkpoints. Batch migration compacts the application-owned repository. Short histories can cost more metadata space than a few small copies; savings are measured, not promised for every library.

## Migrating existing history

Opening a note migrates its known legacy history on demand. `soundcanvas history-migrate` performs the explicit batch pass over the chosen library, nested recordings, attached takes, orphaned loose-note histories and known external files in saved recent lists. It skips other Git repositories, ignored development directories and symbolic links. Tests redirect storage with `SOUNDCANVAS_DIR` or `SOUNDINK_HISTORY_DIR`.

For each legacy file the migration preserves both its exact bytes as `legacy.md` in Git and an attachment-normalized `note.md` for the existing viewer. It retains order and timestamp-bearing labels. Successful imports are published incrementally so an interrupted run can resume. Before retiring old copies it reads their raw blobs back from Git and checks the source bytes again. Invalid UTF-8, unsafe paths, failed Git operations or changed source files stop the migration and retain remaining copies. Unknown non-Markdown files are left alone. Loose working Markdown and recording originals/corrected manuscripts are not rewritten by migration.

Back up the entire application History directory along with notes and audio. Copying only the note folder no longer includes version history. Program rollback does not reverse this data migration: older versions cannot read Git history; reinstalling V0.20.0 or later reconnects it. Keep this directory and its catalog when moving to another Mac; absolute-path mappings need explicit relocation if the library path changes.

## Feature map and verification

The toolbar History button still opens `RevisionSheet`; selecting a version reads its Git snapshot and Restore calls `Entry.revise`. `GitHistoryTests` covers exact legacy bytes, labels, normalized attachments, idempotence, interrupted import/retry, grouped autosave, immutable reads, catalog-publication failure, orphaned histories, Trash identity and packed storage. Existing journal, folder-move, image/audio, native editor and CLI checks remain applicable. The journal quality-gate group includes these tests. Shared `Diary`/`AudioReference` edits also retain audio replay and CLI checks.

A synthetic test of 16 similar long versions reduced 1,902,438 logical bytes of legacy snapshots to 53,359 bytes including repository files and twice the record metadata in the measured development run. It is a reproducible synthetic scenario, not a measurement of the user's library or a guarantee of allocated-disk savings.
