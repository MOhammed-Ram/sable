import Foundation

public struct SearchOptions: Equatable, Sendable {
    public var caseSensitive: Bool = false
    public var wholeWord: Bool = false
    public var useRegex: Bool = false

    public init(caseSensitive: Bool = false, wholeWord: Bool = false, useRegex: Bool = false) {
        self.caseSensitive = caseSensitive
        self.wholeWord = wholeWord
        self.useRegex = useRegex
    }
}

public struct DocumentSearchMatch: Identifiable, Equatable, Sendable {
    public let id: String
    public let range: NSRange
    public let line: Int
    public let column: Int
    public let linePreview: String

    public init(range: NSRange, line: Int, column: Int, linePreview: String) {
        self.id = "\(range.location)-\(range.length)"
        self.range = range
        self.line = line
        self.column = column
        self.linePreview = linePreview
    }
}

public struct WorkspaceFileSearchResult: Identifiable, Equatable, Sendable {
    public let id: URL
    public let fileURL: URL
    public let relativePath: String
    public let matches: [DocumentSearchMatch]

    public init(fileURL: URL, relativePath: String, matches: [DocumentSearchMatch]) {
        self.id = fileURL
        self.fileURL = fileURL
        self.relativePath = relativePath
        self.matches = matches
    }
}

public struct DocumentSymbol: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let kind: String
    public let line: Int

    public init(name: String, kind: String, line: Int) {
        self.id = "\(line):\(name)"
        self.name = name
        self.kind = kind
        self.line = line
    }
}

public enum SearchEngine {

    public static func buildRegex(query: String, options: SearchOptions) -> NSRegularExpression? {
        guard !query.isEmpty else { return nil }
        var pattern = options.useRegex ? query : NSRegularExpression.escapedPattern(for: query)
        if options.wholeWord {
            pattern = "\\b(?:\(pattern))\\b"
        }
        var regexOpts: NSRegularExpression.Options = [.anchorsMatchLines]
        if !options.caseSensitive {
            regexOpts.insert(.caseInsensitive)
        }
        return try? NSRegularExpression(pattern: pattern, options: regexOpts)
    }

    public static func findMatches(in text: String, query: String, options: SearchOptions) -> [DocumentSearchMatch] {
        guard let regex = buildRegex(query: query, options: options), !text.isEmpty else { return [] }
        let ns = text as NSString
        let rawMatches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard !rawMatches.isEmpty else { return [] }

        // Precompute newline offsets for O(log N) line lookup
        var lineStarts: [Int] = [0]
        for i in 0..<ns.length where ns.character(at: i) == 10 {
            lineStarts.append(i + 1)
        }

        return rawMatches.compactMap { m -> DocumentSearchMatch? in
            guard m.range.length > 0 else { return nil }
            let lineIdx = lineIndex(for: m.range.location, lineStarts: lineStarts)
            let lineStart = lineStarts[lineIdx]
            let col = (m.range.location - lineStart) + 1
            let lineRange = ns.lineRange(for: NSRange(location: lineStart, length: 0))
            let preview = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
            return DocumentSearchMatch(range: m.range, line: lineIdx + 1, column: col, linePreview: preview)
        }
    }

    public static func replaceAll(in text: String, query: String, replacement: String, options: SearchOptions) -> (text: String, count: Int) {
        guard let regex = buildRegex(query: query, options: options) else { return (text, 0) }
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: text, options: [], range: fullRange)
        guard !matches.isEmpty else { return (text, 0) }

