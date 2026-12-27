import SwiftUI

/// Keep SwiftUI's window delegate for all other messages. A willClose
/// notification would be too late to cancel a close after a failed write.
struct CloseGuard: NSViewRepresentable {
    let recorder: Recorder
    func makeNSView(context: Context) -> GuardView { GuardView(recorder) }
    func updateNSView(_ view: GuardView, context: Context) {}

    final class GuardView: NSView, NSWindowDelegate {
        weak var original: NSWindowDelegate?
        let recorder: Recorder

        init(_ recorder: Recorder) {
            self.recorder = recorder
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.delegate !== self else { return }
            recorder.mainWindow = window
            original = window.delegate
            window.delegate = self
        }
        override func viewWillMove(toWindow next: NSWindow?) {
            if let window, window.delegate === self { window.delegate = original }
            super.viewWillMove(toWindow: next)
        }
        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }
        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            if recorder.quitPhase == .approved { return true }
            if recorder.recordingEntry != nil || recorder.quitPhase != .none {
                // Keep the window open through confirmation and any failed transcription.
                recorder.requestQuit()
                return false
            }
            return recorder.readyToClose() && (original?.windowShouldClose?(sender) ?? true)
        }
    }
}

/// In-window confirmation shares the journal palette and the recording controls.
struct QuitRecordingPrompt: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @ObservedObject var recorder: Recorder
    let entry: Entry
    let ink: Ink

    var body: some View {
        ZStack {
            Color.black.opacity(ink.dark ? 0.32 : 0.12).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ink.signal)
                    Text(ui("结束录音并退出？", "Finish recording and quit?")).font(.system(size: 17, weight: .semibold))
                }
                HStack(spacing: 7) {
                    Text(ui.date(entry.shortTime))
                    Text("·")
                    Text(recorder.state == .paused ? ui("已暂停", "Paused") : ui("录音中", "Recording"))
                    Text(RecordingPlayback.time(Double(recorder.elapsed), hours: recorder.elapsed >= 3600))
                        .monospacedDigit()
                }
                .font(.system(size: 12)).foregroundStyle(ink.secondary)
                .padding(.top, 9)
                Text(ui("录音和文字稿会保存在这台 Mac 上。\n退出后，无法再接着录这一段。", "The recording and transcript will be saved on this Mac. You cannot resume after quitting."))
                    .font(.system(size: 14)).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                HStack(spacing: 9) {
                    Spacer()
                    Button(ui("取消", "Cancel"), action: recorder.cancelQuit)
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: false))
                        .keyboardShortcut(.cancelAction)
                    Button(ui("结束录音并退出", "Finish and quit"), action: recorder.confirmQuit)
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.top, 24)
            }
            .padding(22).frame(width: 346)
            .background {
                RoundedRectangle(cornerRadius: 16).fill(ink.paper)
                    .shadow(color: .black.opacity(0.14), radius: 20, y: 6)
            }
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ink.line))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

struct RecordingPromptView: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @ObservedObject var recorder: Recorder
    let prompt: Recorder.RecordingPrompt
    let choice: SubtitleEngine
    let ink: Ink

    var body: some View {
        ZStack {
            Color.black.opacity(ink.dark ? 0.32 : 0.12).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Label(prompt == .destination ? ui("录音保存到哪里？", "Where should this recording go?") : ui("转录失败", "Transcription failed"),
                      systemImage: prompt == .destination ? "waveform" : "waveform.badge.exclamationmark")
                    .font(.system(size: 17, weight: .semibold))
                if prompt == .destination {
                    Text(!recorder.canAppend ? ui("当前没有可追加的笔记。", "There is no open note to append to.") : ui("追加会保留原文，并在笔记末尾加入这次转录。", "Append keeps the original text and adds the transcript at the end."))
                        .foregroundStyle(ink.secondary)
                    HStack {
                        Button(ui("取消", "Cancel")) { recorder.prompt = nil }
                            .keyboardShortcut(.cancelAction)
                        Spacer()
                        Button(ui("追加到当前笔记", "Append to current note")) { recorder.start(using: choice, append: true) }
                            .disabled(!recorder.canAppend)
                            .opacity(!recorder.canAppend ? 0.45 : 1)
                        Button(ui("新建笔记", "New note")) { recorder.start(using: choice, append: false) }
                            .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                            .keyboardShortcut(.defaultAction)
                    }
                } else {
                    Text(prompt == .failedNew ? ui("已创建空白笔记，你可以直接输入文字。原录音已保存在本地。", "A blank note is ready for typing. Your audio was saved locally.") : ui("当前笔记没有改动，可以继续编辑。原录音已保存在本地。", "Your note is unchanged. You can keep editing it. Audio was saved locally."))
                        .foregroundStyle(ink.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button(ui("继续编辑", "Continue editing")) {
                            recorder.prompt = nil
                            recorder.editor.edit()
                            if let rich = recorder.find.rich { rich.focus() }
                            else { recorder.find.textView?.window?.makeFirstResponder(recorder.find.textView) }
                        }
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
            .buttonStyle(RecordingButtonStyle(ink: ink, primary: false))
            .padding(22).frame(width: 440).background(ink.paper, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.1), radius: 16, y: 6)
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ink.line))
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        }
        .onExitCommand { recorder.prompt = nil }
    }
}

