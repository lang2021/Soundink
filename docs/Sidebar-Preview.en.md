# Sidebar previews · V0.17.7

[Chinese review draft](Sidebar-Preview.md)

Select a note in the library or recent list. The second line shows a date or filename followed by a short preview. When both are present, the metadata takes at most 70% of the inner width. The preview uses the remaining space. Long text ends with an ellipsis.

## UI-04 · First occurrence on 2026-12-28

At 194 px, a long filename in an indented row pushed the preview past the selection. The original single-line clamp limited height while the filename kept its intrinsic width. Short test labels hid the overflow. ListItem in Sidebar/src/components/ui/index.tsx now truncates both fields and lets the preview shrink.

Run SidebarTests.testBundledComponentsAndComposition with the bundled WebKit page. Select three notes and resize from 194 to 320 and back to 194 px. Check the right padding, single-line height and horizontal scroll width with a long date and preview, an indented filename and ordinary short text.
