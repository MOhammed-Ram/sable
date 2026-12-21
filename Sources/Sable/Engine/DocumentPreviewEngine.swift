import Foundation

/// Formats supported by Sable's Source / Split / Preview view mode.
public enum DocumentPreviewKind: String, CaseIterable, Identifiable, Sendable, Equatable {
    case markdown
    case html
    case svg
    case csv
    case tsv
    case json
    case xml
    case rtf
    case word
    case excel
    case pdf

    public var id: String { rawValue }

    /// Whether this format is a binary document that opens directly in read-only preview mode (no text source mode).
    public var isBinaryPreviewOnly: Bool {
        switch self {
        case .word, .excel, .pdf: return true
        default: return false
        }
    }

    public var shortName: String {
        switch self {
        case .markdown: return "Markdown"
        case .html: return "HTML"
        case .svg: return "SVG"
        case .csv: return "CSV"
        case .tsv: return "TSV"
        case .json: return "JSON"
        case .xml: return "XML"
        case .rtf: return "RTF"
        case .word: return "Word"
        case .excel: return "Excel"
        case .pdf: return "PDF"
        }
    }

    public var previewModeTitle: String {
        switch self {
        case .markdown: return "Formatted Reader Mode"
        case .html: return "Live HTML Preview"
        case .svg: return "SVG Vector Preview"
        case .csv, .tsv: return "Table Preview"
        case .json: return "JSON Tree View"
        case .xml: return "XML Tree View"
        case .rtf: return "Formatted RTF Preview"
        case .word: return "Word Document Viewer"
        case .excel: return "Excel Spreadsheet Viewer"
        case .pdf: return "PDF Document Viewer"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .markdown, .rtf, .word: return "doc.richtext"
        case .html: return "globe"
        case .svg: return "square.on.circle"
        case .csv, .tsv, .excel: return "tablecells"
        case .json, .xml: return "list.bullet.indent"
        case .pdf: return "doc.text.magnifyingglass"
        }
    }

    public static func detect(fileURL: URL?, language: SyntaxLanguage, content: String) -> DocumentPreviewKind? {
        if let ext = fileURL?.pathExtension.lowercased(), !ext.isEmpty {
            switch ext {
            case "md", "markdown", "mdx": return .markdown
            case "html", "htm", "xhtml": return .html
            case "svg": return .svg
            case "csv": return .csv
            case "tsv": return .tsv
            case "json", "jsonc", "webmanifest": return .json
            case "xml", "plist": return .xml
            case "rtf": return .rtf
            case "docx", "doc": return .word
            case "xlsx", "xls": return .excel
            case "pdf": return .pdf
            default: break
            }
        }

        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerPrefix = String(trimmed.prefix(128)).lowercased()

        switch language {
        case .markdown:
            return .markdown
        case .json:
            return .json
        case .html:
            if lowerPrefix.hasPrefix("<svg") || lowerPrefix.contains("<svg ") {
                return .svg
            }
            if lowerPrefix.hasPrefix("<?xml") || lowerPrefix.hasPrefix("<!doctype plist") {
                return .xml
            }
            return .html
        default:
            break
        }

        if trimmed.hasPrefix("{\\rtf") {
            return .rtf
        }
        if lowerPrefix.hasPrefix("<!doctype html") || lowerPrefix.hasPrefix("<html") {
            return .html
        }
        if lowerPrefix.hasPrefix("<svg") {
            return .svg
        }
        return nil
    }
}

// MARK: - CSV / TSV Parser (RFC 4180)

public struct ParsedDelimitedTable: Sendable, Equatable {
    public let rows: [[String]]
    public let columnCount: Int

    public init(rows: [[String]], columnCount: Int) {
        self.rows = rows
        self.columnCount = columnCount
    }
}

