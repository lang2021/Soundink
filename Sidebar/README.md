# Soundink frontend maintenance

[Chinese review draft](README.zh-CN.md)

The desktop frontend lives in this directory. It is built into bundled WebKit resources for the macOS application. The reference UI comes from Scratch 1.0.1 at commit 9a0cf13d1fa5c466bfeba0305835dfe22042f830. Reused components retain their MIT and icon notices. [Component license](LICENSE) · [Icon notices](src/components/icons/LICENSE)

V0.19.0 uses `../ScratchPreview/Production.tsx` plus pinned upstream React sources for the default manuscript. This package owns sidebar/settings and retains the previous editor as a regression baseline. `script/build_sidebar.sh` builds both packages; use that entry point for desktop acceptance. [Production editor](../docs/Reference-Editor.en.md).

## Components and ownership

| Source | Responsibility |
| --- | --- |
| src/components/ui | Reused input, tooltip, select, button and list components. List rows include current-selection semantics. |
| src/components/icons | Reused sidebar, settings and formatting icons with their attribution. |
| src/editor/Blocks.ts and editor.css | Code-block toolbar layout and language-select styling adapted from Scratch CodeBlockView.tsx and App.css at 9a0cf13. DOM NodeViews use the existing native clipboard bridge with acknowledgement. |
| src/lib/utils.ts and src/theme.css | Shared class composition and adapted Scratch colors, scrolling and spacing. |
| src/FormatBar.tsx and src/Typography.tsx | The single-row Markdown toolbar and its bridge to the current editor selection. |
| src/SettingsPage.tsx and src/settings | Settings navigation, folders, integrations, appearance and personal glossary. Swift handles file operations and persistence. |
| src/main.tsx | Sidebar composition, drag/drop and the sidebar, settings and typography message routes. |
| src/editor and src/manuscript.ts | Structured Markdown editing, source preservation, image references, context menus, math and diagram integration. |
| src/editor/LinkPreview.ts and Interactions.ts | Single-row link hover actions and URL editing, with mark-range targeting, original-label preservation and the existing native clipboard bridge. |
| src/diagram.ts | On-demand Mermaid engine entry. |

The note-header save indicator, window pin, find, source and export controls are native SwiftUI in Sources/SoundCanvas/DocumentTools.swift. Interface-language values and user preferences are persisted by Swift. Web components receive state and emit actions through LocalWebBridge. Sidebar epochs and document identity checks reject obsolete actions.

## Build and verify

Run the build entry from the repository root.

```sh
./script/build_sidebar.sh
```

Sidebar/package.json and its lockfile own frontend dependencies. The build runs TypeScript checking with unused locals and parameters enabled, then bundles Sidebar.html, Manuscript.html, Mermaid.js and third-party license text. Packaging copies these resources into the application. LocalWebBridge loads the bundled resources and passes note content through structured arguments.

Use the scoped project gate for frontend changes.

```sh
./script/quality_gate.sh --plan
./script/quality_gate.sh
```

ReadingTests covers the editor, native note tools and mixed native/web hints. SidebarTests covers the note list, composition, folder interactions and scrolling. Tests/quality_plan_test.py checks frontend build ownership and the retired root web entry points. Keep source notices when adapting the reused components.

Earlier component-reuse plans and window comparisons are recorded in the V0.18.7 repository snapshot. [Historical UI records](https://github.com/lang2021/Soundink/tree/V0.18.7/docs)

The manuscript uses @tailwindcss/typography 0.5.19 with prose, prose-lg and dark:prose-invert. Keep these together; copied editor overrides alone do not reproduce the reference cascade. ClipboardTests.testScratchTypographyReferenceMetricsAndTracking guards measured presentation values.
