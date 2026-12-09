import Foundation
import OSLog

@MainActor package final class DictionaryStore {
    enum InvalidEntry: LocalizedError {
        case empty, duplicate

        var errorDescription: String? {
            switch self {
            case .empty: "各行の両方の欄を入力してください。"
            case .duplicate: "同じ「聞き取られた言葉」が複数の行にあります。"
            }
        }
    }

    private let directory: URL

    package init(directory: URL = URL.applicationSupportDirectory.appending(path: "VoiceInput")) {
        self.directory = directory
    }

    package func load() throws -> [DictionaryEntry] {
        do {
            let data = try Data(contentsOf: directory.appending(path: "dictionary.json"))
            return try JSONDecoder().decode([DictionaryEntry].self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            let contents: String
            do {
                contents = try String(contentsOf: directory.appending(path: "dictionary.txt"), encoding: .utf8)
            } catch CocoaError.fileReadNoSuchFile {
                return []
            }
            let imported = UserDictionary.legacyEntries(contents)
            if !imported.isEmpty {
                do { try save(imported) }
                catch {
                    Logger(subsystem: "local.voiceinput", category: "dictionary").warning("Unable to save migrated dictionary")
                }
            }
            return imported
        }
    }

    package func save(_ entries: [DictionaryEntry]) throws {
        let clean = entries.map(\.normalized)
        guard clean.allSatisfy({ !$0.source.isEmpty && !$0.replacement.isEmpty }) else { throw InvalidEntry.empty }
        guard Set(clean.map(\.source)).count == clean.count else { throw InvalidEntry.duplicate }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(clean).write(to: directory.appending(path: "dictionary.json"), options: .atomic)
    }
}