public enum DelimitedTableParser {
    public static func parse(_ text: String, delimiter: Character) -> ParsedDelimitedTable {
        guard !text.isEmpty else {
            return ParsedDelimitedTable(rows: [], columnCount: 0)
        }

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        let chars = Array(text)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(ch)
                }
            } else {
                if ch == "\"" && currentField.isEmpty {
                    inQuotes = true
                } else if ch == delimiter {
                    currentRow.append(currentField)
                    currentField = ""
                } else if ch == "\r\n" || ch == "\n" || ch == "\r" {
                    currentRow.append(currentField)
                    currentField = ""
                    rows.append(currentRow)
                    currentRow = []
                } else {
                    currentField.append(ch)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }

        // Drop a single trailing empty line produced by a final newline
        while let last = rows.last, last.count == 1 && last[0].isEmpty {
            rows.removeLast()
        }

        let maxCols = rows.map(\.count).max() ?? 0
        let normalized = rows.map { row -> [String] in
            if row.count == maxCols { return row }
            return row + Array(repeating: "", count: maxCols - row.count)
        }

        return ParsedDelimitedTable(rows: normalized, columnCount: maxCols)
    }
}

// MARK: - Structured Tree Model (JSON & XML)

public enum StructuredValueKind: String, Sendable, Equatable {
    case object
    case array
    case element
    case string
    case number
    case boolean
    case null
}

public struct StructuredTreeNode: Identifiable, Sendable, Equatable {
    public let id: String
    public let key: String
    public let path: String
    public let kind: StructuredValueKind
    public let summary: String
    public let rawValue: String
    public let attributes: [(name: String, value: String)]
    public let children: [StructuredTreeNode]

    public var isContainer: Bool { !children.isEmpty }

    public init(
        id: String,
        key: String,
        path: String,
        kind: StructuredValueKind,
        summary: String,
        rawValue: String,
        attributes: [(name: String, value: String)] = [],
        children: [StructuredTreeNode] = []
    ) {
        self.id = id
        self.key = key
        self.path = path
        self.kind = kind
        self.summary = summary
        self.rawValue = rawValue
        self.attributes = attributes
        self.children = children
    }

    public static func == (lhs: StructuredTreeNode, rhs: StructuredTreeNode) -> Bool {
        lhs.id == rhs.id &&
        lhs.key == rhs.key &&
        lhs.path == rhs.path &&
        lhs.kind == rhs.kind &&
        lhs.summary == rhs.summary &&
        lhs.rawValue == rhs.rawValue &&
        lhs.attributes.count == rhs.attributes.count &&
        zip(lhs.attributes, rhs.attributes).allSatisfy { $0.name == $1.name && $0.value == $1.value } &&
        lhs.children == rhs.children
    }
}

public struct StructuredTreeResult: Sendable {
    public let roots: [StructuredTreeNode]
    public let totalNodeCount: Int
    public let errorMessage: String?

    public init(roots: [StructuredTreeNode], totalNodeCount: Int, errorMessage: String?) {
        self.roots = roots
        self.totalNodeCount = totalNodeCount
        self.errorMessage = errorMessage
    }
}

