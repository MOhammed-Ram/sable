import Foundation

public enum SyntaxLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case plainText = "Plain Text"
    case swift = "Swift"
    case javascript = "JavaScript"
    case typescript = "TypeScript"
    case python = "Python"
    case rust = "Rust"
    case go = "Go"
    case c = "C / C++"
    case json = "JSON"
    case html = "HTML / XML"
    case css = "CSS"
    case markdown = "Markdown"
    case shell = "Shell Script"
    case yaml = "YAML"
    case sql = "SQL"

    public var id: String { rawValue }

    public var lineCommentPrefix: String? {
        switch self {
        case .swift, .javascript, .typescript, .rust, .go, .c:
            return "//"
        case .python, .shell, .yaml:
            return "#"
        case .sql:
            return "--"
        case .css:
            return "//"
        case .html, .json, .markdown, .plainText:
            return nil
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .swift: return "swift"
        case .javascript, .typescript: return "curlybraces"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .rust, .go, .c: return "cpu"
        case .json, .yaml: return "list.bullet.indent"
        case .html, .css: return "globe"
        case .markdown: return "doc.richtext"
        case .shell: return "terminal"
        case .sql: return "cylinder"
        case .plainText: return "doc.text"
        }
    }

    public static func detect(for url: URL?) -> SyntaxLanguage {
        guard let url else { return .plainText }
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent.lowercased()

        if name == "dockerfile" || name == "makefile" || name == ".zshrc" || name == ".bashrc" || name == ".env" {
            return .shell
        }

        switch ext {
        case "swift": return .swift
        case "js", "jsx", "mjs", "cjs": return .javascript
        case "ts", "tsx", "mts", "cts": return .typescript
        case "py", "pyi", "pyw": return .python
        case "rs": return .rust
        case "go": return .go
        case "c", "h", "cc", "cpp", "cxx", "hpp", "m", "mm": return .c
        case "json", "jsonc", "webmanifest": return .json
        case "html", "htm", "xml", "svg", "plist", "xhtml": return .html
        case "css", "scss", "sass", "less": return .css
        case "md", "markdown", "mdx": return .markdown
        case "sh", "bash", "zsh", "fish": return .shell
        case "yml", "yaml", "toml": return .yaml
        case "sql": return .sql
        default: return .plainText
        }
    }
}
