# Errors and regressions

[Chinese review draft and chronological evidence](常见错误与回归.md)

Consult this index before development, diagnosis and reference comparison. Counts represent independently verified incidents and remain after repair. Linked feature records provide detailed source, acceptance and regression evidence.

| ID | Symptom | Count | Check before delivery |
| --- | --- | --- | --- |
| [PROOF-01](Local-Proofreading.en.md) | Learned replacement loses word context | 1 | LocalProofTests.testImportAndLearn; keep context around terms. |
| MD-01 | Literal Markdown, missing tables/images or empty quotes | 10 | One combined article, actual content and saved source. |
| UI-01 | Divider flickers or cursor moves without resizing | 2 | Hover, first press, continuous drag and release; measure width. |
| UI-02 | Identical pin icons imply different targets | 1 | Window level and note order must change independently. |
| [UI-03](Button-Hints.en.md) | Delayed/missing icon hints | 1 | Native/web hit areas, handoff timing, exit and focus cancellation. |
| [UI-04](Sidebar-Preview.en.md) | Selected preview escapes the gray row | 1 | Long filename/preview, selected-row right boundary. |
| [MD-03](Mermaid.en.md) | Mermaid shows source or misses graph types | 1 | Default render, source switch, multiple graphs and recovery. |
| [PERF-01](Model-Lifecycle.en.md) | Reading keeps the speech model resident | 1 | Lifetime, pause, idle release and first caption. |
| [PERF-02](Large-Tables.en.md) | Blank tall table and missing thumb during drag | 1 | 4,100-row snapshots and integrity checks, then reversal and release in the installed app |
| [MD-04](Table-Clipboard.en.md) | Table clipboard fails or leaks Markdown | 3 | Web events and native editing entry points. |
| [EDIT-01](Interaction-Audit-V1.0.en.md#a01) | Link-input clipboard affects the body | 1 | Assert input and body; include nested DOM focus. |
| [EDIT-02](Interaction-Audit-V1.0.en.md#a02) | Immediate cut/paste reads stale clipboard | 1 | Delayed web acknowledgement and FIFO transactions. |
| [EDIT-03](Interaction-Audit-V1.0.en.md#a04) | Code clipboard leaks fences/markup | 1 | Exact raw code and same-block round trip. |
| MD-02 | External opening stalls or prompts for attachments | 1 | Isolated unreadable attachments; show the body first. |
| [UI-05](New-Note-Templates.en.md) | Duplicate template titles/caret starts on H1 | 1 | Three creations: filename, heading, preview and first body input. |
| [REF-01](Body-Scrollbar.en.md) | Copied reference differs at runtime | 4 | Final runtime typography, real-window geometry and hit areas. |
| AUDIO-01 | Shared path changes break audio references or library containment | 3 | Recording history, source deletion/restoration and finish writeback. |
| PRINT-01 | Printed pages repeat the first paragraphs | 1 | Isolated PDF page count, last paragraph and rightmost column. |
| [HIST-01](History-Storage.en.md) | Historical reads follow mutable current text | 1 | Immutable snapshots, interrupted migration/retry and publication rollback. |

## Counting and escalation

Group incidents by a specific check that could have detected them, not merely by sharing a page or component. Technical causes may differ; record each. For interactions, describe the operation and state change. For reference comparisons, record the pinned version, observed behavior, requested difference and platform outcome.

One incident is an independently evidenced occurrence, including development self-checks. Multiple reports, images or retries in the same occurrence count once. Reappearance after repair, or the same omitted check in a later change, adds one. Changed requirements, intentional differences and retrospective coverage do not add incidents. Mark insufficient evidence as unconfirmed.

Keep useful first occurrences and immediately document high-risk ones. On the second occurrence, retain both examples, the common omission, the recommended repair and executable regression entry point. On the third, explicitly state the total is three and explain why prior prevention failed. Automate the check when practical and add it to the relevant CI scope. Otherwise document the reason, manual steps, passing criteria and actual outcome. Mark unverified prevention as pending. On each later recurrence, increment the count, preserve the old record and update ineffective measures.

Every entry should contain symptoms and context, confirmed causes or open questions, failed approaches, the recommended mechanism, source/test entry points, actual evidence and unverified cases. Use sanitized examples and repository-relative source paths. Do not commit private notes, attachments or personal absolute paths. Update index, affected incident and regression mechanisms together; review their counts and evidence before delivery.

## Current history-storage lessons

**HIST-01, occurrence1, V0.20.0 development checks, 2026-12-31.** A real current-file URL cannot also guarantee immutable historical reads. Bind reads to Git snapshots while retaining real-file URLs for native resources and external watching. Check both document token and expected text during save. Preserve exact legacy bytes separately from normalized attachment paths. Publish verified imports incrementally, read them back before cleanup, and test interruption/retry and catalog-publication rollback. GitHistoryTests is included in the journal gate.

**AUDIO-01, occurrence2, V0.20.0, 2026-12-31.** The earlier occurrence normalized recording links inconsistently; its regression covers source deletion and restoring audio. During Git migration, macOS `/var` versus `/private/var` aliases produced unnecessarily long relative paths. Canonicalize source/destination paths before relocation and check both the actual target and historical text. GitHistoryTests.testRecordingMigrationPreservesSourcesAndLatestWorkingCopy complements the existing image/move/recording tests. The chronological evidence remains in the Chinese review draft.

**AUDIO-01, occurrence3, V0.21.0 development checks, 2026-12-31.** Foundation enumerated /private/var children below a /var library, so a new containment check rejected the same physical manuscript. Prior relocation tests covered audio paths but not new library scans. FolderVersions.canonical now owns identity/containment normalization; testPathAliasesShareLibraryAndNoteIdentity plus recording and moved-reference tests cover both spellings without weakening symlink boundaries.

**Git-controls delivery lesson, V0.21.0.** The V0.20.0 storage change retained the old History window but did not supply the newly requested per-folder enable/footer/commit workflow. Do not count a scope extension as another HIST-01 defect. Tie UI requirements to the actual Settings/footer/native-panel regressions and the complete copy-based acceptance flow in Folder-Versions.en.md.

**Pending-ref retry lesson, V0.21.0.** A failed publication leaves a private pending ref reachable. A retry with a different message can fork that prepared commit, so fast-import must allow replacing only its application-owned pending ref; the published manual ref still uses an expected-head transaction. testPublicationFailureKeepsLastCommitAndPendingChanges verifies failure, unchanged last published commit and a successful nonduplicating retry.

**PERF-02, occurrence1, V0.21.1.** A multi-thousand-row GFM inventory mounted every cell in one editor. Deep AX measurement amplified the stall; removing AX alone did not bound the DOM or its memory. The initial segmentation was reverted in V0.21.2. Regression and measurement boundaries: [Large tables](Large-Tables.en.md).

**PERF-02 follow-up, V0.21.2.** The user rejected pagination. Preserve continuous navigation and measure the cost of full rendering separately from AX traversal. Check the last row and byte integrity on a copy.

**PERF-02 follow-up, V0.21.3.** Scratch 1.0.1 also mounts all cells. Inspect host work separately. A scroll anchor needs only a prefix. Animation frames may pause in background WebKit fixtures, so coalesce events with a short timer and cancel on document changes. Verify with testContinuousTableSearchEditAndReopen and testTitleLookupKeepsLateRecordingDetectionInFullPreview.

**PERF-02 follow-up, V0.21.4.** Synchronous event dispatch timing missed deferred layout work. Use an active window for frame sampling and check the installed build separately. Eliminate recurring host work during scrolling and request the anchor on source switch. See [Large tables](Large-Tables.en.md).

**PERF-02 follow-up, V0.21.5.** Test thumb dragging independently of scripted scrolling. Avoid accessibility reads while sampling. Check actual native thumb movement and note integrity. See [Large tables](Large-Tables.en.md).

**PERF-02 follow-up, V0.21.6.** Moving scroll offsets hid prolonged blank frames. Native thumb styling alone failed. Remove nested scrolling and excess positioning for tall tables. Measure visible content in a recording before claiming success. See [Large tables](Large-Tables.en.md).

### PERF-02 review and prevention · V0.21.7

One continuous incident through V0.21.6, including the unsuccessful attempts. No edit was needed. The old recording showed near-white content at 38.32–44.08 s and 46.13–51.82 s. Scroll offsets, event timings and animation callbacks missed blank frames after the offset changed. Reducing host callbacks and changing thumb styling alone did not resolve the issue.

Drag samples showed WebKit compositing updates, hit testing and layer transactions. The previous layout nested a horizontal table scroller inside the manuscript and positioned many cells relatively. There is no evidence of Markdown reparsing on every frame. Individual CSS contributions were not isolated. V0.21.6 puts tables with at least 300 tbody rows on the manuscript scroll surface, wraps long paths, keeps relative positioning for selection and uses the same narrow thumb. This increases height but preserves every row without paging. The user confirmed improved speed in the installed build. No post-fix frame recording was available.

The local UI gate runs ReferenceEditorTests.testTallTableScrollReversalKeepsContentVisible. Generate 4,100 five-column rows with long paths. Check continuous rows, paths, overflow, thumb dimensions, clean state and disk bytes. Inspect manuscript snapshots after jumps to the middle, near the bottom, backwards and to the last row. Setting table opacity to zero in an isolated copy must fail. Keep the ordinary-note drag and tall-table search, edit, save and reopen tests.

Snapshots cover landing positions only. After scrolling changes, compare the foreground installed app with Scratch using the same unedited copy and window size. Drag quickly down, reverse and release. Inspect pointer, thumb and text frame by frame for blanks and jumps after release. Verify the final row and original bytes separately.
