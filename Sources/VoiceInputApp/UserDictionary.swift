import Foundation
import OSLog

package struct DictionaryEntry: Codable, Equatable {
    package var source: String
    package var replacement: String

    package init(source: String, replacement: String) {
        self.source = source
        self.replacement = replacement
    }

    var normalized: Self {
        Self(
            source: source.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping,
            replacement: replacement.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        )
    }
}

package struct UserDictionary {
    private struct Rule {
        let source: String
        let replacement: String
        let needsLeftBoundary: Bool
        let needsRightBoundary: Bool
    }

    private let rules: [Character: [Rule]]

    package init(_ contents: String) {
        self.init(entries: Self.legacyEntries(contents))
    }

    package init(entries: [DictionaryEntry]) {
        var seen: Set<String> = []
        let ordered = entries.map(\.normalized).compactMap { entry -> Rule? in
            guard let first = entry.source.first, let last = entry.source.last, !entry.replacement.isEmpty,
                  seen.insert(entry.source).inserted else { return nil }
            return Rule(source: entry.source, replacement: entry.replacement,
                        needsLeftBoundary: Self.isASCIIWord(first), needsRightBoundary: Self.isASCIIWord(last))
        }.sorted { $0.source.count > $1.source.count }
        rules = Dictionary(grouping: ordered) { $0.source.first! }
    }

    static func legacyEntries(_ contents: String) -> [DictionaryEntry] {
        var seen: Set<String> = []
        let trimming = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}"))
        return contents.split(whereSeparator: \.isNewline).compactMap {
            let line = $0.trimmingCharacters(in: trimming)
            guard !line.hasPrefix("#"),
                  let separator = line.range(of: "\t") ?? line.range(of: "　+| {2,}", options: .regularExpression)
            else { return nil }
            let entry = DictionaryEntry(source: String(line[..<separator.lowerBound]),
                                        replacement: String(line[separator.upperBound...])).normalized
            guard !entry.source.isEmpty, !entry.replacement.isEmpty, seen.insert(entry.source).inserted else { return nil }
            return entry
        }
    }

    package func apply(to text: String) -> String {
        let text = text.precomposedStringWithCanonicalMapping
        guard !rules.isEmpty else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            var matched = false
            for rule in rules[text[index]] ?? [] {
                if rule.needsLeftBoundary && index > text.startIndex && Self.isASCIIWord(text[text.index(before: index)]) {
                    continue
                }
                guard let range = text.range(of: rule.source, options: [.literal, .anchored], range: index..<text.endIndex)
                else { continue }
                if rule.needsRightBoundary && range.upperBound < text.endIndex && Self.isASCIIWord(text[range.upperBound]) {
                    continue
                }
                result += rule.replacement
                index = range.upperBound
                matched = true
                break
            }
            if !matched {
                result.append(text[index])
                text.formIndex(after: &index)
            }
        }
        return result
    }

    private static func isASCIIWord(_ character: Character) -> Bool {
        guard let code = character.asciiValue else { return false }
        return (48...57).contains(code) || (65...90).contains(code) || (97...122).contains(code) || code == 95
    }

    @MainActor
    static func applySavedRules(to text: String) -> String {
        do {
            let entries = try DictionaryStore().load()
            return entries.isEmpty ? text : UserDictionary(entries: entries).apply(to: text)
        } catch {
            Logger(subsystem: "local.voiceinput", category: "dictionary").warning("Unable to read the user dictionary")
            return text
        }
    }

}
