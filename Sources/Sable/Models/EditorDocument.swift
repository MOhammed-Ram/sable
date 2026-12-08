import Foundation
import Observation

public enum LineEnding: String, CaseIterable, Sendable {
    case lf = "LF"
    case crlf = "CRLF"
}

@MainActor
@Observable
public final class EditorDocument: Identifiable {
    public let id: UUID
    public var fileURL: URL?
    public var untitledTitle: String
    public var content: String
    public var savedContent: String
    public var language: SyntaxLanguage
    public var lineEnding: LineEnding
    public var tabWidth: Int = 4
    public var useSpaces: Bool = true

    // Live editor telemetry for status bar
    public var cursorLine: Int = 1
    public var cursorColumn: Int = 1
    public var cursorCount: Int = 1
    public var selectedCharCount: Int = 0
    public var selectedLineCount: Int = 0
    public var wordCount: Int = 0
    public var lineCount: Int = 1

    // External file change, Git diff, bookmarks, large-file & tail state
    public var hasExternalChange: Bool = false
    public var gitDiffLines: [Int: GitLineStatus] = [:]
    public var bookmarkedLines: Set<Int> = []
    public var followTail: Bool = false
    public var isLargeFile: Bool = false
    public static let largeFileThresholdBytes: Int = 1_500_000

    // One-shot navigation request (used by Goto Anything, Project Search, etc.)
    public var pendingNavigation: NavigationRequest?

    // Revision bumped when content is changed externally (e.g., Replace All or reload)
    public var externalRevision: Int = 0

    public struct NavigationRequest: Equatable {
        public let id = UUID()
        public let line: Int
        public let column: Int
        public let range: NSRange?

        public init(line: Int, column: Int = 1, range: NSRange? = nil) {
            self.line = line
            self.column = column
            self.range = range
        }
    }

    public init(
        id: UUID = UUID(),
        fileURL: URL? = nil,
        untitledTitle: String = "untitled",
        content: String = "",
        language: SyntaxLanguage? = nil
    ) {
        self.id = id
        self.fileURL = fileURL
        self.untitledTitle = untitledTitle
        self.content = content
        self.savedContent = content
        self.language = language ?? SyntaxLanguage.detect(for: fileURL)
        self.lineEnding = content.contains("\r\n") ? .crlf : .lf
        self.wordCount = TextTransformEngine.wordCount(in: content)
        self.lineCount = TextTransformEngine.lineCount(in: content)
        self.isLargeFile = content.utf8.count >= Self.largeFileThresholdBytes
    }

    public var displayName: String {
        fileURL?.lastPathComponent ?? untitledTitle
    }

    public var isDirty: Bool {
        content != savedContent
    }

    public var relativePathDescription: String {
        fileURL?.path ?? "Unsaved Buffer"
    }

    public var runnerLabel: String? {
        TerminalSession.runnerLabel(for: fileURL, language: language)
    }

    public var canRunInTerminal: Bool {
        runnerLabel != nil
    }

    public var previewKind: DocumentPreviewKind? {
        DocumentPreviewKind.detect(fileURL: fileURL, language: language, content: content)
    }

    public var supportsPreview: Bool {
        previewKind != nil
    }

    public func updateFromEditorText(_ newText: String) {
        if content != newText {
            content = newText
            isLargeFile = newText.utf8.count >= Self.largeFileThresholdBytes
            wordCount = isLargeFile ? 0 : TextTransformEngine.wordCount(in: newText)
            lineCount = TextTransformEngine.lineCount(in: newText)
        }
    }

    public func applyExternalContent(_ newText: String) {
        content = newText
        isLargeFile = newText.utf8.count >= Self.largeFileThresholdBytes
        wordCount = isLargeFile ? 0 : TextTransformEngine.wordCount(in: newText)
        lineCount = TextTransformEngine.lineCount(in: newText)
        externalRevision += 1
    }

    public func convertLineEnding(to target: LineEnding) {
        let converted = TextTransformEngine.convertLineEndings(content, to: target)
        lineEnding = target
        if converted != content {
            applyExternalContent(converted)
        }
    }

    public func reloadFromDisk() throws {
        guard let url = fileURL else { return }
        let reloaded = try EditorDocument.load(from: url)
        content = reloaded.content
        savedContent = reloaded.content
        lineEnding = reloaded.lineEnding
        isLargeFile = content.utf8.count >= Self.largeFileThresholdBytes
        wordCount = isLargeFile ? 0 : TextTransformEngine.wordCount(in: content)
        lineCount = TextTransformEngine.lineCount(in: content)
        hasExternalChange = false
        externalRevision += 1
    }

    public func save() throws {
        guard let url = fileURL else { return }
        try content.write(to: url, atomically: true, encoding: .utf8)
        savedContent = content
        hasExternalChange = false
    }

    public func saveAs(to url: URL) throws {
        try content.write(to: url, atomically: true, encoding: .utf8)
        fileURL = url
        savedContent = content
        hasExternalChange = false
        language = SyntaxLanguage.detect(for: url)
    }

    public static func load(from url: URL) throws -> EditorDocument {
        let data = try Data(contentsOf: url)
        let binaryExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "ico", "icns", "pdf", "zip", "gz", "tar", "dmg", "woff", "woff2", "ttf", "otf", "mp3", "mp4", "mov"]
        let isBinary = binaryExts.contains(url.pathExtension.lowercased()) || data.prefix(512).contains(0)
        if isBinary {
            let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
            let preview = "// Binary file: \(url.lastPathComponent) (\(sizeStr))\n// Binary files cannot be edited as plain text.\n"
            return EditorDocument(fileURL: url, content: preview, language: .plainText)
        }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return EditorDocument(fileURL: url, content: text)
    }
}
