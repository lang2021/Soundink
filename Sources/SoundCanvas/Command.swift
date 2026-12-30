import Foundation

enum Command {
    static let help = """
    soundcanvas history-migrate
    soundcanvas list
    soundcanvas read <id> [--raw]
    soundcanvas transcribe <id>
    soundcanvas correct <id>    # 通过 Codex 发送正文进行校对
    """

    static func execute(_ args: [String]) throws {
        if args == ["--help"] || args == ["help"] {
            print(help)
            return
        }
        if args == ["history-migrate"] {
            let count = try GitHistory.migrateLibrary(Entry.root)
            try GitHistory.compact()
            print("Migrated history groups: \(count)")
            return
        }
        let entries = try Entry.list()
        if args == ["list"] {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try encoder.encode(entries), as: UTF8.self))
            return
        }
        guard args.count >= 2, let entry = entries.first(where: { $0.id == args[1] }) else {
            throw Failure("请检查日记 ID 和参数\n" + help)
        }
        switch (args[0], Array(args.dropFirst(2))) {
        case ("read", []):
            print(try entry.read(), terminator: "")
        case ("read", ["--raw"]):
            print(try entry.read(raw: true), terminator: "")
        case ("transcribe", []):
            guard entry.status == "audio" else { throw Failure("已有原稿") }
            try entry.transcribe()
            print(entry.original.path)
        case ("correct", []):
            guard entry.status == "transcribed" else { throw Failure("需要一份尚未校对的原稿") }
            try entry.proofread()
            print(entry.corrected.path)
        default:
            throw Failure(help)
        }
    }
}
