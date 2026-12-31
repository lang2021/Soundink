import SwiftUI

struct VersionControlState: Encodable, Equatable {
    var root = ""
    var enabled = false
    var initialized = false
    var count = 0
    var busy = false
    var error = ""
}

@MainActor final class FolderVersionModel: ObservableObject {
    @Published var info = VersionControlState()
    @Published var showing = false
    @Published var changes: [FolderVersions.Change] = []
    @Published var commits: [FolderVersions.Commit] = []
    @Published var historyNotes: [FolderVersions.Note] = []
    @Published var preview: FolderVersions.Restore?
    @Published var message = ""
    @Published private(set) var historyLimit = 100
    @Published var confirming = false
    @Published var restoredPath = ""
    private var library: FolderVersions.Library?
    private var epoch = UUID()
    private var selectionEpoch = UUID()
    private var ignored: [String] = []

    func refresh(root: URL, ignoring: [String]) async {
        let path = FolderVersions.canonical(root).path
        if path != info.root {
            epoch = UUID(); selectionEpoch = UUID(); info = VersionControlState(root: path)
            changes = []; commits = []; historyNotes = []; preview = nil; confirming = false
            library = nil; message = ""; historyLimit = 100
        }
        ignored = ignoring
        guard !info.busy else { return }
        let token = UUID(); epoch = token
        let details = showing, limit = historyLimit
        let work = Task.detached(priority: .utility) {
            let root = URL(fileURLWithPath: path)
            return (try FolderVersions.library(root), Result { try FolderVersions.status(root, ignoring: ignoring, details: details, historyLimit: limit) })
        }
        do {
            let result = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
            guard epoch == token, !Task.isCancelled else { return }
            library = result.0
            info = VersionControlState(root: path, enabled: result.0.enabled, initialized: result.0.initialized)
            switch result.1 {
            case .success(let status):
                changes = status.changes; commits = status.commits; info.count = status.changes.count
            case .failure(let error): info.error = error.localizedDescription
            }
            if !info.enabled { selectionEpoch = UUID(); historyLimit = 100; showing = false; preview = nil; confirming = false }
        } catch {
            guard epoch == token, !Task.isCancelled else { return }
            info.error = error.localizedDescription
        }
    }
    private func run(_ operation: @escaping (URL, [String]) throws -> String?, completed: @escaping (String?) -> Void = { _ in }) {
        guard !info.busy, !info.root.isEmpty else { return }
        let path = info.root, ignored = ignored, token = UUID()
        epoch = token; selectionEpoch = UUID(); info.busy = true; info.error = ""
        Task {
            do {
                let result = try await Task.detached(priority: .utility) { try operation(URL(fileURLWithPath: path), ignored) }.value
                guard epoch == token else { return }
                info.busy = false; completed(result)
                await refresh(root: URL(fileURLWithPath: path), ignoring: ignored)
            } catch {
                guard epoch == token else { return }
                info.busy = false; info.error = error.localizedDescription
            }
        }
    }
    func enable(_ enabled: Bool) { run { root, _ in _ = try FolderVersions.enable(enabled, in: root); return nil } }
    func initialize() { run { root, _ in _ = try FolderVersions.initialize(root); return nil } }
    func loadMoreHistory() {
        guard !info.busy, showing else { return }
        historyLimit += 100
        let path = info.root, ignored = ignored, token = epoch
        Task {
            guard epoch == token, info.root == path, showing else { return }
            await refresh(root: URL(fileURLWithPath: path), ignoring: ignored)
        }
    }
    func close() {
        selectionEpoch = UUID(); historyLimit = 100; showing = false; preview = nil; historyNotes = []; commits = []; confirming = false
        changes = changes.map { .init(note: $0.note, kind: $0.kind, before: "", after: "") }
    }
    func open(commit: Bool = false) {
        guard info.enabled else { return }
        showing = true
        if commit { message = "" }
    }
    func commit(flush: () -> Bool) {
        guard info.enabled, info.initialized, !info.busy else { return }
        guard flush() else { info.error = InterfaceLanguage.current("请先完成当前输入并保存正文。", "Finish the current input and save the note first."); return }
        let description = message
        run({ root, ignored in
            try FolderVersions.commit(FolderVersions.capture(root, ignoring: ignored), message: description)
        }, completed: { [weak self] _ in self?.message = "" })
    }
    func selectCommit(_ id: String) {
        guard !info.busy, let library, commits.contains(where: { $0.id == id }) else { return }
        preview = nil; historyNotes = []; confirming = false
        let token = UUID(); selectionEpoch = token
        Task {
            do {
                let notes = try await Task.detached(priority: .utility) { try FolderVersions.notes(in: id, library: library) }.value
                guard selectionEpoch == token else { return }
                historyNotes = notes
            } catch { if selectionEpoch == token { info.error = error.localizedDescription } }
        }
    }
    func selectNote(_ note: FolderVersions.Note, commit: String, flush: () -> Bool) {
        guard let library, !info.busy, flush() else { return }
        preview = nil; confirming = false
        let token = UUID(); selectionEpoch = token
        Task {
            do {
                let proposal = try await Task.detached(priority: .utility) { try FolderVersions.prepareRestore(note, commit: commit, library: library) }.value
                guard selectionEpoch == token else { return }
                preview = proposal; restoredPath = proposal.suggestedPath
            } catch { if selectionEpoch == token { info.error = error.localizedDescription } }
        }
    }
    func restore(flush: () -> Bool, completed: @escaping (String) -> Void) {
        guard let preview, flush() else { return }
        let path = restoredPath
        run({ _, _ in try FolderVersions.restore(preview, newPath: path) }, completed: { [weak self] id in
            self?.confirming = false; self?.preview = nil
            if let id { completed(id) }
        })
    }
}
