import SwiftUI

struct FolderVersionPanel: View {
    @ObservedObject var model: FolderVersionModel
    let ink: Ink
    let flush: () -> Bool
    let restored: (String) -> Void
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @State private var tab = 0
    @State private var selectedChange: String?
    @State private var selectedCommit: String?
    @State private var comparison: [VersionDiffLine] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(ui("本地版本", "Local versions")).font(.system(size: 15, weight: .semibold))
                Spacer()
                ToolButton(ui("刷新版本状态", "Refresh versions"), "arrow.clockwise") {
                    Task { await model.refresh(root: URL(fileURLWithPath: model.info.root), ignoring: NoteFolder.ignored) }
                }.disabled(model.info.busy)
                ToolButton(ui("关闭版本面板", "Close versions"), "xmark") { model.close() }
            }
            Text((model.info.root as NSString).lastPathComponent).font(.caption).foregroundStyle(ink.secondary).lineLimit(1)
            if !model.info.initialized {
                Text(ui("为此笔记库初始化本地版本。笔记和自动历史保持不变。", "Initialize local versions for this library. Notes and automatic history stay intact."))
                Button(ui("初始化本地版本", "Initialize local versions")) { model.initialize() }.buttonStyle(RecordingButtonStyle(ink: ink, primary: true)).disabled(model.info.busy)
                Spacer()
            } else {
                HStack(spacing: 3) {
                    ForEach(0..<2) { index in
                        Button(index == 0 ? ui("变更", "Changes") : ui("提交历史", "Commits")) { tab = index }
                            .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                            .padding(.vertical, 6).frame(maxWidth: .infinity)
                            .foregroundStyle(tab == index ? ink.paper : ink.secondary)
                            .background(tab == index ? ink.text : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .accessibilityAddTraits(tab == index ? .isSelected : [])
                    }
                }.padding(3).background(ink.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(ui("版本视图", "Version view"))
                if tab == 0 { changes } else { history }
            }
            if model.info.busy { ProgressView().controlSize(.small) }
            if !model.info.error.isEmpty {
                Text(model.info.error).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
            Text(ui("仅保存正文和引用。图片、录音不包含在版本中。", "Text and references only. Images and recordings are not versioned."))
                .font(.caption2).foregroundStyle(ink.secondary)
        }
        .font(.system(size: 12)).padding(16)
        .foregroundStyle(ink.text).background(ink.sidebar)
        .overlay(alignment: .leading) { ink.line.frame(width: 1) }
        .allowsHitTesting(!model.confirming)
        .overlay {
            if model.confirming, let preview = model.preview {
                VStack(alignment: .leading, spacing: 14) {
                    Text(ui("恢复这篇笔记？", "Restore this note?")).font(.headline)
                    Text(preview.note.path).lineLimit(3)
                    Text(ui("恢复作为一次新修改，保留现有历史。其他笔记不会改变。", "Restore as a new edit, retaining history. Other notes stay unchanged."))
                    if preview.entry == nil {
                        TextField(ui("恢复文件名", "Restore filename"), text: $model.restoredPath)
                            .textFieldStyle(.roundedBorder)
                        Text(ui("原笔记已删除。路径被占用时请改名，不会覆盖现有文件。", "The note was deleted. Choose another name if occupied; existing files will not be overwritten."))
                            .font(.caption).foregroundStyle(ink.secondary)
                    }
                    if !model.info.error.isEmpty { Text(model.info.error).foregroundStyle(.orange).font(.caption) }
                    HStack {
                        Spacer()
                        Button(ui("取消", "Cancel")) { model.confirming = false }
                        Button(ui("恢复此笔记", "Restore this note")) { model.restore(flush: flush, completed: restored) }
                            .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                            .disabled(model.info.busy)
                    }
                }
                .padding(20).frame(maxWidth: .infinity)
                .background(ink.paper, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(ink.line) }
                .shadow(color: .black.opacity(0.12), radius: 18, y: 5).padding(12)
            }
        }
        .onChange(of: model.info.root) { selectedChange = nil; selectedCommit = nil }
        .accessibilityIdentifier("folderVersions")
    }
    private var changes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.changes.isEmpty ? ui("没有待提交的修改", "No pending changes") : ui("待提交笔记：", "Pending notes: ") + String(model.changes.count))
                .foregroundStyle(ink.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(model.changes) { change in
                        Button {
                            selectedChange = change.id
                        } label: {
                            HStack(alignment: .top) {
                                Text(change.kind == "added" ? "+" : change.kind == "deleted" ? "−" : "•").monospaced()
                                Text(change.note.path).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(7).background(ink.text.opacity(selectedChange == change.id ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 5))
                        }.buttonStyle(.plain)
                    }
                    if let change = model.changes.first(where: { $0.id == selectedChange }) {
                        Text(ui("正文对比 · + 新增 / − 移除", "Text comparison · + added / − removed"))
                            .font(.caption).foregroundStyle(ink.secondary)
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(comparison.enumerated()), id: \.offset) { _, line in
                                Text(line.prefix + line.text).font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(line.kind > 0 ? Color.green : line.kind < 0 ? Color.red : ink.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                            }
                        }
                        .task(id: change) {
                            let work = Task.detached(priority: .utility) { VersionDiffLine.compare(change.before, change.after) }
                            let lines = await work.value
                            if !Task.isCancelled { comparison = lines }
                        }
                    }
                }.slimScrollContent()
            }
            TextField(ui("提交说明（可选）", "Commit message (optional)"), text: $model.message).textFieldStyle(.roundedBorder)
            Button(ui("提交更改", "Commit changes")) { model.commit(flush: flush) }
                .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                .opacity(model.info.busy || model.changes.isEmpty ? 0.4 : 1)
                .disabled(model.info.busy || model.changes.isEmpty)
        }
    }
    private var history: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.commits.isEmpty { Text(ui("还没有手动提交", "No manual commits yet")).foregroundStyle(ink.secondary) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(model.commits) { commit in
                        Button {
                            selectedCommit = commit.id
                            model.selectCommit(commit.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(commit.message).lineLimit(2)
                                Text(commit.date.formatted(date: .abbreviated, time: .shortened) + " · \(commit.count) " + ui("篇变更", "notes changed"))
                                    .font(.caption2).foregroundStyle(ink.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(7)
                                .background(ink.text.opacity(selectedCommit == commit.id ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 5))
                        }.buttonStyle(.plain)
                    }
                    if model.commits.count >= model.historyLimit {
                        Button(ui("加载更早提交", "Load earlier commits")) { model.loadMoreHistory() }
                    }
                    if let selectedCommit {
                        Divider()
                        ForEach(model.historyNotes) { note in
                            Button(note.path) { model.selectNote(note, commit: selectedCommit, flush: flush) }
                                .buttonStyle(.plain).lineLimit(2).padding(.vertical, 4)
                        }
                    }
                    if let preview = model.preview {
                        textPreview(ui("版本正文", "Version text"), preview.text, color: ink.secondary)
                    }
                }.slimScrollContent()
            }
            Button(ui("恢复此笔记…", "Restore this note…")) { model.confirming = true }
                .disabled(model.preview == nil || model.info.busy)
        }
    }
    private func textPreview(_ title: String, _ text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption).foregroundStyle(color)
            Text(text.isEmpty ? ui("（空白）", "(Empty)") : text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.padding(10).background(ink.paper, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct VersionDiffLine: Equatable {
    let text: String
    let kind: Int
    var prefix: String { kind > 0 ? "+ " : kind < 0 ? "− " : "  " }
    static func compare(_ before: String, _ after: String) -> [Self] {
        let old = before.components(separatedBy: "\n"), new = after.components(separatedBy: "\n")
        // Bound worst-case diff work for unrelated very long documents.
        if old.count + new.count > 6000 {
            var prefix = 0
            while prefix < min(old.count, new.count), old[prefix] == new[prefix] { prefix += 1 }
            var suffix = 0
            while suffix < min(old.count, new.count) - prefix, old[old.count - suffix - 1] == new[new.count - suffix - 1] { suffix += 1 }
            return old.prefix(prefix).map { Self(text: $0, kind: 0) }
                + old[prefix..<(old.count-suffix)].map { Self(text: $0, kind: -1) }
                + new[prefix..<(new.count-suffix)].map { Self(text: $0, kind: 1) }
                + old.suffix(suffix).map { Self(text: $0, kind: 0) }
        }
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var a = 0, b = 0, lines: [Self] = []
        while a < old.count || b < new.count {
            if a < old.count && removed.contains(a) {
                lines.append(Self(text: old[a], kind: -1)); a += 1
            } else if b < new.count && inserted.contains(b) {
                lines.append(Self(text: new[b], kind: 1)); b += 1
            } else if a < old.count && b < new.count {
                lines.append(Self(text: old[a], kind: 0)); a += 1; b += 1
            } else { break }
        }
        return lines
    }
}
