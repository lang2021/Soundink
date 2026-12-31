# Continuous tables · V0.21.2

[Chinese review](Large-Tables.md)

The full manuscript uses the Scratch editor in one scrolling view. Search, selection, undo and printing span the document. The host compares immutable editor documents on change and checks row boundaries, cell types, spans and text during save validation.

Run ReferenceEditorTests.testContinuousTableSearchEditAndReopen for the 350-row fixture. For the local inventory, set SOUNDINK_TABLE_BENCH to its path and run ReferenceEditorTests.testLargeTablePrivatePerformanceProbe on a copy. Verify 4,459 rendered rows and original bytes. The 1,889,380-byte inventory took 2.61 seconds including 600 ms of fixture settling. The sampled body WebContent peak RSS was 592 MiB. This single run measures the continuous editor and includes no accessibility traversal. The prior paged version took 1.08 seconds and 146 MiB. Full rendering increases memory and latency.
