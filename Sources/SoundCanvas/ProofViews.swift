import SwiftUI

struct TermEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var recorder: Recorder
    @State var word: PersonalTerm
    @State private var error = ""
    private let ui = InterfaceLanguage.current

    private func field(_ title: String, _ path: WritableKeyPath<PersonalTerm, [String]>) -> some View {
        TextField(title, text: Binding(get: { word[keyPath: path].joined(separator: "，") }, set: {
            word[keyPath: path] = $0.components(separatedBy: CharacterSet(charactersIn: ",，"))
        }))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(ui("个人术语库", "Personal glossary")).font(.title2.bold())
            Text(ui("标准写法会受到保护。填写常见误识别后，校对时会先替换再整理。多项用逗号分隔。",
                    "Preferred spellings are protected. Add misrecognitions to replace first. Separate entries with commas."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if word.term.isEmpty, word.aliases.count == 1, let selected = word.aliases.first, !selected.isEmpty {
                Button(ui("仅保护选中的写法", "Protect selected spelling")) {
                    word.term = selected
                    word.aliases = []
                }
            }
            Form {
                TextField(ui("标准写法", "Preferred term"), text: $word.term)
                field(ui("常见误识别", "Misrecognitions"), \.aliases)
                field(ui("同段包含任一词", "Require any"), \.context)
                field(ui("遇到以下词跳过", "Exclude any"), \.avoid)
                Toggle(ui("启用词条", "Enabled"), isOn: $word.enabled)
            }.textFieldStyle(.roundedBorder)
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button(ui("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ui("保存", "Save")) {
                    var value = word
                    value.term = value.term.trimmingCharacters(in: .whitespacesAndNewlines)
                    for key in [\PersonalTerm.aliases, \.context, \.avoid] {
                        value[keyPath: key] = value[keyPath: key].map {
                            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                        }.filter { !$0.isEmpty }
                    }
                    do {
                        try recorder.updateDictionary { try $0.put(value) }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 480)
    }
}

struct ProofStrip: View {
    @ObservedObject var recorder: Recorder
    @Binding var presented: ProofReview?
    private let ui = InterfaceLanguage.current
    var body: some View {
        if recorder.proofJob != nil || recorder.review != nil || !recorder.proofNotice.isEmpty {
            HStack(spacing: 10) {
                if recorder.proofJob != nil {
                    ProgressView().controlSize(.small)
                    Text(ui("正在本机校对，原稿已保存", "Reviewing locally · Original saved"))
                } else if let review = recorder.review {
                    Image(systemName: "text.badge.checkmark")
                    Text(ui("有 \(review.result.items.count) 段校对建议", "\(review.result.items.count) suggestions"))
                    Button(ui("查看校对", "Review")) { presented = review }.controlSize(.small)
                } else { Text(recorder.proofNotice) }
                Spacer()
                Button { recorder.cancelProof() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).help(ui("取消校对", "Dismiss review"))
            }.font(.callout).padding(.horizontal, 20).padding(.vertical, 8).background(.primary.opacity(0.045))
        }
    }
}

struct ProofSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var recorder: Recorder
    let review: ProofReview
    @State private var accepted: Set<Int> = []
    @State private var error = ""
    private let ui = InterfaceLanguage.current

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(ui("本地校对", "Local review")).font(.title2.bold())
            Text(ui("勾选要采用的段落。原稿可在笔记历史中恢复。", "Select passages to apply. Restore the original from note history."))
            if review.result.blocked > 0 {
                Text(ui("已拦截 \(review.result.blocked) 段异常输出，仅保留原文或术语替换。",
                        "\(review.result.blocked) outputs blocked. Only originals or glossary changes were retained."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(review.result.items) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(item.reason.isEmpty ? ui("采用建议", "Apply edit") : ui("仅采用术语替换", "Apply glossary only"),
                                   isOn: Binding(get: { accepted.contains(item.id) }, set: { on in
                                       if on { accepted.insert(item.id) } else { accepted.remove(item.id) }
                                   }))
                            Text(verbatim: item.original).foregroundStyle(.secondary)
                            Text(verbatim: item.suggestion).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Button(accepted.count == review.result.items.count ? ui("取消全选", "Select none") : ui("全选", "Select all")) {
                    accepted = accepted.count == review.result.items.count ? [] : Set(review.result.items.map(\.id))
                }
                Spacer()
                Button(ui("返回", "Back")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ui("应用 \(accepted.count) 段", "Apply \(accepted.count)")) {
                    do { try recorder.accept(review, selectedIDs: accepted); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.disabled(accepted.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(minWidth: 470, idealWidth: 620, minHeight: 340, idealHeight: 530)
    }
}
