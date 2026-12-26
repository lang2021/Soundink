import SwiftUI

struct DocumentSheet: Identifiable {
    let entry: Entry
    let versions: [Entry.Revision]
    let base: Entry.Revision
    let text: String
    let history: Bool
    var id: String { entry.id }
}

struct RevisionSheet: View {
    let document: DocumentSheet
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var selected: URL?
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(document.history ? "修改历史" : "编辑稿件").font(.title2.bold())
            if document.history {
                HStack {
                    List(selection: $selected) {
                        ForEach(document.versions.reversed()) { version in
                            Text(version.label).tag(version.id)
                        }
                    }.frame(width: 230)
                    ScrollView {
                        Text(draft).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .onChange(of: selected) {
                    guard let version = document.versions.first(where: { $0.id == selected }) else { return }
                    do {
                        draft = try version.read()
                        error = ""
                    } catch { self.error = error.localizedDescription }
                }
            } else {
                TextEditor(text: $draft).font(.body).lineSpacing(6)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(document.history ? "恢复此版本" : "保存") {
                    do {
                        try document.entry.revise(draft, basedOn: document.base, restoring: document.history)
                        saved()
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .disabled(!error.isEmpty && document.history || draft == document.text || draft.isEmpty)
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
