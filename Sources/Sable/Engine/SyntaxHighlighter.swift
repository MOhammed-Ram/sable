import AppKit
import Foundation

public enum SyntaxTokenKind: Sendable {
    case comment
    case keyword
    case string
    case number
    case type
    case function
    case attribute
    case property
    case operatorToken
    case heading
}

public struct SyntaxToken: Equatable, Sendable {
    public let range: NSRange
    public let kind: SyntaxTokenKind

    public init(range: NSRange, kind: SyntaxTokenKind) {
        self.range = range
        self.kind = kind
    }
}

public final class SyntaxHighlighter: @unchecked Sendable {
    public static let shared = SyntaxHighlighter()

    private struct Rule {
        let regex: NSRegularExpression
        let kind: SyntaxTokenKind
        let captureGroup: Int
    }

    private var cache: [SyntaxLanguage: [Rule]] = [:]
    private let lock = NSLock()

    private init() {}

    public func tokenize(_ text: String, language: SyntaxLanguage) -> [SyntaxToken] {
        guard language != .plainText, !text.isEmpty else { return [] }
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let rules = rulesFor(language)

        // Track already-claimed character indices so comments/strings win over keywords inside them.
        var claimed = IndexSet()
        var tokens: [SyntaxToken] = []
        tokens.reserveCapacity(min(nsText.length / 8, 4096))

        for rule in rules {
            rule.regex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
                guard let match else { return }
                let range = rule.captureGroup < match.numberOfRanges ? match.range(at: rule.captureGroup) : match.range
                guard range.location != NSNotFound, range.length > 0 else { return }
                let span = range.location..<(range.location + range.length)
                if !claimed.intersects(integersIn: span) {
                    claimed.insert(integersIn: span)
                    tokens.append(SyntaxToken(range: range, kind: rule.kind))
                }
            }
        }

