import AppKit
import Foundation
import Observation

public enum SplitLayout: String, CaseIterable, Identifiable, Sendable {
    case single = "Single"
    case twoColumns = "2 Columns"
    case twoRows = "2 Rows"

    public var id: String { rawValue }
}

public enum DocumentViewMode: String, CaseIterable, Identifiable, Sendable {
    case source = "Source"
    case split = "Split"
    case preview = "Preview"

    public var id: String { rawValue }
}

public typealias MarkdownViewMode = DocumentViewMode

public enum EditorZoomMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case canvas = "canvas"
    case fontSize = "fontSize"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .canvas: return "Canvas Zoom (Scale View)"
        case .fontSize: return "Font Size (Reflow Text)"
        }
    }
}

public enum OverlayMode: Equatable, Sendable {
    case none
    case gotoAnything(initialPrefix: String)
    case commandPalette
}

public enum BottomPanelMode: Equatable, Sendable {
    case none
    case find
    case findAndReplace
    case projectSearch
}

@MainActor
@Observable
public final class EditorPane: Identifiable {
    public let id: UUID
    public var tabs: [EditorDocument]
    public var activeDocumentID: UUID?

    public init(id: UUID = UUID(), tabs: [EditorDocument] = [], activeDocumentID: UUID? = nil) {
        self.id = id
        self.tabs = tabs
        self.activeDocumentID = activeDocumentID ?? tabs.first?.id
    }

    public var activeDocument: EditorDocument? {
        if let activeDocumentID, let found = tabs.first(where: { $0.id == activeDocumentID }) {
            return found
        }
        return tabs.first
    }
}

public enum EditorCommandAction: Sendable {
    case selectNextOccurrence
    case selectAllOccurrences
    case splitSelectionIntoLines
    case addCursorAbove
    case addCursorBelow
    case duplicateLine
    case toggleComment
    case moveLineUp
    case moveLineDown
    case collapseCursors
    case focusEditor
    case foldBlock
    case unfoldBlock
    case unfoldAll
    case formatJSON
    case minifyJSON
    case sortLinesAsc
    case sortLinesDesc
    case removeDuplicateLines
    case joinLines
    case trimTrailingWhitespace
    case transformCase(TextCaseStyle)
    case stripRTF
    case base64Encode
    case base64Decode
    case urlEncode
    case urlDecode
    case insertUUID
    case insertTimestamp
}

@MainActor
@Observable
public final class WorkspaceState {
    // Workspace folder & files
    public var rootFolderURL: URL?
    public var fileTree: [FileTreeNode] = []
    public var indexedFiles: [URL] = []
    public var recentFolders: [URL] = []
    public var recentFiles: [URL] = []

    // Git awareness
    public var gitBranch: String? = nil
    public var gitBranches: [String] = []
    public var gitFileBadges: [String: GitFileBadge] = [:]
    public var showNewBranchSheet: Bool = false

    // Diff viewer & Zen mode
    public var activeDiffSession: DiffSession? = nil
    public var isZenMode: Bool = false
    private var preZenSidebar: Bool = true
    private var preZenStatusBar: Bool = true
    private var preZenTerminal: Bool = false

    // Split panes
    public var splitLayout: SplitLayout = .single
    public var primaryPane: EditorPane
    public var secondaryPane: EditorPane
    public var activePaneID: UUID

    // UI chrome & user settings
    public var showSidebar: Bool = true {
        didSet { UserDefaults.standard.set(showSidebar, forKey: "sable.showSidebar") }
    }
    public var sidebarWidth: CGFloat = 205 {
        didSet {
            let clamped = max(150, min(340, sidebarWidth))
            if sidebarWidth != clamped { sidebarWidth = clamped }
            UserDefaults.standard.set(Double(sidebarWidth), forKey: "sable.sidebarWidth")
        }
    }
    public var showMinimap: Bool = true {
        didSet { UserDefaults.standard.set(showMinimap, forKey: "sable.showMinimap") }
    }
    public var showStatusBar: Bool = true
    public var previewMode: DocumentViewMode = .source
    public var showPreview: Bool {
        get { previewMode != .source }
        set { previewMode = newValue ? .split : .source }
    }
    public var markdownViewMode: DocumentViewMode {
        get { previewMode }
        set { previewMode = newValue }
    }
    public var showMarkdownPreview: Bool {
        get { showPreview }
        set { showPreview = newValue }
    }
    public var wordWrap: Bool = false {
        didSet { UserDefaults.standard.set(wordWrap, forKey: "sable.wordWrap") }
    }
    public var showIndentGuides: Bool = true {
        didSet { UserDefaults.standard.set(showIndentGuides, forKey: "sable.showIndentGuides") }
    }
    public var showInvisibles: Bool = false {
        didSet { UserDefaults.standard.set(showInvisibles, forKey: "sable.showInvisibles") }
    }
    public var enableAutocomplete: Bool = true {
        didSet { UserDefaults.standard.set(enableAutocomplete, forKey: "sable.enableAutocomplete") }
    }
    public var autoSaveOnFocusLoss: Bool = false {
        didSet { UserDefaults.standard.set(autoSaveOnFocusLoss, forKey: "sable.autoSaveOnFocusLoss") }
    }
    public var confirmBeforeClosingDirtyTab: Bool = true {
        didSet { UserDefaults.standard.set(confirmBeforeClosingDirtyTab, forKey: "sable.confirmCloseDirty") }
    }
    public var defaultTabWidth: Int = 4 {
        didSet { UserDefaults.standard.set(defaultTabWidth, forKey: "sable.defaultTabWidth") }
    }
    public var defaultUseSpaces: Bool = true {
        didSet { UserDefaults.standard.set(defaultUseSpaces, forKey: "sable.defaultUseSpaces") }
    }
    public var fontName: String = "SF Mono" {
        didSet { UserDefaults.standard.set(fontName, forKey: "sable.fontName") }
    }
    public var fontSize: CGFloat = 13.5 {
        didSet {
            let clamped = max(10, min(32, fontSize))
            if fontSize != clamped { fontSize = clamped }
            UserDefaults.standard.set(Double(fontSize), forKey: "sable.fontSize")
        }
    }
    public var zoomMode: EditorZoomMode = .canvas {
        didSet {
            UserDefaults.standard.set(zoomMode.rawValue, forKey: "sable.zoomMode")
            if zoomMode == .fontSize && abs(canvasZoom - 1.0) > 0.001 {
                canvasZoom = 1.0
            }
        }
    }
    public var canvasZoom: CGFloat = 1.0 {
        didSet {
            let clamped = max(0.5, min(3.0, (canvasZoom * 100).rounded() / 100))
            if abs(canvasZoom - clamped) > 0.0001 { canvasZoom = clamped }
        }
    }
    public var lineHeightMultiple: CGFloat = 1.26 {
        didSet {
            let clamped = max(1.05, min(1.8, lineHeightMultiple))
            if lineHeightMultiple != clamped { lineHeightMultiple = clamped }
            UserDefaults.standard.set(Double(lineHeightMultiple), forKey: "sable.lineHeightMultiple")
        }
    }
    public var themeID: EditorThemeID = .nativeDark {
        didSet {
            UserDefaults.standard.set(themeID.rawValue, forKey: "sable.themeID.v2")
            applyWindowAppearance()
        }
    }

