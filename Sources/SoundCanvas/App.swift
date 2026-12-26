import SwiftUI

@main
enum Launcher {

    @MainActor static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.isEmpty || args.first?.hasPrefix("-psn_") == true {
            SoundCanvas.main()
        } else {
            do { try Command.execute(args) }
            catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        }
    }

}

struct SoundCanvas: App {
    @StateObject private var recorder = Recorder()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("SoundCanvas", id: "diary") {
            DiaryView(recorder: recorder)
                .frame(minWidth: 760, minHeight: 550)
                .onAppear { delegate.recorder = recorder }
        }
        .defaultSize(width: 930, height: 660)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var recorder: Recorder?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder, recorder.state != .idle else { return .terminateNow }
        recorder.message = "请先结束录音或等待处理完成。"
        sender.windows.first { $0.title == "SoundCanvas" }?.makeKeyAndOrderFront(nil)
        return .terminateCancel
    }
}

struct DiaryView: View {
    @ObservedObject var recorder: Recorder
    @State private var raw = false
    @State private var confirm = false
    @State private var sheet: DocumentSheet?
    @State private var editing: DocumentSheet?
    @State private var draft = ""
    @FocusState private var editorFocused: Bool
    @State private var copied = false
    private let mint = Color(red: 0.39, green: 0.94, blue: 0.81)

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                Label("语音日记", systemImage: "waveform.circle.fill")
                    .font(.title2.bold()).foregroundStyle(mint)
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(recorder.entries) { entry in
                            Button {
                                guard entry.id != recorder.selected?.id, saveEditing() else { return }
                                recorder.selected = entry
                                recorder.message = ""
                                raw = false
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(entry.started).font(.callout.weight(.medium))
                                    Text(entry.status == "audio" ? "待转录" : entry.status == "corrected" ? "已校对" : "已转录")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(recorder.selected?.id == entry.id ? mint.opacity(0.13) : .clear,
                                            in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Button("打开日记文件夹", systemImage: "folder") {
                    NSWorkspace.shared.open(Entry.root)
                }.buttonStyle(.plain).disabled(recorder.entries.isEmpty)
            }
            .padding(20).frame(width: 255)
            .background(Color(white: 0.085))
            .disabled(recorder.state != .idle)
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(recorder.selected?.started ?? "今天的记录").font(.title3.bold())
                    Spacer()
                    Text(status).foregroundStyle(mint).font(.callout)
                }
                Waveform(levels: recorder.levels, tint: mint)
                    .frame(height: 135)
                    .background(Color(white: 0.055), in: RoundedRectangle(cornerRadius: 14))
                HStack(spacing: 12) {
                    if recorder.state == .recording || recorder.state == .paused {
                        Button(recorder.state == .paused ? "继续" : "暂停",
                               systemImage: recorder.state == .paused ? "play.fill" : "pause.fill") {
                            recorder.togglePause()
                        }
                        Button("结束录音", systemImage: "stop.fill") { recorder.finish() }
                        Spacer()
                        Text(String(format: "%02d:%02d:%02d", recorder.elapsed / 3600,
                                    recorder.elapsed / 60 % 60, recorder.elapsed % 60)).monospacedDigit()
                    } else {
                        Button("开始录音", systemImage: "mic.fill") {
                            guard saveEditing() else { return }
                            raw = false
                            recorder.start()
                        }.buttonStyle(.borderedProminent).tint(mint).foregroundStyle(.black)
                        Spacer()
                        if let entry = recorder.selected {
                            Button("播放 / 停止", systemImage: "play.fill") { recorder.playback(entry) }
                            if editing != nil {
                                Text("切换时自动保存").font(.callout).foregroundStyle(.secondary)
                            } else if entry.status == "audio" {
                                Button("转录") { recorder.process(entry, correction: false) }
                            } else if entry.status == "transcribed" && !entry.hasEdits {
                                Button("AI 校对") { confirm = true }
                            } else {
                                Toggle("原稿", isOn: $raw).toggleStyle(.switch)
                            }
                        }
                    }
                }.controlSize(.large).disabled(recorder.state == .requesting || recorder.state == .transcribing || recorder.state == .correcting)
                if editing != nil {
                    HStack {
                        Button("保存", systemImage: "checkmark") {
                            saveEditing()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(mint)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("取消") { endEditing() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if recorder.state == .idle, let entry = recorder.selected, entry.status != "audio" {
                    HStack {
                        Button(copied ? "已复制" : "复制", systemImage: "doc.on.doc") {
                            do {
                                let text = try entry.read(raw: raw)
                                let clipboard = NSPasteboard.general
                                clipboard.clearContents()
                                copied = clipboard.setString(text, forType: .string)
                                if !copied { recorder.message = "复制失败" }
                            } catch { recorder.message = error.localizedDescription }
                        }
                        Button("编辑", systemImage: "pencil") { open(entry, history: false) }
                            .disabled(raw)
                        Button("历史", systemImage: "clock.arrow.circlepath") { open(entry, history: true) }
                    }
                    .onChange(of: raw) { copied = false }
                    .onChange(of: entry.id) { copied = false }
                }
                Divider()
                if !recorder.message.isEmpty {
                    Text(recorder.message).foregroundStyle(.orange).textSelection(.enabled)
                }
                if editing != nil {
                    TextEditor(text: $draft)
                        .font(.body).lineSpacing(7)
                        .scrollContentBackground(.hidden)
                        .focused($editorFocused)
                        .onAppear { editorFocused = true }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            if recorder.state == .recording || recorder.state == .paused || recorder.state == .transcribing {
                                Text(recorder.transcript.isEmpty ? (recorder.state == .paused ? "已暂停" : "等待语音…") : recorder.transcript)
                                    .font(.body).lineSpacing(7).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Color.clear.frame(height: 1).id("end")
                            } else if let entry = recorder.selected, entry.status != "audio" {
                                Text((try? entry.read(raw: raw)) ?? "无法打开稿件")
                                    .font(.body).lineSpacing(7).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else if recorder.state == .idle {
                                Text("开始说话后，文字会在这里实时更新。").foregroundStyle(.secondary)
                            }
                        }
                        .onChange(of: recorder.transcript) { proxy.scrollTo("end", anchor: .bottom) }
                    }
                }
            }
            .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.115))
        }
        .sheet(item: $sheet) { document in
            RevisionSheet(document: document) {
                raw = false
                copied = false
                recorder.refresh(document.entry.id)
            }
        }
        .preferredColorScheme(.dark)
        .alert("使用 Codex 校对这篇日记？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("发送正文并校对") {
                if let entry = recorder.selected { recorder.process(entry, correction: true) }
            }
        } message: {
            Text("Codex 会将文字发送至当前配置的模型服务。原稿会保留。")
        }
    }

    private func open(_ entry: Entry, history: Bool) {
        do {
            let versions = try entry.revisions()
            guard let base = versions.last else { return }
            let document = DocumentSheet(entry: entry, versions: versions, base: base, text: try base.read())
            if history { sheet = document }
            else {
                draft = document.text
                recorder.message = ""
                copied = false
                editing = document
            }
        } catch { recorder.message = error.localizedDescription }
    }

    @discardableResult
    private func saveEditing() -> Bool {
        guard let editing else { return true }
        do {
            if draft != editing.text {
                try editing.entry.revise(draft, basedOn: editing.base)
                recorder.refresh(editing.entry.id)
            }
            endEditing()
            return true
        } catch {
            recorder.message = error.localizedDescription
            return false
        }
    }

    private func endEditing() {
        editing = nil
        draft = ""
        recorder.message = ""
    }

    var status: String {
        if editing != nil { return "编辑中" }
        switch recorder.state {
        case .idle: return "本地转录"
        case .requesting: return "等待麦克风权限"
        case .recording: return recorder.transcript.isEmpty ? "正在听" : "实时转录中"
        case .paused: return "已暂停"
        case .transcribing: return "正在整理原稿…"
        case .correcting: return "正在校对…"
        }
    }
}

struct Waveform: View {
    let levels: [CGFloat]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let center = size.height / 2
            let spacing = size.width / CGFloat(levels.count)
            var path = Path()
            for (index, level) in levels.enumerated() {
                let x = (CGFloat(index) + 0.5) * spacing
                let height = 1 + level * center * 0.88
                path.move(to: CGPoint(x: x, y: center - height))
                path.addLine(to: CGPoint(x: x, y: center + height))
            }
            context.addFilter(.shadow(color: tint.opacity(0.7), radius: 6))
            context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}
