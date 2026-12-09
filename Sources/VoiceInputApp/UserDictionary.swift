import AppKit
import OSLog

package struct UserDictionary {
    private struct Rule {
        let source: String
        let replacement: String
        let needsLeftBoundary: Bool
        let needsRightBoundary: Bool
    }

    private let rules: [Character: [Rule]]

    package init(_ contents: String) {
        var seen: Set<String> = []
        let ordered = contents.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isNewline).compactMap { line -> Rule? in
            let line = line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            guard !line.hasPrefix("#"), let separator = line.firstIndex(of: "\t") else { return nil }
            let source = line[..<separator].trimmingCharacters(in: .whitespaces)
            let replacement = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            guard let first = source.first, let last = source.last, !replacement.isEmpty,
                  seen.insert(source).inserted else { return nil }
            return Rule(source: source, replacement: replacement,
                        needsLeftBoundary: Self.isASCIIWord(first), needsRightBoundary: Self.isASCIIWord(last))
        }.sorted { $0.source.count > $1.source.count }
        rules = Dictionary(grouping: ordered) { $0.source.first! }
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

    private static var file: URL {
        URL.applicationSupportDirectory.appending(path: "VoiceInput/dictionary.txt")
    }

    static func applySavedRules(to text: String) -> String {
        do {
            let contents = try String(contentsOf: file, encoding: .utf8)
            return UserDictionary(contents).apply(to: text)
        } catch CocoaError.fileReadNoSuchFile {
            return text
        } catch {
            Logger(subsystem: "local.voiceinput", category: "dictionary").warning("Unable to read the user dictionary")
            return text
        }
    }

    @MainActor static func openForEditing() throws {
        let url = file
        let manager = FileManager.default
        if !manager.fileExists(atPath: url.path) {
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let template = """
                # ユーザー辞書（UTF-8）
                # 1行に1件、認識された語と正しい表記をタブで区切ります。
                # 例）ぎっとはぶ	GitHub
                # 先頭が # の行は説明です。保存後、次の文字起こしから反映します。
                # 1〜2文字のひらがななどは他の語の一部にも一致しやすいため、長めの語を登録してください。

                """
            try Data(template.utf8).write(to: url, options: .withoutOverwriting)
        }
        if !NSWorkspace.shared.open(url) { throw CocoaError(.fileReadUnknown) }
    }
}