public enum StructuredTreeParser {
    /// Strip JSONC single-line (`//`) and block (`/* ... */`) comments outside string literals,
    /// plus trailing commas before `}` or `]`, so `.jsonc` files preview cleanly.
    public static func stripJSONCComments(_ source: String) -> String {
        let chars = Array(source)
        var out = ""
        out.reserveCapacity(source.count)

        var i = 0
        var inString = false
        var escaped = false

        while i < chars.count {
            let ch = chars[i]
            if inString {
                out.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if ch == "\"" {
                inString = true
                out.append(ch)
                i += 1
            } else if ch == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                i += 2
                while i < chars.count && chars[i] != "\n" && chars[i] != "\r\n" {
                    i += 1
                }
            } else if ch == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") {
                    i += 1
                }
                i = min(chars.count, i + 2)
            } else {
                out.append(ch)
                i += 1
            }
        }
        return out
    }

    public static func parseJSON(_ source: String) -> StructuredTreeResult {
        let cleaned = stripJSONCComments(source).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return StructuredTreeResult(roots: [], totalNodeCount: 0, errorMessage: "Empty JSON document")
        }
        guard let data = cleaned.data(using: .utf8) else {
            return StructuredTreeResult(roots: [], totalNodeCount: 0, errorMessage: "Invalid UTF-8 encoding")
        }

        do {
            let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            var count = 0
            let root = buildJSONNode(key: "root", path: "$", value: obj, count: &count)
            return StructuredTreeResult(roots: [root], totalNodeCount: count, errorMessage: nil)
        } catch {
            return StructuredTreeResult(roots: [], totalNodeCount: 0, errorMessage: error.localizedDescription)
        }
    }

    private static func buildJSONNode(key: String, path: String, value: Any, count: inout Int) -> StructuredTreeNode {
        count += 1
        if let dict = value as? [String: Any] {
            let sortedKeys = dict.keys.sorted()
            let children = sortedKeys.map { k -> StructuredTreeNode in
                let childPath = path == "$" ? "$.\(k)" : "\(path).\(k)"
                return buildJSONNode(key: k, path: childPath, value: dict[k] as Any, count: &count)
            }
            let summary = sortedKeys.count == 1 ? "{ 1 key }" : "{ \(sortedKeys.count) keys }"
            return StructuredTreeNode(
                id: path,
                key: key,
                path: path,
                kind: .object,
                summary: summary,
                rawValue: summary,
                children: children
            )
        }
        if let arr = value as? [Any] {
            let children = arr.enumerated().map { idx, item -> StructuredTreeNode in
                let childPath = "\(path)[\(idx)]"
                return buildJSONNode(key: "[\(idx)]", path: childPath, value: item, count: &count)
            }
            let summary = arr.count == 1 ? "[ 1 item ]" : "[ \(arr.count) items ]"
            return StructuredTreeNode(
                id: path,
                key: key,
                path: path,
                kind: .array,
                summary: summary,
                rawValue: summary,
                children: children
            )
        }
        if value is NSNull {
            return StructuredTreeNode(
                id: path,
                key: key,
                path: path,
                kind: .null,
                summary: "null",
                rawValue: "null"
            )
        }
        if let num = value as? NSNumber {
            // Distinguish CFBoolean from numeric NSNumber
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                let boolStr = num.boolValue ? "true" : "false"
                return StructuredTreeNode(
                    id: path,
                    key: key,
                    path: path,
                    kind: .boolean,
                    summary: boolStr,
                    rawValue: boolStr
                )
            }
            let str = num.stringValue
            return StructuredTreeNode(
                id: path,
                key: key,
                path: path,
                kind: .number,
                summary: str,
                rawValue: str
            )
        }
        let str = "\(value)"
        return StructuredTreeNode(
            id: path,
            key: key,
            path: path,
            kind: .string,
            summary: "\"\(str)\"",
            rawValue: str
        )
    }

    public static func parseXML(_ source: String) -> StructuredTreeResult {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return StructuredTreeResult(roots: [], totalNodeCount: 0, errorMessage: "Empty XML document")
        }

        do {
            let doc = try XMLDocument(xmlString: trimmed, options: [.nodePreserveWhitespace])
            guard let rootEl = doc.rootElement() else {
                return StructuredTreeResult(roots: [], totalNodeCount: 0, errorMessage: "No root XML element found")
            }
            var count = 0
            let rootNode = buildXMLNode(element: rootEl, path: "/\(rootEl.name ?? "root")", count: &count)
            return StructuredTreeResult(roots: [rootNode], totalNodeCount: count, errorMessage: nil)
        } catch {
            return StructuredTreeResult(roots: [], totalNodeCount: 0, errorMessage: error.localizedDescription)
        }
    }

    private static func buildXMLNode(element: XMLElement, path: String, count: inout Int) -> StructuredTreeNode {
        count += 1
        let tagName = element.name ?? "element"
        let attrs: [(name: String, value: String)] = (element.attributes ?? []).map {
            (name: $0.name ?? "", value: $0.stringValue ?? "")
        }

        let childElements = (element.children ?? []).compactMap { $0 as? XMLElement }
        let directText = (element.children ?? [])
            .filter { $0.kind == .text }
            .compactMap(\.stringValue)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var children: [StructuredTreeNode] = []
        var siblingCounts: [String: Int] = [:]
        for child in childElements {
            let name = child.name ?? "node"
            let idx = siblingCounts[name, default: 0]
            siblingCounts[name] = idx + 1
            let childPath = "\(path)/\(name)[\(idx)]"
            children.append(buildXMLNode(element: child, path: childPath, count: &count))
        }

        let summary: String
        if !directText.isEmpty && children.isEmpty {
            summary = directText
        } else if !children.isEmpty {
            summary = children.count == 1 ? "<1 child>" : "<\(children.count) children>"
        } else {
            summary = ""
        }

        return StructuredTreeNode(
            id: path,
            key: "<\(tagName)>",
            path: path,
            kind: .element,
            summary: summary,
            rawValue: directText.isEmpty ? (element.xmlString) : directText,
            attributes: attrs,
            children: children
        )
    }

    /// Extracts width/height or viewBox label from an SVG string for display in the SVG preview toolbar.
    public static func extractSVGDimensions(from svg: String) -> String? {
        if let regex = try? NSRegularExpression(pattern: #"viewBox\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: svg, range: NSRange(location: 0, length: (svg as NSString).length)),
           match.numberOfRanges > 1 {
            let raw = (svg as NSString).substring(with: match.range(at: 1))
            let parts = raw.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
            if parts.count == 4 {
                return "\(parts[2]) × \(parts[3])"
            }
            return raw
        }
        return nil
    }
}

