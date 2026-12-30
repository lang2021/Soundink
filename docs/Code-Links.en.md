# Inline code in links · V0.19.1

[Chinese review draft](Code-Links.md)

Inline code inside a link now saves normally, with text, code marks, link destinations and titles retained after reopening. The shipped original Scratch UI and its 38 pinned files remain unchanged. This patch is in the shared host Markdown adapter, used by both production and the independent preview.

## Confirmed causes and implementation

TipTap 3.20's Markdown manager closes marks in schema order. With a code/link combination this can put the link syntax inside the backticks. Marked 17.0.3 also has a boundary case where a label containing mixed backtick fences swallows subsequent links. The original save guard correctly blocked the resulting content change, but blocking was not a functional repair.

`ScratchPreview/host/markdown.ts` registers a narrow inline-code/link boundary tokenizer through the manager's public extension API. It finds a balanced, code-aware label/destination prefix, delegates that prefix to Marked for actual link grammar, then retains the original label tokenizers. The original block-math start hint also ignores dollar delimiters inside those code-link ranges, while real block math keeps its original grammar. Other link and block syntax keeps its original path.

Serialization operates on temporary JSON, never the live editor document. Contiguous text carrying the same link attributes is rendered as a complete link, with emphasis around correctly fenced inner code. Destinations and titles are escaped. Different targets or titles stay distinct. Code literals are temporarily protected while the original block/table renderer runs, preserving spaces, pipes, backtick runs and literal entity text and replacement-like dollar sequences. Non-code nbsp placeholders are cleaned before the code literals return. Production and preview save from the authoritative current editor document; stale preview callbacks cannot write a newer note into an older path.

Native paste into a homogeneous code run uses literal text replacement with its complete existing marks. This avoids the default paste pipeline stripping code or the enclosing link. Ordinary fields, tables, code blocks and mixed selections retain their existing paths. The representation guard remains a fallback for unexpected loss and is tested with an explicitly faulty serializer.

## Regression entry points and results

- `ReferenceEditorTests.testInlineCodeLinksSaveReopenAndUndoWithoutLoss`: old build reproduced blocked saves; fixed build edits, undoes/redoes, saves, switches notes and reopens. Full structured content comparison checks code, labels, target/title attributes and tables, with only empty trailing paragraphs normalized. It includes emphasis, mixed backtick lengths, code pipes/spaces/entities, adjacent links and equal destinations with distinct titles.
- `testEditingLinkedCodeLabelKeepsCodeAndDestination`: native paste changes a linked code label, preserves both marks, undoes/redoes and saves the actual Markdown.
- `testUnsafeSerializationBlocksStorageUntilUndo` and `testUnsafeExplicitDiscardReloadsSafeDocument`: injected corruption still blocks writes and restores safely through undo or explicit discard.
- The standalone matrix also contains a titled code link and checks its real save and DOM readback. Pinned-source verification still runs. The UI gate already selects ReferenceEditorTests; no remote Actions or full speech-model run is needed.

Four local private documents (README, protocol, long report and the accepted December 22 note) passed copy/edit/save/readback acceptance. Only temporary copies were edited and original bytes were verified unchanged. Logs stay under `.build/code-links-*` and do not enter Git. Markdown whitespace may normalize; this patch does not promise byte-identical edited source or every possible Markdown attribute.
