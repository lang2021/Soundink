# Manuscript typography · V0.18.15

[Chinese review draft](Typography.md)

**V0.19.0:** The default manuscript now uses the accepted original Scratch React editor and beautiful-mermaid. See [current integration and boundaries](Reference-Editor.en.md). The earlier implementation and checks below remain a legacy regression record. `ReferenceEditorTests` exercises the shipped manuscript, including original presentation, rectangular clipboard, fonts, diagram SVG, printing and storage guards. Diagram syntax support follows the pinned original renderer; the old full Mermaid engine is not the default.

Reference: Scratch 9a0cf13, App.css, context/ThemeContext.tsx and components/editor/Editor.tsx. The reference package locks @tailwindcss/typography 0.5.19. Soundink now uses that dependency and prose/prose-lg/dark:prose-invert together, retaining the adapted offline editor and source-preserving writer.

At the 15px, 1.6 baseline, list indentation is 18.75px per level. Quotes use italic weight 500, a 4px border and 25px top/bottom margins. Page padding is 32px top, 24px sides and 96px bottom. Restore the reference wrapping behavior and plain-pre typography. Code NodeViews retain the app's compact SVG controls while using reference code spacing and the complete monospace stack. Tables carry not-prose as in Scratch, preserving their explicit cell rules. Blue link styling and hover actions remain intentional product behavior.

Keep the full system-sans, serif and monospace fallback stacks. A selected Chinese family precedes the base stack. Existing stored size, line height, weight, tracking, family and width values are preserved; do not overwrite a custom width with another app's saved width. Default size 15, line height 1.6 and bold weight 600 already matched and remain unchanged. Local-font file loading is not copied from Tauri; this app uses its existing macOS font choices.

REF-01 occurrence 3: earlier checks covered preset values and scroll geometry, omitting the typography dependency, editor classes and later CSS overrides. A 1.5em list rule overrode the copied 1.25em. Replacing missing base styles with isolated patches also lost quote emphasis, punctuation and spacing. Remove those replacements and reuse the underlying foundation.

ClipboardTests.testScratchTypographyReferenceMetricsAndTracking runs against actual bundled WebKit content in the existing UI gate. Independent reference measurements cover paragraphs, headings, three list levels, ordered start=8, quote metrics and punctuation, code spacing and table padding. It also checks custom 1.5px tracking and dark/RTL smoke behavior without changing user preferences. Existing editor, clipboard, Mermaid, journal and history regressions remain required. This is not a claim of pixel-identical behavior across every OS font, custom theme, live window size or native fallback.

After the repair, the controlled 700-by-1000 browser fixture matched all 15 measured properties on 17 selected element types (zero remaining differences). The console had no errors. The bundled native WebKit reference-metric test also passed. This controlled comparison does not substitute for every paired app-window layout.
