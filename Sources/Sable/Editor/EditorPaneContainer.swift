import AppKit
import SwiftUI

/// NSScrollView subclass adding Cmd + Scroll Wheel zooming on top of native pinch magnification.
public final class EditorScrollView: NSScrollView {
    public var onCommandScrollZoom: ((_ deltaY: CGFloat) -> Void)?

    public override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command), abs(event.scrollingDeltaY) > 0.1 {
            onCommandScrollZoom?(event.scrollingDeltaY)
            return
        }
        super.scrollWheel(with: event)
    }
}

/// Native AppKit container hosting [LineNumberGutterView | EditorScrollView(CodeTextView) | MinimapView].
public final class EditorCompositeNSView: NSView {
    private static let maxTextExtent: CGFloat = 10_000_000

    public let gutterView = LineNumberGutterView()
    public let scrollView = EditorScrollView()
    public let textView: CodeTextView
    public let minimapView = MinimapView()

    public var onLiveMagnificationChange: ((CGFloat) -> Void)?

    public var showMinimap: Bool = true {
        didSet {
            minimapView.isHidden = !showMinimap
            needsLayout = true
        }
    }

    public var wordWrap: Bool = false {
        didSet { configureWordWrap() }
    }

    public var allowsCanvasMagnification: Bool = true {
        didSet {
            scrollView.allowsMagnification = allowsCanvasMagnification
            if !allowsCanvasMagnification && abs(scrollView.magnification - 1.0) > 0.001 {
                scrollView.magnification = 1.0
                needsLayout = true
                gutterView.needsDisplay = true
                minimapView.needsDisplay = true
            }
        }
    }

    private var scrollObserver: NSObjectProtocol?
    private var liveMagnifyObserver: NSObjectProtocol?
    private var endMagnifyObserver: NSObjectProtocol?
    private let minimapWidth: CGFloat = 96