        let template = options.useRegex
            ? replacement
            : NSRegularExpression.escapedTemplate(for: replacement)
        let replaced = regex.stringByReplacingMatches(in: text, options: [], range: fullRange, withTemplate: template)
        return (replaced, matches.count)
    }

    public static func searchWorkspace(
        rootURL: URL,
        files: [URL],
        query: String,
        options: SearchOptions,
        fileFilter: String = "",
        maxResultsPerFile: Int = 50,
        maxFiles: Int = 200
    ) -> [WorkspaceFileSearchResult] {
        guard let regex = buildRegex(query: query, options: options) else { return [] }
        let filterTrimmed = fileFilter.trimmingCharacters(in: .whitespaces).lowercased()
        let rootPath = rootURL.path

        var results: [WorkspaceFileSearchResult] = []
        for fileURL in files {
            if results.count >= maxFiles { break }

            let relPath = fileURL.path.hasPrefix(rootPath)
                ? String(fileURL.path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                : fileURL.lastPathComponent

            if !filterTrimmed.isEmpty && !relPath.lowercased().contains(filterTrimmed) {
                continue
            }

            // Skip large or binary files (> 1.5 MB)
            if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 1_500_000 {
                continue
            }

            guard let data = try? Data(contentsOf: fileURL),
                  !data.prefix(512).contains(0), // quick binary skip
                  let text = String(data: data, encoding: .utf8) else {
                continue
            }

            let ns = text as NSString
            let rawMatches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
            guard !rawMatches.isEmpty else { continue }

            var lineStarts: [Int] = [0]
            for i in 0..<ns.length where ns.character(at: i) == 10 {
                lineStarts.append(i + 1)
            }

            var docMatches: [DocumentSearchMatch] = []
            for m in rawMatches.prefix(maxResultsPerFile) where m.range.length > 0 {
                let lineIdx = lineIndex(for: m.range.location, lineStarts: lineStarts)
                let lineStart = lineStarts[lineIdx]
                let col = (m.range.location - lineStart) + 1
                let lineRange = ns.lineRange(for: NSRange(location: lineStart, length: 0))
                let preview = ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
                docMatches.append(DocumentSearchMatch(range: m.range, line: lineIdx + 1, column: col, linePreview: preview))
            }

            if !docMatches.isEmpty {
                results.append(WorkspaceFileSearchResult(fileURL: fileURL, relativePath: relPath, matches: docMatches))
            }
        }
        return results
    }

    /// Lightweight symbol extraction for Sublime Goto Anything (`@symbol`).
    public static func extractSymbols(in text: String, language: SyntaxLanguage) -> [DocumentSymbol] {
        let patterns: [(String, String)] = {
            switch language {
            case .swift:
                return [
                    ("^\\s*(?:public |private |internal |fileprivate |open |final |static )*(?:class|struct|enum|protocol|actor|extension)\\s+([A-Za-z_][A-Za-z0-9_]*)", "type"),
                    ("^\\s*(?:public |private |internal |fileprivate |open |static |override |mutating |class )*func\\s+([A-Za-z_][A-Za-z0-9_]*)", "func")
                ]
            case .javascript, .typescript:
                return [
                    ("^\\s*(?:export\\s+)?(?:default\\s+)?(?:abstract\\s+)?(?:class|interface|type|enum)\\s+([A-Za-z_$][A-Za-z0-9_$]*)", "type"),
                    ("^\\s*(?:export\\s+)?(?:async\\s+)?function\\s+([A-Za-z_$][A-Za-z0-9_$]*)", "func"),
                    ("^\\s*(?:export\\s+)?(?:const|let)\\s+([A-Za-z_$][A-Za-z0-9_$]*)\\s*=\\s*(?:async\\s*)?(?:\\([^)]*\\)|[A-Za-z_$][A-Za-z0-9_$]*)\\s*=>", "func")
                ]
            case .python:
                return [
                    ("^\\s*class\\s+([A-Za-z_][A-Za-z0-9_]*)", "class"),
                    ("^\\s*(?:async\\s+)?def\\s+([A-Za-z_][A-Za-z0-9_]*)", "def")
                ]
            case .rust:
                return [
                    ("^\\s*(?:pub\\s+)?(?:struct|enum|trait)\\s+([A-Za-z_][A-Za-z0-9_]*)", "type"),
                    ("^\\s*(?:pub\\s+)?(?:async\\s+)?fn\\s+([A-Za-z_][A-Za-z0-9_]*)", "fn")
                ]
            case .go:
                return [
                    ("^\\s*type\\s+([A-Za-z_][A-Za-z0-9_]*)", "type"),
                    ("^\\s*func\\s+(?:\\([^)]*\\)\\s*)?([A-Za-z_][A-Za-z0-9_]*)", "func")
                ]
            case .markdown:
                return [
                    ("^(#{1,4})\\s+(.+)$", "heading")
                ]
            default:
                return [
                    ("^\\s*(?:class|struct|func|function|def|fn)\\s+([A-Za-z_][A-Za-z0-9_]*)", "symbol")
                ]
            }
        }()

        let lines = text.components(separatedBy: "\n")
        var symbols: [DocumentSymbol] = []
        let compiled = patterns.compactMap { p, kind -> (NSRegularExpression, String)? in
            guard let r = try? NSRegularExpression(pattern: p) else { return nil }
            return (r, kind)
        }

        for (index, line) in lines.enumerated() {
            let nsLine = line as NSString
            let full = NSRange(location: 0, length: nsLine.length)
            for (regex, kind) in compiled {
                if let m = regex.firstMatch(in: line, range: full) {
                    let groupIdx = kind == "heading" && m.numberOfRanges > 2 ? 2 : 1
                    guard groupIdx < m.numberOfRanges else { continue }
                    let r = m.range(at: groupIdx)
                    if r.location != NSNotFound {
                        let name = nsLine.substring(with: r).trimmingCharacters(in: .whitespaces)
                        symbols.append(DocumentSymbol(name: name, kind: kind, line: index + 1))
                        break
                    }
                }
            }
        }
        return symbols
    }

    private static func lineIndex(for offset: Int, lineStarts: [Int]) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if lineStarts[mid] <= offset {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return max(0, high)
    }
}
