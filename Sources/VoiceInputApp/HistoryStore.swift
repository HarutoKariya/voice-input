import Foundation

package enum HistoryRetention: String, CaseIterable {
    case week, month, forever

    var title: String {
        switch self {
        case .week: "7日"
        case .month: "30日"
        case .forever: "無期限"
        }
    }

    func cutoff(from now: Date) -> Date? {
        switch self {
        case .week: now.addingTimeInterval(-7 * 86_400)
        case .month: now.addingTimeInterval(-30 * 86_400)
        case .forever: nil
        }
    }
}

package struct HistoryEntry: Codable, Equatable {
    package let id: UUID
    package let date: Date
    package let appName: String?
    package let text: String
}

@MainActor package final class HistoryStore {
    private let file: URL

    package init(file: URL = URL.applicationSupportDirectory.appending(path: "VoiceInput/History/history.json")) {
        self.file = file
    }

    package func entries(retention: HistoryRetention, now: Date = .now) throws -> [HistoryEntry] {
        let entries = try load()
        let kept = retained(entries, retention: retention, now: now)
        if kept.count < entries.count { try save(kept) }
        return kept
    }

    package func record(_ text: String, appName: String?, enabled: Bool,
                        retention: HistoryRetention, now: Date = .now) throws {
        guard enabled, !text.isEmpty else { return }
        var entries = retained(try load(), retention: retention, now: now)
        entries.insert(HistoryEntry(id: UUID(), date: now, appName: appName, text: text), at: 0)
        try save(entries)
    }

    package func delete(id: UUID) throws {
        var entries = try load()
        let previousCount = entries.count
        entries.removeAll { $0.id == id }
        if entries.count != previousCount { try save(entries) }
    }

    package func clear() throws {
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            // Already empty.
        }
    }

    package static func search(_ query: String, in entries: [HistoryEntry]) -> [HistoryEntry] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        return entries.filter {
            $0.text.localizedCaseInsensitiveContains(query) ||
                $0.appName?.localizedCaseInsensitiveContains(query) == true
        }
    }

    private func retained(_ entries: [HistoryEntry], retention: HistoryRetention, now: Date) -> [HistoryEntry] {
        guard let cutoff = retention.cutoff(from: now) else { return entries }
        return entries.filter { $0.date >= cutoff }
    }

    private func load() throws -> [HistoryEntry] {
        do {
            return try JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    private func save(_ entries: [HistoryEntry]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }
}
