import Foundation

public struct SnippetItem: Codable, Equatable, Sendable {
    public let trigger: String
    public let title: String
    public let body: String
    public let languages: [String]? // nil or empty = all languages
}

public struct CompletionCandidate: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case snippet = "snippet"
        case keyword = "keyword"
        case word = "word"
    }

    public let id: String
    public let label: String
    public let detail: String
    public let insertionText: String
    public let kind: Kind
    public let score: Int
}

public enum CompletionEngine {

    public static var userSnippetsURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("Sable", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("snippets.json")
    }

    public static func ensureUserSnippetsFileExists() -> URL {
        let url = userSnippetsURL
        if !FileManager.default.fileExists(atPath: url.path) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(defaultSnippets) {
                try? data.write(to: url, options: .atomic)
            }
        }
        return url
    }

    public static func loadSnippets() -> [SnippetItem] {
        let url = userSnippetsURL
        if let data = try? Data(contentsOf: url),
           let custom = try? JSONDecoder().decode([SnippetItem].self, from: data),
           !custom.isEmpty {
            return custom
        }
        return defaultSnippets
    }

    public static let defaultSnippets: [SnippetItem] = [
        SnippetItem(trigger: "func", title: "Swift function", body: "func name() {\n    \n}", languages: ["Swift"]),
        SnippetItem(trigger: "struct", title: "Swift struct", body: "struct Name {\n    \n}", languages: ["Swift"]),
        SnippetItem(trigger: "guard", title: "Swift guard let", body: "guard let value = optional else { return }", languages: ["Swift"]),
        SnippetItem(trigger: "def", title: "Python function", body: "def name():\n    pass", languages: ["Python"]),
        SnippetItem(trigger: "main", title: "Python main guard", body: "if __name__ == \"__main__\":\n    main()", languages: ["Python"]),
        SnippetItem(trigger: "log", title: "console.log", body: "console.log()", languages: ["JavaScript", "TypeScript"]),
        SnippetItem(trigger: "afn", title: "Async arrow function", body: "const name = async () => {\n    \n}", languages: ["JavaScript", "TypeScript"]),
        SnippetItem(trigger: "for", title: "For loop", body: "for item in items {\n    \n}", languages: ["Swift", "Rust"]),
        SnippetItem(trigger: "todo", title: "TODO comment", body: "// TODO: ", languages: nil),
        SnippetItem(trigger: "fixme", title: "FIXME comment", body: "// FIXME: ", languages: nil)
    ]

    public static func suggestions(
        prefix: String,
        in text: String,
        extraDocumentsText: [String] = [],
        language: SyntaxLanguage,
        limit: Int = 18
    ) -> [CompletionCandidate] {
        guard prefix.count >= 2 else { return [] }
        let lowerPrefix = prefix.lowercased()

        var results: [CompletionCandidate] = []
        var seen = Set<String>()

        // 1. Snippets matching language
        for snip in loadSnippets() {
            if let langs = snip.languages, !langs.isEmpty, !langs.contains(language.rawValue) {
                continue
            }
            if let m = FuzzyMatcher.match(query: prefix, target: snip.trigger) {
                let bonus = snip.trigger.lowercased().hasPrefix(lowerPrefix) ? 80 : 30
                let key = "snip:\(snip.trigger)"
                if seen.insert(key).inserted {
                    results.append(CompletionCandidate(
                        id: key,
                        label: snip.trigger,
                        detail: snip.title,
                        insertionText: snip.body,
                        kind: .snippet,
                        score: m.score + bonus
                    ))
                }
            }
        }

        // 2. Language keywords
        for kw in keywords(for: language) where kw != prefix {
            if let m = FuzzyMatcher.match(query: prefix, target: kw) {
                let bonus = kw.lowercased().hasPrefix(lowerPrefix) ? 45 : 10
                if seen.insert("word:\(kw)").inserted {
                    results.append(CompletionCandidate(
                        id: "kw:\(kw)",
                        label: kw,
                        detail: language.rawValue,
                        insertionText: kw,
                        kind: .keyword,
                        score: m.score + bonus
                    ))
                }
            }
        }

        // 3. Identifiers from active document & other open buffers
        let words = extractIdentifiers(from: text, maxChars: 120_000)
            .union(extraDocumentsText.prefix(4).reduce(into: Set<String>()) { acc, docText in
                acc.formUnion(extractIdentifiers(from: docText, maxChars: 40_000))
            })

        for word in words where word != prefix && word.count >= 2 {
            if let m = FuzzyMatcher.match(query: prefix, target: word) {
                let bonus = word.lowercased().hasPrefix(lowerPrefix) ? 55 : 0
                if seen.insert("word:\(word)").inserted {
                    results.append(CompletionCandidate(
                        id: "word:\(word)",
                        label: word,
                        detail: "identifier",
                        insertionText: word,
                        kind: .word,
                        score: m.score + bonus
                    ))
                }
            }
        }

        results.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.label.count < rhs.label.count
        }
        return Array(results.prefix(limit))
    }

    private static func extractIdentifiers(from text: String, maxChars: Int) -> Set<String> {
        let slice = text.count > maxChars ? String(text.prefix(maxChars)) : text
        var set = Set<String>()
        var current = ""
        for scalar in slice.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" {
                current.unicodeScalars.append(scalar)
            } else {
                if current.count >= 2 && !(current.first?.isNumber ?? false) {
                    set.insert(current)
                }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= 2 && !(current.first?.isNumber ?? false) {
            set.insert(current)
        }
        return set
    }

    private static func keywords(for language: SyntaxLanguage) -> [String] {
        switch language {
        case .swift:
            return ["import", "struct", "class", "enum", "protocol", "extension", "actor", "func", "let", "var", "guard", "return", "switch", "case", "default", "async", "await", "throws", "public", "private", "static", "override", "mutating", "self", "nil", "true", "false"]
        case .javascript, .typescript:
            return ["import", "export", "from", "function", "const", "let", "class", "interface", "type", "return", "async", "await", "try", "catch", "finally", "switch", "case", "default", "true", "false", "null", "undefined", "console"]
        case .python:
            return ["def", "class", "import", "from", "return", "yield", "async", "await", "with", "try", "except", "finally", "raise", "lambda", "True", "False", "None", "self", "print"]
        case .rust:
            return ["fn", "let", "mut", "struct", "enum", "trait", "impl", "pub", "use", "mod", "match", "return", "async", "await", "where", "true", "false"]
        case .go:
            return ["package", "import", "func", "type", "struct", "interface", "return", "defer", "range", "select", "switch", "case", "true", "false", "nil"]
        default:
            return []
        }
    }
}
