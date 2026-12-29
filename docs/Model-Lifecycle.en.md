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
