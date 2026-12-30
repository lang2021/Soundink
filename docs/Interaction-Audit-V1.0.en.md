# Manuscript interaction audit V1.0

Date 2026-12-30. Baseline Soundink V0.18.11 build 67, commit 601d034c7af7072e19a9d2f25d05285a133412aa. This audit delivers observations, reproduction tools and a repair backlog. The tested production implementation is the baseline.

## Findings

| ID | Priority | Finding | Evidence |
| --- | --- | --- | --- |
| A01 | P1 | Link-dialog clipboard commands can target the manuscript selection. Cutting the selected URL deletes the selected body text. | link-input.copy, link-input.cut-preserves-body |
| A02 | P1 | Immediate cut followed by paste can insert the old clipboard value. | rapid-cut-paste-0ms |
| A03 | P2 | Whole-table plain-text copy transposes separators between rows and columns. Headered and headerless tables reproduce it. | table-whole.copy-tsv, table-reverse.copy-tsv, table-headed-whole.copy-tsv |
| A04 | P2 | Copying a code substring adds Markdown fences. Pasting the result back into a code block inserts those fences as code. | code-substring.copy-text, code-copy-paste.roundtrip, real-key.code-copy |
| D01 | Decision | Bold and inline-code text copy includes Markdown markers. The current implementation deliberately serializes Markdown outside tables. Decide whether default clipboard text should use visible text consistently. | bold.copy-text, inline-code.copy-text |
| D02 | UX gap | Code-block Tab indentation is disabled by the extension configuration. The keyboard sample recorded no indentation, with focus validity requiring further confirmation. | Blocks.ts configuration, code-block extension default enableTabIndentation=false |

P1 indicates potential editing of the wrong text or insertion of stale data. P2 affects output correctness and consistency. These are audit priorities, independent of release policy.

## A01

1. Select Alpha in a paragraph containing Alpha Beta.
2. Open the link editor, enter https://example.org and select the URL in its input.
3. Invoke copy through the production clipboard bridge. Clipboard text becomes Alpha.
4. Repeat with cut. The paragraph becomes ` Beta`, while the URL input disappears.
5. Paste in that input also failed to preserve the input interaction in the probe. The body remained unchanged in that paste sample.

HybridEditor.Coordinator.clipboard checks the native first responder's membership in the manuscript WebView. Link inputs share that WebView, so the guard accepts them. Editor.ts dispatches copy/cut/paste on the ProseMirror root using the body selection. The guard needs a DOM editing-target check. The same architecture is relevant to formula dialogs, which remain unverified.

Acceptance must assert both the input value and the body before and after copy, cut, paste, undo, Escape and Apply. A field clipboard action should preserve unrelated body text. Include the real app menu shortcut path.

## A02

Start with Alpha Beta and clipboard text STALE. Select Alpha. Request cut and immediately request paste through the native bridge. The result is STALE Beta. Samples with a 20 ms or 150 ms gap passed on this Mac. The immediate case reproduced across probe runs. Those delays describe the samples, and do not establish a safe timing threshold.

Copy/cut is sent to WebKit asynchronously. Paste reads NSPasteboard synchronously before the preceding copy acknowledgement reaches Swift. Fix the ordering of clipboard transactions and retain the document/focus/generation checks. Test delayed WebKit completion explicitly. Undo should restore both operations independently.

## A03

Select all cells in a two-by-two table containing the following values.

```text
北极星<TAB>Beta
Gamma<TAB>Delta
```

Expected plain text uses tabs between columns and newlines between rows. Actual text was the following.

```text
北极星
Beta<TAB>Gamma
Delta
```

Single-row and single-column selection passed. Whole selection and reverse whole selection failed. A headed three-row table also failed.

ProseMirror CellSelection.content returns row fragments for a partial selection and a table node for an entire table. clipboardTextSerializer assumes the top-level fragment always contains rows. This is MD-04's third confirmed incident. Earlier row-only and single-cell tests passed while the full-table shape remained uncovered. Add headered/headerless, partial/full/reversed, empty and merged-cell matrices to the regular UI gate during the repair. The audit runner already exits with failure for the confirmed mismatches.

## A04

Selecting alpha inside a Swift code block adds a line containing three backticks and swift before alpha, followed by a closing line of three backticks. The evidence JSON preserves the exact characters.

The same mismatch was reproduced through real macOS Command-C in the isolated application. Selecting Alpha, copying, selecting Beta in the same block and pasting produced code containing the fence characters. The code block's own Copy button returned raw code correctly, including tabs and line breaks. Plain-text paste and markup-like text pasted into a code block preserved literal characters and indentation. The issue is in the copied plain-text representation.