    public override init(frame frameRect: NSRect) {
        let initialSize = NSSize(
            width: max(frameRect.width, 600),
            height: max(frameRect.height, 400)
        )
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: Self.maxTextExtent, height: Self.maxTextExtent))
        container.widthTracksTextView = false
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)

        self.textView = CodeTextView(frame: NSRect(origin: .zero, size: initialSize), textContainer: container)
        super.init(frame: frameRect)

        setupHierarchy()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    deinit {
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
        if let liveMagnifyObserver {
            NotificationCenter.default.removeObserver(liveMagnifyObserver)
        }
        if let endMagnifyObserver {
            NotificationCenter.default.removeObserver(endMagnifyObserver)
        }
    }

    private func setupHierarchy() {
        wantsLayer = true
        clipsToBounds = true

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.5
        scrollView.maxMagnification = 3.0
        scrollView.magnification = 1.0
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true

        textView.minSize = NSSize(width: 200, height: 200)
        textView.maxSize = NSSize(width: Self.maxTextExtent, height: Self.maxTextExtent)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = []

        gutterView.clipsToBounds = true
        minimapView.clipsToBounds = true
        gutterView.textView = textView
        minimapView.textView = textView
        textView.gutterView = gutterView
        textView.minimapView = minimapView

        addSubview(gutterView)
        addSubview(scrollView)
        addSubview(minimapView)

        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.gutterView.updateRequiredWidth()
            self.gutterView.needsDisplay = true
            self.minimapView.needsDisplay = true
            if self.allowsCanvasMagnification {
                self.onLiveMagnificationChange?(self.scrollView.magnification)
            }
        }

        let handleMagnify: (Notification) -> Void = { [weak self] _ in
            guard let self else { return }
            self.gutterView.updateRequiredWidth()
            self.needsLayout = true
            self.gutterView.needsDisplay = true
            self.minimapView.needsDisplay = true
            self.onLiveMagnificationChange?(self.scrollView.magnification)
        }

        liveMagnifyObserver = NotificationCenter.default.addObserver(
            forName: NSScrollView.willStartLiveMagnifyNotification,
            object: scrollView,
            queue: .main,
            using: handleMagnify
        )
        endMagnifyObserver = NotificationCenter.default.addObserver(
            forName: NSScrollView.didEndLiveMagnifyNotification,
            object: scrollView,
            queue: .main,
            using: handleMagnify
        )
    }

    public func setCanvasMagnification(_ target: CGFloat) {
        let clamped = max(scrollView.minMagnification, min(scrollView.maxMagnification, target))
        guard abs(scrollView.magnification - clamped) > 0.005 else { return }
        // Preserve top-left visible origin cleanly when zooming via keyboard/buttons
        let visibleCenter = NSPoint(
            x: scrollView.contentView.bounds.minX,
            y: scrollView.contentView.bounds.minY + scrollView.contentView.bounds.height * 0.25
        )
        scrollView.setMagnification(clamped, centeredAt: visibleCenter)
        gutterView.updateRequiredWidth()
        needsLayout = true
        gutterView.needsDisplay = true
        minimapView.needsDisplay = true
    }

    private func configureWordWrap() {
        guard let container = textView.textContainer else { return }
        let contentW = max(200, scrollView.contentSize.width)
        if wordWrap {
            scrollView.hasHorizontalScroller = false
            textView.isHorizontallyResizable = false
            container.widthTracksTextView = true
            container.containerSize = NSSize(width: contentW, height: Self.maxTextExtent)
            textView.frame.size.width = contentW
        } else {
            scrollView.hasHorizontalScroller = true
            textView.isHorizontallyResizable = true
            container.widthTracksTextView = false
            container.containerSize = NSSize(width: Self.maxTextExtent, height: Self.maxTextExtent)
        }
        if let lm = textView.layoutManager {
            lm.ensureLayout(for: container)
        }
        needsLayout = true
        textView.needsDisplay = true
        gutterView.needsDisplay = true
    }

    public override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }

        let gutterW = gutterView.requiredWidth
        let mapW = showMinimap ? minimapWidth : 0
        let scrollW = max(80, bounds.width - gutterW - mapW)

        gutterView.frame = NSRect(x: 0, y: 0, width: gutterW, height: bounds.height)
        scrollView.frame = NSRect(x: gutterW, y: 0, width: scrollW, height: bounds.height)
        minimapView.frame = NSRect(x: gutterW + scrollW, y: 0, width: mapW, height: bounds.height)

        let contentSize = scrollView.contentSize
        textView.minSize = NSSize(width: max(80, contentSize.width), height: max(80, contentSize.height))

        if wordWrap {
            textView.frame.size.width = contentSize.width
            textView.textContainer?.containerSize = NSSize(width: contentSize.width, height: Self.maxTextExtent)
        } else if textView.frame.width < contentSize.width {
            textView.frame.size.width = contentSize.width
        }

        if let lm = textView.layoutManager, let tc = textView.textContainer {
            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc)
            let targetHeight = max(contentSize.height, ceil(used.height + textView.textContainerInset.height * 2 + 40))
            let targetWidth = wordWrap
                ? contentSize.width
                : max(contentSize.width, ceil(used.width + textView.textContainerInset.width * 2 + 40))
            if abs(textView.frame.height - targetHeight) > 1 || abs(textView.frame.width - targetWidth) > 1 {
                textView.setFrameSize(NSSize(width: targetWidth, height: targetHeight))
            }
        }

        textView.needsDisplay = true
        gutterView.needsDisplay = true
        minimapView.needsDisplay = true
    }
}

public struct EditorPaneContainer: NSViewRepresentable {
    public let paneID: UUID
    public let document: EditorDocument
    public let workspace: WorkspaceState

    public final class Coordinator {
        var loadedDocumentID: UUID?
        var lastExternalRevision: Int = -1
        var lastNavigationID: UUID?
        var lastThemeID: EditorThemeID?
        var lastFontName: String = ""
        var lastFontSize: CGFloat = 0
        var lastLineHeight: CGFloat = 0
        var lastLanguage: SyntaxLanguage?
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: EditorCompositeNSView, context: Context) -> CGSize? {
        CGSize(
            width: proposal.width ?? 600,
            height: proposal.height ?? 400
        )
    }

    public func makeNSView(context: Context) -> EditorCompositeNSView {
        let composite = EditorCompositeNSView(frame: .zero)
        let tv = composite.textView

        workspace.registerEditorView(tv, for: paneID)

        tv.onFocusGained = { [weak workspace] in
            Task { @MainActor in
                workspace?.activePaneID = paneID
                workspace?.refreshFindMatches()
            }
        }

        composite.onLiveMagnificationChange = { [weak workspace] mag in
            Task { @MainActor in
                guard let workspace, workspace.zoomMode == .canvas else { return }
                let rounded = (mag * 100).rounded() / 100
                if abs(workspace.canvasZoom - rounded) > 0.005 {
                    workspace.canvasZoom = rounded
                }
            }
        }

        composite.scrollView.onCommandScrollZoom = { [weak workspace] deltaY in
            Task { @MainActor in
                guard let workspace else { return }
                if deltaY > 0 {
                    workspace.zoomIn()
                } else {
                    workspace.zoomOut()
                }
            }
        }

        return composite
    }

