# Soundink development protocol

## Review the error log before development and update it before delivery

Use the [project error log](docs/Errors-and-Regressions.en.md) for all modules, interactions and reference comparisons during development, diagnosis and review.

1. Search the index by task, symptom and operation. Read matching incidents and include their regression checks in acceptance. For reference work, verify the reference version, actual behavior, expected result and requested differences.
2. Check prior incidents. Record useful first occurrences. Add or update the entry on the second. On the third, mark the total as three and implement prevention. For each later recurrence, update the count and explain why the last measure failed. Follow the log's counting and escalation rules.
3. Run related checks and update the index, incidents and regression entry points in the same change for recurrences. Review counts, prevention and evidence. Report identifiers, results and unverified cases. Skip empty entries when there are no matches or findings.

## Scope CI and quality checks by impact

Select the smallest sufficient set based on features and dependencies. Reproduce defects first and run relevant regressions. Combine affected suites and avoid duplicate checks. A button or wording change alone needs no full audio replay.

- Preview with `./script/quality_gate.sh --plan` and execute with `./script/quality_gate.sh`. This covers commits since divergence from main, local changes and untracked files.
- Use `--staged` for merge hooks and `--base <commit>` for PR merge results. Put `--plan` first for previews.
- Check interactions for UI changes, history, conflicts and readback for storage, and live replay, pause/resume and hallucination prevention for recording and recognition. Check CLI for shared storage or bridge changes. Prepare dependencies as needed.
- Use `--full` for broad or uncertain impact, suspected cross-module regressions or explicit requests. Add checks for uncovered paths. Never narrow scope to bypass a failure or required check.
- Report checks run and reasons for omissions. Update script/quality_plan.py, Tests/quality_plan_test.py and this protocol together when groups change.

| Change | Minimum verification |
| --- | --- |
| Isolated ScratchPreview or its launch/tests | Pinned-source hashes, copy-boundary tests, frontend build and standalone native WebKit acceptance; no production deployment or audio inference |
| Docs and acceptance images | Git diff check |
| Hooks, CI and gates | Shell and YAML syntax, gate selection |
| Local CD, packaging, Makefile, Soundink.command and deployment hooks | Gate syntax, bundle, isolated upgrade, running protection and rollback without touching the real installation |
| App icon | Reuse UI artifacts and verify signature, declarations and ten icon resources in isolation |
| Hybrid editor, sidebar, toolbar, scrolling, audio controls and playback, typography or settings | Frontend build, WebKit, journal and history |
| Structured clipboard commands and audit replay | Frontend build, ClipboardTests, ReadingTests and journal/history through the UI gate |
| Manuscript editing, search or history | Relevant Swift manuscript tests |
| Local review and glossary | Offline protection checks, Swift review and history tests, WebKit and bundled helper. On the deployment Mac set SOUNDINK_TEST_REFINER to the absolute path of Refiner/refine.py for real inference. |
| Captions | UI and caption logic with small VAD, without the large model |
| Recording, transcription and recognition bridge | Caption logic and replay, plus CLI for shared storage or bridge |
| Audio storage and Markdown references | History, replay and CLI, plus UI for display changes |
| CLI | Synthetic audio and CLI regression |
| Retired root web paths | Gate retirement checks and desktop frontend build |
| Swift package and unclassified changes | All desktop checks |

The local and CI entry point is script/quality_gate.sh. Sidebar owns the desktop npm package. Tests/quality_plan_test.py checks that retired root web entry points are absent, and the frontend build rejects unused TypeScript locals and parameters.

## Local deployment

- Keep one current installer at dist/releases/current/Soundink.zip and one production application. Publish from primary main only. Verify the new package before replacement. Remove legacy releases only when manifests and hashes match. Use a distinct preview identity and clean up after exit. Keep rollback data in a regular file. Verify ZIP count, system app registration, signature and CLI.
- Deploy to ~/Applications/Soundink.app on this Mac. Follow the [deployment guide](docs/Local-CD.en.md). Set version and increment macBuild in Sidebar/package.json and synchronize the package-lock.json root version.
- With local CD enabled, normal merges automatically check and package. Use make status. When running, the app defers installation. Use make deploy manually. Never force quit, overwrite an active app or rewrite the notes directory.
- Reuse checks only when baseline, tree and check record match. Verify the installed version, signature, self-check and rollback point after merging.

ScratchPreview owns a separate experimental npm package and standalone host. The preview group does not imply production UI changes. Keep copied upstream sources byte-identical and implement host adaptation outside upstream/. Never register the preview as the default Markdown handler or point it at production notes.

## Production reference editor

ScratchPreview/upstream is also the production manuscript source from V0.19.0. Shared upstream, dependency manifests, host shims and production-wrapper changes require both preview and production UI/journal checks. `ReferenceEditorTests` exercises the shipped resource and native clipboard/storage bridge; `ReadingTests` and `ClipboardTests` retain the previous renderer's regression baseline. Never treat the legacy fixture as evidence for the new production editor. The source fingerprint gate applies to both. Keep native save/error guards, source mode, recording projection and generation ownership. A blocked serializer must prevent checkpoints, switching and quitting until undo or explicit discard.

GitHistoryTests belongs to the journal group; shared GitHistory storage uses the same audio/CLI scope as Diary. The journal gate includes verified legacy migration, failure rollback, immutable snapshots and local Git history. Shared Diary/AudioReference changes retain audio replay and CLI coverage.

FolderVersions and FolderVersionsTests use the journal group; FolderVersionModel, FolderVersionPanel and FolderVersionUITests use UI. Keep manual library refs separate from automatic note refs. Acceptance must exercise Settings enable/init, the fixed footer, commit, preview and per-note restore; storage tests alone do not prove those entries exist. Canonicalize paths through FolderVersions.canonical before library identity or containment comparisons.

Continuous table search, editing, save and reopen are covered by ReferenceEditorTests.testContinuousTableSearchEditAndReopen. See [Large tables](docs/Large-Tables.en.md).

The local UI gate checks tall-table landing snapshots via ReferenceEditorTests.testTallTableScrollReversalKeepsContentVisible. Verify drag smoothness separately in the installed window per PERF-02.