Define exact clipboard expectations for a substring, a full code block, multiline code, inline code and formatted text. Preserve rich HTML for editing round trips. The raw-code button and keyboard selection should have compatible text semantics.

## Verification and limits

The final clipboard probe has 67 observations. Of these, 51 met the target, 12 defect mismatches belong to the four findings above, two concern default clipboard policy and two are blocked by window conditions. The runner classifies confirmed defect mismatches, policy observations and blocked probes separately. It returns a nonzero status for defects. The XCTest probe itself records observations and checks its setup. Its successful completion means the measurements ran, so inspect the JSON and runner result for product acceptance.

The existing UI, WebKit, journal, revision and sidebar suites passed 80 tests. One diagnostic run was executed with those suites, giving 81 XCTest cases. That diagnostic revision contained 59 observations. Later focused diagnostic runs added URL-input and headed-table coverage. These additional observations were run through the same production baseline.

Additional native-app evidence includes 23 keyboard observations, four right-click observations and three source-copy repetition observations. They use a distinct preview bundle, isolated notes and targeted events without recording user keyboard input. The real right-click menu appeared and copied Alpha correctly. Plain copy, cut, undo, redo, table text copy, Shift-arrow selection and table Tab/Shift-Tab navigation passed in that run. Source-mode copy passed in two repeated active-app samples. One repetition recorded the app inactive and is blocked evidence. A separate source-copy mismatch lacked a concurrent activation measurement and remains unresolved.

The XCTest window could not become the key window for a right-click clipboard check. Its two affected observations are blocked. The independent native preview right-click check passed. A probe implementation initially redeclared a top-level JavaScript const while iterating link dialogs. It was corrected to use a local function scope before collecting the final complete results.

The native source-text substrate passed emoji copy, cut, undo and paste. Composition guarding was checked with synthetic composition events. Actual Chinese IME candidate selection remains untested. Other remaining cases include physical mouse drag across merged cells, rich clipboard interoperability with Excel/Numbers/Word, RTF-only data, image-plus-text clipboard payloads, formula-dialog fields, multiple windows, very large selections and long-session repetition. The current coverage supports the listed findings and individual passes.

## Reproduction and next verification

Run the local clipboard probe from the repository root.

```sh
./research/interaction-audit-V1.0/run.sh
```

It builds the desktop frontend, temporarily installs the XCTest probe, runs with isolated storage, restores the clipboard representations and removes the temporary test source. Results go under .build/interaction-audit. The baseline produces exit status 1 for defect observations. The archived [evidence](../research/interaction-audit-V1.0/evidence/results.json) and [native keyboard observations](../research/interaction-audit-V1.0/evidence/keyboard.json) are synthetic fixtures. [Native right-click evidence](../research/interaction-audit-V1.0/evidence/rightclick.json) and [source repetitions](../research/interaction-audit-V1.0/evidence/source-repeat.json) retain their scope and validity limits.

Repair order is A01, A02, then A03 and A04. Integrate focused assertions into existing ReadingTests during each repair. Add app-menu shortcut coverage alongside bridge-level checks. Resolve D01 and the code Tab interaction before changing those defaults. This audit's probes remain local research tools until their assertions and fixtures are promoted into the normal quality gate.

## Repair record for V0.18.13

A01 through A04 are addressed in build 69. ClipboardTests covers embedded input copy/cut/paste and undo, textarea isolation, immediate cut/paste with a delayed WebKit response, rectangular table serialization and raw-code round trips. The UI gate includes ClipboardTests with the existing reading, sidebar and journal suites. The original evidence above remains the baseline record. The local replay now evaluates the current implementation through the same observations.

The native coordinator serializes editing commands, including Undo, Redo and Select All. Copy returns data to Swift, which completes the pasteboard write before a queued paste reads it. Cut deletion is a separate commit that verifies its document and selection still match. Inputs use their own DOM selections and browser editing commands for undo. Table serialization uses TableMap for both fragment shapes, and a selected code block provides raw text alongside its rich HTML. D01 and D02 retain their recorded scope.

The repair replay has zero defect mismatches across the 67 observations. The two policy observations and two blocked-window observations retain their original classification. A native preview run has 29 matching keyboard observations out of 30, including URL copy/cut/paste and Command-Z preserving the body. The remaining code-Tab indentation observation is D02. The initial default Undo command failed to restore a URL cut through the bridge, which led to routing Undo/Redo through the same editing target and queue.
