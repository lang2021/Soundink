import Foundation

struct PersonalTerm: Codable, Identifiable, Equatable {
    var id = UUID()
    var term = ""
    var aliases: [String] = []
    var context: [String] = []
    var avoid: [String] = []
    var enabled = true
}

extension PersonalTerm {
    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        term = try row.decode(String.self, forKey: .term)
        id = try row.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        aliases = try row.decodeIfPresent([String].self, forKey: .aliases) ?? []
        context = try row.decodeIfPresent([String].self, forKey: .context) ?? []
        avoid = try row.decodeIfPresent([String].self, forKey: .avoid) ?? []
        enabled = try row.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

struct Correction: Codable, Identifiable, Equatable {
    var id = UUID()
    let date: Date
    let before: String
    let after: String

    // Keep surrounding context for short differences. A one-character diff
    // rarely makes a safe global replacement.
    var draft: PersonalTerm {
        let left = zip(before, after).prefix { $0 == $1 }.count
        let right = zip(before.dropFirst(left).reversed(), after.dropFirst(left).reversed()).prefix { $0 == $1 }.count
        func excerpt(_ text: String) -> String {
            if text.count <= 80 { return text }
            let start = max(0, left - 10)
            let end = min(text.count, text.count - right + 10)
            guard end - start <= 80 else { return "" }
            return String(text.dropFirst(start).prefix(end - start))
        }
        let old = excerpt(before)
        return PersonalTerm(term: excerpt(after), aliases: old.isEmpty ? [] : [old])
    }
}

struct PersonalDictionary: Codable, Equatable {
    var words: [PersonalTerm] = []
    var history: [Correction] = []
    var automatic = true
    var remember = true
    static let home = Entry.home.appending(path: "Library/Application Support/Soundink")
    static var file: URL {
        let folder = ProcessInfo.processInfo.environment["SOUNDCANVAS_DIR"].map { URL(fileURLWithPath: $0) } ?? home
        return folder.appending(path: "glossary.json")
    }

    static func load(from file: URL = file) throws -> Self {
        guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    }

    func save(to file: URL = file) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    mutating func put(_ word: PersonalTerm) throws {
        let ui = InterfaceLanguage.current
        let keys = [word.term] + word.aliases
        let all = keys + word.context + word.avoid
        guard all.count <= 100, all.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            $0.count <= 80 && !$0.contains(where: \.isNewline) && !$0.contains("<|") }) else {
            throw Failure(ui("请填写标准写法，每项不超过 80 字。", "Enter a preferred term. Each item may have up to 80 characters."))
        }
        func key(_ s: String) -> String { s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let names = Set(keys.map(key))
        guard names.count == keys.count, !words.contains(where: {
            $0.id != word.id && !names.isDisjoint(with: ([$0.term] + $0.aliases).map(key))
        }) else { throw Failure(ui("标准写法或别名重复，请编辑已有词条。", "Term or alias already used. Edit the existing entry.")) }
        if let i = words.firstIndex(where: { $0.id == word.id }) { words[i] = word }
        else { words.insert(word, at: 0) }
    }

    mutating func record(_ changes: [ProofChange], now: Date = Date()) {
        guard remember else { return }
        history = Array((changes.map { Correction(date: now, before: $0.original, after: $0.suggestion) } + history).prefix(100))
    }
}

struct ProofChange: Codable, Identifiable {
    let offset: Int
    let original: String
    let suggestion: String
    let reason: String
    var id: Int { offset }
}

struct ProofResult: Codable {
    let items: [ProofChange]
    let blocked: Int

    // Python counts Unicode scalars. Keep the exact original bytes between edits.
    static func applying(_ changes: [ProofChange], to text: String) throws -> String {
        let scalars = text.unicodeScalars
        var last = scalars.startIndex, position = 0, result = ""
        for item in changes {
            guard item.offset >= position, !item.original.isEmpty,
                  !item.suggestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !item.suggestion.contains(where: \.isNewline),
                  let start = scalars.index(last, offsetBy: item.offset - position, limitedBy: scalars.endIndex),
                  let end = scalars.index(start, offsetBy: item.original.unicodeScalars.count, limitedBy: scalars.endIndex),
                  scalars[start..<end].elementsEqual(item.original.unicodeScalars) else {
                throw Failure(InterfaceLanguage.current("原文与校对结果不匹配。", "The review no longer matches the source."))
            }
            result += String(scalars[last..<start]) + item.suggestion
            last = end
            position = item.offset + item.original.unicodeScalars.count
        }
        return result + String(scalars[last...])
    }
}

