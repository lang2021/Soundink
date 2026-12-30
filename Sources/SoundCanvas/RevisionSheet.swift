import SwiftUI

struct DocumentSheet: Identifiable {
    let entry: Entry
    let versions: [Entry.Revision]
    let base: Entry.Revision
    let text: String
    var id: String { entry.id }
}

struct RevisionSheet: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    let document: DocumentSheet
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var selected: URL?
    @State private var error = ""

    private func revisionLabel(_ text: String) -> String {
        guard ui == .en else { return text }
        let names = ["本地校对": "Local review", "原稿": "Original", "当前笔记": "Current note", "AI 校对稿": "Proofread",
                     "编辑前": "Before edit", "外部修改": "External change", "追加录音": "Recording added", "重转录": "Retranscribed", "编辑": "Edited", "恢复": "Restored"]
        let parts = text.components(separatedBy: "  ")
        guard let first = parts.first, let label = names[first] else { return text }
        return ([label] + parts.dropFirst()).joined(separator: "  ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(ui("修改历史", "Revision history")).font(.title2.bold())
            HStack {
                List(selection: $selected) {
                    ForEach(document.versions.reversed()) { version in
                        Text(revisionLabel(version.label)).slimScrollContent().tag(version.id)
                    }
                }.frame(width: 230)
                ScrollView {
                    Text(draft).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .slimScrollContent()
                }
            }
            .onChange(of: selected) {
                guard let version = document.versions.first(where: { $0.id == selected }) else { return }
                do {
                    draft = try version.read()
                    error = ""
                } catch { self.error = error.localizedDescription }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button(ui("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ui("恢复此版本", "Restore version")) {
                    do {
                        try document.entry.revise(draft, basedOn: document.base, expected: document.text,
                                                  restoring: true, source: selected)
                        saved()
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .disabled(!error.isEmpty || draft == document.text || draft.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 700, height: 480)
        .onAppear {
            draft = document.text
            selected = document.base.id
        }
    }
}