/// Keep the name field in the app overlay so the sidebar cannot clip the dialog.
struct NamePrompt: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    let ink: Ink
    let parent: String
    let target: LibraryTarget?
    @State var name = ""
    let cancel: () -> Void
    let commit: (String) throws -> Void
    @State private var failure = ""
    @FocusState private var focused: Bool

    private var title: String {
        guard let target else { return ui("新建文件夹", "New Folder") }
        return target.isFolder ? ui("重命名文件夹", "Rename Folder") : ui("重命名笔记", "Rename Note")
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func confirm() {
        guard !trimmed.isEmpty else { return }
        do { try commit(trimmed) }
        catch { failure = error.localizedDescription; focused = true }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(ink.dark ? 0.32 : 0.12).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Label(title, systemImage: target == nil ? "folder.badge.plus" : "pencil")
                    .font(.system(size: 17, weight: .semibold))
                Text(parent.isEmpty ? Entry.root.lastPathComponent : parent)
                    .lineLimit(1).truncationMode(.head).foregroundStyle(ink.secondary)
                TextField(target?.isFolder == false ? ui("笔记名称", "Note name") : ui("文件夹名称", "Folder name"),
                          text: $name)
                    .focused($focused).textFieldStyle(.plain)
                    .padding(.horizontal, 10).frame(height: 34)
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ink.line))
                    .onSubmit(confirm).onChange(of: name) { failure = "" }
                if !failure.isEmpty {
                    Text(failure).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button(ui("取消", "Cancel"), action: cancel)
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: false)).keyboardShortcut(.cancelAction)
                    Button(target == nil ? ui("创建", "Create") : ui("重命名", "Rename"), action: confirm)
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                        .disabled(trimmed.isEmpty).opacity(trimmed.isEmpty ? 0.45 : 1)
                }
            }
            .padding(22).frame(width: 390).background(ink.paper, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.1), radius: 16, y: 6)
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ink.line))
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        }
        .onAppear { focused = true }
        .onExitCommand(perform: cancel)
    }
}

struct RemovalPrompt: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    let recorder: Recorder
    let removal: LibraryTarget
    let ink: Ink

    private var detail: String {
        guard case .folder(let folder) = removal else { return removal.id }
        let count = recorder.entries.count(where: removal.contains)
        let summary = ui("共 \(count) 篇笔记（含子文件夹）",
                         "\(count) \(count == 1 ? "note" : "notes") including subfolders")
        return folder.id.contains("/") ? folder.id + " · " + summary : summary
    }

    private var warning: String {
        switch removal {
        case .folder:
            return ui("整个文件夹及其所有内容都会移到废纸篓，包括子文件夹、录音和未在侧栏显示的文件。",
                      "This folder and all its contents will move to the Trash, including subfolders, recordings and files hidden from the sidebar.")
        case .note(let note):
            return note.bundle
                ? ui("整个笔记文件夹将移到废纸篓，包括录音、文字稿和修改历史。", "The entire note folder will move to the Trash, including recordings, transcripts and edit history.")
                : ui("只移走这份 Markdown 文件，引用的图片和音频会保留。", "Only this Markdown file will move. Linked images and audio will stay in place.")
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(ink.dark ? 0.32 : 0.12).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Label(ui("移到废纸篓？", "Move to Trash?"), systemImage: "trash")
                    .font(.system(size: 17, weight: .semibold))
                Text(removal.title).font(.system(size: 14, weight: .medium))
                    .lineLimit(2).padding(.top, 16)
                Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(ink.secondary)
                    .lineLimit(2).truncationMode(.middle).padding(.top, 4)
                Text(warning)
                    .font(.system(size: 14)).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                HStack(spacing: 9) {
                    Spacer()
                    Button(ui("取消", "Cancel"), action: recorder.cancelRemoval)
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: false))
                        .keyboardShortcut(.cancelAction)
                    Button(role: .destructive) { recorder.confirmRemoval() } label: {
                        Text(ui("移到废纸篓", "Move to Trash"))
                            .font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 30)
                            .foregroundStyle(.white).background(Color.red, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                }.padding(.top, 24)
            }
            .padding(22).frame(width: 356)
            .background(RoundedRectangle(cornerRadius: 16).fill(ink.paper)
                .shadow(color: .black.opacity(0.14), radius: 20, y: 6))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ink.line))
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        }
    }
}
