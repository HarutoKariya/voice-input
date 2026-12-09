import Darwin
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

    @discardableResult
    package func delete(id: UUID) throws -> HistoryEntry? {
        var entries = try load()
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = entries.remove(at: index)
        try save(entries)
        return removed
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
        let fd = Darwin.open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return [] }
            throw Self.posixError()
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw Self.posixError() }
        // Tighten permissions on files created by older app versions as well.
        if info.st_mode & 0o777 != 0o600 && fchmod(fd, 0o600) != 0 {
            throw Self.posixError()
        }
        return try JSONDecoder().decode([HistoryEntry].self, from: handle.readToEnd() ?? Data())
    }

    private func save(_ entries: [HistoryEntry]) throws {
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(entries)
        // mkstemp opens a new file with owner-only permissions before any text is written.
        var name = directory.appending(path: ".history-XXXXXX").path.utf8CString
        let fd = name.withUnsafeMutableBufferPointer { mkstemp($0.baseAddress!) }
        guard fd >= 0 else { throw Self.posixError() }
        let temporary = name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        defer { _ = unlink(temporary) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.close()
        guard rename(temporary, file.path) == 0 else { throw Self.posixError() }
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