// MARK: - Local HTML Preview Preprocessor

public enum HTMLPreviewPreprocessor {
    /// Prepares an HTML document for local `WKWebView.loadFileURL` preview by:
    /// 1. Inlining local `<link rel="stylesheet">` files (avoiding `file://` CORS issues and resolving nested `@import`/`url()`).
    /// 2. Discovering CSS imported by local `<script type="module" src="...ts|js">` entry points (e.g. Vite projects)
    ///    and injecting those stylesheets into `<head>` so pages render styled even without a dev server.
    /// 3. Resolving root-relative `href="/..."` and `src="/..."` attributes to local `file://` URLs
    ///    when a matching asset exists under `workspaceRoot`, `workspaceRoot/public`, or `fileURL`'s directory.
    /// 4. Injecting a `<base href="...">` tag pointing to `fileURL`'s directory for remaining relative assets.
    public static func prepare(html: String, fileURL: URL?, workspaceRoot: URL?) -> String {
        var result = html

        let fileDir = fileURL?.deletingLastPathComponent()
        var searchRoots: [URL] = []
        if let root = workspaceRoot {
            searchRoots.append(root)
            searchRoots.append(root.appendingPathComponent("public", isDirectory: true))
        }
        if let dir = fileDir, !searchRoots.contains(dir) {
            searchRoots.append(dir)
        }

        var loadedCSSPaths = Set<String>()
        var injectedStyles: [String] = []

        // 1. Inline local <link rel="stylesheet" href="..."> tags (handles relative & root-relative, avoids crossorigin CORS errors)
        if let linkRegex = try? NSRegularExpression(pattern: #"(?i)<link\b[^>]*>"#, options: []),
           let hrefRegex = try? NSRegularExpression(pattern: #"(?i)\bhref\s*=\s*(["'])([^"'\?#]+)[^"']*\1"#, options: []) {
            let ns = result as NSString
            let matches = linkRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let tag = ns.substring(with: match.range)
                guard tag.range(of: #"rel\s*=\s*["'][^"']*stylesheet"#, options: [.regularExpression, .caseInsensitive]) != nil else {
                    continue
                }
                let tagNS = tag as NSString
                guard let hrefMatch = hrefRegex.firstMatch(in: tag, range: NSRange(location: 0, length: tagNS.length)),
                      hrefMatch.numberOfRanges >= 3 else { continue }
                let hrefPath = tagNS.substring(with: hrefMatch.range(at: 2))
                if let cssURL = resolveLocalFile(hrefPath, relativeTo: fileDir, searchRoots: searchRoots),
                   let inlined = loadCSSRecursively(from: cssURL, searchRoots: searchRoots, visited: &loadedCSSPaths) {
                    if let swiftRange = Range(match.range, in: result) {
                        result.replaceSubrange(swiftRange, with: "<style>\n\(inlined)\n</style>")
                    }
                }
            }
        }

        // 2. Discover CSS imported from local <script type="module" src="..."> entry files (Vite / bundler source HTML)
        if let scriptRegex = try? NSRegularExpression(pattern: #"(?i)<script\b[^>]*\bsrc\s*=\s*(["'])([^"'\?#]+)[^"']*\1[^>]*>"#, options: []) {
            let ns = result as NSString
            let matches = scriptRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            var visitedScripts = Set<String>()
            for match in matches {
                guard match.numberOfRanges >= 3 else { continue }
                let srcPath = ns.substring(with: match.range(at: 2))
                if let scriptURL = resolveLocalScriptFile(srcPath, relativeTo: fileDir, searchRoots: searchRoots) {
                    collectCSSFromScript(
                        at: scriptURL,
                        searchRoots: searchRoots,
                        depth: 0,
                        visitedScripts: &visitedScripts,
                        visitedCSS: &loadedCSSPaths,
                        into: &injectedStyles
                    )
                }
            }
        }

        // 3. Rewrite remaining root-relative src="/..." and href="/..." when the referenced file exists locally
        if !searchRoots.isEmpty,
           let regex = try? NSRegularExpression(
            pattern: #"(?i)\b(href|src)\s*=\s*(["'])(/(?!/)[^"'\?#]+)([^"']*)\2"#,
            options: []
           ) {
            let ns = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                guard match.numberOfRanges >= 5 else { continue }
                let attr = ns.substring(with: match.range(at: 1))
                let quote = ns.substring(with: match.range(at: 2))
                let rawPath = ns.substring(with: match.range(at: 3))
                let suffix = ns.substring(with: match.range(at: 4))

                if let resolvedURL = resolveLocalFile(rawPath, relativeTo: fileDir, searchRoots: searchRoots) {
                    let replacement = "\(attr)=\(quote)\(resolvedURL.absoluteString)\(suffix)\(quote)"
                    if let swiftRange = Range(match.range, in: result) {
                        result.replaceSubrange(swiftRange, with: replacement)
                    }
                }
            }
        }

