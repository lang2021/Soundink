# Opening notes · V0.18.8

[Chinese review draft](Opening.md)

## Current loading path

Ordinary notes load Manuscript.html. The first Mermaid block requests the bundled Mermaid.js through LocalWebBridge. Concurrent diagrams share the loading promise, and a page reuses its loaded engine. Failed loads expose an error and can be retried. Switching documents invalidates pending diagram output.

Within one manuscript web view, the rich editor caches parsed JSON for exact heading and paragraph source. The cache evicts the least recently used entries at 1,536 blocks or 256 Ki UTF-16 code units of keys. Blocks longer than 4,096 units bypass it. Full-source validation, source maps, image resolution, document state and undo history are prepared for each note.

Short notes reuse the manuscript host. Leaving a note with at least 600 line breaks, over 128 KiB of source or a Mermaid fence recreates the host at the document boundary. Existing save-before-switch behavior is authoritative. Generation checks reject obsolete image and editor callbacks. Whisper initialization begins when recording needs it. [Model lifecycle](Model-Lifecycle.en.md)

## Verification

ReadingTests.testHybridEditorRoundTrip verifies rendering, diagram loading and editor round trips. ReadingTests.testReusedEditorLoadsRelativeImagesFromCurrentNote checks relative images, short-note reuse, heavy-note host reclamation and source preservation. ReadingTests.testReclaimPolicyKeepsShortNotesAndRecognizesHeavyContent covers the boundary policy.

Earlier startup experiments and timings are available at their recorded revision in the V0.18.7 snapshot. Use that revision to reproduce its historical probes. [Earlier measurements](https://github.com/lang2021/Soundink/blob/V0.18.7/docs/Opening.en.md)
