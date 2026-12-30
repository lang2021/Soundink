# Table clipboard commands

V0.18.9, build 65. Regression entry point is ReadingTests.testTableClipboardKeepsCellStructure, selected by the UI quality gate.

## Symptom and cause

Copy and paste worked for ordinary text after focus returned to the manuscript. Copying a rectangular table selection through the macOS responder action produced no clipboard data. A DOM-only copy test missed this distinction.

The custom copy handler also prevented the editor's normal HTML serialization and wrote only Markdown. A cell selection contains table rows without an enclosing table, which the Markdown writer serialized as empty text. Pasting that result could clear the destination cells.

## Behavior and implementation

The Edit menu routes Command-C, Command-X and Command-V to the focused structured manuscript through HybridEditor.Coordinator.clipboard. Native text fields and source views continue through the AppKit responder chain. Right-click clipboard actions share the manuscript route. Focus and document-generation checks limit operations to the current manuscript.

The bundled page dispatches the editor's copy, cut and paste events, retaining HTML and slice metadata for rectangular selections. clipboardTextSerializer supplies Markdown alongside HTML and wraps selected table rows in a table for serialization. Cut and paste create separate undo groups. Clipboard payloads use the existing local bridge. Image-only paste uses WebKit's existing path.

## Verification

The regression first failed on the old copy handler, with empty clipboard content and cleared destination cells. Moving serialization fixed DOM copy and paste, while an additional macOS responder test still failed to copy a cell selection. The final regression covers DOM events and the production native-to-editor clipboard route, preserving the original system clipboard afterward. The existing round-trip regression checks formatted ordinary-text copy.

Use an isolated table with Alpha/Beta and Gamma/Delta rows. Select the first row's two cells, copy and paste into the second row. Both rows should contain Alpha/Beta, with the same column count. Also check a single-cell text selection, native search-field copy and paste, source mode and undo.