        // 4. Inject <base href="..."> and any discovered module CSS into <head>
        var headAdditions: [String] = []
        if let fileDir,
           result.range(of: "<base", options: .caseInsensitive) == nil {
            var baseHref = fileDir.absoluteString
            if !baseHref.hasSuffix("/") { baseHref += "/" }
            headAdditions.append("<base href=\"\(baseHref)\">")
        }
        if !injectedStyles.isEmpty {
            let combined = injectedStyles.joined(separator: "\n")
            headAdditions.append("<style data-sable-module-css>\n\(combined)\n</style>")
        }

        if !headAdditions.isEmpty {
            let injection = "\n" + headAdditions.joined(separator: "\n")
            if let headOpen = result.range(of: #"<head\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
                result.insert(contentsOf: injection, at: headOpen.upperBound)
            } else if let htmlOpen = result.range(of: #"<html\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
                result.insert(contentsOf: "\n<head>\(injection)\n</head>", at: htmlOpen.upperBound)
            } else {
                result = "\(injection)\n\(result)"
            }
        }

        return result
    }

    private static func resolveLocalFile(_ rawPath: String, relativeTo baseDir: URL?, searchRoots: [URL]) -> URL? {
        let lower = rawPath.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("data:") || lower.hasPrefix("file://") || lower.hasPrefix("//") {
            return nil
        }

        let fm = FileManager.default
        if rawPath.hasPrefix("/") {
            let relPath = String(rawPath.dropFirst())
            for root in searchRoots {
                let candidate = root.appendingPathComponent(relPath).standardizedFileURL
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue {
                    return candidate
                }
            }
            return nil
        }

        if let baseDir {
            let candidate = baseDir.appendingPathComponent(rawPath).standardizedFileURL
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue {
                return candidate
            }
        }
        return nil
    }

    private static func resolveLocalScriptFile(_ rawPath: String, relativeTo baseDir: URL?, searchRoots: [URL]) -> URL? {
        if let exact = resolveLocalFile(rawPath, relativeTo: baseDir, searchRoots: searchRoots) {
            return exact
        }
        let exts = [".ts", ".tsx", ".js", ".jsx", ".mjs"]
        for ext in exts {
            if let candidate = resolveLocalFile(rawPath + ext, relativeTo: baseDir, searchRoots: searchRoots) {
                return candidate
            }
        }
        for ext in exts {
            if let candidate = resolveLocalFile(rawPath + "/index" + ext, relativeTo: baseDir, searchRoots: searchRoots) {
                return candidate
            }
        }
        return nil
    }

    private static func collectCSSFromScript(
        at scriptURL: URL,
        searchRoots: [URL],
        depth: Int,
        visitedScripts: inout Set<String>,
        visitedCSS: inout Set<String>,
        into styles: inout [String]
    ) {
        guard depth <= 3 else { return }
        let pathKey = scriptURL.standardizedFileURL.path
        guard visitedScripts.insert(pathKey).inserted else { return }
        guard let source = try? String(contentsOf: scriptURL, encoding: .utf8) else { return }

        let scriptDir = scriptURL.deletingLastPathComponent()
        guard let importRegex = try? NSRegularExpression(
            pattern: #"(?m)^\s*import\s+(?:[^'"]+?\s+from\s+)?(["'])([^"'\?#]+)\1"#,
            options: []
        ) else { return }

        let ns = source as NSString
        let matches = importRegex.matches(in: source, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            let specifier = ns.substring(with: match.range(at: 2))
            guard specifier.hasPrefix(".") || specifier.hasPrefix("/") else { continue }

            if specifier.lowercased().hasSuffix(".css") {
                if let cssURL = resolveLocalFile(specifier, relativeTo: scriptDir, searchRoots: searchRoots),
                   let css = loadCSSRecursively(from: cssURL, searchRoots: searchRoots, visited: &visitedCSS) {
                    styles.append(css)
                }
            } else if let nestedScript = resolveLocalScriptFile(specifier, relativeTo: scriptDir, searchRoots: searchRoots) {
                collectCSSFromScript(
                    at: nestedScript,
                    searchRoots: searchRoots,
                    depth: depth + 1,
                    visitedScripts: &visitedScripts,
                    visitedCSS: &visitedCSS,
                    into: &styles
                )
            }
        }
    }

    private static func loadCSSRecursively(
        from cssURL: URL,
        searchRoots: [URL],
        visited: inout Set<String>
    ) -> String? {
        let key = cssURL.standardizedFileURL.path
        guard visited.insert(key).inserted else { return nil }
        guard var css = try? String(contentsOf: cssURL, encoding: .utf8) else { return nil }

        let cssDir = cssURL.deletingLastPathComponent()

        // Inline local @import statements
        if let importRegex = try? NSRegularExpression(
            pattern: #"(?i)@import\s+(?:url\(\s*)?(["'])([^"'\?#]+)\1\s*\)?\s*;"#,
            options: []
        ) {
            let ns = css as NSString
            let matches = importRegex.matches(in: css, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                guard match.numberOfRanges >= 3 else { continue }
                let importPath = ns.substring(with: match.range(at: 2))
                if let importedURL = resolveLocalFile(importPath, relativeTo: cssDir, searchRoots: searchRoots),
                   let importedCSS = loadCSSRecursively(from: importedURL, searchRoots: searchRoots, visited: &visited),
                   let swiftRange = Range(match.range, in: css) {
                    css.replaceSubrange(swiftRange, with: importedCSS)
                }
            }
        }

        // Resolve local url(...) references (fonts, background images) relative to the CSS file's folder
        if let urlRegex = try? NSRegularExpression(
            pattern: #"(?i)url\(\s*(["']?)([^"'\)\?#]+)([^"'\)]*)\1\s*\)"#,
            options: []
        ) {
            let ns = css as NSString
            let matches = urlRegex.matches(in: css, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                guard match.numberOfRanges >= 4 else { continue }
                let rawPath = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                let suffix = ns.substring(with: match.range(at: 3))
                if let resolved = resolveLocalFile(rawPath, relativeTo: cssDir, searchRoots: searchRoots),
                   let swiftRange = Range(match.range, in: css) {
                    css.replaceSubrange(swiftRange, with: "url(\"\(resolved.absoluteString)\(suffix)\")")
                }
            }
        }

        return css
    }
}