    // Overlays & panels
    public var overlayMode: OverlayMode = .none
    public var bottomPanelMode: BottomPanelMode = .none

    // Integrated terminal state
    public var showTerminal: Bool = false
    public var terminalHeight: CGFloat = 220 {
        didSet {
            let clamped = max(120, min(560, terminalHeight))
            if terminalHeight != clamped { terminalHeight = clamped }
            UserDefaults.standard.set(Double(terminalHeight), forKey: "sable.terminalHeight")
        }
    }
    public var terminalSessions: [TerminalSession] = []
    public var activeTerminalID: UUID? = nil
    public var terminalFocusToken: UUID = UUID()

    public var activeTerminalSession: TerminalSession? {
        if let activeTerminalID, let found = terminalSessions.first(where: { $0.id == activeTerminalID }) {
            return found
        }
        return terminalSessions.first
    }

    // In-file Find & Replace state
    public var findQuery: String = "" {
        didSet { refreshFindMatches() }
    }
    public var replaceQuery: String = ""
    public var findOptions: SearchOptions = SearchOptions() {
        didSet { refreshFindMatches() }
    }
    public var findMatches: [DocumentSearchMatch] = []
    public var activeFindMatchIndex: Int = 0

    // Project-wide search state
    public var projectSearchQuery: String = ""
    public var projectSearchFilter: String = ""
    public var projectSearchOptions: SearchOptions = SearchOptions()
    public var projectSearchResults: [WorkspaceFileSearchResult] = []
    public var isSearchingProject: Bool = false

    // Transient status message
    public var statusMessage: String?

    private var untitledCounter: Int = 1
    private var initialWelcomeDocumentID: UUID?

    @ObservationIgnored
    private var editorViews: [UUID: WeakTextViewBox] = [:]
    @ObservationIgnored
    private let fileWatcher = FileWatcher()
    @ObservationIgnored
    private let folderWatcher = FileWatcher()
    @ObservationIgnored
    private var sessionSaveTask: Task<Void, Never>?
    @ObservationIgnored
    private var recentlySavedPaths: [String: Date] = [:]

    private final class WeakTextViewBox {
        weak var view: CodeTextView?
        init(_ view: CodeTextView) { self.view = view }
    }

    public var theme: EditorTheme { themeID.theme }

    public var activePane: EditorPane {
        if splitLayout != .single && activePaneID == secondaryPane.id {
            return secondaryPane
        }
        return primaryPane
    }

    public var activeDocument: EditorDocument? {
        activePane.activeDocument
    }

    public var allOpenDocuments: [EditorDocument] {
        var seen = Set<UUID>()
        var result: [EditorDocument] = []
        for doc in primaryPane.tabs + secondaryPane.tabs {
            if seen.insert(doc.id).inserted {
                result.append(doc)
            }
        }
        return result
    }

    public init(restorePreviousSession: Bool = false, includeWelcomeTab: Bool = true) {
        let ud = UserDefaults.standard
        if let savedTheme = ud.string(forKey: "sable.themeID.v2"),
           let parsed = EditorThemeID(rawValue: savedTheme) {
            self.themeID = parsed
        }
        if let savedFont = ud.string(forKey: "sable.fontName"), !savedFont.isEmpty {
            self.fontName = savedFont
        }
        let savedSize = ud.double(forKey: "sable.fontSize")
        if savedSize >= 10 && savedSize <= 32 {
            self.fontSize = CGFloat(savedSize)
        }
        if let savedZoomMode = ud.string(forKey: "sable.zoomMode"),
           let parsedZoom = EditorZoomMode(rawValue: savedZoomMode) {
            self.zoomMode = parsedZoom
        }
        let savedLH = ud.double(forKey: "sable.lineHeightMultiple")
        if savedLH >= 1.05 && savedLH <= 1.8 {
            self.lineHeightMultiple = CGFloat(savedLH)
        }
        let savedSidebarW = ud.double(forKey: "sable.sidebarWidth")
        if savedSidebarW >= 150 && savedSidebarW <= 340 {
            self.sidebarWidth = CGFloat(savedSidebarW)
        }
        let savedTermH = ud.double(forKey: "sable.terminalHeight")
        if savedTermH >= 120 && savedTermH <= 560 {
            self.terminalHeight = CGFloat(savedTermH)
        }
        if ud.object(forKey: "sable.showSidebar") != nil {
            self.showSidebar = ud.bool(forKey: "sable.showSidebar")
        }
        if ud.object(forKey: "sable.showMinimap") != nil {
            self.showMinimap = ud.bool(forKey: "sable.showMinimap")
        }
        if ud.object(forKey: "sable.wordWrap") != nil {
            self.wordWrap = ud.bool(forKey: "sable.wordWrap")
        }
        if ud.object(forKey: "sable.showIndentGuides") != nil {
            self.showIndentGuides = ud.bool(forKey: "sable.showIndentGuides")
        }
        if ud.object(forKey: "sable.showInvisibles") != nil {
            self.showInvisibles = ud.bool(forKey: "sable.showInvisibles")
        }
        if ud.object(forKey: "sable.enableAutocomplete") != nil {
            self.enableAutocomplete = ud.bool(forKey: "sable.enableAutocomplete")
        }
        if ud.object(forKey: "sable.autoSaveOnFocusLoss") != nil {
            self.autoSaveOnFocusLoss = ud.bool(forKey: "sable.autoSaveOnFocusLoss")
        }
        if ud.object(forKey: "sable.confirmCloseDirty") != nil {
            self.confirmBeforeClosingDirtyTab = ud.bool(forKey: "sable.confirmCloseDirty")
        }
        let savedTab = ud.integer(forKey: "sable.defaultTabWidth")
        if savedTab == 2 || savedTab == 4 || savedTab == 8 {
            self.defaultTabWidth = savedTab
        }
        if ud.object(forKey: "sable.defaultUseSpaces") != nil {
            self.defaultUseSpaces = ud.bool(forKey: "sable.defaultUseSpaces")
        }

        let initialDoc = includeWelcomeTab
            ? WorkspaceState.makeWelcomeDocument()
            : EditorDocument(untitledTitle: "untitled", content: "", language: .plainText)
        let p1 = EditorPane(tabs: [initialDoc], activeDocumentID: initialDoc.id)
        let p2 = EditorPane(tabs: [])
        self.primaryPane = p1
        self.secondaryPane = p2
        self.activePaneID = p1.id
        self.initialWelcomeDocumentID = initialDoc.id

        if restorePreviousSession {
            restoreSession()
        }
    }

    // MARK: - Hot Exit & Session Persistence

