import SwiftUI

/// An audio attachment stays outside the Markdown scroll view for its whole lifetime.
struct AudioPanel: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @ObservedObject var recorder: Recorder
    @StateObject private var playback: RecordingPlayback
    let number: Int?
    let audio: URL
    let status: String
    let ink: Ink

    init(recorder: Recorder, audio: URL, status: String, ink: Ink, number: Int? = nil) {
        self.recorder = recorder
        self.number = number
        _playback = StateObject(wrappedValue: number == nil || number == 1 ? recorder.playback : RecordingPlayback())
        self.audio = audio
        self.status = status
        self.ink = ink
    }

    private var paused: Bool { recorder.state == .paused }
    private var finishing: Bool { recorder.state == .transcribing }

    var body: some View {
        switch recorder.pageState {
        case .recording, .paused, .transcribing:
            liveControls
        case .idle:
            playbackControls
        case .requesting, .correcting:
            EmptyView()
        }
    }

    private var elapsed: String {
        RecordingPlayback.time(playback.position, hours: playback.duration >= 3600)
    }

    private var total: String {
        RecordingPlayback.time(playback.duration, hours: playback.duration >= 3600)
    }

    private var playbackControls: some View {
        VStack(spacing: 0) {
            if playback.audio == audio {
                if playback.duration > 0 {
                    HStack(spacing: 14) {
                        if let number {
                            Text(String(format: "%02d", number)).font(.caption.monospacedDigit()).foregroundStyle(ink.secondary)
                        }
                        Button(action: { recorder.togglePlayback(playback) }) {
                            Image(systemName: playback.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .offset(x: playback.playing ? 0 : 1)
                                .foregroundStyle(ink.paper)
                                .frame(width: 32, height: 32)
                                .background(ink.text, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(playback.playing ? ui("暂停播放", "Pause playback") : ui("播放录音", "Play recording"))
                        .buttonHint(playback.playing ? ui("暂停播放", "Pause playback") : ui("播放录音", "Play recording"))
                        timeline
                        HStack(spacing: 5) {
                            Text(elapsed)
                            Text("/").foregroundStyle(ink.secondary.opacity(0.65))
                            Text(total).foregroundStyle(ink.secondary)
                        }
                        .font(.system(size: 12).monospacedDigit()).fixedSize()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .audioSurface(ink)
                    .padding(.top, 20).padding(.bottom, 8)
                }
                if playback.failed {
                    Label(ui("无法播放这段录音", "Unable to play this recording"), systemImage: "speaker.slash")
                        .foregroundStyle(ink.secondary).font(.callout).padding(.top, 12)
                }
            }
        }
        .task(id: audio) { await playback.load(audio) }
        .onDisappear {
            guard playback.audio == audio else { return }
            if playback === recorder.playback && recorder.editor.attachments.first == .available(audio) {
                playback.pause()
            } else { playback.stop() }
        }
    }

    private var timeline: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let levels = playback.levels.isEmpty ? Array(repeating: CGFloat.zero, count: 160) : playback.levels
            Waveform(levels: levels, tint: ink.signal, progress: playback.position / playback.duration,
                     remaining: ink.secondary.opacity(0.46))
                .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                    playback.seek(to: event.location.x / width * playback.duration)
                })
        }
        .frame(height: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ui("播放进度", "Playback position"))
        .accessibilityValue(elapsed + ui("，总时长 ", " of ") + total)
        .accessibilityAdjustableAction { direction in
            playback.seek(to: playback.position + (direction == .increment ? 5 : -5))
        }
    }

    private var time: String {
        String(format: "%02d:%02d:%02d", recorder.elapsed / 3600, recorder.elapsed / 60 % 60, recorder.elapsed % 60)
    }

    private var liveControls: some View {
        VStack(spacing: 12) {
            Waveform(levels: recorder.levels, tint: paused || finishing ? ink.secondary.opacity(0.55) : ink.signal)
                .frame(height: 64)
                .accessibilityHidden(true)
            HStack(spacing: 9) {
                if finishing {
                    ProgressView().controlSize(.small)
                } else {
                    Circle().fill(paused ? ink.secondary : ink.signal).frame(width: 7, height: 7)
                }
                Text(time).font(.system(size: 14, weight: .medium).monospacedDigit()).fixedSize()
                Text(status).font(.system(size: 13)).foregroundStyle(ink.secondary).lineLimit(1).help(status)
                Spacer(minLength: 4)
                if !finishing {
                    Button(action: recorder.togglePause) {
                        Label(paused ? ui("继续", "Resume") : ui("暂停", "Pause"), systemImage: paused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(RecordingButtonStyle(ink: ink, primary: false))
                    Button(action: recorder.finish) {
                        Label(ui("结束录音", "Finish"), systemImage: "stop.fill")
                    }
                    .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                }
            }
            .frame(height: 30)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .audioSurface(ink)
        .padding(.top, 24)
    }
}

struct RecordingButtonStyle: ButtonStyle {
    let ink: Ink
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium)).imageScale(.small)
            .fixedSize().padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(primary ? ink.paper : ink.text)
            .background(primary ? ink.text : ink.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            .opacity(configuration.isPressed ? 0.65 : 1)
            .contentShape(Rectangle())
    }
}

private extension View {
    func audioSurface(_ ink: Ink) -> some View {
        background(ink.text.opacity(ink.dark ? 0.045 : 0.022), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(ink.line))
    }
}
