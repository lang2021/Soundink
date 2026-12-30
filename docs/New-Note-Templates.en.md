# New-note titles and insertion point

V0.18.11, build 67. Create a note through the sidebar plus menu or Command-N. The selected notes directory must be writable.

The expanded naming template supplies the initial heading. Repeated titles have unique disk filenames such as Plan.md, Plan-1.md and Plan-2.md, while each initial heading and sidebar title is Plan. Sidebar previews already read the first heading. An explicit rename continues to use the existing manual-title behavior. Explicit counter placeholders still expand normally. Existing files are preserved and their contents are not migrated by this change.

Creation places a collapsed caret in the blank body below the heading. The native editor uses the second source line. The structured editor uses the following paragraph, creating that paragraph when the Markdown parser has omitted trailing blank lines. A focus request made before the web resource is ready is retained. Typing the first body sentence preserves the heading. Regular formatting commands keep their existing focus behavior.

## Local reference comparison

The inspected Scratch source is revision 9a0cf13d1fa5c466bfeba0305835dfe22042f830. Its Rust create_note generates unique filename suffixes and derives the initial heading from final_id through extract_title_from_id, which replaces dashes with spaces. Editor.tsx consumes the pending new-note ID and calls focusAndSelectTitle, selecting the first heading. Therefore that source does not establish the reported suffix-free and second-line behavior. Soundink implements the user's explicitly requested behavior while retaining independent disk identity and heading-derived sidebar previews.

## Regression and cause

Soundink previously wrote the collision-resolved filename stem into the heading and requested title selection after creation. The filename stem and heading are now separate local values. DiaryView requests body focus for new notes, HybridEditor retains that focus target across loading, and ManuscriptTextView.requestBodyFocus uses UTF-16 line coordinates.

JournalToolsTests.testSidebarNewNoteCreatesUniqueSiblingOutsideRecording creates three matching titles in one directory, verifies filenames, heading contents, sidebar preview and original-file preservation. ReadingTests.testNewTemplateNoteFocusesBodyBeforeFirstTyping checks pre-load focus and first typing in real WebKit. ReadingTests.testNativeNewNoteBodyCaretUsesSecondLine checks the native caret with an emoji heading. These tests run through the existing UI quality gate.