    public func scheduleSessionSave() {
        sessionSaveTask?.cancel()
        sessionSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self.saveSessionNow()
        }
    }

    public func saveSessionNow() {
        if SnapshotDirector.isActive { return }
        func serializePane(_ pane: EditorPane) -> PersistedPane {
            let docs = pane.tabs.map { doc -> PersistedDocument in
                let shouldPersistContent = (doc.fileURL == nil) || doc.isDirty
                return PersistedDocument(
                    fileURLPath: doc.fileURL?.path,
                    untitledTitle: doc.untitledTitle,
                    content: shouldPersistContent ? doc.content : nil,
                    languageRaw: doc.language.rawValue,
                    cursorLine: doc.cursorLine,
                    cursorColumn: doc.cursorColumn,
                    tabWidth: doc.tabWidth,
                    useSpaces: doc.useSpaces
                )
            }
            let activeIdx = pane.tabs.firstIndex(where: { $0.id == pane.activeDocumentID }) ?? 0
            return PersistedPane(tabs: docs, activeTabIndex: activeIdx)
        }

        let session = PersistedSession(
            rootFolderPath: rootFolderURL?.path,
            recentFolders: recentFolders.map(\.path),
            recentFiles: recentFiles.map(\.path),
            splitLayoutRaw: splitLayout.rawValue,
            activePaneIndex: activePaneID == secondaryPane.id ? 1 : 0,
            primaryPane: serializePane(primaryPane),
            secondaryPane: serializePane(secondaryPane)
        )
        SessionStore.save(session)
    }

    public func restoreSession() {
        guard let session = SessionStore.load() else { return }

        recentFolders = session.recentFolders
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        recentFiles = session.recentFiles
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }

        if let rootPath = session.rootFolderPath {
            let url = URL(fileURLWithPath: rootPath)
            if FileManager.default.fileExists(atPath: url.path) {
                rootFolderURL = url
                refreshFileTree()
                watchRootFolder(url)
                refreshGitWorkspace()
            }
        }

        func deserializePane(_ persisted: PersistedPane) -> [EditorDocument] {
            var docs: [EditorDocument] = []
            for item in persisted.tabs {
                let lang = SyntaxLanguage(rawValue: item.languageRaw)
                if let path = item.fileURLPath {
                    let url = URL(fileURLWithPath: path)
                    guard FileManager.default.fileExists(atPath: path) else { continue }
                    if let loaded = try? EditorDocument.load(from: url) {
                        if let dirtyOverride = item.content, dirtyOverride != loaded.content {
                            loaded.content = dirtyOverride
                            loaded.wordCount = TextTransformEngine.wordCount(in: dirtyOverride)
                            loaded.lineCount = TextTransformEngine.lineCount(in: dirtyOverride)
                        }
                        if let lang { loaded.language = lang }
                        loaded.tabWidth = item.tabWidth
                        loaded.useSpaces = item.useSpaces
                        loaded.pendingNavigation = EditorDocument.NavigationRequest(line: item.cursorLine, column: item.cursorColumn)
                        docs.append(loaded)
                    }
                } else {
                    let doc = EditorDocument(
                        untitledTitle: item.untitledTitle,
                        content: item.content ?? "",
                        language: lang ?? .plainText
                    )
                    doc.savedContent = "" // preserve dirty indicator if non-empty scratchpad
                    doc.tabWidth = item.tabWidth
                    doc.useSpaces = item.useSpaces
                    doc.pendingNavigation = EditorDocument.NavigationRequest(line: item.cursorLine, column: item.cursorColumn)
                    docs.append(doc)
                }
            }
            return docs
        }

        let restoredPrimary = deserializePane(session.primaryPane)
        let restoredSecondary = deserializePane(session.secondaryPane)

        if !restoredPrimary.isEmpty {
            primaryPane.tabs = restoredPrimary
            let idx = max(0, min(session.primaryPane.activeTabIndex, restoredPrimary.count - 1))
            primaryPane.activeDocumentID = restoredPrimary[idx].id
            initialWelcomeDocumentID = nil
        }

        if !restoredSecondary.isEmpty {
            secondaryPane.tabs = restoredSecondary
            let idx = max(0, min(session.secondaryPane.activeTabIndex, restoredSecondary.count - 1))
            secondaryPane.activeDocumentID = restoredSecondary[idx].id
        }

        if let layout = SplitLayout(rawValue: session.splitLayoutRaw) {
            splitLayout = layout
        }
        activePaneID = (session.activePaneIndex == 1 && splitLayout != .single) ? secondaryPane.id : primaryPane.id

        syncOpenFileWatchers()
        refreshGitForActiveDocument()
    }

    public func handleApplicationWillResignActive() {
        if autoSaveOnFocusLoss {
            for doc in allOpenDocuments where doc.isDirty && doc.fileURL != nil {
                try? saveDocument(doc)
            }
        }
        saveSessionNow()
    }

    // MARK: - Editor View Registration & Dispatch

    public func registerEditorView(_ view: CodeTextView, for paneID: UUID) {
        editorViews[paneID] = WeakTextViewBox(view)
    }

    public func activeEditorView() -> CodeTextView? {
        editorViews[activePane.id]?.view
    }

    public func performEditorAction(_ action: EditorCommandAction) {
        guard let textView = activeEditorView() else { return }
        switch action {
        case .selectNextOccurrence: textView.selectNextOccurrence()
        case .selectAllOccurrences: textView.selectAllOccurrences()
        case .splitSelectionIntoLines: textView.splitSelectionIntoLines()
        case .addCursorAbove: textView.addCursorAbove()
        case .addCursorBelow: textView.addCursorBelow()
        case .duplicateLine: textView.duplicateCurrentLines()
        case .toggleComment: textView.toggleCommentOnCurrentLines()
        case .moveLineUp: textView.moveCurrentLineUp()
        case .moveLineDown: textView.moveCurrentLineDown()
        case .collapseCursors: textView.collapseToPrimaryCursor()
        case .focusEditor: textView.window?.makeFirstResponder(textView)
        case .foldBlock: textView.foldCurrentBlock()
        case .unfoldBlock: textView.unfoldCurrentBlock()
        case .unfoldAll: textView.unfoldAllBlocks()
        case .formatJSON:
            do {
                let formatted = try TextTransformEngine.formatJSON(textView.string, pretty: true)
                textView.applyTextTransform { _ in formatted }
                activeDocument?.language = .json
                flashStatus("Formatted JSON")
            } catch {
                flashStatus("Invalid JSON: \(error.localizedDescription)")
            }
        case .minifyJSON:
            do {
                let minified = try TextTransformEngine.formatJSON(textView.string, pretty: false)
                textView.applyTextTransform { _ in minified }
                flashStatus("Minified JSON")
            } catch {
                flashStatus("Invalid JSON: \(error.localizedDescription)")
            }
        case .sortLinesAsc:
            textView.applyTextTransform { TextTransformEngine.sortLines($0, ascending: true) }
            flashStatus("Sorted lines A → Z")
        case .sortLinesDesc:
            textView.applyTextTransform { TextTransformEngine.sortLines($0, ascending: false) }
            flashStatus("Sorted lines Z → A")
        case .removeDuplicateLines:
            textView.applyTextTransform { TextTransformEngine.removeDuplicateLines($0) }
            flashStatus("Removed duplicate lines")
        case .joinLines:
            textView.applyTextTransform { TextTransformEngine.joinLines($0) }
        case .trimTrailingWhitespace:
            textView.applyTextTransform { TextTransformEngine.trimTrailingWhitespace($0) }
            flashStatus("Trimmed trailing whitespace")
        case .transformCase(let style):
            textView.applyTextTransform { TextTransformEngine.transformCase($0, to: style) }
            flashStatus("Converted to \(style.rawValue)")
        case .stripRTF:
            if let plain = TextTransformEngine.stripRTFToPlainText(textView.string) {
                textView.applyTextTransform { _ in plain }
                flashStatus("Converted RTF to plain text")
            } else {
                flashStatus("Active buffer is not valid RTF")
            }
        case .base64Encode:
            textView.applyTextTransform { TextTransformEngine.base64Encode($0) }
            flashStatus("Encoded Base64")
        case .base64Decode:
            textView.applyTextTransform { input in
                TextTransformEngine.base64Decode(input) ?? input
            }
            flashStatus("Decoded Base64")
        case .urlEncode:
            textView.applyTextTransform { TextTransformEngine.urlEncode($0) }
            flashStatus("URL encoded")
        case .urlDecode:
            textView.applyTextTransform { TextTransformEngine.urlDecode($0) ?? $0 }
            flashStatus("URL decoded")
        case .insertUUID:
            textView.insertLiteralAtCursors(UUID().uuidString.lowercased())
            flashStatus("Inserted UUID")
        case .insertTimestamp:
            textView.insertLiteralAtCursors(TextTransformEngine.currentISOTimestamp())
            flashStatus("Inserted ISO timestamp")
        }
        scheduleSessionSave()
    }

    public func applyWindowAppearance() {
        let appearance = theme.nsAppearance
        for window in NSApp.windows {
            window.appearance = appearance
        }
    }

    // MARK: - Folder, File & Watcher Operations

    public func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Open"
        panel.title = "Open File or Folder"

        if panel.runModal() == .OK {
            for url in panel.urls {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                    if isDir.boolValue {
                        openFolder(url)
                    } else {
                        openFile(url)
                    }
                }
            }
        }
    }

    public func openFolder(_ url: URL) {
        let std = url.standardizedFileURL
        rootFolderURL = std
        recordRecentFolder(std)
        showSidebar = true
        refreshFileTree()
        watchRootFolder(std)
        refreshGitWorkspace()
        scheduleSessionSave()
        flashStatus("Opened folder \(std.lastPathComponent)")
    }

    public func refreshFileTree() {
        guard let root = rootFolderURL else {
            fileTree = []
            indexedFiles = []
            return
        }
        fileTree = FileTreeNode.loadDirectory(at: root, maxDepth: 5)
        indexedFiles = FileTreeNode.collectAllFiles(under: root)
    }

    private func watchRootFolder(_ url: URL) {
        folderWatcher.stopAll()
        folderWatcher.watch(url: url) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshFileTree()
                self?.refreshGitWorkspace()
            }
        }
    }

    private func syncOpenFileWatchers() {
        let urls = Set(allOpenDocuments.compactMap { $0.fileURL?.standardizedFileURL })
        fileWatcher.syncWatchedURLs(urls) { [weak self] changedURL in
            Task { @MainActor [weak self] in
                self?.handleExternalFileChange(at: changedURL)
            }
        }
    }

    private func handleExternalFileChange(at url: URL) {
        let path = url.standardizedFileURL.path
        // Ignore our own saves within the last 1.2s
        if let savedAt = recentlySavedPaths[path], Date().timeIntervalSince(savedAt) < 1.2 {
            return
        }
        guard FileManager.default.fileExists(atPath: path) else { return }

        let matchingDocs = allOpenDocuments.filter { $0.fileURL?.standardizedFileURL.path == path }
        for doc in matchingDocs {
            guard doc.hasChangedOnDisk() else { continue }
            if !doc.isDirty {
                do {
                    try doc.reloadFromDisk()
                    flashStatus("Reloaded \(doc.displayName) from disk")
                } catch {
                    // ignore transient write lock
                }
            } else {
                doc.hasExternalChange = true
            }
        }
        refreshGitWorkspace()
        refreshGitForActiveDocument()
    }

    public func reloadActiveDocumentFromDisk() {
        guard let doc = activeDocument else { return }
        do {
            try doc.reloadFromDisk()
            refreshGitForActiveDocument()
            flashStatus("Reloaded \(doc.displayName)")
        } catch {
            flashStatus("Reload failed: \(error.localizedDescription)")
        }
    }

    public func dismissExternalChangeBanner() {
        activeDocument?.hasExternalChange = false
    }

    // MARK: - Git Refresh & Branch Switching

    public func refreshGitWorkspace() {
        guard let root = rootFolderURL else {
            gitBranch = nil
            gitBranches = []
            gitFileBadges = [:]
            return
        }
        Task {
            let snapshot = await GitService.fetchWorkspaceSnapshot(in: root)
            await MainActor.run {
                self.gitBranch = snapshot.branch
                self.gitBranches = snapshot.branches
                self.gitFileBadges = snapshot.fileBadges
            }
        }
    }

    public func switchGitBranch(to branchName: String) {
        guard let root = rootFolderURL else { return }
        Task {
            let outcome = await GitService.checkoutBranch(branchName, in: root)
            await MainActor.run {
                if outcome.success {
                    self.reloadCleanOpenFilesAfterGitChange()
                    self.refreshFileTree()
                    self.refreshGitWorkspace()
                    self.refreshGitForActiveDocument()
                    self.flashStatus("Switched to branch \(branchName)")
                } else {
                    self.flashStatus("Branch switch failed: \(outcome.message)")
                }
            }
        }
    }

    public func createGitBranch(named branchName: String) {
        let trimmed = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let root = rootFolderURL else { return }
        Task {
            let outcome = await GitService.createAndCheckoutBranch(trimmed, in: root)
            await MainActor.run {
                if outcome.success {
                    self.refreshGitWorkspace()
                    self.refreshGitForActiveDocument()
                    self.flashStatus("Created and switched to \(trimmed)")
                } else {
                    self.flashStatus("Create branch failed: \(outcome.message)")
                }
            }
        }
    }

    public func fetchGitRemote() {
        guard let root = rootFolderURL else { return }
        Task {
            let outcome = await GitService.fetchRemote(in: root)
            await MainActor.run {
                self.refreshGitWorkspace()
                self.flashStatus(outcome.success ? "Fetched remote updates" : "Fetch failed: \(outcome.message)")
            }
        }
    }

    public func pullGitBranch() {
        guard let root = rootFolderURL else { return }
        Task {
            let outcome = await GitService.pullCurrentBranch(in: root)
            await MainActor.run {
                if outcome.success {
                    self.reloadCleanOpenFilesAfterGitChange()
                    self.refreshFileTree()
                    self.refreshGitWorkspace()
                    self.refreshGitForActiveDocument()
                    self.flashStatus("Pulled latest changes")
                } else {
                    self.flashStatus("Pull failed: \(outcome.message)")
                }
            }
        }
    }

    private func reloadCleanOpenFilesAfterGitChange() {
        for doc in allOpenDocuments {
            if let url = doc.fileURL, FileManager.default.fileExists(atPath: url.path) {
                if !doc.isDirty {
                    try? doc.reloadFromDisk()
                } else {
                    doc.hasExternalChange = true
                }
            }
        }
    }

    // MARK: - Zen Mode, Bookmarks, Diff, Snippets & Sidebar File Ops

    public func toggleZenMode() {
        if isZenMode {
            isZenMode = false
            showSidebar = preZenSidebar
            showStatusBar = preZenStatusBar
            showTerminal = preZenTerminal
        } else {
            preZenSidebar = showSidebar
            preZenStatusBar = showStatusBar
            preZenTerminal = showTerminal
            isZenMode = true
            showSidebar = false
            showStatusBar = false
            showTerminal = false
        }
    }

    public func toggleBookmarkAtCurrentLine() {
        guard let doc = activeDocument else { return }
        let line = doc.cursorLine
        if doc.bookmarkedLines.contains(line) {
            doc.bookmarkedLines.remove(line)
            flashStatus("Removed bookmark at line \(line)")
        } else {
            doc.bookmarkedLines.insert(line)
            flashStatus("Bookmarked line \(line)")
        }
    }

    public func jumpToNextBookmark() {
        guard let doc = activeDocument, !doc.bookmarkedLines.isEmpty else {
            flashStatus("No bookmarks in active file")
            return
        }
        let sorted = doc.bookmarkedLines.sorted()
        let next = sorted.first(where: { $0 > doc.cursorLine }) ?? sorted[0]
        doc.pendingNavigation = EditorDocument.NavigationRequest(line: next)
    }

    public func jumpToPreviousBookmark() {
        guard let doc = activeDocument, !doc.bookmarkedLines.isEmpty else {
            flashStatus("No bookmarks in active file")
            return
        }
        let sorted = doc.bookmarkedLines.sorted()
        let prev = sorted.last(where: { $0 < doc.cursorLine }) ?? sorted.last!
        doc.pendingNavigation = EditorDocument.NavigationRequest(line: prev)
    }

    public func clearBookmarks() {
        activeDocument?.bookmarkedLines.removeAll()
        flashStatus("Cleared bookmarks")
    }

    public func compareDocuments(_ lhs: EditorDocument, _ rhs: EditorDocument) {
        activeDiffSession = DiffSession(
            leftTitle: lhs.displayName,
            leftText: lhs.content,
            rightTitle: rhs.displayName,
            rightText: rhs.content
        )
    }

    public func compareFileWithActive(_ url: URL) {
        guard let active = activeDocument else {
            openFile(url)
            return
        }
        do {
            let other = try EditorDocument.load(from: url)
            compareDocuments(active, other)
        } catch {
            flashStatus("Could not read \(url.lastPathComponent)")
        }
    }

    public func openSnippetsFile() {
        let url = CompletionEngine.ensureUserSnippetsFileExists()
        openFile(url)
        flashStatus("Editing custom snippets.json")
    }

    public func createNewFolderInWorkspace(named name: String, inside directory: URL) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let targetURL = directory.appendingPathComponent(trimmed, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: targetURL, withIntermediateDirectories: true)
            refreshFileTree()
            flashStatus("Created folder \(trimmed)")
        } catch {
            flashStatus("Could not create folder: \(error.localizedDescription)")
        }
    }

    public func renameFileOrFolder(at url: URL, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != url.lastPathComponent else { return }
        let destURL = url.deletingLastPathComponent().appendingPathComponent(trimmed)
        do {
            try FileManager.default.moveItem(at: url, to: destURL)
            // Update open tabs pointing to renamed file
            let oldStd = url.standardizedFileURL
            for doc in allOpenDocuments where doc.fileURL?.standardizedFileURL == oldStd {
                doc.fileURL = destURL.standardizedFileURL
                doc.language = SyntaxLanguage.detect(for: destURL)
            }
            syncOpenFileWatchers()
            refreshFileTree()
            refreshGitWorkspace()
            scheduleSessionSave()
            flashStatus("Renamed to \(trimmed)")
        } catch {
            flashStatus("Rename failed: \(error.localizedDescription)")
        }
    }

    public func duplicateFileOrFolder(at url: URL) {
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        let parent = url.deletingLastPathComponent()

        var candidate = parent.appendingPathComponent(ext.isEmpty ? "\(base) copy" : "\(base) copy.\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent(ext.isEmpty ? "\(base) copy \(counter)" : "\(base) copy \(counter).\(ext)")
            counter += 1
        }

        do {
            try FileManager.default.copyItem(at: url, to: candidate)
            refreshFileTree()
            refreshGitWorkspace()
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue {
                openFile(candidate)
            }
            flashStatus("Duplicated to \(candidate.lastPathComponent)")
        } catch {
            flashStatus("Duplicate failed: \(error.localizedDescription)")
        }
    }

    public func refreshGitForActiveDocument() {
        guard let doc = activeDocument, let url = doc.fileURL else { return }
        Task {
            let diff = await GitService.fetchLineDiff(for: url)
            await MainActor.run {
                doc.gitDiffLines = diff
            }
        }
    }

    // MARK: - Tab & Document Lifecycle

    public func openFile(_ url: URL, in targetPane: EditorPane? = nil, line: Int? = nil, column: Int = 1) {
        let std = url.standardizedFileURL
        let pane = targetPane ?? activePane
        activePaneID = pane.id
        recordRecentFile(std)

        if let existing = pane.tabs.first(where: { $0.fileURL?.standardizedFileURL == std }) {
            pane.activeDocumentID = existing.id
            if let line {
                existing.pendingNavigation = EditorDocument.NavigationRequest(line: line, column: column)
            }
            refreshFindMatches()
            refreshGitForActiveDocument()
            scheduleSessionSave()
            return
        }

        let otherPane = pane.id == primaryPane.id ? secondaryPane : primaryPane
        if let shared = otherPane.tabs.first(where: { $0.fileURL?.standardizedFileURL == std }) {
            pane.tabs.append(shared)
            pane.activeDocumentID = shared.id
            if let line {
                shared.pendingNavigation = EditorDocument.NavigationRequest(line: line, column: column)
            }
            refreshFindMatches()
            refreshGitForActiveDocument()
            scheduleSessionSave()
            return
        }

        do {
            let doc = try EditorDocument.load(from: std)
            doc.tabWidth = defaultTabWidth
            doc.useSpaces = defaultUseSpaces

            if let welcomeID = initialWelcomeDocumentID,
               pane.tabs.count == 1,
               let onlyDoc = pane.tabs.first,
               onlyDoc.id == welcomeID,
               !onlyDoc.isDirty {
                pane.tabs = [doc]
                initialWelcomeDocumentID = nil
            } else {
                pane.tabs.append(doc)
            }
            pane.activeDocumentID = doc.id
            if let line {
                doc.pendingNavigation = EditorDocument.NavigationRequest(line: line, column: column)
            }
            syncOpenFileWatchers()
            refreshFindMatches()
            refreshGitForActiveDocument()
            scheduleSessionSave()
        } catch {
            flashStatus("Could not open \(std.lastPathComponent): \(error.localizedDescription)")
        }
    }

    public func openScratchBuffer(title: String = "piped", content: String, language: SyntaxLanguage = .plainText) {
        let pane = activePane
        let doc = EditorDocument(untitledTitle: title, content: content, language: language)
        doc.savedContent = ""
        doc.tabWidth = defaultTabWidth
        doc.useSpaces = defaultUseSpaces
        pane.tabs.append(doc)
        pane.activeDocumentID = doc.id
        refreshFindMatches()
        scheduleSessionSave()
    }

    public func newTab(in targetPane: EditorPane? = nil) {
        let pane = targetPane ?? activePane
        activePaneID = pane.id
        let title = untitledCounter == 1 ? "untitled" : "untitled \(untitledCounter)"
        untitledCounter += 1
        let doc = EditorDocument(untitledTitle: title, content: "", language: .plainText)
        doc.tabWidth = defaultTabWidth
        doc.useSpaces = defaultUseSpaces
        pane.tabs.append(doc)
        pane.activeDocumentID = doc.id
        refreshFindMatches()
        scheduleSessionSave()
    }

    public func closeTab(_ doc: EditorDocument, in pane: EditorPane, skipConfirm: Bool = false) {
        if !skipConfirm && confirmBeforeClosingDirtyTab && doc.isDirty && doc.fileURL != nil {
            let alert = NSAlert()
            alert.messageText = "Save changes to \"\(doc.displayName)\" before closing?"
            alert.informativeText = "Your changes will be lost if you don't save them."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                if doc.isBinaryPreviewOnly {
                    if let handler = doc.binarySaveHandler {
                        if !handler() { return }
                    } else {
                        do {
                            let saved = try doc.saveBinaryDraft()
                            if saved, let url = doc.fileURL {
                                markBinaryFileSaved(at: url, message: "Saved \(doc.displayName)")
                            } else if doc.hasBinaryUnsavedChanges {
                                return
                            }
                        } catch {
                            flashStatus("Save failed: \(error.localizedDescription)")
                            return
                        }
                    }
                } else {
                    try? saveDocument(doc)
                }
            } else if response == .alertThirdButtonReturn {
                return
            }
        }

        guard let idx = pane.tabs.firstIndex(where: { $0.id == doc.id }) else { return }
        pane.tabs.remove(at: idx)
        if pane.activeDocumentID == doc.id {
            if pane.tabs.isEmpty {
                pane.activeDocumentID = nil
            } else {
                let nextIdx = min(idx, pane.tabs.count - 1)
                pane.activeDocumentID = pane.tabs[nextIdx].id
            }
        }
        syncOpenFileWatchers()
        refreshFindMatches()
        refreshGitForActiveDocument()
        scheduleSessionSave()
    }

    public func closeOtherTabs(keeping doc: EditorDocument, in pane: EditorPane) {
        let others = pane.tabs.filter { $0.id != doc.id }
        for other in others {
            closeTab(other, in: pane)
        }
        pane.activeDocumentID = doc.id
        scheduleSessionSave()
    }

    public func closeTabsToRight(of doc: EditorDocument, in pane: EditorPane) {
        guard let idx = pane.tabs.firstIndex(where: { $0.id == doc.id }) else { return }
        let rightTabs = Array(pane.tabs.dropFirst(idx + 1))
        for tab in rightTabs {
            closeTab(tab, in: pane)
        }
        scheduleSessionSave()
    }

    public func moveFileToTrash(_ url: URL) {
        let std = url.standardizedFileURL
        NSWorkspace.shared.recycle([std]) { [weak self] _, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error {
                    self.flashStatus("Could not move to Trash: \(error.localizedDescription)")
                    return
                }
                for pane in [self.primaryPane, self.secondaryPane] {
                    if let openDoc = pane.tabs.first(where: { $0.fileURL?.standardizedFileURL == std }) {
                        self.closeTab(openDoc, in: pane, skipConfirm: true)
                    }
                }
                self.refreshFileTree()
                self.refreshGitWorkspace()
                self.flashStatus("Moved \(std.lastPathComponent) to Trash")
            }
        }
    }

    public func openDirectoryInTerminal(_ directory: URL) {
        openTerminal()
        if let session = activeTerminalSession {
            session.runCommand("cd \(TerminalSession.shellQuote(directory.path))")
        }
    }

    public func searchInDirectory(_ directory: URL) {
        if let root = rootFolderURL, directory.path.hasPrefix(root.path) {
            let rel = String(directory.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            projectSearchFilter = rel
        } else {
            projectSearchFilter = directory.lastPathComponent
        }
        bottomPanelMode = .projectSearch
    }

    public func findSelectionInWorkspace(_ query: String) {
        projectSearchQuery = query
        bottomPanelMode = .projectSearch
        runProjectSearch()
    }

    public func runFileInTerminal(_ url: URL) {
        openTerminal()
        guard let session = activeTerminalSession else { return }
        if let cmd = TerminalSession.runCommandForFile(at: url) {
            session.runCommand(cmd)
            flashStatus("Running \(url.lastPathComponent)...")
        } else {
            session.runCommand("cd \(TerminalSession.shellQuote(url.deletingLastPathComponent().path))")
            flashStatus("Opened terminal in \(url.deletingLastPathComponent().lastPathComponent)")
        }
    }

    public func closeActiveTab() {
        guard let doc = activeDocument else { return }
        closeTab(doc, in: activePane)
    }

    public func moveTab(draggedID: UUID, before targetID: UUID, in pane: EditorPane) {
        guard draggedID != targetID,
              let fromIdx = pane.tabs.firstIndex(where: { $0.id == draggedID }),
              let toIdx = pane.tabs.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        let item = pane.tabs.remove(at: fromIdx)
        pane.tabs.insert(item, at: toIdx)
        scheduleSessionSave()
    }

    public func selectTab(atOneBasedIndex index: Int) {
        let zeroIdx = index - 1
        guard zeroIdx >= 0 && zeroIdx < activePane.tabs.count else { return }
        activePane.activeDocumentID = activePane.tabs[zeroIdx].id
        refreshFindMatches()
        refreshGitForActiveDocument()
        scheduleSessionSave()
    }

    private func saveDocument(_ doc: EditorDocument) throws {
        if let path = doc.fileURL?.standardizedFileURL.path {
            recentlySavedPaths[path] = Date()
        }
        try doc.save()
        refreshGitWorkspace()
        refreshGitForActiveDocument()
        scheduleSessionSave()
    }

    public func saveActiveDocument() {
        guard let doc = activeDocument else { return }
        if doc.isBinaryPreviewOnly {
            if doc.hasBinaryUnsavedChanges {
                if let handler = doc.binarySaveHandler {
                    _ = handler()
                } else {
                    do {
                        if try doc.saveBinaryDraft(), let url = doc.fileURL {
                            markBinaryFileSaved(at: url, message: "Saved \(doc.displayName)")
                        }
                    } catch {
                        flashStatus("Save failed: \(error.localizedDescription)")
                    }
                }
            }
            return
        }
        if doc.fileURL != nil {
            do {
                try saveDocument(doc)
                flashStatus("Saved \(doc.displayName)")
            } catch {
                flashStatus("Save failed: \(error.localizedDescription)")
            }
        } else {
            saveActiveDocumentAs()
        }
    }

    public func markBinaryFileSaved(at url: URL, message: String) {
        let stdPath = url.standardizedFileURL.path
        recentlySavedPaths[stdPath] = Date()
        for doc in allOpenDocuments where doc.fileURL?.standardizedFileURL.path == stdPath {
            doc.refreshDiskFingerprint()
        }
        flashStatus(message)
    }

    public func saveActiveDocumentAs() {
        guard let doc = activeDocument else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = doc.displayName
        if let root = rootFolderURL {
            panel.directoryURL = root
        }
        if panel.runModal() == .OK, let url = panel.url {
            do {
                recentlySavedPaths[url.standardizedFileURL.path] = Date()
                try doc.saveAs(to: url)
                recordRecentFile(url.standardizedFileURL)
                syncOpenFileWatchers()
                refreshFileTree()
                refreshGitWorkspace()
                refreshGitForActiveDocument()
                scheduleSessionSave()
                flashStatus("Saved \(url.lastPathComponent)")
            } catch {
                flashStatus("Save failed: \(error.localizedDescription)")
            }
        }
    }

    public func createNewFileInWorkspace(named name: String, inside directory: URL) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let targetURL = directory.appendingPathComponent(trimmed)
        if !FileManager.default.fileExists(atPath: targetURL.path) {
            FileManager.default.createFile(atPath: targetURL.path, contents: Data())
        }
        refreshFileTree()
        openFile(targetURL)
    }

    private func recordRecentFolder(_ url: URL) {
        recentFolders.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        recentFolders.insert(url, at: 0)
        if recentFolders.count > 10 { recentFolders = Array(recentFolders.prefix(10)) }
    }

    private func recordRecentFile(_ url: URL) {
        recentFiles.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        recentFiles.insert(url, at: 0)
        if recentFiles.count > 15 { recentFiles = Array(recentFiles.prefix(15)) }
    }

    public func clearRecentItems() {
        recentFolders.removeAll()
        recentFiles.removeAll()
        scheduleSessionSave()
    }

    // MARK: - Split Layout Management

    public func setSplitLayout(_ layout: SplitLayout) {
        splitLayout = layout
        if layout != .single && secondaryPane.tabs.isEmpty {
            if let current = primaryPane.activeDocument {
                secondaryPane.tabs.append(current)
                secondaryPane.activeDocumentID = current.id
            } else {
                newTab(in: secondaryPane)
            }
        } else if layout == .single {
            activePaneID = primaryPane.id
        }
        scheduleSessionSave()
    }

    public func moveActiveTabToOtherPane() {
        if splitLayout == .single {
            setSplitLayout(.twoColumns)
        }
        let source = activePane
        let dest = source.id == primaryPane.id ? secondaryPane : primaryPane
        guard let doc = source.activeDocument else { return }
        if !dest.tabs.contains(where: { $0.id == doc.id }) {
            dest.tabs.append(doc)
        }
        dest.activeDocumentID = doc.id
        if source.tabs.count > 1 {
            closeTab(doc, in: source, skipConfirm: true)
        }
        activePaneID = dest.id
        scheduleSessionSave()
    }

    // MARK: - Overlays & Panels

    public func openGotoAnything(prefix: String = "") {
        overlayMode = .gotoAnything(initialPrefix: prefix)
    }

    public func openCommandPalette() {
        overlayMode = .commandPalette
    }

    public func dismissOverlay() {
        overlayMode = .none
        performEditorAction(.focusEditor)
    }

    public func openFindPanel(withReplace: Bool = false) {
        if let tv = activeEditorView() {
            let sel = tv.selectedRange()
            if sel.length > 0 && sel.length < 120 {
                let ns = tv.string as NSString
                let snippet = ns.substring(with: sel)
                if !snippet.contains("\n") {
                    findQuery = snippet
                }
            }
        }
        bottomPanelMode = withReplace ? .findAndReplace : .find
        refreshFindMatches()
    }

    public func openProjectSearch() {
        if let tv = activeEditorView() {
            let sel = tv.selectedRange()
            if sel.length > 0 && sel.length < 120 {
                let ns = tv.string as NSString
                let snippet = ns.substring(with: sel)
                if !snippet.contains("\n") {
                    projectSearchQuery = snippet
                }
            }
        }
        bottomPanelMode = .projectSearch
    }

    public func closeBottomPanel() {
        bottomPanelMode = .none
        performEditorAction(.focusEditor)
    }

    // MARK: - Integrated Terminal

    private func defaultTerminalWorkingDirectory() -> URL {
        if let root = rootFolderURL, FileManager.default.fileExists(atPath: root.path) {
            return root
        }
        if let fileDir = activeDocument?.fileURL?.deletingLastPathComponent(),
           FileManager.default.fileExists(atPath: fileDir.path) {
            return fileDir
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public func toggleTerminal() {
        if showTerminal {
            showTerminal = false
            performEditorAction(.focusEditor)
        } else {
            openTerminal()
        }
    }

    public func openTerminal() {
        if terminalSessions.isEmpty {
            newTerminalSession()
        } else {
            showTerminal = true
            focusTerminal()
        }
    }

    public func newTerminalSession() {
        let cwd = defaultTerminalWorkingDirectory()
        let session = TerminalSession(workingDirectory: cwd)
        terminalSessions.append(session)
        activeTerminalID = session.id
        showTerminal = true
        session.start()
        focusTerminal()
    }

    public func closeTerminalSession(_ session: TerminalSession) {
        session.stop()
        terminalSessions.removeAll { $0.id == session.id }
        if activeTerminalID == session.id {
            activeTerminalID = terminalSessions.last?.id
        }
        if terminalSessions.isEmpty {
            showTerminal = false
            performEditorAction(.focusEditor)
        }
    }

    public func focusTerminal() {
        terminalFocusToken = UUID()
    }

    public func stopAllTerminals() {
        for s in terminalSessions {
            s.stop()
        }
    }

    /// Sublime-style `⌘B`: auto-save (if backed by disk) and run the active script in the terminal!
    /// Even works for unsaved scratchpad scripts (Swift, Python, JS/TS, Shell).
    public func runActiveFileInTerminal() {
        guard let doc = activeDocument else {
            openTerminal()
            return
        }

        if let url = doc.fileURL {
            if doc.isDirty {
                try? saveDocument(doc)
            }
            openTerminal()
            guard let session = activeTerminalSession else { return }

            if let cmd = TerminalSession.runCommandForFile(at: url) {
                session.runCommand(cmd)
                flashStatus("Running \(doc.displayName)...")
            } else {
                flashStatus("No default runner for .\(url.pathExtension) — run manually in terminal")
            }
            return
        }

        // Unsaved scratchpad script runner
        let extAndRunner: (String, (String) -> String)? = {
            switch doc.language {
            case .python: return ("py", { "python3 \(TerminalSession.shellQuote($0))" })
            case .javascript: return ("mjs", { "node \(TerminalSession.shellQuote($0))" })
            case .typescript: return ("ts", { "npx tsx \(TerminalSession.shellQuote($0))" })
            case .shell: return ("sh", { "bash \(TerminalSession.shellQuote($0))" })
            case .swift: return ("swift", { "swift \(TerminalSession.shellQuote($0))" })
            case .go: return ("go", { "go run \(TerminalSession.shellQuote($0))" })
            case .rust: return ("rs", { "rustc \(TerminalSession.shellQuote($0)) -o /tmp/sable_rs_bin && /tmp/sable_rs_bin" })
            case .c: return ("c", { "clang \(TerminalSession.shellQuote($0)) -o /tmp/sable_c_bin && /tmp/sable_c_bin" })
            default: return nil
            }
        }()

        openTerminal()
        guard let (ext, makeCmd) = extAndRunner, let session = activeTerminalSession else {
            flashStatus("Set syntax (e.g. Python, JS, Swift, Shell) or save file to run with ⌘B")
            return
        }

        let tmpURL = URL(fileURLWithPath: "/tmp/sable-run-\(UUID().uuidString.prefix(8)).\(ext)")
        do {
            try doc.content.write(to: tmpURL, atomically: true, encoding: .utf8)
            session.runCommand(makeCmd(tmpURL.path))
            flashStatus("Running scratchpad (\(doc.language.rawValue))...")
        } catch {
            flashStatus("Could not run scratchpad: \(error.localizedDescription)")
        }
    }

    // MARK: - In-File Find & Replace

    public func refreshFindMatches() {
        guard let doc = activeDocument, !findQuery.isEmpty else {
            findMatches = []
            activeFindMatchIndex = 0
            return
        }
        findMatches = SearchEngine.findMatches(in: doc.content, query: findQuery, options: findOptions)
        if activeFindMatchIndex >= findMatches.count {
            activeFindMatchIndex = 0
        }
    }

    public func findNext() {
        guard !findMatches.isEmpty, let doc = activeDocument else { return }
        activeFindMatchIndex = (activeFindMatchIndex + 1) % findMatches.count
        let m = findMatches[activeFindMatchIndex]
        doc.pendingNavigation = EditorDocument.NavigationRequest(line: m.line, column: m.column, range: m.range)
    }

    public func findPrevious() {
        guard !findMatches.isEmpty, let doc = activeDocument else { return }
        activeFindMatchIndex = (activeFindMatchIndex - 1 + findMatches.count) % findMatches.count
        let m = findMatches[activeFindMatchIndex]
        doc.pendingNavigation = EditorDocument.NavigationRequest(line: m.line, column: m.column, range: m.range)
    }

    public func replaceCurrentMatch() {
        guard !findMatches.isEmpty, let doc = activeDocument else { return }
        let idx = max(0, min(activeFindMatchIndex, findMatches.count - 1))
        let match = findMatches[idx]
        let mutable = NSMutableString(string: doc.content)
        guard match.range.location + match.range.length <= mutable.length else { return }
        mutable.replaceCharacters(in: match.range, with: replaceQuery)
        doc.applyExternalContent(mutable as String)
        refreshFindMatches()
        scheduleSessionSave()
        if !findMatches.isEmpty {
            let nextIdx = min(idx, findMatches.count - 1)
            activeFindMatchIndex = nextIdx
            let next = findMatches[nextIdx]
            doc.pendingNavigation = EditorDocument.NavigationRequest(line: next.line, column: next.column, range: next.range)
        }
    }

    public func replaceAllMatches() {
        guard let doc = activeDocument, !findQuery.isEmpty else { return }
        let result = SearchEngine.replaceAll(in: doc.content, query: findQuery, replacement: replaceQuery, options: findOptions)
        if result.count > 0 {
            doc.applyExternalContent(result.text)
            refreshFindMatches()
            scheduleSessionSave()
            flashStatus("Replaced \(result.count) occurrence\(result.count == 1 ? "" : "s")")
        }
    }

    // MARK: - Project Search

    public func runProjectSearch() {
        guard !projectSearchQuery.isEmpty else {
            projectSearchResults = []
            return
        }
        guard let root = rootFolderURL else {
            var results: [WorkspaceFileSearchResult] = []
            for doc in allOpenDocuments {
                let matches = SearchEngine.findMatches(in: doc.content, query: projectSearchQuery, options: projectSearchOptions)
                if !matches.isEmpty {
                    let fakeURL = doc.fileURL ?? URL(fileURLWithPath: "/\(doc.displayName)")
                    results.append(WorkspaceFileSearchResult(fileURL: fakeURL, relativePath: doc.displayName, matches: matches))
                }
            }
            projectSearchResults = results
            return
        }

        let files = indexedFiles.isEmpty ? FileTreeNode.collectAllFiles(under: root) : indexedFiles
        let query = projectSearchQuery
        let filter = projectSearchFilter
        let options = projectSearchOptions

        isSearchingProject = true
        Task.detached(priority: .userInitiated) {
            let found = SearchEngine.searchWorkspace(
                rootURL: root,
                files: files,
                query: query,
                options: options,
                fileFilter: filter
            )
            await MainActor.run {
                self.projectSearchResults = found
                self.isSearchingProject = false
            }
        }
    }

    public func zoomIn() {
        switch zoomMode {
        case .canvas:
            canvasZoom = min(3.0, canvasZoom + 0.1)
        case .fontSize:
            fontSize = min(32, fontSize + 1)
        }
    }

    public func zoomOut() {
        switch zoomMode {
        case .canvas:
            canvasZoom = max(0.5, canvasZoom - 0.1)
        case .fontSize:
            fontSize = max(10, fontSize - 1)
        }
    }

    public func resetZoom() {
        switch zoomMode {
        case .canvas:
            canvasZoom = 1.0
        case .fontSize:
            fontSize = 13.5
        }
    }

    public var zoomPercentage: Int {
        switch zoomMode {
        case .canvas:
            return Int((canvasZoom * 100).rounded())
        case .fontSize:
            return Int(((fontSize / 13.5) * 100).rounded())
        }
    }

    public func flashStatus(_ message: String) {
        statusMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if self.statusMessage == message {
                self.statusMessage = nil
            }
        }
    }

    // MARK: - Sample Welcome Document

    private static func makeWelcomeDocument() -> EditorDocument {
        let sample = """
        // Welcome to Sable — Native macOS Code Editor
        // Fast, distraction-free editing built natively for macOS.
        //
        // Signature Shortcuts:
        //   ⌘P          Goto Anything (files, :line, @symbol)
        //   ⇧⌘P         Command Palette (themes, tools, layouts, commands)
        //   ⌘D          Quick Add Next Occurrence (multi-cursor)
        //   ⌃⌘G         Select All Occurrences
        //   ⌥-Click     Add or remove a cursor anywhere
        //   ⌃⇧↑ / ⌃⇧↓   Add cursor on line above / below
        //   ⇧⌘L         Split selection into lines
        //   ⇧⌘D         Duplicate line or selection
        //   ⌘/          Toggle line comment
        //   ⌥⌘[ / ⌥⌘]   Fold / Unfold code block
        //   ⌘J          Join lines
        //   ⇧⌘V         Toggle Markdown Preview
        //   ⌘F / ⌥⌘F    Find / Find & Replace
        //   ⇧⌘F         Find in Files across workspace
        //   ⌘\\          Toggle Sidebar   |   ⌘,  Settings

        import Foundation

        struct WorkspaceEngine {
            let name: String
            let themes: [String]
            var activeTheme: String

            mutating func switchTheme(to theme: String) -> Bool {
                guard themes.contains(theme) else { return false }
                activeTheme = theme
                return true
            }

            func summarize() -> String {
                let count = themes.count
                return "\\(name) ready with \\(count) themes (active: \\(activeTheme))"
            }
        }

        // Try pressing ⌘D on "theme" above to edit every occurrence at once!
        var editor = WorkspaceEngine(
            name: "Sable",
            themes: ["Native macOS Dark", "Native macOS Light", "Mariana", "Monokai"],
            activeTheme: "Native macOS Dark"
        )
        print(editor.summarize())
        """
        return EditorDocument(untitledTitle: "Welcome.swift", content: sample, language: .swift)
    }
}
