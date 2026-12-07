import Foundation

public enum MarkdownColumnAlignment: Equatable, Sendable {
    case leading
    case center
    case trailing
}

public struct MarkdownListItem: Identifiable, Equatable, Sendable {
    public let id: Int
    public let indentLevel: Int
    public let marker: String        // "1." for ordered, "" for unordered
    public let isOrdered: Bool
    public let isChecked: Bool?      // nil = normal item, true/false = task checkbox
    public let text: String
}

public enum MarkdownBlock: Identifiable, Equatable, Sendable {
    case heading(id: Int, level: Int, text: String)
    case paragraph(id: Int, text: String)
    case codeBlock(id: Int, language: String, code: String)
    case quote(id: Int, text: String)
    case list(id: Int, items: [MarkdownListItem])
    case table(id: Int, headers: [String], alignments: [MarkdownColumnAlignment], rows: [[String]])
    case divider(id: Int)

    public var id: Int {
        switch self {
        case .heading(let id, _, _),
             .paragraph(let id, _),
             .codeBlock(let id, _, _),
             .quote(let id, _),
             .list(let id, _),
             .table(let id, _, _, _),
             .divider(let id):
            return id
        }
    }
}

public enum MarkdownParser {

    public static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var nextID = 0
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 1. Fenced code block (``` or ~~~)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = trimmed.hasPrefix("```") ? "```" : "~~~"
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    codeLines.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 }
                blocks.append(.codeBlock(id: nextID, language: lang, code: codeLines.joined(separator: "\n")))
                nextID += 1
                continue
            }

            // 2. Horizontal rule
            if isHorizontalRule(trimmed) {
                blocks.append(.divider(id: nextID))
                nextID += 1
                i += 1
                continue
            }

            // 3. ATX Heading (# ... ######)
            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(id: nextID, level: heading.level, text: heading.text))
                nextID += 1
                i += 1
                continue
            }

            // 4. GFM Table (header line with pipes + delimiter line `| --- | --- |`)
            if i + 1 < lines.count,
               trimmed.contains("|"),
               let alignments = parseTableDelimiterRow(lines[i + 1]) {
                let headers = splitTableCells(line)
                var rows: [[String]] = []
                i += 2
                while i < lines.count {
                    let rowTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") {
                        break
                    }
                    var cells = splitTableCells(lines[i])
                    while cells.count < headers.count { cells.append("") }
                    if cells.count > headers.count { cells = Array(cells.prefix(headers.count)) }
                    rows.append(cells)
                    i += 1
                }
                var normAlign = alignments
                while normAlign.count < headers.count { normAlign.append(.leading) }
                blocks.append(.table(id: nextID, headers: headers, alignments: normAlign, rows: rows))
                nextID += 1
                continue
            }

            // 5. Blockquote (`> ...`)
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(">") {
                        var body = String(t.dropFirst())
                        if body.hasPrefix(" ") { body.removeFirst() }
                        quoteLines.append(body)
                        i += 1
                    } else if !t.isEmpty && !isBlockStarter(lines, at: i) && !quoteLines.isEmpty {
                        quoteLines.append(t)
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.quote(id: nextID, text: quoteLines.joined(separator: "\n")))
                nextID += 1
                continue
            }

            // 6. Ordered, Unordered, or Task List (including wrapped continuation lines!)
            if parseListLine(line) != nil {
                var items: [MarkdownListItem] = []
                var itemID = 0
                while i < lines.count {
                    let curLine = lines[i]
                    let curTrimmed = curLine.trimmingCharacters(in: .whitespaces)
                    if curTrimmed.isEmpty {
                        // Allow single blank line between list items only if next line continues the same list type
                        if i + 1 < lines.count,
                           let nextParsed = parseListLine(lines[i + 1]),
                           let lastItem = items.last,
                           nextParsed.isOrdered == lastItem.isOrdered,
                           (nextParsed.isChecked != nil) == (lastItem.isChecked != nil) {
                            i += 1
                            continue
                        }
                        break
                    }

                    if let parsed = parseListLine(curLine) {
                        var textParts = [parsed.text]
                        i += 1
                        // Gather wrapped continuation lines belonging to this list item
                        while i < lines.count {
                            let nextLine = lines[i]
                            let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                            if nextTrimmed.isEmpty || isBlockStarter(lines, at: i) || parseListLine(nextLine) != nil {
                                break
                            }
                            textParts.append(nextTrimmed)
                            i += 1
                        }
                        items.append(MarkdownListItem(
                            id: itemID,
                            indentLevel: parsed.indentLevel,
                            marker: parsed.marker,
                            isOrdered: parsed.isOrdered,
                            isChecked: parsed.isChecked,
                            text: textParts.joined(separator: " ")
                        ))
                        itemID += 1
                    } else {
                        break
                    }
                }
                if !items.isEmpty {
                    blocks.append(.list(id: nextID, items: items))
                    nextID += 1
                    continue
                }
            }

            // 7. Paragraph (stops cleanly before any heading, table, list, fence, quote, or divider)
            var paraLines: [String] = [trimmed]
            i += 1
            while i < lines.count {
                let nextTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty || isBlockStarter(lines, at: i) || parseListLine(lines[i]) != nil {
                    break
                }
                paraLines.append(nextTrimmed)
                i += 1
            }
            blocks.append(.paragraph(id: nextID, text: paraLines.joined(separator: " ")))
            nextID += 1
        }

        return blocks
    }

    // MARK: - Block Helpers

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        let first = stripped.first!
        return (first == "-" || first == "*" || first == "_") && stripped.allSatisfy { $0 == first }
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        guard trimmed.hasPrefix("#") else { return nil }
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard hashes >= 1 && hashes <= 6 else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.isEmpty || rest.hasPrefix(" ") || rest.hasPrefix("\t") else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\\s+#+$", with: "", options: .regularExpression)
        return (hashes, title)
    }

    private static func parseTableDelimiterRow(_ line: String) -> [MarkdownColumnAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") && trimmed.contains("|") else { return nil }
        let cells = splitTableCells(trimmed)
        guard !cells.isEmpty else { return nil }

        var alignments: [MarkdownColumnAlignment] = []
        for cell in cells {
            let c = cell.trimmingCharacters(in: .whitespaces)
            guard c.count >= 1 else { return nil }
            let startsColon = c.hasPrefix(":")
            let endsColon = c.hasSuffix(":")
            let inner = c.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard inner.count >= 1, inner.allSatisfy({ $0 == "-" }) else { return nil }

            if startsColon && endsColon {
                alignments.append(.center)
            } else if endsColon {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    public static func splitTableCells(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") && !trimmed.hasSuffix("\\|") { trimmed.removeLast() }

        var cells: [String] = []
        var current = ""
        var escaped = false
        for ch in trimmed {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private struct ParsedListLine {
        let indentLevel: Int
        let marker: String
        let isOrdered: Bool
        let isChecked: Bool?
        let text: String
    }

    private static func parseListLine(_ line: String) -> ParsedListLine? {
        var leadingSpaces = 0
        for ch in line {
            if ch == " " { leadingSpaces += 1 }
            else if ch == "\t" { leadingSpaces += 4 }
            else { break }
        }
        let indentLevel = min(4, leadingSpaces / 2)
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        // Unordered bullet (`- `, `* `, `+ `) + optional task checkbox (`[ ] `, `[x] `)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            let afterBullet = String(trimmed.dropFirst(2))
            if afterBullet.hasPrefix("[ ] ") {
                return ParsedListLine(indentLevel: indentLevel, marker: "", isOrdered: false, isChecked: false, text: String(afterBullet.dropFirst(4)))
            }
            if afterBullet.hasPrefix("[x] ") || afterBullet.hasPrefix("[X] ") {
                return ParsedListLine(indentLevel: indentLevel, marker: "", isOrdered: false, isChecked: true, text: String(afterBullet.dropFirst(4)))
            }
            return ParsedListLine(indentLevel: indentLevel, marker: "", isOrdered: false, isChecked: nil, text: afterBullet)
        }

        // Ordered list (`1. `, `2) `, `12. `)
        let digits = trimmed.prefix(while: { $0.isNumber })
        if !digits.isEmpty && digits.count <= 4 {
            let afterDigits = trimmed.dropFirst(digits.count)
            if afterDigits.hasPrefix(". ") || afterDigits.hasPrefix(") ") {
                let text = String(afterDigits.dropFirst(2))
                return ParsedListLine(indentLevel: indentLevel, marker: "\(digits).", isOrdered: true, isChecked: nil, text: text)
            }
        }
        return nil
    }

    private static func isBlockStarter(_ lines: [String], at index: Int) -> Bool {
        let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { return true }
        if trimmed.hasPrefix(">") { return true }
        if isHorizontalRule(trimmed) { return true }
        if parseHeading(trimmed) != nil { return true }
        if index + 1 < lines.count && trimmed.contains("|") && parseTableDelimiterRow(lines[index + 1]) != nil {
            return true
        }
        return false
    }
}
