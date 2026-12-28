# Opening notes · V0.17.6

The rich editor validates the full source on each load. It reuses parsed JSON for exact heading and paragraph text within one web view. The cache evicts the least recently used entries at 1,536 blocks or 256 Ki UTF-16 code units of keys. Blocks longer than 4,096 units bypass it. Each note builds its own source map, document, image resolution and history.

The current document signals readiness after two animation callbacks. Native and empty views request warmup 50 ms after appearing. Recorder starts automatic Whisper loading once while idle. Starting a recording immediately can still load the model on demand. Check ReadingTests.testHybridEditorRoundTrip and FinishTests.testWarmupWaitsForFirstScreenAndRunsOnce. For the paint signal, use a visible window because hidden WebKit views suspend animation callbacks.

In a visible test window with 135 synthetic notes and Whisper enabled, five runs per version gave median times from Recorder creation to the first heading of 512 to 416 ms for the repeated sample and 528 to 423 ms for the distinct sample. Switching to the 901-block note took 180 to 175 ms and 193 to 187 ms respectively. These measurements exclude OS launch and first caption latency. Instrumented parsing counted 3 and 901 block parses on first open, then zero for both on reopening within the same view. Full-source validation and document layout still run.

## Opening notes · V0.17.4

The rich editor retains its WKWebView while switching notes. Each document gets its own TipTap editor and undo stack. Reset the search, scroll anchor and pending suggestions on identity changes, even when text matches. Check the generation of asynchronous image responses. Keep the native view keyed to the file.

The app loads Manuscript.html for the body and Sidebar.html for tools, settings and the sidebar. Both use the offline script hash policy. Build 53 and later require both resources. Run the UI and packaging gates. ReadingTests.testHybridEditorRoundTrip verifies undo, search and source preservation. ReadingTests.testReusedEditorLoadsRelativeImagesFromCurrentNote checks two identical notes with different images.

On an isolated window with 135 synthetic notes, three runs per configuration and model preload disabled, median time from Recorder creation to the first heading changed from 471 to 456 ms. Switching a short note changed from 146 to 9 ms. A 25 KB note with 900 blocks changed from 269 to 179 ms. These timings exclude OS launch and do not establish a cold-start improvement.