    public func updateNSView(_ composite: EditorCompositeNSView, context: Context) {
        let coord = context.coordinator
        let tv = composite.textView

        workspace.registerEditorView(tv, for: paneID)

        // Update callbacks to always point to the current document
        tv.onTextChange = { [weak document, weak workspace] newText in
            Task { @MainActor in
                document?.updateFromEditorText(newText)
                workspace?.scheduleSessionSave()
                if workspace?.activeDocument?.id == document?.id {
                    workspace?.refreshFindMatches()
                }
            }
        }

        tv.onCursorTelemetryChange = { [weak document] line, col, count, selChars, selLines in
            Task { @MainActor in
                guard let document else { return }
                document.cursorLine = line
                document.cursorColumn = col
                document.cursorCount = count
                document.selectedCharCount = selChars
                document.selectedLineCount = selLines
            }
        }

        tv.documentFileURL = document.fileURL
        tv.onContextMenuAction = { [weak document, weak workspace] action in
            Task { @MainActor in
                guard let workspace else { return }
                switch action {
                case .findSelection(let query):
                    workspace.findQuery = query
                    workspace.bottomPanelMode = .find
                    workspace.refreshFindMatches()
                case .findSelectionInFiles(let query):
                    workspace.findSelectionInWorkspace(query)
                case .gotoSymbol:
                    workspace.openGotoAnything(prefix: "@")
                case .commandPalette:
                    workspace.openCommandPalette()
                case .runActiveFile:
                    workspace.runActiveFileInTerminal()
                case .openFolderInTerminal:
                    if let dir = document?.fileURL?.deletingLastPathComponent() {
                        workspace.openDirectoryInTerminal(dir)
                    }
                case .revealInFinder:
                    if let url = document?.fileURL {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                case .copyFilePath:
                    if let path = document?.fileURL?.path {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(path, forType: .string)
                        workspace.flashStatus("Copied file path")
                    }
                case .toggleBookmark: workspace.toggleBookmarkAtCurrentLine()
                case .formatJSON: workspace.performEditorAction(.formatJSON)
                case .minifyJSON: workspace.performEditorAction(.minifyJSON)
                case .sortLinesAsc: workspace.performEditorAction(.sortLinesAsc)
                case .sortLinesDesc: workspace.performEditorAction(.sortLinesDesc)
                case .removeDuplicateLines: workspace.performEditorAction(.removeDuplicateLines)
                case .joinLines: workspace.performEditorAction(.joinLines)
                case .trimTrailingWhitespace: workspace.performEditorAction(.trimTrailingWhitespace)
                case .transformCase(let style): workspace.performEditorAction(.transformCase(style))
                case .stripRTF: workspace.performEditorAction(.stripRTF)
                case .base64Encode: workspace.performEditorAction(.base64Encode)
                case .base64Decode: workspace.performEditorAction(.base64Decode)
                case .urlEncode: workspace.performEditorAction(.urlEncode)
                case .urlDecode: workspace.performEditorAction(.urlDecode)
                case .insertUUID: workspace.performEditorAction(.insertUUID)
                case .insertTimestamp: workspace.performEditorAction(.insertTimestamp)
                }
            }
        }

        // Theme & visual settings
        let theme = workspace.theme
        if coord.lastThemeID != theme.id {
            coord.lastThemeID = theme.id
            composite.scrollView.backgroundColor = theme.editorBackgroundNS
            tv.theme = theme
            composite.minimapView.theme = theme
        }

        if coord.lastFontName != workspace.fontName {
            coord.lastFontName = workspace.fontName
            tv.editorFontName = workspace.fontName
        }

        if coord.lastFontSize != workspace.fontSize {
            coord.lastFontSize = workspace.fontSize
            tv.editorFontSize = workspace.fontSize
        }

        if coord.lastLineHeight != workspace.lineHeightMultiple {
            coord.lastLineHeight = workspace.lineHeightMultiple
            tv.lineHeightMultiple = workspace.lineHeightMultiple
        }

        if tv.showIndentGuides != workspace.showIndentGuides {
            tv.showIndentGuides = workspace.showIndentGuides
        }

        if tv.showInvisibles != workspace.showInvisibles {
            tv.showInvisibles = workspace.showInvisibles
        }

        if composite.gutterView.gitDiffLines != document.gitDiffLines {
            composite.gutterView.gitDiffLines = document.gitDiffLines
        }

        if composite.gutterView.bookmarkedLines != document.bookmarkedLines {
            composite.gutterView.bookmarkedLines = document.bookmarkedLines
        }

        composite.gutterView.onToggleBookmarkLine = { [weak document] line in
            Task { @MainActor in
                guard let document else { return }
                if document.bookmarkedLines.contains(line) {
                    document.bookmarkedLines.remove(line)
                } else {
                    document.bookmarkedLines.insert(line)
                }
            }
        }

        tv.isLargeFileMode = document.isLargeFile
        tv.enableAutocomplete = workspace.enableAutocomplete
        tv.extraOpenDocumentsTextProvider = { [weak workspace, weak document] in
            guard let workspace else { return [] }
            return workspace.allOpenDocuments
                .filter { $0.id != document?.id && !$0.isLargeFile }
                .map(\.content)
        }

        let allowCanvasZoom = (workspace.zoomMode == .canvas)
        if composite.allowsCanvasMagnification != allowCanvasZoom {
            composite.allowsCanvasMagnification = allowCanvasZoom
        }
        let targetMag = allowCanvasZoom ? workspace.canvasZoom : 1.0
        if abs(composite.scrollView.magnification - targetMag) > 0.005 {
            composite.setCanvasMagnification(targetMag)
        }

        let isMarkdownSplit = (document.language == .markdown && workspace.markdownViewMode == .split)
        let effectiveShowMinimap = workspace.showMinimap && !document.isLargeFile && !workspace.isZenMode && !isMarkdownSplit
        if composite.showMinimap != effectiveShowMinimap {
            composite.showMinimap = effectiveShowMinimap
        }

        if composite.wordWrap != workspace.wordWrap {
            composite.wordWrap = workspace.wordWrap
        }

        if tv.tabWidth != document.tabWidth {
            tv.tabWidth = document.tabWidth
        }
        tv.useSpaces = document.useSpaces

        // Document switch or external content update (e.g. Replace All)
        if coord.loadedDocumentID != document.id {
            coord.loadedDocumentID = document.id
            coord.lastExternalRevision = document.externalRevision
            coord.lastLanguage = document.language
            tv.loadDocumentText(document.content, language: document.language, resetCursor: true)
            composite.scrollView.contentView.scroll(to: .zero)
            composite.scrollView.reflectScrolledClipView(composite.scrollView.contentView)
            composite.needsLayout = true
        } else if coord.lastExternalRevision != document.externalRevision {
            coord.lastExternalRevision = document.externalRevision
            tv.loadDocumentText(document.content, language: document.language, resetCursor: false)
            composite.needsLayout = true
            if document.followTail {
                DispatchQueue.main.async {
                    tv.scrollToEndOfDocument(nil)
                }
            }
        } else if coord.lastLanguage != document.language {
            coord.lastLanguage = document.language
            tv.language = document.language
        }

        // Update Find match highlights if this pane displays the active document
        if workspace.activeDocument?.id == document.id && (workspace.bottomPanelMode == .find || workspace.bottomPanelMode == .findAndReplace) {
            let ranges = workspace.findMatches.map { $0.range }
            if tv.findMatchRanges != ranges {
                tv.findMatchRanges = ranges
            }
            let activeRange: NSRange? = workspace.findMatches.indices.contains(workspace.activeFindMatchIndex)
                ? workspace.findMatches[workspace.activeFindMatchIndex].range
                : nil
            if tv.activeFindMatchRange != activeRange {
                tv.activeFindMatchRange = activeRange
            }
        } else if !tv.findMatchRanges.isEmpty {
            tv.findMatchRanges = []
            tv.activeFindMatchRange = nil
        }

        // Handle pending jump navigation (Goto Anything / Find Next / Project Search click)
        if let nav = document.pendingNavigation, coord.lastNavigationID != nav.id {
            coord.lastNavigationID = nav.id
            tv.navigateTo(line: nav.line, column: nav.column, selectRange: nav.range)
            tv.window?.makeFirstResponder(tv)
        }
    }
}
