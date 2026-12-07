import Foundation

public struct FoldableRegion: Equatable, Hashable, Sendable {
    public let startLine: Int        // 1-based line number of header line (kept visible)
    public let endLine: Int          // 1-based last line of block
    public let hiddenCharRange: NSRange // UTF-16 character range hidden when folded (starts right before '\n' of startLine)

    public var foldedLineCount: Int {
        max(0, endLine - startLine)
    }
}

public enum CodeFoldingEngine {

    /// Detects foldable regions via brace matching (`{ ... }`, `[ ... ]`) and indentation blocks
    /// (Python, YAML, Markdown headings, etc.).
    public static func detectRegions(in text: String, language: SyntaxLanguage) -> [FoldableRegion] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }

        // Build line metadata (1-based index, range, trimmed text, leading indent)
        struct LineInfo {
            let number: Int
            let range: NSRange // includes trailing \n if present
            let contentEnd: Int // excludes trailing \n
            let indent: Int
            let trimmed: String
            let isBlank: Bool
        }

        var lines: [LineInfo] = []
        var pos = 0
        var lineNum = 1
        while pos < ns.length {
            let lr = ns.lineRange(for: NSRange(location: pos, length: 0))
            var contentEnd = lr.location + lr.length
            if contentEnd > lr.location && ns.character(at: contentEnd - 1) == 10 {
                contentEnd -= 1
            }
            let str = ns.substring(with: NSRange(location: lr.location, length: contentEnd - lr.location))
            let trimmed = str.trimmingCharacters(in: .whitespaces)
            var indent = 0
            for ch in str {
                if ch == " " { indent += 1 }
                else if ch == "\t" { indent += 4 }
                else { break }
            }
            lines.append(LineInfo(
                number: lineNum,
                range: lr,
                contentEnd: contentEnd,
                indent: indent,
                trimmed: trimmed,
                isBlank: trimmed.isEmpty
            ))
            pos = lr.location + lr.length
            lineNum += 1
        }

        guard lines.count >= 2 else { return [] }

        var byStartLine: [Int: FoldableRegion] = [:]

        // 1. Markdown heading folding
        if language == .markdown {
            for i in 0..<lines.count {
                let t = lines[i].trimmed
                guard t.hasPrefix("#") else { continue }
                let level = t.prefix(while: { $0 == "#" }).count
                guard level >= 1 && level <= 6 else { continue }
                var endIdx = lines.count - 1
                for j in (i + 1)..<lines.count {
                    let jt = lines[j].trimmed
                    if jt.hasPrefix("#") {
                        let nextLevel = jt.prefix(while: { $0 == "#" }).count
                        if nextLevel <= level {
                            endIdx = j - 1
                            break
                        }
                    }
                }
                while endIdx > i && lines[endIdx].isBlank { endIdx -= 1 }
                if endIdx > i {
                    let hideStart = lines[i].contentEnd
                    let hideEnd = lines[endIdx].contentEnd
                    if hideEnd > hideStart {
                        byStartLine[lines[i].number] = FoldableRegion(
                            startLine: lines[i].number,
                            endLine: lines[endIdx].number,
                            hiddenCharRange: NSRange(location: hideStart, length: hideEnd - hideStart)
                        )
                    }
                }
            }
            return byStartLine.values.sorted { $0.startLine < $1.startLine }
        }

        // 2. Indentation-based folding (great for Swift/JS/JSON/Python/YAML alike!)
        for i in 0..<(lines.count - 1) {
            let cur = lines[i]
            if cur.isBlank { continue }

            // Find next non-blank line
            var nextIdx = i + 1
            while nextIdx < lines.count && lines[nextIdx].isBlank {
                nextIdx += 1
            }
            guard nextIdx < lines.count else { continue }

            let nextLine = lines[nextIdx]
            guard nextLine.indent > cur.indent else { continue }

            // Walk forward while lines stay more indented than `cur`
            var endIdx = nextIdx
            var scan = nextIdx + 1
            while scan < lines.count {
                if lines[scan].isBlank {
                    scan += 1
                    continue
                }
                if lines[scan].indent > cur.indent {
                    endIdx = scan
                    scan += 1
                } else {
                    // Include a matching closing brace/bracket line at the same indent level
                    let t = lines[scan].trimmed
                    if lines[scan].indent == cur.indent && (t.hasPrefix("}") || t.hasPrefix("]") || t.hasPrefix(")")) {
                        endIdx = scan
                    }
                    break
                }
            }

            if endIdx > i {
                let hideStart = cur.contentEnd
                let hideEnd = lines[endIdx].contentEnd
                if hideEnd > hideStart {
                    byStartLine[cur.number] = FoldableRegion(
                        startLine: cur.number,
                        endLine: lines[endIdx].number,
                        hiddenCharRange: NSRange(location: hideStart, length: hideEnd - hideStart)
                    )
                }
            }
        }

        return byStartLine.values.sorted { $0.startLine < $1.startLine }
    }
}
