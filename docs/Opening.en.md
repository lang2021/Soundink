# Opening notes · V0.17.4

The rich editor retains its WKWebView while switching notes. Each document gets its own TipTap editor and undo stack. Reset the search, scroll anchor and pending suggestions on identity changes, even when text matches. Check the generation of asynchronous image responses. Keep the native view keyed to the file.

The app loads Manuscript.html for the body and Sidebar.html for tools, settings and the sidebar. Both use the offline script hash policy. Build 53 and later require both resources. Run the UI and packaging gates. ReadingTests.testHybridEditorRoundTrip verifies undo, search and source preservation. ReadingTests.testReusedEditorLoadsRelativeImagesFromCurrentNote checks two identical notes with different images.

On an isolated window with 135 synthetic notes, three runs per configuration and model preload disabled, median time from Recorder creation to the first heading changed from 471 to 456 ms. Switching a short note changed from 146 to 9 ms. A 25 KB note with 900 blocks changed from 269 to 179 ms. These timings exclude OS launch and do not establish a cold-start improvement.