final class LocalProof: @unchecked Sendable {
    private let task = Process()
    private let lock = NSLock()
    private var cancelled = false
    private static let root = PersonalDictionary.home.appending(path: "Refiner")
    static let python = root.appending(path: "runtime/bin/python")
    static let model = root.appending(path: "model")
    static var ready: Bool {
        FileManager.default.isExecutableFile(atPath: python.path) &&
        FileManager.default.isReadableFile(atPath: model.appending(path: "model.safetensors").path)
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            if task.isRunning { task.terminate() }
        }
    }

    private struct Request: Encodable {
        let text: String
        let start: Int
        let words: [PersonalTerm]
    }

    func run(_ text: String, start: Int, words: [PersonalTerm],
             script: URL? = Bundle.main.url(forResource: "refine", withExtension: "py")) throws -> ProofResult {
        let ui = InterfaceLanguage.current
        guard Self.ready, let script else {
            throw Failure(ui("未安装校对模型，请检查个人术语库设置。", "Local model unavailable. Check Glossary settings."))
        }
        let input = try JSONEncoder().encode(Request(text: text, start: start, words: words.filter(\.enabled)))
        let stdin = Pipe(), stdout = Pipe()
        task.executableURL = Self.python
        task.arguments = ["-I", "-B", script.path, Self.model.path]
        task.standardInput = stdin
        task.standardOutput = stdout
        task.standardError = FileHandle.nullDevice
        try lock.withLock {
            if cancelled { throw CancellationError() }
            try task.run()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 300) { [weak self] in self?.cancel() }
        defer { if task.isRunning { cancel() } }
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try stdin.fileHandleForWriting.write(contentsOf: input)
        try stdin.fileHandleForWriting.close()
        let output = try stdout.fileHandleForReading.readToEnd() ?? Data()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let result = try? JSONDecoder().decode(ProofResult.self, from: output)
        else { throw Failure(ui("本地校对失败或超时，已保留原文。", "Local review failed or timed out. Original retained.")) }
        _ = try ProofResult.applying(result.items, to: text)
        return result
    }
}

struct ProofReview: Identifiable {
    let id = UUID()
    let document: DocumentSheet
    let result: ProofResult
}

extension Recorder {
    func updateDictionary(_ change: (inout PersonalDictionary) throws -> Void) throws {
        if let dictionaryError { throw Failure(dictionaryError) }
        var copy = dictionary
        try change(&copy)
        try copy.save()
        if copy.words != dictionary.words || (dictionary.automatic && !copy.automatic) { cancelProof() }
        dictionary = copy
    }

    func cancelProof() {
        proofJob?.cancel()
        proofJob = nil
        review = nil
        proofNotice = ""
    }

    func proofreadLocally(latest: Bool = false) {
        guard state == .idle, quitPhase == .none, !editor.raw, !changedExternally,
              saveEdits(), let doc = editor.document, doc.id == selected?.id else { return }
        cancelProof()
        if let dictionaryError { proofNotice = dictionaryError; return }
        var start = 0
        if latest {
            guard let link = AudioReference.all(in: doc.text).last else { return }
            start = doc.text.unicodeScalars.distance(from: doc.text.startIndex, to: link.block.upperBound)
        }
        let job = LocalProof(), words = dictionary.words, offset = start
        proofJob = job
        Task {
            do {
                let result = try await Task.detached(priority: .utility) {
                    try job.run(doc.text, start: offset, words: words)
                }.value
                guard proofJob === job else { return }
                proofJob = nil
                guard editor.document?.text == doc.text, !editor.dirty else { return }
                if result.items.isEmpty {
                    proofNotice = result.blocked > 0
                        ? InterfaceLanguage.current("建议未通过保护检查，原稿已保留。", "Suggestions rejected. Original retained.")
                        : InterfaceLanguage.current("没有可用建议。仅检查中文纯文本段落。", "No suggestions. Only plain Chinese paragraphs are checked.")
                } else { review = ProofReview(document: doc, result: result) }
            } catch {
                guard proofJob === job else { return }
                proofJob = nil
                proofNotice = error.localizedDescription
            }
        }
    }

    func accept(_ proposal: ProofReview, selectedIDs: Set<Int>) throws {
        let doc = proposal.document
        let changes = proposal.result.items.filter { selectedIDs.contains($0.id) }
        guard review?.id == proposal.id, !changes.isEmpty, !editor.dirty, !changedExternally,
              editor.document?.text == doc.text, editor.document?.base.id == doc.base.id,
              state == .idle, saveEdits(), review?.id == proposal.id else {
            throw Failure(InterfaceLanguage.current("稿件有变动，请重新校对。", "The document changed. Run review again."))
        }
        let updated = try ProofResult.applying(changes, to: doc.text)
        try doc.entry.revise(updated, basedOn: doc.base, expected: doc.text, action: "本地校对")
        cancelProof()
        refresh(doc.id)
        markProofSaved()
        if dictionary.remember {
            do { try updateDictionary { $0.record(changes) } }
            catch { message = error.localizedDescription }
        }
    }
}
