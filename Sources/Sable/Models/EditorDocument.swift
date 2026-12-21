import Foundation
import Observation
import PDFKit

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
    public var isReadOnly: Bool = false
    public var hasBinaryUnsavedChanges: Bool = false
    public var binarySaveRequestRevision: Int = 0
    public var binaryStatusSummary: String? = nil
    public var diskModificationDate: Date? = nil
    public var diskFileSize: UInt64? = nil
    @ObservationIgnored public var binarySaveHandler: (() -> Bool)? = nil

    // Per-document binary drafts (persist across tab switches & allow saving inactive tabs)
    @ObservationIgnored public var excelDraftSheets: [ParsedExcelSheet]? = nil
    @ObservationIgnored public var excelModifiedSheetIDs: Set<String> = []
    @ObservationIgnored public var excelSelectedSheetIndex: Int = 0
    @ObservationIgnored public var wordDraftAttributedText: NSAttributedString? = nil
    @ObservationIgnored public var wordIsEditingDraft: Bool = false
    @ObservationIgnored public var pdfDraftDocument: PDFDocument? = nil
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
        if let fileURL {
            let fp = Self.diskFingerprint(for: fileURL)
            self.diskModificationDate = fp.modificationDate
            self.diskFileSize = fp.fileSize
        }
    }

    public static func diskFingerprint(for url: URL) -> (modificationDate: Date?, fileSize: UInt64?) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return (nil, nil)
        }
        return (attrs[.modificationDate] as? Date, attrs[.size] as? UInt64)
    }

    public func hasChangedOnDisk() -> Bool {
        guard let fileURL else { return false }
        let current = Self.diskFingerprint(for: fileURL)
        return current.modificationDate != diskModificationDate || current.fileSize != diskFileSize
    }

    public func refreshDiskFingerprint() {
        guard let fileURL else { return }
        let current = Self.diskFingerprint(for: fileURL)
        diskModificationDate = current.modificationDate
        diskFileSize = current.fileSize
    }

    public var displayName: String {
        fileURL?.lastPathComponent ?? untitledTitle
    }

    public var isDirty: Bool {
        isBinaryPreviewOnly ? hasBinaryUnsavedChanges : (content != savedContent)
    }

    public var supportsBinaryEditing: Bool {
        guard let ext = fileURL?.pathExtension.lowercased() else { return false }
        return ext == "xlsx" || ext == "docx" || ext == "pdf"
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

    public var isBinaryPreviewOnly: Bool {
        previewKind?.isBinaryPreviewOnly == true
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
        isReadOnly = reloaded.isReadOnly
        clearBinaryDrafts()
        isLargeFile = content.utf8.count >= Self.largeFileThresholdBytes
        wordCount = isLargeFile ? 0 : TextTransformEngine.wordCount(in: content)
        lineCount = TextTransformEngine.lineCount(in: content)
        hasExternalChange = false
        refreshDiskFingerprint()
        externalRevision += 1
    }

    public func save() throws {
        guard !isReadOnly, let url = fileURL else { return }
        try content.write(to: url, atomically: true, encoding: .utf8)
        savedContent = content
        hasExternalChange = false
        refreshDiskFingerprint()
    }

    public func saveAs(to url: URL) throws {
        guard !isReadOnly else { return }
        try content.write(to: url, atomically: true, encoding: .utf8)
        fileURL = url
        savedContent = content
        hasExternalChange = false
        language = SyntaxLanguage.detect(for: url)
        refreshDiskFingerprint()
    }

    public func clearBinaryDrafts() {
        excelDraftSheets = nil
        excelModifiedSheetIDs.removeAll()
        wordDraftAttributedText = nil
        wordIsEditingDraft = false
        pdfDraftDocument = nil
        hasBinaryUnsavedChanges = false
    }

    /// Saves any in-memory binary draft (Excel, Word, or PDF) directly to disk — works even when the tab is inactive.
    public func saveBinaryDraft() throws -> Bool {
        guard isBinaryPreviewOnly, hasBinaryUnsavedChanges, let url = fileURL else {
            return !hasBinaryUnsavedChanges
        }
        switch previewKind {
        case .excel:
            guard var sheets = excelDraftSheets, !excelModifiedSheetIDs.isEmpty else { return false }
            try OfficeDocumentEngine.saveExcelWorkbook(sheets: sheets, modifiedSheetIDs: excelModifiedSheetIDs, to: url)
            for idx in sheets.indices {
                sheets[idx].editedFormulaKeys.removeAll()
            }
            excelDraftSheets = sheets
            excelModifiedSheetIDs.removeAll()
            hasBinaryUnsavedChanges = false
            refreshDiskFingerprint()
            let label = sheets.count == 1 ? "1 sheet" : "\(sheets.count) sheets"
            binaryStatusSummary = "Excel · \(label)"
            return true

        case .word:
            guard let attr = wordDraftAttributedText else { return false }
            try OfficeDocumentEngine.saveWordDocument(attr, to: url)
            hasBinaryUnsavedChanges = false
            refreshDiskFingerprint()
            binaryStatusSummary = wordIsEditingDraft ? "Word · Editing" : "Word · Preview"
            return true

        case .pdf:
            guard let pdfDoc = pdfDraftDocument else { return false }
            guard pdfDoc.write(to: url) else {
                throw NSError(domain: "SableOffice", code: 20, userInfo: [NSLocalizedDescriptionKey: "Failed to save PDF annotations."])
            }
            hasBinaryUnsavedChanges = false
            refreshDiskFingerprint()
            binaryStatusSummary = "PDF · Page 1 of \(pdfDoc.pageCount)"
            return true

        default:
            return false
        }
    }

    public static func load(from url: URL) throws -> EditorDocument {
        let ext = url.pathExtension.lowercased()

        // Rich binary documents handled by Sable's native viewers (Word, Excel, PDF)
        let officeAndPDFExts: Set<String> = ["docx", "doc", "xlsx", "xls", "pdf"]
        if officeAndPDFExts.contains(ext) {
            let doc = EditorDocument(fileURL: url, content: "", language: .plainText)
            doc.isReadOnly = true
            switch ext {
            case "docx", "doc": doc.binaryStatusSummary = "Word · Preview"
            case "xlsx": doc.binaryStatusSummary = "Excel"
            case "xls": doc.binaryStatusSummary = "Excel (.xls) · Read-Only"
            case "pdf": doc.binaryStatusSummary = "PDF"
            default: break
            }
            return doc
        }

        let data = try Data(contentsOf: url)
        let binaryExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "ico", "icns", "zip", "gz", "tar", "dmg", "woff", "woff2", "ttf", "otf", "mp3", "mp4", "mov"]
        let isBinary = binaryExts.contains(ext) || data.prefix(512).contains(0)
        if isBinary {
            let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
            let preview = "// Binary file: \(url.lastPathComponent) (\(sizeStr))\n// Binary files cannot be edited as plain text.\n"
            let doc = EditorDocument(fileURL: url, content: preview, language: .plainText)
            doc.isReadOnly = true
            return doc
        }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return EditorDocument(fileURL: url, content: text)
    }
}
