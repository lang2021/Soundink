# Scratch manuscript preview · V0.19.0 experiment

[Chinese review draft](README.zh-CN.md)

This standalone macOS application trials the original Scratch manuscript editor inside a Swift WKWebView host. The accepted editor is now also adopted by [production V0.19.0](../docs/Reference-Editor.en.md). This standalone host does not register a Markdown document handler, load speech models or write to original notes. The production wrapper is Production.tsx; Preview.tsx remains copy-only.

## Reused implementation

upstream/ contains the exact transitive source files for Scratch 9a0cf13's Editor, AppearanceSettingsSection, ThemeProvider, React NodeViews, extensions and UI dependencies. upstream-manifest.json records their SHA-256 values; verify.py blocks edits to these files. The source license and Vite dependency licenses are bundled. Host substitutions live outside upstream/. They adapt Tauri system APIs and include the [V0.19.1 code-link persistence repair](../docs/Code-Links.en.md). The original parser, serializer, Sans/Serif/Mono maps, Unicode-range Chinese FontFace mechanism, Typography, math and beautiful-mermaid renderer remain in use. The narrow code-link boundary/serialization adapter is shared with production; no custom visual link/highlight/color extensions are injected.

## Run

From the worktree root:

```sh
./script/scratch_preview.sh --open
./script/scratch_preview.sh --open --note /absolute/path/to/example.md
./script/scratch_preview.sh --test
./script/quality_gate.sh --plan
./script/quality_gate.sh
```

The first command builds .build/scratch-preview/Soundink Scratch Preview.app and opens it against .build/scratch-preview/copies. Close any running preview normally before rebuilding; the script refuses to overwrite an active preview. Original file paths and hashes are recorded only under .build, never in source control. Pass multiple --note arguments to import selected local files. The window's Add note copy button imports another Markdown file through the system picker, including supported local image/audio references. Relative references stay relative when contained; escaping or absolute attachment references are redirected inside the per-note copy namespace and recorded. Remote images are blocked by the preview's offline CSP.

The left list selects copies. Font and appearance opens the original Scratch settings section, including Sans, Serif, Mono and Chinese-font selection. The central document and its toolbar are the original Editor. Changes save only to imported copies. Switching and quitting flush pending text. Trial settings are stored in its own settings.json, not the production preferences domain.

## Isolation and rollback

The bundle ID is local.soundink.scratch-preview. The host requires a marked trial directory, restricts Markdown writes to registered copies, and resolves symlinks before checking boundaries. Native asset reads stay inside the trial root. Image picking grants access only to the selected image before copying it. Markdown export goes to trial-root/export.md. General Scratch library management, application pinning and system printing are outside this manuscript-only host; no production file operations are mapped. Unsupported host commands fail explicitly.

Quit the preview to return to the unchanged production app. Keep or remove trial copies only after deciding whether they are useful. Do not run production deployment or merge this experiment into main as acceptance of the migration. Production adoption requires a separate user decision.

## Checks

The scoped preview group runs source verification, Python copy/isolation tests, TypeScript and Vite build, Swift host compilation/signing, and actual WKWebView acceptance. Native checks exercise the original editor, table/lists/quote/code/link matrix, native Copy/Paste responder actions, undo/redo, switching/save/reopen, all three font presets, loaded Unicode-range Chinese font, original diagram rendering, independent settings and rejected traversal/unregistered/symlink access. Tests preserve the clipboard. Private note copies can be supplied to --test through --note and are never required by the regular gate.

Scratch deliberately regenerates Markdown when saving. Byte-identical source is not promised. Private-copy readback compares meaningful text blocks, code text and URL targets; empty paragraphs and reference-style whitespace normalization are recorded separately from content loss. This preview does not establish that every original Scratch rendering or serializer edge case is correct. Failures stay visible in acceptance.json and must not be silently marked passed.

## Current trial findings

The four private document copies were exercised locally. Two exposed original-reference serialization differences: link labels containing inline code can lose their URL targets on save/readback. The host refuses that write and displays an alert without changing the original editor sources. An unchanged document is not rewritten merely by navigation. Undo the trial edit to continue switching, or explicitly discard the unsaved trial edit on quit. Therefore this trial is ready for visual comparison, not approved for production adoption. The regular gate tests safety behavior; private acceptance reports passed_with_findings rather than claiming those serialization cases are repaired.

## Code-link repair · V0.19.1

The original code-link findings above are historical. The shared host adapter now repairs these combinations, including backticks, table whitespace and link titles. Real private-copy edit/save/readback passes rather than relying on refusal. Other unexpected losses still trigger the guard. See [implementation and regressions](../docs/Code-Links.en.md).