        tokens.sort { $0.range.location < $1.range.location }
        return tokens
    }

    public func color(for kind: SyntaxTokenKind, palette: SyntaxPalette) -> NSColor {
        switch kind {
        case .comment: return NSColor(hex: palette.comment)
        case .keyword: return NSColor(hex: palette.keyword)
        case .string: return NSColor(hex: palette.string)
        case .number: return NSColor(hex: palette.number)
        case .type: return NSColor(hex: palette.type)
        case .function: return NSColor(hex: palette.function)
        case .attribute: return NSColor(hex: palette.attribute)
        case .property: return NSColor(hex: palette.property)
        case .operatorToken: return NSColor(hex: palette.operatorColor)
        case .heading: return NSColor(hex: palette.heading)
        }
    }

    private func rulesFor(_ language: SyntaxLanguage) -> [Rule] {
        lock.lock()
        defer { lock.unlock() }
        if let existing = cache[language] {
            return existing
        }
        let compiled = buildRules(for: language)
        cache[language] = compiled
        return compiled
    }

    private func rule(_ pattern: String, _ kind: SyntaxTokenKind, options: NSRegularExpression.Options = [], group: Int = 0) -> Rule? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        return Rule(regex: regex, kind: kind, captureGroup: group)
    }

    private func keywordRule(_ words: [String]) -> Rule? {
        let joined = words.joined(separator: "|")
        return rule("\\b(?:\(joined))\\b", .keyword)
    }

    private func buildRules(for language: SyntaxLanguage) -> [Rule] {
        var rules: [Rule] = []
        func add(_ r: Rule?) { if let r { rules.append(r) } }

        switch language {
        case .plainText:
            break

        case .swift:
            add(rule("/\\*[\\s\\S]*?\\*/", .comment))
            add(rule("//[^\\n]*", .comment))
            add(rule("\"\"\"[\\s\\S]*?\"\"\"", .string))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"", .string))
            add(rule("@[A-Za-z_][A-Za-z0-9_]*", .attribute))
            add(rule("#[A-Za-z_][A-Za-z0-9_]*", .attribute))
            add(keywordRule([
                "import", "struct", "class", "enum", "protocol", "extension", "actor",
                "func", "var", "let", "init", "deinit", "subscript", "typealias",
                "if", "else", "switch", "case", "default", "for", "in", "while", "repeat",
                "guard", "defer", "return", "break", "continue", "fallthrough",
                "do", "try", "catch", "throw", "throws", "rethrows", "async", "await",
                "public", "private", "fileprivate", "internal", "open", "static", "final",
                "override", "mutating", "nonmutating", "lazy", "weak", "unowned", "inout",
                "self", "Self", "super", "true", "false", "nil", "some", "any", "where", "is", "as"
            ]))
            add(rule("\\b0x[0-9A-Fa-f_]+\\b|\\b\\d+(?:\\.\\d+)?\\b", .number))
            add(rule("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*(?=\\()", .function, group: 1))
            add(rule("\\b[A-Z][A-Za-z0-9_]*\\b", .type))

        case .javascript, .typescript:
            add(rule("/\\*[\\s\\S]*?\\*/", .comment))
            add(rule("//[^\\n]*", .comment))
            add(rule("`(?:[^`\\\\]|\\\\.)*`", .string))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", .string))
            add(rule("@[A-Za-z_][A-Za-z0-9_]*", .attribute))
            add(keywordRule([
                "import", "export", "from", "default", "function", "const", "let", "var",
                "class", "extends", "implements", "interface", "type", "enum", "namespace",
                "if", "else", "switch", "case", "for", "of", "in", "while", "do", "break", "continue",
                "return", "try", "catch", "finally", "throw", "new", "delete", "typeof", "instanceof",
                "async", "await", "yield", "this", "super", "true", "false", "null", "undefined",
                "public", "private", "protected", "readonly", "as", "is", "keyof", "infer", "void"
            ]))
            add(rule("\\b0x[0-9A-Fa-f_]+\\b|\\b\\d+(?:\\.\\d+)?\\b", .number))
            add(rule("\\b([A-Za-z_$][A-Za-z0-9_$]*)\\s*(?=\\()", .function, group: 1))
            add(rule("\\b[A-Z][A-Za-z0-9_]*\\b", .type))

        case .python:
            add(rule("\"\"\"[\\s\\S]*?\"\"\"|'''[\\s\\S]*?'''", .string))
            add(rule("#[^\\n]*", .comment))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", .string))
            add(rule("@[A-Za-z_][A-Za-z0-9_.]*", .attribute))
            add(keywordRule([
                "def", "class", "import", "from", "as", "if", "elif", "else", "for", "in", "while",
                "try", "except", "finally", "with", "yield", "return", "pass", "break", "continue",
                "raise", "lambda", "and", "or", "not", "is", "global", "nonlocal", "assert", "del",
                "async", "await", "match", "case", "True", "False", "None", "self"
            ]))
            add(rule("\\b0x[0-9A-Fa-f_]+\\b|\\b\\d+(?:\\.\\d+)?\\b", .number))
            add(rule("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*(?=\\()", .function, group: 1))
            add(rule("\\b[A-Z][A-Za-z0-9_]*\\b", .type))

        case .rust:
            add(rule("/\\*[\\s\\S]*?\\*/", .comment))
            add(rule("//[^\\n]*", .comment))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"", .string))
            add(rule("#!?\\[[^\\]]*\\]", .attribute))
            add(keywordRule([
                "fn", "let", "mut", "const", "static", "struct", "enum", "trait", "impl", "type",
                "mod", "use", "pub", "crate", "super", "self", "Self", "if", "else", "match",
                "loop", "while", "for", "in", "break", "continue", "return", "where", "as", "ref",
                "move", "async", "await", "unsafe", "extern", "dyn", "true", "false"
            ]))
            add(rule("\\b[A-Za-z_][A-Za-z0-9_]*!", .attribute))
            add(rule("\\b0x[0-9A-Fa-f_]+\\b|\\b\\d+(?:\\.\\d+)?\\b", .number))
            add(rule("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*(?=\\()", .function, group: 1))
            add(rule("\\b[A-Z][A-Za-z0-9_]*\\b", .type))

        case .go:
            add(rule("/\\*[\\s\\S]*?\\*/", .comment))
            add(rule("//[^\\n]*", .comment))
            add(rule("`[^`]*`", .string))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", .string))
            add(keywordRule([
                "package", "import", "func", "var", "const", "type", "struct", "interface", "map",
                "chan", "if", "else", "switch", "case", "default", "select", "for", "range",
                "break", "continue", "return", "defer", "go", "goto", "fallthrough", "true", "false", "nil"
            ]))
            add(rule("\\b0x[0-9A-Fa-f_]+\\b|\\b\\d+(?:\\.\\d+)?\\b", .number))
            add(rule("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*(?=\\()", .function, group: 1))
            add(rule("\\b[A-Z][A-Za-z0-9_]*\\b", .type))

        case .c:
            add(rule("/\\*[\\s\\S]*?\\*/", .comment))
            add(rule("//[^\\n]*", .comment))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", .string))
            add(rule("^\\s*#[A-Za-z_]+", .attribute, options: [.anchorsMatchLines]))
            add(keywordRule([
                "auto", "break", "case", "char", "const", "continue", "default", "do", "double",
                "else", "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long",
                "register", "return", "short", "signed", "sizeof", "static", "struct", "switch",
                "typedef", "union", "unsigned", "void", "volatile", "while", "class", "namespace",
                "template", "typename", "public", "private", "protected", "virtual", "override",
                "nullptr", "true", "false", "new", "delete", "using", "bool"
            ]))
            add(rule("\\b0x[0-9A-Fa-f]+\\b|\\b\\d+(?:\\.\\d+)?\\b", .number))
            add(rule("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*(?=\\()", .function, group: 1))

        case .json:
            add(rule("\"((?:[^\"\\\\]|\\\\.)*)\"\\s*(?=:)", .property))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"", .string))
            add(rule("\\b(?:true|false|null)\\b", .keyword))
            add(rule("-?\\b\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b", .number))

        case .html:
            add(rule("<!--[\\s\\S]*?-->", .comment))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", .string))
            add(rule("</?[A-Za-z][A-Za-z0-9:-]*|/?>", .keyword))
            add(rule("\\b([A-Za-z_:][A-Za-z0-9_.:-]*)\\s*(?==)", .attribute, group: 1))

        case .css:
            add(rule("/\\*[\\s\\S]*?\\*/", .comment))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", .string))
            add(rule("@[A-Za-z-]+", .keyword))
            add(rule("#[0-9A-Fa-f]{3,8}\\b", .number))
            add(rule("\\b\\d+(?:\\.\\d+)?(?:px|em|rem|%|vh|vw|s|ms|deg)?\\b", .number))
            add(rule("([a-z-]+)\\s*(?=:)", .property, group: 1))
            add(rule("[.#][A-Za-z_-][A-Za-z0-9_-]*", .type))

        case .markdown:
            add(rule("```[\\s\\S]*?```", .string))
            add(rule("^#{1,6}\\s+[^\\n]*", .heading, options: [.anchorsMatchLines]))
            add(rule("`[^`\\n]+`", .string))
            add(rule("\\*\\*[^*\\n]+\\*\\*|__[^_\\n]+__", .keyword))
            add(rule("\\[[^\\]]+\\]\\([^\\)]+\\)", .function))
            add(rule("^\\s*>[^\\n]*", .comment, options: [.anchorsMatchLines]))

        case .shell:
            add(rule("#[^\\n]*", .comment))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*'", .string))
            add(rule("\\$\\{?[A-Za-z_][A-Za-z0-9_]*\\}?", .property))
            add(keywordRule([
                "if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "until",
                "case", "esac", "function", "return", "exit", "export", "local", "readonly",
                "set", "unset", "shift", "source", "echo", "cd", "true", "false"
            ]))
            add(rule("\\b\\d+\\b", .number))

        case .yaml:
            add(rule("#[^\\n]*", .comment))
            add(rule("\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*'", .string))
            add(rule("^\\s*([A-Za-z0-9_.-]+)\\s*(?=:)", .property, options: [.anchorsMatchLines], group: 1))
            add(rule("\\b(?:true|false|null|yes|no)\\b", .keyword))
            add(rule("\\b\\d+(?:\\.\\d+)?\\b", .number))

        case .sql:
            add(rule("--[^\\n]*", .comment))
            add(rule("/\\*[\\s\\S]*?\\*/", .comment))
            add(rule("'(?:[^']|'')*'", .string))
            add(rule(
                "\\b(?:SELECT|FROM|WHERE|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|ALTER|DROP|INDEX|JOIN|LEFT|RIGHT|INNER|OUTER|ON|AS|AND|OR|NOT|NULL|IS|IN|ORDER|BY|GROUP|HAVING|LIMIT|OFFSET|DISTINCT|UNION|PRIMARY|KEY|FOREIGN|REFERENCES)\\b",
                .keyword,
                options: [.caseInsensitive]
            ))
            add(rule("\\b\\d+(?:\\.\\d+)?\\b", .number))
        }

        return rules
    }
}
