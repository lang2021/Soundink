# Recording model lifecycle · V0.18.3

[Chinese review draft](Model-Lifecycle.md)

## Feature map

Opening the app or a note does not load Whisper. On recording start, Recorder.startLive first attempts the selected Apple Speech engine. Whisper loads only when selected or required by fallback. Concurrent requests share one initialization task. The microphone capture begins after the recognition session is prepared, so a cold start includes model setup time.

Pausing keeps the input and recognition session, including its model. Resume reuses the session. A paused recording can remain retained while another note is selected. Idle release never runs during recording, pause, requesting or transcription. Approved quit stops and finishes the recording and waits for model teardown.

After recording completion, a recoverable startup/capture error or a completed manual processing task, the app schedules model release after 60 seconds idle. Starting another recording cancels that timer and reuses the loaded model. Apple Speech by itself does not start Whisper. Fallback to external retranscription can drop the cached model earlier, while an in-flight live session retains its own reference until it finishes.

Recorder.recordingModel and scheduleModelRelease own initialization and idle scheduling. Duration is injectable for tests. Removed the first-paint preload signal from SwiftUI, WebKit and JavaScript. hasRecordingModel denotes a pending or loaded model. A generation check prevents an old failing initializer from clearing a newer request.

## Verification

FinishTests.testModelLoadsOnDemandAndReleasesAfterIdle checks ordinary startup, shared model identity, pause protection, idle expiry, restart cancellation and explicit shutdown. FinishTests.testBrowseWhilePausedAndQuitFromDifferentDiary covers real recorder state transitions with a controlled session. ReplayTests.testLiveMixedLanguageAndPause exercises the local recognizer and two pauses with synthetic mixed-language audio. Local gates include audio, transcript, UI, journal and CLI checks.

The investigation in 30_Workbench/soundink-memory-audit identified approximately 1,597 MiB recoverable model allocation. Delaying preload until first paint had improved perceived startup while preserving idle model residency. The new ownership policy removes that trigger. Memory and first-caption measurements for this release follow below. Hardware microphone permission and capture startup latency need separate manual acceptance.

## Measurements · 2026-12-29

An isolated real-model test used the default 60-second retention period. After a synthetic recording test in the same host, idle footprint was 206.81 MiB, loading raised it to 1,808.83 MiB, and waiting 62 seconds after idle scheduling reduced it to 211.55 MiB. The recovered allocation was 1,597.28 MiB. These are test-host physical-footprint measurements, excluding WebKit and live microphone capture.

With the same synthetic mixed-language WAV, one cold run loaded the model in 0.575 seconds and produced its first caption 2.794 seconds after the model request. One already-loaded run reused the model in under 0.001 seconds and produced its first caption in 2.163 seconds. Each run produced 12 updates, passed text and hallucination checks and paused/resumed twice. This comparison shows the cold-start trade-off, not a statistical latency guarantee. Audio was replayed at real-time pace. The measured interval excludes the destination dialog, microphone authorization and hardware input startup.

Temporary MemoryProbe and LifecycleReplayProbe sources and logs are kept locally in .build/model-lifecycle. The production gates use the permanent lifecycle and mixed-language replay tests. The default timeout was chosen as 60 seconds for consecutive recordings and can be changed in code.

## Adaptive idle budget · V0.18.4

The product goal is low ordinary memory around 500 MB, with transient recording and heavy-document peaks allowed. This is a soft working-set target, not a process-wide allocation cap.

Recorder samples its physical footprint when scheduling idle model release. Above 250,000,000 bytes, retention is capped at 5 seconds; below that threshold it keeps the configured maximum, normally 60 seconds. A macOS memory-pressure warning or critical notification requests immediate release when idle. A normal notification resets pressure state. Active recording, paused sessions and in-flight transcription remain protected. After releasing the model, malloc_zone_pressure_relief offers unused allocator pages back to the system. The threshold covers the main process only and leaves headroom for WebKit.

ManuscriptHost retains the normal reusable editor for short notes. When switching away from a document with at least 600 line breaks, over 128 KiB of source, or a Mermaid fence, it recreates the manuscript WKWebView. This discards the former document's engine, parsed DOM and history at a document boundary. Existing save-before-switch handling remains authoritative. It does not reconstruct an active document during typing. The cost is a fresh WebKit load on these transitions. Explicit view-generation checks reject obsolete callbacks.

FinishTests.testIdleBudgetAdaptsWithoutExtendingConfiguredDelay verifies the policy. The model lifecycle test exercises pressure while paused and idle. ReadingTests.testReclaimPolicyKeepsShortNotesAndRecognizesHeavyContent covers the source policy. The relative-image switching test now checks short-note reuse, long-note reclamation, correct images and unchanged source files.

An isolated real-model run recovered about 1,597 MiB after scheduling adaptive release and waiting 7 seconds. Test-host footprint changed from 1,775.53 to 178.59 MiB. No WebKit was present in that test.

A separate identical UI sequence opened a short note, a 900-block note, returned to the short note, and switched between a diagram and short note five times. After settling 18 seconds, disabling host reclamation gave 504.8 MiB of new WebKit/GPU RSS plus 97.5 MiB test-host RSS, approximately 632 MB in total. With reclamation, corresponding values were 288.7 and 102.8 MiB, approximately 411 MB. This is one run per configuration using synthetic notes, with no recording model. RSS sums can count shared pages more than once. No guarantee for arbitrary documents follows from these measurements. Active large documents, images and recording can exceed the target.

Sharing a nonpersistent WebKit data store did not materially reduce process count or memory in the experiment, so that change was discarded. Investigation probes and evidence remain in .build/budget and .build/budget-*.log. Hardware caption latency was not remeasured; the model, recognizer and capture path are unchanged from V0.18.3. High model use shortens the warm reuse window to five seconds, so later recordings incur the documented cold-start cost.

## Native note-header controls · V0.18.5

The production DocumentTools row now uses its existing SwiftUI controls directly. It retains the 144 × 28 placement, save indicator, window pin, find, Markdown source and export actions. Icons are system symbols. Find and source keep selected backgrounds, save hints support both interface languages and the existing fast tooltip overlay is retained. The historical standalone web component remains available to its existing component callers and tests.

An isolated matching-source test with installed page resources repeated the V0.18.4 five-round long-note/diagram sequence and recording with a seven-second pause. The new WebKit/GPU PID count decreased from five to four. Main-host plus new WebKit/GPU RSS was about 343.6 MB for plain reading and 361.8 MB after switching, versus 396.7 and 411.5 MB in the prior V0.18.4 sample. After recording, the new sample was about 436.6 MB at 30 seconds, compared with 427.8 MB previously. One sample per configuration and RSS shared-page accounting prevent claims of a post-recording improvement. The demonstrated reduction concerns ordinary reading and one fewer web process. Recorded audio and transcript checks passed.

ReadingTests.testNativeNoteToolsHaveNoWebKitAndKeepFiveHints checks that the production row creates no web view and retains five hover targets. A separate visible NSApplication probe sent mouse-down/up events to the four buttons and verified window pin state and find/source/export callbacks. Hidden XCTest accessibility and mouse input did not deliver these actions; the successful visible probe is recorded in .build/native-tools-check-run.log. The experiment and memory logs are local artifacts under .build/native-tools and .build/native-tools-memory.log. Cold recording retains the V0.18.4 model and recognizer paths.
