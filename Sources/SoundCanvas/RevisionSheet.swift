import SwiftUI

struct DocumentSheet: Identifiable {
    let entry: Entry
    let versions: [Entry.Revision]
    let base: Entry.Revision
    let text: String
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
            Text("修改历史").font(.title2.bold())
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
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("恢复此版本") {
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
