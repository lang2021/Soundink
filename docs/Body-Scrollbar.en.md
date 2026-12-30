# Body editor scrollbar · V0.19.2

[Chinese review draft](Body-Scrollbar.md)

The production editor restores the narrow body scrollbar from V0.18.15 while retaining the accepted original Scratch editor. `ScratchPreview/production/shell.css` scopes the adaptation to `[data-editor-scroll]`. The upstream source fingerprints remain unchanged.

## Behavior and boundaries

The transparent track is 12 CSS pixels wide. A 4px transparent border leaves an approximately 4px visible rounded thumb, with a minimum height of 32px. Hover and drag use 43% and 56% text ink. Idle uses an explicit 25% text ink in both themes: the old CSS referenced an idle variable that was not defined on the manuscript, so its exact historic idle appearance cannot be established from that declaration. Scrolling and capture remain WebKit's own behavior; there is no custom drag loop or global system preference change.

Only the body vertical scrollbar is adapted. Its transparent 12px lane stays reserved for short notes to prevent horizontal layout shifts. Sidebar, settings, table/code horizontal scrolling, typography and serialization retain their existing ownership. System preferences and WebKit still govern platform visibility behavior. Source mode uses the original nested textarea scrollbar.

## Regression and acceptance

`ReferenceEditorTests.testBodyScrollbarUsesLegacyDimensionsAndNativeDrag` loads the production resource, checks actual pseudo-element dimensions and nontransparent theme ink, sends native mouse drag events, reaches the end, and verifies stable manuscript width when switching from long to short content. The existing UI gate includes this suite. Copy/save/reopen coverage remains in the same suite; upstream hashes and the standalone preview are checked separately by the scoped gate.

Compare a real window in light/dark themes, including idle, hover and drag, width handles and the window edge. Do not substitute sidebar checks or CSS source inspection for production-body acceptance. Trackpad feel and alternate system scrollbar preferences require separate interactive verification when not exercised by automation.

## REF-01 occurrence 4

The V0.19.0 editor migration changed the body container and stylesheet imports. The old `.manuscript` scrollbar selector no longer matched. Existing sidebar/settings assertions still passed because they never exercised the new production body. Restore the requested host styling and add a production-body regression rather than modifying the copied reference editor or importing unrelated sidebar layout rules. This is a newly confirmed migration omission after the earlier typography incidents.

Final-window acceptance found the original width-handle overlay extending over the scrollbar lane. The host now limits and clips that overlay to the content viewport. A production regression checks its right boundary before the native drag. The initial 700px drag test alone did not prove the entire lane was clear; a temporary hit-test probe also missed this overlap. Compare geometry and actual track clicks in the real window.

V0.20.0 integration exposed two fixture assumptions: a valid overlay boundary did not prove that WebKit had adopted the requested window width, and XCTest kept NSApplication inactive, allowing NSWindow to discard synthetic clicks. The regression now waits for the actual CSS viewport width, checks that the native lane hits WebKit, and sends NSEvents through WebKit’s native mouse responders. The same fixture that previously remained at scrollTop 0 reached 694 after the drag. Actual window activation and global pointer capture remain interactive acceptance checks. Production scrollbar code is unchanged.
