# Continuous tables · V0.21.4

[Chinese review](Large-Tables.md)

The full manuscript uses the Scratch editor in one scrolling view. Search, selection, undo and printing span the document. The host compares immutable editor documents on change and checks row boundaries, cell types, spans and text during save validation.

Run ReferenceEditorTests.testContinuousTableSearchEditAndReopen for the 350-row fixture. For the local inventory, set SOUNDINK_TABLE_BENCH to its path and run ReferenceEditorTests.testLargeTablePrivatePerformanceProbe on a copy. Verify 4,459 rendered rows and original bytes. The 1,889,380-byte inventory took 2.61 seconds including 600 ms of fixture settling. The sampled body WebContent peak RSS was 592 MiB. This single run measures the continuous editor and includes no accessibility traversal. The prior paged version took 1.08 seconds and 146 MiB. Full rendering increases memory and latency.

The V0.21.2 baseline and V0.21.3 both rendered 4,459 rows. The copy probe measures time through the first WKWebView snapshot, before the fixture settles. One run per build gave 2.07 s and 579 MiB peak RSS before, 2.05 s and 580 MiB after. The main-thread dispatch time for 30 synthetic scroll events fell from 16 ms to below timer resolution. This excludes the deferred anchor update. The test checks the visible anchor, rejects full table text reads and verifies bytes. Native title lookups use only the preview prefix. Full previews still detect late audio references.

V0.21.4: The production wrapper no longer monitors scrolling. The source switch requests the visible prefix once, with a generation check. In an active 1180 × 820 WKWebView, scroll the same inventory by 64 CSS pixels per animation frame for 60 intervals per run. Four Scratch editor preview runs gave 17 ms median and 18 ms maximum. With the production wrapper, the first interval series peaked at 37 ms with the narrow scrollbar first and 28 ms with native first. Later runs peaked at 18 ms. These are scripted frame callbacks, not trackpad or display measurements. Background XCTest windows suspend callbacks. Verify the anchor and absence of scroll messages in testContinuousTableSearchEditAndReopen.
