import AppKit
import Foundation

public enum TextCaseStyle: String, CaseIterable, Sendable {
    case uppercase = "UPPERCASE"
    case lowercase = "lowercase"
    case titleCase = "Title Case"
    case camelCase = "camelCase"
    case snakeCase = "snake_case"
    case kebabCase = "kebab-case"
}

public enum TextTransformEngine {

    public static func sortLines(_ text: String, ascending: Bool = true, caseInsensitive: Bool = true) -> String {
        let hasTrailingNewline = text.hasSuffix("\n")
        var lines = text.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }
        lines.sort { lhs, rhs in
            let cmp = caseInsensitive ? lhs.localizedCaseInsensitiveCompare(rhs) : lhs.compare(rhs)
            return ascending ? cmp == .orderedAscending : cmp == .orderedDescending
        }
        return lines.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
    }

    public static func removeDuplicateLines(_ text: String) -> String {
        let hasTrailingNewline = text.hasSuffix("\n")
        var lines = text.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }
        var seen = Set<String>()
        let unique = lines.filter { seen.insert($0).inserted }
        return unique.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
    }

    public static func trimTrailingWhitespace(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.map { line in
            var s = line
            while s.last == " " || s.last == "\t" || s.last == "\r" {
                s.removeLast()
            }
            return s
        }.joined(separator: "\n")
    }

    public static func joinLines(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.filter { !$0.isEmpty }.joined(separator: " ")
    }

    public static func formatJSON(_ text: String, pretty: Bool) throws -> String {
        guard let data = text.data(using: .utf8) else {
            throw NSError(domain: "SableJSON", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 text"])
        }
        let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var opts: JSONSerialization.WritingOptions = [.sortedKeys, .fragmentsAllowed]
        if pretty {
            opts.insert(.prettyPrinted)
        }
        let formatted = try JSONSerialization.data(withJSONObject: obj, options: opts)
        return String(data: formatted, encoding: .utf8) ?? text
    }

    public static func transformCase(_ text: String, to style: TextCaseStyle) -> String {
        switch style {
        case .uppercase:
            return text.uppercased()
        case .lowercase:
            return text.lowercased()
        case .titleCase:
            return text.localizedCapitalized
        case .camelCase:
            let parts = splitIdentifierWords(text)
            guard let first = parts.first else { return text }
            return first.lowercased() + parts.dropFirst().map { $0.capitalized }.joined()
        case .snakeCase:
            return splitIdentifierWords(text).map { $0.lowercased() }.joined(separator: "_")
        case .kebabCase:
            return splitIdentifierWords(text).map { $0.lowercased() }.joined(separator: "-")
        }
    }

    public static func stripRTFToPlainText(_ text: String) -> String? {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{\\rtf"),
              let data = text.data(using: .utf8),
              let attr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
              ) else {
            return nil
        }
        return attr.string
    }

    public static func base64Encode(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    public static func base64Decode(_ text: String) -> String? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned, options: [.ignoreUnknownCharacters]),
              let decoded = String(data: data, encoding: .utf8) else {
            return nil
        }
        return decoded
    }

    public static func urlEncode(_ text: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    public static func urlDecode(_ text: String) -> String? {
        text.removingPercentEncoding
    }

    public static func convertLineEndings(_ text: String, to target: LineEnding) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        switch target {
        case .lf: return normalized
        case .crlf: return normalized.replacingOccurrences(of: "\n", with: "\r\n")
        }
    }

    public static func currentISOTimestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date())
    }

    public static func wordCount(in text: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }

    public static func lineCount(in text: String) -> Int {
        if text.isEmpty { return 1 }
        var lines = 1
        for byte in text.utf8 where byte == 10 {
            lines += 1
        }
        return lines
    }

    private static func splitIdentifierWords(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        let chars = Array(text)
        for i in 0..<chars.count {
            let ch = chars[i]
            if ch == "_" || ch == "-" || ch.isWhitespace {
                if !current.isEmpty {
                    words.append(current)
                    current = ""
                }
                continue
            }
            if ch.isUppercase && !current.isEmpty {
                let prev = chars[i - 1]
                if prev.isLowercase || prev.isNumber {
                    words.append(current)
                    current = String(ch)
                    continue
                }
            }
            current.append(ch)
        }
        if !current.isEmpty {
            words.append(current)
        }
        return words
    }
}
