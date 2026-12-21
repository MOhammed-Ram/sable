import AppKit
import PDFKit
import QuickLookUI
import SwiftUI
import WebKit

// MARK: - Zoomable WebKit View (for HTML / SVG Previews)

/// WKWebView subclass that routes trackpad pinch cleanly into `pageZoom` for HTML/SVG previews.
public final class ZoomablePreviewWebView: WKWebView {
    public var onPageZoomChanged: ((CGFloat) -> Void)?
    private var isActivelyPinching: Bool = false

    public override func magnify(with event: NSEvent) {
        isActivelyPinching = (event.phase != .ended && event.phase != .cancelled)
        let next = max(0.5, min(3.0, pageZoom * (1.0 + event.magnification)))
        pageZoom = next
        if !isActivelyPinching {
            onPageZoomChanged?(CGFloat(next))
        }
    }
}

// MARK: - DOCX Rendered as Vector PDF inside Native PDFView (1:1 PDF Zoom Behavior)

public struct DocxPDFPreviewRepresentable: NSViewRepresentable {
    public let fileURL: URL
    public let backgroundColor: NSColor
    public let zoomScale: CGFloat
    public let reloadNonce: Int
    public let fitWidthNonce: Int
    public var onRenderError: ((String?) -> Void)? = nil

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.autoScales = false
        pdfView.minScaleFactor = 0.25
        pdfView.maxScaleFactor = 5.0
        pdfView.backgroundColor = backgroundColor
        context.coordinator.pdfView = pdfView
        context.coordinator.onRenderError = onRenderError
        context.coordinator.lastFitWidthNonce = fitWidthNonce
        context.coordinator.loadIfNeeded(
            fileURL: fileURL,
            zoomScale: zoomScale,
            reloadNonce: reloadNonce
        )
        return pdfView
    }

    public func updateNSView(_ pdfView: PDFView, context: Context) {
        pdfView.backgroundColor = backgroundColor
        context.coordinator.pdfView = pdfView
        context.coordinator.onRenderError = onRenderError
        context.coordinator.loadIfNeeded(
            fileURL: fileURL,
            zoomScale: zoomScale,
            reloadNonce: reloadNonce
        )
        if context.coordinator.lastFitWidthNonce != fitWidthNonce {
            context.coordinator.lastFitWidthNonce = fitWidthNonce
            context.coordinator.fitWidth(on: pdfView)
        } else {
            context.coordinator.applyZoomIfNeeded(on: pdfView, zoomScale: zoomScale)
        }
    }

    public final class Coordinator: NSObject, WKNavigationDelegate {
        weak var pdfView: PDFView?
        var onRenderError: ((String?) -> Void)?
        var lastFitWidthNonce: Int = 0
        private var lastURL: URL?
        private var lastReloadNonce: Int = -1
        private var lastZoomScale: CGFloat = 1.0
        private var baseWidthScale: CGFloat = 1.0
        private var pendingZoomScale: CGFloat = 1.0
        private var renderGeneration: Int = 0
        private var offscreenWebView: WKWebView?
        private let tempDir: URL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-docx-pdf-\(UUID().uuidString)", isDirectory: true)

        deinit {
            offscreenWebView?.navigationDelegate = nil
            offscreenWebView = nil
            try? FileManager.default.removeItem(at: tempDir)
        }

        func loadIfNeeded(fileURL: URL, zoomScale: CGFloat, reloadNonce: Int) {
            let needsReload = (lastURL != fileURL) || (lastReloadNonce != reloadNonce)
            guard needsReload else { return }
            lastURL = fileURL
            lastReloadNonce = reloadNonce
            lastZoomScale = zoomScale
            pendingZoomScale = zoomScale
            renderGeneration += 1
            let generation = renderGeneration

            do {
                let indexURL = try OfficeDocumentEngine.renderDocxToHTMLBundle(
                    from: fileURL,
                    into: tempDir,
                    deskBackgroundHex: 0xFFFFFF
                )
                DispatchQueue.main.async { [weak self] in
                    self?.onRenderError?(nil)
                }
                let config = WKWebViewConfiguration()
                let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 816, height: 1056), configuration: config)
                wv.navigationDelegate = self
                offscreenWebView = wv
                wv.loadFileURL(indexURL, allowingReadAccessTo: tempDir)
            } catch {
                if generation == renderGeneration {
                    offscreenWebView = nil
                    let msg = error.localizedDescription
                    DispatchQueue.main.async { [weak self] in
                        self?.onRenderError?(msg)
                    }
                }
            }
        }

        public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { [weak self] in
                self?.onRenderError?(error.localizedDescription)
            }
        }

        public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { [weak self] in
                self?.onRenderError?(error.localizedDescription)
            }
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let generation = renderGeneration
            webView.evaluateJavaScript("Math.max(1056, document.documentElement.scrollHeight)") { [weak self, weak webView] result, _ in
                guard let self, let webView, generation == self.renderGeneration else { return }
                let docHeight = (result as? NSNumber)?.doubleValue ?? 1056.0
                let clampedHeight = max(1056.0, min(40_000.0, docHeight))
                let cfg = WKPDFConfiguration()
                cfg.rect = CGRect(x: 0, y: 0, width: 816.0, height: clampedHeight)

                webView.createPDF(configuration: cfg) { [weak self] pdfResult in
                    DispatchQueue.main.async {
                        guard let self, generation == self.renderGeneration else { return }
                        self.offscreenWebView?.navigationDelegate = nil
                        self.offscreenWebView = nil

                        switch pdfResult {
                        case .success(let data):
                            guard let pdfDoc = PDFDocument(data: data),
                                  let pdfView = self.pdfView else {
                                self.onRenderError?("Could not build preview pages for this document.")
                                return
                            }
                            self.onRenderError?(nil)
                            pdfView.document = pdfDoc
                            self.applyWidthFit(on: pdfView, multiplier: self.pendingZoomScale, scrollToTop: true)
                        case .failure(let error):
                            self.onRenderError?(error.localizedDescription)
                        }
                    }
                }
            }
        }

        func fitWidth(on pdfView: PDFView) {
            lastZoomScale = 1.0
            pendingZoomScale = 1.0
            applyWidthFit(on: pdfView, multiplier: 1.0, scrollToTop: false)
        }

        func applyZoomIfNeeded(on pdfView: PDFView, zoomScale: CGFloat) {
            guard abs(zoomScale - lastZoomScale) > 0.005 else { return }
            lastZoomScale = zoomScale
            pendingZoomScale = zoomScale
            guard pdfView.document != nil else { return }
            if baseWidthScale <= 0.1 {
                baseWidthScale = computeWidthFitScale(on: pdfView)
            }
            pdfView.scaleFactor = max(0.25, min(5.0, baseWidthScale * zoomScale))
        }

        private func computeWidthFitScale(on pdfView: PDFView) -> CGFloat {
            guard let firstPage = pdfView.document?.page(at: 0) else { return 1.0 }
            let pageWidth = max(100, firstPage.bounds(for: .mediaBox).width)
            let availWidth = max(320, pdfView.bounds.width - 40)
            return max(0.35, min(2.2, availWidth / pageWidth))
        }

        private func applyWidthFit(on pdfView: PDFView, multiplier: CGFloat, scrollToTop: Bool) {
            DispatchQueue.main.async { [weak self, weak pdfView] in
                guard let self, let pdfView, let firstPage = pdfView.document?.page(at: 0) else { return }
                self.baseWidthScale = self.computeWidthFitScale(on: pdfView)
                pdfView.scaleFactor = max(0.25, min(5.0, self.baseWidthScale * multiplier))
                if scrollToTop {
                    let bounds = firstPage.bounds(for: .mediaBox)
                    pdfView.go(to: PDFDestination(page: firstPage, at: CGPoint(x: 0, y: bounds.height)))
                }
            }
        }
    }
}

// MARK: - Quick Look Preview Wrapper (macOS Native Visual Renderer)

public final class QLContainerNSView: NSView {
    let previewView: QLPreviewView
    private var pendingURL: URL?
    private var loadedURL: URL?
    private var lastReloadNonce: Int = -1
    private var hasScheduledInitialLoad: Bool = false

    override init(frame frameRect: NSRect) {
        let initial = NSRect(x: 0, y: 0, width: max(400, frameRect.width), height: max(300, frameRect.height))
        let pv = QLPreviewView(frame: initial, style: .normal) ?? QLPreviewView()
        pv.autostarts = true
        pv.shouldCloseWithWindow = false
        pv.translatesAutoresizingMaskIntoConstraints = false
        self.previewView = pv
        super.init(frame: initial)
        self.clipsToBounds = true
        addSubview(pv)
        NSLayoutConstraint.activate([
            pv.leadingAnchor.constraint(equalTo: leadingAnchor),
            pv.trailingAnchor.constraint(equalTo: trailingAnchor),
            pv.topAnchor.constraint(equalTo: topAnchor),
            pv.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            scheduleApplyIfReady()
        }
    }

    public override func layout() {
        super.layout()
        if pendingURL != nil && window != nil && bounds.width > 10 && bounds.height > 10 {
            scheduleApplyIfReady()
        }
    }

    func setPreview(url: URL, reloadNonce: Int) {
        if loadedURL == url && lastReloadNonce == reloadNonce {
            return
        }
        let isExplicitReload = (loadedURL == url && lastReloadNonce != -1 && lastReloadNonce != reloadNonce)
        lastReloadNonce = reloadNonce
        pendingURL = url

        if isExplicitReload {
            if window != nil && bounds.width > 10 && bounds.height > 10 {
                pendingURL = nil
                previewView.refreshPreviewItem()
            }
        } else {
            scheduleApplyIfReady()
        }
    }

    private func scheduleApplyIfReady() {
        guard window != nil, pendingURL != nil, !hasScheduledInitialLoad else { return }
        hasScheduledInitialLoad = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.hasScheduledInitialLoad = false
            guard self.window != nil, self.bounds.width > 10, self.bounds.height > 10, let url = self.pendingURL else {
                return
            }
            self.pendingURL = nil
            if self.loadedURL != url {
                self.loadedURL = url
                self.previewView.previewItem = url as NSURL
            } else {
                self.previewView.refreshPreviewItem()
            }
        }
    }

    func tearDown() {
        pendingURL = nil
        previewView.close()
    }
}

public struct QuickLookPreviewRepresentable: NSViewRepresentable {
    public let fileURL: URL
    public var reloadNonce: Int = 0

    public init(fileURL: URL, reloadNonce: Int = 0) {
        self.fileURL = fileURL
        self.reloadNonce = reloadNonce
    }

    public func makeNSView(context: Context) -> QLContainerNSView {
        let container = QLContainerNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        container.setPreview(url: fileURL, reloadNonce: reloadNonce)
        return container
    }

    public func updateNSView(_ nsView: QLContainerNSView, context: Context) {
        nsView.setPreview(url: fileURL, reloadNonce: reloadNonce)
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: QLContainerNSView, context: Context) -> CGSize? {
        CGSize(
            width: max(200, proposal.width ?? 800),
            height: max(200, proposal.height ?? 600)
        )
    }

    public static func dismantleNSView(_ nsView: QLContainerNSView, coordinator: ()) {
        nsView.tearDown()
    }
}

// MARK: - Word Document Preview & Rich-Text Editor (.docx / .doc)

private enum RichTextFormatCommand: Equatable {
    case bold
    case italic
    case underline
    case increaseFont
    case decreaseFont
    case alignLeft
    case alignCenter
    case alignRight
}

private struct RichTextFormatEvent: Equatable {
    let id = UUID()
    let command: RichTextFormatCommand
}

public struct WordDocumentPreviewView: View {
    public let document: EditorDocument?
    public let fileURL: URL?
    public let displayName: String
    public let theme: EditorTheme
    public let zoomScale: CGFloat
    public var onPinchMagnify: ((CGFloat) -> Void)? = nil
    public var onOpenScratchTab: ((String, String) -> Void)? = nil
    public var onSavedBinaryFile: ((URL, String) -> Void)? = nil

    @State private var isEditing: Bool = false
    @State private var editedAttributedText: NSAttributedString = NSAttributedString(string: "")
    @State private var hasUnsavedEdits: Bool = false
    @State private var showLayoutNotice: Bool = true
    @State private var formatEvent: RichTextFormatEvent? = nil
    @State private var quickLookReloadNonce: Int = 0
    @State private var fitWidthNonce: Int = 0
    @State private var renderError: String? = nil
    @State private var statusFeedback: String? = nil
    @State private var pinchStartScale: CGFloat? = nil

    private var scale: CGFloat {
        max(0.5, min(3.0, zoomScale))
    }

    private var ext: String {
        fileURL?.pathExtension.lowercased() ?? "docx"
    }

    private var canEditDocx: Bool {
        ext == "docx" && fileURL != nil
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header Bar (consistent 30pt height)
            HStack(spacing: 8) {
                Text(ext.uppercased())
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Text(displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)

                if hasUnsavedEdits {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 6, height: 6)
                        .help("Unsaved changes")
                }

                if let msg = statusFeedback {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.accent)
                        .lineLimit(1)
                }

                Spacer()

                if !isEditing && ext == "docx" {
                    Button {
                        fitWidthNonce += 1
                        onPinchMagnify?(1.0)
                    } label: {
                        Image(systemName: "arrow.left.and.right.square")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Fit Width (⌘0)")
                }

                if isEditing {
                    if hasUnsavedEdits {
                        Button("Save") {
                            _ = saveWordInPlace()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.accent.opacity(theme.isDark ? 0.35 : 0.22))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.accent.opacity(0.6), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .help("Save changes to .docx (⌘S)")
                    }

                    Button("Save Copy…") {
                        saveWordAsCopy()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .help("Save as a new .docx file without altering original layout")

                    Button("Done") {
                        finishEditing()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.tabInactiveBackground)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .help("Return to Preview mode")
                } else if canEditDocx {
                    Button {
                        enterEditMode()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10.5))
                            Text("Edit")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.tabInactiveBackground)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Edit rich text in Sable")
                }

                // Overflow menu keeps header bar uncluttered
                Menu {
                    if let fileURL, let onOpenScratchTab {
                        Button("Extract Plain Text to New Tab") {
                            let text = isEditing ? editedAttributedText.string : OfficeDocumentEngine.loadWordDocument(from: fileURL).plainText
                            if !text.isEmpty {
                                let base = fileURL.deletingPathExtension().lastPathComponent
                                onOpenScratchTab("\(base).txt", text)
                            }
                        }
                    }
                    if let fileURL {
                        Button("Open in Default Word App") {
                            NSWorkspace.shared.open(fileURL)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More Actions")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            if isEditing {
                // Compact Rich-Text Formatting Toolbar
                HStack(spacing: 4) {
                    formatButton("bold", help: "Bold (⌘B)", cmd: .bold)
                    formatButton("italic", help: "Italic (⌘I)", cmd: .italic)
                    formatButton("underline", help: "Underline (⌘U)", cmd: .underline)
                    Divider().frame(height: 14).padding(.horizontal, 4)
                    formatButton("textformat.size.smaller", help: "Decrease Font Size", cmd: .decreaseFont)
                    formatButton("textformat.size.larger", help: "Increase Font Size", cmd: .increaseFont)
                    Divider().frame(height: 14).padding(.horizontal, 4)
                    formatButton("text.alignleft", help: "Align Left", cmd: .alignLeft)
                    formatButton("text.aligncenter", help: "Align Center", cmd: .alignCenter)
                    formatButton("text.alignright", help: "Align Right", cmd: .alignRight)

                    Spacer()

                    if showLayoutNotice {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.secondaryText)
                            Text("Basic rich-text mode — use Save Copy… to preserve complex Word headers/footers.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                            Button {
                                showLayoutNotice = false
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(theme.tabBarBackground)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.border).frame(height: 1)
                }

                EditableRichTextNSView(
                    attributedText: $editedAttributedText,
                    formatEvent: formatEvent,
                    deskBackgroundColor: NSColor(hex: theme.editorBackgroundHex),
                    zoomScale: scale,
                    onUserDidEdit: {
                        document?.wordDraftAttributedText = editedAttributedText
                        document?.wordIsEditingDraft = true
                        if !hasUnsavedEdits {
                            hasUnsavedEdits = true
                            document?.hasBinaryUnsavedChanges = true
                            document?.binaryStatusSummary = "Word · Editing (Modified)"
                        }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchStartScale == nil { pinchStartScale = scale }
                            let target = max(0.5, min(3.0, (pinchStartScale ?? 1.0) * value.magnification))
                            onPinchMagnify?(target)
                        }
                        .onEnded { _ in pinchStartScale = nil }
                )
            } else if let fileURL {
                if ext == "docx" {
                    ZStack {
                        DocxPDFPreviewRepresentable(
                            fileURL: fileURL,
                            backgroundColor: NSColor(hex: theme.editorBackgroundHex),
                            zoomScale: scale,
                            reloadNonce: quickLookReloadNonce,
                            fitWidthNonce: fitWidthNonce,
                            onRenderError: { err in
                                renderError = err
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if let renderError {
                            VStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.system(size: 24))
                                    .foregroundStyle(.orange)
                                Text("Could not render \(displayName)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.primaryText)
                                Text(renderError)
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.secondaryText)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 420)
                                HStack(spacing: 8) {
                                    if canEditDocx {
                                        Button("Open in Rich-Text Editor") {
                                            enterEditMode()
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                    Button("Open in Default Word App") {
                                        NSWorkspace.shared.open(fileURL)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(theme.accent)
                                }
                            }
                            .padding(24)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(theme.editorBackground)
                        }
                    }
                } else {
                    QuickLookPreviewRepresentable(fileURL: fileURL, reloadNonce: quickLookReloadNonce)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Text("No Word document selected")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.editorBackground)
        .onAppear {
            if let doc = document, doc.wordIsEditingDraft, let draft = doc.wordDraftAttributedText {
                editedAttributedText = draft
                isEditing = true
                hasUnsavedEdits = doc.hasBinaryUnsavedChanges
            }
            registerWordSaveHandler()
        }
        .onDisappear {
            if isEditing {
                document?.wordDraftAttributedText = editedAttributedText
                document?.wordIsEditingDraft = true
            }
            document?.binarySaveHandler = nil
        }
        .onChange(of: fileURL) { _, _ in
            isEditing = false
            hasUnsavedEdits = false
            renderError = nil
            registerWordSaveHandler()
        }
        .onChange(of: document?.binarySaveRequestRevision ?? 0) { _, _ in
            if isEditing && hasUnsavedEdits {
                _ = saveWordInPlace()
            }
        }
        .onChange(of: document?.externalRevision ?? 0) { _, _ in
            isEditing = false
            hasUnsavedEdits = false
            renderError = nil
            document?.wordDraftAttributedText = nil
            document?.wordIsEditingDraft = false
            quickLookReloadNonce += 1
        }
    }

    private func formatButton(_ symbol: String, help: String, cmd: RichTextFormatCommand) -> some View {
        Button {
            formatEvent = RichTextFormatEvent(command: cmd)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.primaryText.opacity(0.88))
                .frame(width: 24, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func enterEditMode() {
        guard let fileURL else { return }
        if let draft = document?.wordDraftAttributedText {
            editedAttributedText = draft
            hasUnsavedEdits = document?.hasBinaryUnsavedChanges == true
        } else {
            let parsed = OfficeDocumentEngine.loadWordDocument(from: fileURL)
            editedAttributedText = parsed.attributedString
            document?.wordDraftAttributedText = parsed.attributedString
            hasUnsavedEdits = false
            document?.hasBinaryUnsavedChanges = false
        }
        document?.wordIsEditingDraft = true
        document?.binaryStatusSummary = hasUnsavedEdits ? "Word · Editing (Modified)" : "Word · Editing"
        isEditing = true
    }

    private func finishEditing() {
        if hasUnsavedEdits {
            let alert = NSAlert()
            alert.messageText = "Save changes to \"\(displayName)\" before returning to Preview?"
            alert.informativeText = "Your unsaved rich-text edits will be lost if you discard them."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Discard")
            alert.addButton(withTitle: "Cancel")

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                guard saveWordInPlace() else { return }
            } else if response == .alertThirdButtonReturn {
                return
            }
        }
        isEditing = false
        hasUnsavedEdits = false
        document?.wordDraftAttributedText = nil
        document?.wordIsEditingDraft = false
        document?.hasBinaryUnsavedChanges = false
        document?.binaryStatusSummary = "Word · Preview"
        quickLookReloadNonce += 1
    }

    private func registerWordSaveHandler() {
        document?.binarySaveHandler = {
            guard isEditing && hasUnsavedEdits else { return true }
            return saveWordInPlace()
        }
    }

    @discardableResult
    private func saveWordInPlace() -> Bool {
        guard let fileURL else { return false }
        do {
            try OfficeDocumentEngine.saveWordDocument(editedAttributedText, to: fileURL)
            hasUnsavedEdits = false
            document?.wordDraftAttributedText = editedAttributedText
            document?.hasBinaryUnsavedChanges = false
            document?.binaryStatusSummary = "Word · Editing"
            quickLookReloadNonce += 1
            onSavedBinaryFile?(fileURL, "Saved \(displayName)")
            flashInline("Saved")
            return true
        } catch {
            flashInline("Save failed: \(error.localizedDescription)")
            return false
        }
    }

    private func saveWordAsCopy() {
        let panel = NSSavePanel()
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? "Document"
        panel.nameFieldStringValue = "\(base) (Edited).docx"
        if let dir = fileURL?.deletingLastPathComponent() {
            panel.directoryURL = dir
        }
        if panel.runModal() == .OK, let dest = panel.url {
            do {
                try OfficeDocumentEngine.saveWordDocument(editedAttributedText, to: dest)
                flashInline("Saved copy")
            } catch {
                flashInline("Export failed: \(error.localizedDescription)")
            }
        }
    }

    private func flashInline(_ text: String) {
        statusFeedback = text
        Task {
            try? await Task.sleep(for: .seconds(2.0))
            if statusFeedback == text { statusFeedback = nil }
        }
    }
}

private struct EditableRichTextNSView: NSViewRepresentable {
    @Binding var attributedText: NSAttributedString
    let formatEvent: RichTextFormatEvent?
    let deskBackgroundColor: NSColor
    let zoomScale: CGFloat
    let onUserDidEdit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = deskBackgroundColor
        scrollView.allowsMagnification = false

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 794, height: 980))
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = true
        textView.allowsUndo = true
        textView.usesFontPanel = true
        textView.drawsBackground = true
        textView.backgroundColor = .white
        textView.textColor = .black
        textView.insertionPointColor = .black
        textView.textContainerInset = NSSize(width: 56, height: 44)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 794, height: 10_000_000)
        textView.delegate = context.coordinator

        textView.textStorage?.setAttributedString(attributedText)
        scrollView.documentView = textView
        scrollView.magnification = zoomScale
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        scrollView.backgroundColor = deskBackgroundColor
        if abs(scrollView.magnification - zoomScale) > 0.005 {
            scrollView.magnification = zoomScale
        }
        if let event = formatEvent {
            context.coordinator.applyFormatEvent(event)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EditableRichTextNSView
        weak var textView: NSTextView?
        private var lastEventID: UUID?

        init(parent: EditableRichTextNSView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView, let storage = tv.textStorage else { return }
            parent.attributedText = NSAttributedString(attributedString: storage)
            parent.onUserDidEdit()
        }

        func applyFormatEvent(_ event: RichTextFormatEvent) {
            guard lastEventID != event.id, let tv = textView else { return }
            lastEventID = event.id
            let range = tv.selectedRange()
            let fm = NSFontManager.shared

            switch event.command {
            case .bold:
                toggleTrait(.boldFontMask, in: tv, range: range, fm: fm)
            case .italic:
                toggleTrait(.italicFontMask, in: tv, range: range, fm: fm)
            case .underline:
                tv.underline(nil)
            case .increaseFont:
                adjustFontSize(by: 2, in: tv, range: range, fm: fm)
            case .decreaseFont:
                adjustFontSize(by: -2, in: tv, range: range, fm: fm)
            case .alignLeft:
                tv.alignLeft(nil)
            case .alignCenter:
                tv.alignCenter(nil)
            case .alignRight:
                tv.alignRight(nil)
            }
            if let storage = tv.textStorage {
                parent.attributedText = NSAttributedString(attributedString: storage)
                parent.onUserDidEdit()
            }
        }

        private func toggleTrait(_ trait: NSFontTraitMask, in tv: NSTextView, range: NSRange, fm: NSFontManager) {
            guard let storage = tv.textStorage else { return }
            if range.length == 0 {
                let current = (tv.typingAttributes[.font] as? NSFont) ?? NSFont.systemFont(ofSize: 13)
                let has = fm.traits(of: current).contains(trait)
                let next = has ? fm.convert(current, toNotHaveTrait: trait) : fm.convert(current, toHaveTrait: trait)
                tv.typingAttributes[.font] = next
                return
            }
            storage.beginEditing()
            storage.enumerateAttribute(.font, in: range, options: []) { value, subRange, _ in
                let current = (value as? NSFont) ?? NSFont.systemFont(ofSize: 13)
                let has = fm.traits(of: current).contains(trait)
                let next = has ? fm.convert(current, toNotHaveTrait: trait) : fm.convert(current, toHaveTrait: trait)
                storage.addAttribute(.font, value: next, range: subRange)
            }
            storage.endEditing()
        }

        private func adjustFontSize(by delta: CGFloat, in tv: NSTextView, range: NSRange, fm: NSFontManager) {
            guard let storage = tv.textStorage else { return }
            if range.length == 0 {
                let current = (tv.typingAttributes[.font] as? NSFont) ?? NSFont.systemFont(ofSize: 13)
                let nextSize = max(9, min(48, current.pointSize + delta))
                tv.typingAttributes[.font] = fm.convert(current, toSize: nextSize)
                return
            }
            storage.beginEditing()
            storage.enumerateAttribute(.font, in: range, options: []) { value, subRange, _ in
                let current = (value as? NSFont) ?? NSFont.systemFont(ofSize: 13)
                let nextSize = max(9, min(48, current.pointSize + delta))
                storage.addAttribute(.font, value: fm.convert(current, toSize: nextSize), range: subRange)
            }
            storage.endEditing()
        }
    }
}

// MARK: - Excel Spreadsheet Preview & In-Place Editor (.xlsx / .xls)

private enum ExcelViewerTab: String, CaseIterable, Identifiable {
    case table = "Table"
    case visual = "Visual"

    var id: String { rawValue }
}

private struct ExcelCellCoord: Equatable, Hashable {
    /// Zero-based index into `sheet.rows` (includes header row if present).
    let rowIndex: Int
    let colIndex: Int

    var label: String {
        "\(OfficeDocumentEngine.columnLetter(fromIndex: colIndex))\(rowIndex + 1)"
    }
}

private struct ExcelUndoSnapshot {
    let sheets: [ParsedExcelSheet]
    let modifiedSheetIDs: Set<String>
    let columnWidths: [CGFloat]
}

/// Captures ⌘C / ⌘V / ⌘Z for the Excel grid before macOS's Edit menu intercepts them,
/// while strictly ignoring events whenever an AppKit text field / field editor (`NSText`) is focused.
private struct ExcelGridShortcutBridge: NSViewRepresentable {
    let isActive: Bool
    let canUndo: Bool
    let onCopy: () -> Void
    let onPaste: () -> Void
    let onUndo: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.hostView = view
        context.coordinator.update(isActive: isActive, canUndo: canUndo, onCopy: onCopy, onPaste: onPaste, onUndo: onUndo)
        context.coordinator.installMonitor()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.hostView = nsView
        context.coordinator.update(isActive: isActive, canUndo: canUndo, onCopy: onCopy, onPaste: onPaste, onUndo: onUndo)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.removeMonitor()
    }

    final class Coordinator {
        weak var hostView: NSView?
        private var isActive: Bool = false
        private var canUndo: Bool = false
        private var onCopy: () -> Void = {}
        private var onPaste: () -> Void = {}
        private var onUndo: () -> Void = {}
        private var monitor: Any?

        deinit {
            removeMonitor()
        }

        func update(
            isActive: Bool,
            canUndo: Bool,
            onCopy: @escaping () -> Void,
            onPaste: @escaping () -> Void,
            onUndo: @escaping () -> Void
        ) {
            self.isActive = isActive
            self.canUndo = canUndo
            self.onCopy = onCopy
            self.onPaste = onPaste
            self.onUndo = onUndo
        }

        func installMonitor() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isActive,
                      let window = self.hostView?.window, window.isKeyWindow else {
                    return event
                }
                // Never hijack shortcuts while editing inside any NSTextField / NSTextView / SearchField
                if window.firstResponder is NSText {
                    return event
                }
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                guard mods == .command,
                      let chars = event.charactersIgnoringModifiers?.lowercased() else {
                    return event
                }
                switch chars {
                case "c":
                    self.onCopy()
                    return nil
                case "v":
                    self.onPaste()
                    return nil
                case "z":
                    if self.canUndo {
                        self.onUndo()
                        return nil
                    }
                    return event
                default:
                    return event
                }
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}

public struct ExcelDocumentPreviewView: View {
    public let document: EditorDocument?
    public let fileURL: URL?
    public let displayName: String
    public let theme: EditorTheme
    public let zoomScale: CGFloat
    public var onPinchMagnify: ((CGFloat) -> Void)? = nil
    public var onOpenScratchTab: ((String, String) -> Void)? = nil
    public var onSavedBinaryFile: ((URL, String) -> Void)? = nil

    @State private var viewerTab: ExcelViewerTab = .table
    @State private var loadedURL: URL? = nil
    @State private var sheets: [ParsedExcelSheet] = []
    @State private var isLegacyXLS: Bool = false
    @State private var loadError: String? = nil
    @State private var isLoaded: Bool = false
    @State private var selectedSheetIndex: Int = 0
    @State private var modifiedSheetIDs: Set<String> = []
    @State private var quickLookReloadNonce: Int = 0

    // Table UX state
    @State private var firstRowIsHeader: Bool = true
    @State private var filterText: String = ""
    @State private var sortColumn: Int? = nil
    @State private var sortAscending: Bool = true
    @State private var selectedCell: ExcelCellCoord? = nil
    @State private var editingCell: ExcelCellCoord? = nil
    @State private var editingText: String = ""
    @State private var formulaBarText: String = ""
    @State private var copiedFeedback: Bool = false
    @State private var statusFeedback: String? = nil
    @State private var pinchStartScale: CGFloat? = nil

    // Column sizing, scrolling & undo state
    @State private var columnWidths: [CGFloat] = []
    @State private var resizingColIndex: Int? = nil
    @State private var resizeStartWidth: CGFloat = 0
    @State private var scrollTargetRow: Int? = nil
    @State private var scrollToRowNonce: Int = 0
    @State private var undoStack: [ExcelUndoSnapshot] = []
    private let maxUndoDepth = 30

    @FocusState private var inlineEditFocused: Bool
    @FocusState private var formulaBarFocused: Bool
    @FocusState private var filterFocused: Bool
    @FocusState private var gridFocused: Bool

    private var scale: CGFloat {
        max(0.5, min(3.0, zoomScale))
    }

    private var badgeText: String {
        fileURL?.pathExtension.uppercased() ?? "XLSX"
    }

    private var hasUnsavedChanges: Bool {
        !modifiedSheetIDs.isEmpty
    }

    private var activeSheet: ParsedExcelSheet? {
        guard !sheets.isEmpty else { return nil }
        let safeIdx = max(0, min(selectedSheetIndex, sheets.count - 1))
        return sheets[safeIdx]
    }

    private struct IndexedRow: Identifiable {
        let id: Int // actual index inside `sheet.rows`
        let cells: [String]
    }

    private func computeFilteredRows(sheet: ParsedExcelSheet?) -> [IndexedRow] {
        let effectiveRows = sheet?.rows ?? []
        let colCount = sheet?.columnCount ?? 0
        guard !effectiveRows.isEmpty else { return [] }
        let start = firstRowIsHeader ? 1 : 0
        guard start < effectiveRows.count else { return [] }
        let raw = (start..<effectiveRows.count).map { IndexedRow(id: $0, cells: effectiveRows[$0]) }

        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = q.isEmpty
            ? raw
            : raw.filter { row in row.cells.contains { $0.lowercased().contains(q) } }

        guard let col = sortColumn, col < colCount else { return matching }
        return matching.sorted { lhs, rhs in
            let a = col < lhs.cells.count ? lhs.cells[col] : ""
            let b = col < rhs.cells.count ? rhs.cells[col] : ""
            if let na = OfficeDocumentEngine.numericValueForStats(a),
               let nb = OfficeDocumentEngine.numericValueForStats(b) {
                return sortAscending ? (na < nb) : (na > nb)
            }
            let cmp = a.localizedStandardCompare(b)
            return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }
    }

    public var body: some View {
        let sheet = activeSheet
        let effectiveRows = sheet?.rows ?? []
        let colCount = sheet?.columnCount ?? 0

        let headers: [String] = {
            guard colCount > 0 else { return [] }
            if firstRowIsHeader, let first = effectiveRows.first {
                return first
            }
            return (0..<colCount).map { OfficeDocumentEngine.columnLetter(fromIndex: $0) }
        }()

        let filteredRows = computeFilteredRows(sheet: sheet)

        let selectedColumnStats: ExcelColumnStats? = {
            guard let coord = selectedCell, let sheet else { return nil }
            return OfficeDocumentEngine.columnStats(
                in: sheet.rows,
                column: coord.colIndex,
                skipHeader: firstRowIsHeader
            )
        }()

        let selectedHasFormula: Bool = {
            guard let coord = selectedCell else { return false }
            return formulaText(at: coord) != nil || formulaBarText.hasPrefix("=")
        }()

        VStack(spacing: 0) {
            // Header Bar (clean 30pt height, overflow menu prevents crowding)
            HStack(spacing: 8) {
                Text(badgeText)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                if isLegacyXLS {
                    Text("Legacy .xls — Visual Mode")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                } else if sheet != nil {
                    Text("\(filteredRows.count) rows × \(colCount) cols")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                }

                if hasUnsavedChanges {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 6, height: 6)
                        .help("Unsaved spreadsheet edits")
                }

                if let msg = statusFeedback {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.accent)
                        .lineLimit(1)
                }

                Spacer()

                if viewerTab == .table && !isLegacyXLS && sheet != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.secondaryText)
                        TextField("Filter…", text: $filterText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.primaryText)
                            .focused($filterFocused)
                            .frame(width: 115)
                        if !filterText.isEmpty {
                            Button { filterText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(theme.editorBackground)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                    Toggle("Header", isOn: $firstRowIsHeader)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)

                    if !undoStack.isEmpty {
                        Button {
                            performUndo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Undo last edit (⌘Z)")
                    }

                    Button {
                        addRowAtBottom()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Row")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Append a new row")

                    // Copy menu (cell / row / column / sheet TSV or CSV)
                    Menu {
                        if let coord = selectedCell {
                            Button("Copy Cell \(coord.label)") {
                                copyText(value(at: coord))
                            }
                            if let f = formulaText(at: coord) {
                                Button("Copy Formula (=\(f))") {
                                    copyText("=\(f)")
                                }
                            }
                            Button("Copy Row \(coord.rowIndex + 1) (TSV)") {
                                copyRow(at: coord.rowIndex)
                            }
                            Button("Copy Column \(OfficeDocumentEngine.columnLetter(fromIndex: coord.colIndex))") {
                                copyColumn(at: coord.colIndex)
                            }
                            Divider()
                        }
                        Button("Copy Sheet (TSV for Excel / Sheets)") {
                            if let sheet {
                                copyText(OfficeDocumentEngine.serializeTSV(rows: sheet.rows))
                            }
                        }
                        Button("Copy Sheet (CSV)") {
                            if let sheet {
                                copyText(OfficeDocumentEngine.serializeCSV(rows: sheet.rows))
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5))
                            Text(copiedFeedback ? "Copied" : "Copy")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(copiedFeedback ? theme.accent : theme.secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Copy cell, row, column, or sheet")
                }

                if hasUnsavedChanges {
                    Button("Revert") {
                        revertEdits()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 5)

                    Button("Save") {
                        _ = saveWorkbookEdits()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.accent.opacity(theme.isDark ? 0.35 : 0.22))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.accent.opacity(0.6), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .help("Save edits into .xlsx (⌘S)")
                }

                if !isLegacyXLS {
                    HStack(spacing: 2) {
                        ForEach(ExcelViewerTab.allCases) { tab in
                            Button(tab.rawValue) {
                                commitInlineEditIfNeeded()
                                commitFormulaBarIfNeeded()
                                viewerTab = tab
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: viewerTab == tab ? .semibold : .regular))
                            .foregroundStyle(viewerTab == tab ? theme.primaryText : theme.secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(viewerTab == tab ? theme.accent.opacity(theme.isDark ? 0.28 : 0.16) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(2)
                    .background(theme.tabInactiveBackground)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }

                Menu {
                    if let sheet, sheet.columnCount > 0 {
                        Button("Auto-Fit All Columns") {
                            autoFitAllColumns()
                        }
                        Button("Add Column at End") {
                            insertColumn(at: sheet.columnCount)
                        }
                        Divider()
                    }
                    if let sheet, !sheet.rows.isEmpty, let onOpenScratchTab {
                        Button("Open Sheet as Editable CSV Tab") {
                            let csv = OfficeDocumentEngine.serializeCSV(rows: sheet.rows)
                            onOpenScratchTab("\(sheet.name).csv", csv)
                        }
                    }
                    if let fileURL {
                        Button("Open in Default Spreadsheet App") {
                            NSWorkspace.shared.open(fileURL)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More Actions")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            // Formula / Selected Cell Inspector Bar (Table mode only)
            if viewerTab == .table && !isLegacyXLS && sheet != nil {
                HStack(spacing: 8) {
                    Text(selectedCell?.label ?? "—")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(selectedCell != nil ? theme.accent : theme.secondaryText)
                        .frame(minWidth: 36, alignment: .center)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.editorBackground)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(theme.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    if selectedHasFormula {
                        Text("fx")
                            .font(.system(size: 10.5, weight: .semibold, design: .serif))
                            .italic()
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .help("Formula cell — edits starting with '=' save as an Excel formula")
                    }

                    if let coord = selectedCell {
                        TextField("Cell value or =FORMULA…", text: $formulaBarText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(theme.primaryText)
                            .focused($formulaBarFocused)
                            .onSubmit {
                                commitFormulaBarIfNeeded()
                                moveSelection(rowDelta: 1, colDelta: 0, in: filteredRows, colCount: colCount)
                            }
                            .onExitCommand {
                                formulaBarText = inspectorText(at: coord)
                                formulaBarFocused = false
                                gridFocused = true
                            }
                            .onChange(of: formulaBarFocused) { oldFocused, newFocused in
                                if oldFocused && !newFocused {
                                    commitFormulaBarIfNeeded()
                                }
                            }

                        Button {
                            copyText(formulaBarText)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.secondaryText)
                                .frame(width: 22, height: 20)
                        }
                        .buttonStyle(.plain)
                        .help("Copy cell \(coord.label)")
                    } else {
                        Text("Click a cell · Arrow keys to navigate · Double-click or Return to edit · ⌘C/⌘V copy & paste")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText.opacity(0.8))
                            .lineLimit(1)
                        Spacer()
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(theme.tabBarBackground)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.border).frame(height: 1)
                }
            }

            // Main Body
            if (viewerTab == .visual || isLegacyXLS), let fileURL {
                QuickLookPreviewRepresentable(fileURL: fileURL, reloadNonce: quickLookReloadNonce)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !isLoaded {
                ProgressView("Loading Excel workbook…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = loadError {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24))
                        .foregroundStyle(.orange)
                    Text("Could not parse \(displayName)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                        .frame(maxWidth: 420)
                    if fileURL != nil {
                        Button("Switch to Visual Mode") {
                            viewerTab = .visual
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if effectiveRows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tablecells")
                        .font(.system(size: 22))
                        .foregroundStyle(theme.secondaryText.opacity(0.6))
                    Text("Empty worksheet")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                    Button("Add First Row") {
                        addRowAtBottom()
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scrollProxy in
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            ForEach(Array(filteredRows.enumerated()), id: \.element.id) { visualIdx, indexedRow in
                                let actualRowIdx = indexedRow.id
                                let isRowSelected = (selectedCell?.rowIndex == actualRowIdx)

                                HStack(spacing: 0) {
                                    Text("\(actualRowIdx + 1)")
                                        .font(.system(size: 11 * scale, weight: isRowSelected ? .semibold : .regular, design: .monospaced))
                                        .foregroundStyle(isRowSelected ? theme.accent : theme.secondaryText.opacity(0.75))
                                        .frame(width: 46 * scale, alignment: .trailing)
                                        .padding(.horizontal, 8 * scale)
                                        .padding(.vertical, 6 * scale)
                                        .background(isRowSelected ? theme.accent.opacity(theme.isDark ? 0.10 : 0.06) : Color.clear)
                                        .overlay(alignment: .trailing) {
                                            Rectangle().fill(theme.border.opacity(0.6)).frame(width: 1)
                                        }

                                    ForEach(0..<colCount, id: \.self) { colIdx in
                                        let coord = ExcelCellCoord(rowIndex: actualRowIdx, colIndex: colIdx)
                                        let cellValue = colIdx < indexedRow.cells.count ? indexedRow.cells[colIdx] : ""
                                        let isSelected = (selectedCell == coord)
                                        let isEditingThis = (editingCell == coord)
                                        let colWidth = widthForColumn(colIdx) * scale
                                        let cellKey = ParsedExcelSheet.cellKey(row: actualRowIdx, col: colIdx)
                                        let cellStyle = sheet?.cellStyles[cellKey]
                                        let hasFormula = (sheet?.formulas[cellKey] != nil)
                                        let isBoolean = (cellValue == "TRUE" || cellValue == "FALSE")
                                        let isNumeric = !isBoolean && OfficeDocumentEngine.isNumericDisplayValue(cellValue)

                                        Group {
                                            if isEditingThis {
                                                TextField("", text: $editingText)
                                                    .textFieldStyle(.plain)
                                                    .font(.system(size: 12 * scale, design: editingText.hasPrefix("=") ? .monospaced : .default))
                                                    .foregroundStyle(theme.primaryText)
                                                    .focused($inlineEditFocused)
                                                    .onSubmit {
                                                        commitInlineEditIfNeeded()
                                                        moveSelection(rowDelta: 1, colDelta: 0, in: filteredRows, colCount: colCount)
                                                    }
                                                    .onExitCommand {
                                                        editingCell = nil
                                                        gridFocused = true
                                                    }
                                                    .onChange(of: inlineEditFocused) { oldFocused, newFocused in
                                                        if oldFocused && !newFocused && editingCell == coord {
                                                            commitInlineEditIfNeeded()
                                                        }
                                                    }
                                            } else if isBoolean {
                                                let isTrue = (cellValue == "TRUE")
                                                Text(cellValue)
                                                    .font(.system(size: 10.5 * scale, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(isTrue ? Color.green : theme.secondaryText)
                                                    .padding(.horizontal, 6 * scale)
                                                    .padding(.vertical, 1.5 * scale)
                                                    .background(
                                                        (isTrue ? Color.green : theme.secondaryText)
                                                            .opacity(theme.isDark ? 0.16 : 0.12)
                                                    )
                                                    .clipShape(Capsule())
                                            } else if isNumeric {
                                                Text(cellValue)
                                                    .font(.system(size: 12 * scale, weight: cellStyle?.isBold == true ? .semibold : .regular))
                                                    .monospacedDigit()
                                                    .foregroundStyle(cellForegroundColor(cellStyle))
                                                    .lineLimit(1)
                                            } else {
                                                Text(cellValue.isEmpty ? " " : cellValue)
                                                    .font(.system(size: 12 * scale, weight: cellStyle?.isBold == true ? .semibold : .regular))
                                                    .foregroundStyle(cellForegroundColor(cellStyle))
                                                    .lineLimit(2)
                                            }
                                        }
                                        .frame(width: colWidth, alignment: isNumeric ? .trailing : .leading)
                                        .padding(.horizontal, 10 * scale)
                                        .padding(.vertical, 6 * scale)
                                        .background(cellBackgroundColor(isSelected: isSelected, style: cellStyle))
                                        .overlay(alignment: .topTrailing) {
                                            if hasFormula && !isEditingThis {
                                                Rectangle()
                                                    .fill(theme.accent.opacity(0.75))
                                                    .frame(width: 5 * scale, height: 5 * scale)
                                                    .clipShape(
                                                        Path { p in
                                                            let s = 5 * scale
                                                            p.move(to: CGPoint(x: 0, y: 0))
                                                            p.addLine(to: CGPoint(x: s, y: 0))
                                                            p.addLine(to: CGPoint(x: s, y: s))
                                                            p.closeSubpath()
                                                        }
                                                    )
                                            }
                                        }
                                        .overlay {
                                            if isSelected {
                                                Rectangle().stroke(theme.accent, lineWidth: 1.5)
                                            }
                                        }
                                        .overlay(alignment: .trailing) {
                                            Rectangle().fill(theme.border.opacity(0.5)).frame(width: 1)
                                        }
                                        .contentShape(Rectangle())
                                        .onTapGesture(count: 2) {
                                            beginInlineEdit(coord)
                                        }
                                        .onTapGesture(count: 1) {
                                            if editingCell != nil && editingCell != coord {
                                                commitInlineEditIfNeeded()
                                            }
                                            if formulaBarFocused {
                                                commitFormulaBarIfNeeded()
                                                formulaBarFocused = false
                                            }
                                            selectCell(coord)
                                        }
                                        .contextMenu {
                                            Button("Edit Cell \(coord.label)") {
                                                beginInlineEdit(coord)
                                            }
                                            Button("Copy Cell") {
                                                copyText(cellValue)
                                            }
                                            if let f = sheet?.formulas[cellKey] {
                                                Button("Copy Formula (=\(f))") {
                                                    copyText("=\(f)")
                                                }
                                            }
                                            Button("Paste at \(coord.label)") {
                                                selectCell(coord)
                                                pasteFromClipboard()
                                            }
                                            Button("Clear Cell") {
                                                selectCell(coord)
                                                updateCell(coord, to: "")
                                                formulaBarText = ""
                                            }
                                            Divider()
                                            Button("Copy Row \(actualRowIdx + 1) (TSV)") {
                                                copyRow(at: actualRowIdx)
                                            }
                                            Button("Insert Row Above") {
                                                insertRow(at: actualRowIdx)
                                            }
                                            Button("Insert Row Below") {
                                                insertRow(at: actualRowIdx + 1)
                                            }
                                            Button("Delete Row \(actualRowIdx + 1)", role: .destructive) {
                                                deleteRow(at: actualRowIdx)
                                            }
                                        }
                                    }
                                }
                                .background(visualIdx.isMultiple(of: 2) ? Color.clear : theme.panelBackground.opacity(0.42))
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(theme.border.opacity(0.5)).frame(height: 1)
                                }
                                .id(actualRowIdx)
                            }
                        } header: {
                            // Frozen / Sticky Column Header Row with Excel Letters & Drag-Resize Handles
                            HStack(spacing: 0) {
                                Text("#")
                                    .font(.system(size: 11 * scale, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                                    .frame(width: 46 * scale, alignment: .trailing)
                                    .padding(.horizontal, 8 * scale)
                                    .padding(.vertical, 6 * scale)
                                    .overlay(alignment: .trailing) {
                                        Rectangle().fill(theme.border).frame(width: 1)
                                    }

                                ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, title in
                                    let letter = OfficeDocumentEngine.columnLetter(fromIndex: colIdx)
                                    let colWidth = widthForColumn(colIdx) * scale
                                    let isColActive = (selectedCell?.colIndex == colIdx)
                                    let headerStyle = firstRowIsHeader ? sheet?.cellStyles[ParsedExcelSheet.cellKey(row: 0, col: colIdx)] : nil

                                    let headerCoord = ExcelCellCoord(rowIndex: 0, colIndex: colIdx)
                                    let isEditingHeader = firstRowIsHeader && (editingCell == headerCoord)

                                    ZStack(alignment: .trailing) {
                                        if isEditingHeader {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(letter)
                                                    .font(.system(size: 9.5 * scale, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(theme.accent)
                                                TextField("", text: $editingText)
                                                    .textFieldStyle(.plain)
                                                    .font(.system(size: 11.5 * scale, weight: .semibold))
                                                    .foregroundStyle(theme.primaryText)
                                                    .focused($inlineEditFocused)
                                                    .onSubmit {
                                                        commitInlineEditIfNeeded()
                                                    }
                                                    .onExitCommand {
                                                        editingCell = nil
                                                        gridFocused = true
                                                    }
                                                    .onChange(of: inlineEditFocused) { oldFocused, newFocused in
                                                        if oldFocused && !newFocused && editingCell == headerCoord {
                                                            commitInlineEditIfNeeded()
                                                        }
                                                    }
                                            }
                                            .frame(width: colWidth, alignment: .leading)
                                            .padding(.horizontal, 10 * scale)
                                            .padding(.vertical, 5 * scale)
                                            .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                                            .overlay {
                                                Rectangle().stroke(theme.accent, lineWidth: 1.5)
                                            }
                                        } else {
                                        Button {
                                            if sortColumn == colIdx {
                                                if sortAscending {
                                                    sortAscending = false
                                                } else {
                                                    sortColumn = nil
                                                }
                                            } else {
                                                sortColumn = colIdx
                                                sortAscending = true
                                            }
                                        } label: {
                                            HStack(spacing: 4) {
                                                if firstRowIsHeader {
                                                    VStack(alignment: .leading, spacing: 1) {
                                                        Text(letter)
                                                            .font(.system(size: 9.5 * scale, weight: .semibold, design: .monospaced))
                                                            .foregroundStyle(isColActive ? theme.accent : theme.secondaryText.opacity(0.72))
                                                        Text(title.isEmpty ? "—" : title)
                                                            .font(.system(size: 11.5 * scale, weight: .semibold))
                                                            .foregroundStyle(theme.primaryText)
                                                            .lineLimit(1)
                                                    }
                                                } else {
                                                    Text(letter)
                                                        .font(.system(size: 11.5 * scale, weight: .semibold, design: .monospaced))
                                                        .foregroundStyle(isColActive ? theme.accent : theme.primaryText)
                                                        .lineLimit(1)
                                                }
                                                Spacer(minLength: 4)
                                                if sortColumn == colIdx {
                                                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                                                        .font(.system(size: 9 * scale, weight: .semibold))
                                                        .foregroundStyle(theme.accent)
                                                }
                                            }
                                            .frame(width: colWidth, alignment: .leading)
                                            .padding(.horizontal, 10 * scale)
                                            .padding(.vertical, 5 * scale)
                                            .background(
                                                isColActive
                                                    ? theme.accent.opacity(theme.isDark ? 0.12 : 0.08)
                                                    : (headerStyle?.fillHex.flatMap { excelFillTint($0) } ?? Color.clear)
                                            )
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            if firstRowIsHeader {
                                                Button("Edit Header Cell (\(letter)1)") {
                                                    beginInlineEdit(ExcelCellCoord(rowIndex: 0, colIndex: colIdx))
                                                }
                                            }
                                            Button("Auto-Fit Column \(letter)") {
                                                autoFitColumn(at: colIdx)
                                            }
                                            Button("Copy Column \(letter)") {
                                                copyColumn(at: colIdx)
                                            }
                                            Divider()
                                            Button("Insert Column Left") {
                                                insertColumn(at: colIdx)
                                            }
                                            Button("Insert Column Right") {
                                                insertColumn(at: colIdx + 1)
                                            }
                                            if colCount > 1 {
                                                Button("Delete Column \(letter)", role: .destructive) {
                                                    deleteColumn(at: colIdx)
                                                }
                                            }
                                        }
                                        }

                                        // Interactive column resize handle (drag to resize, double-click to auto-fit)
                                        Rectangle()
                                            .fill(resizingColIndex == colIdx ? theme.accent : theme.border)
                                            .frame(width: resizingColIndex == colIdx ? 2 : 1)
                                            .padding(.horizontal, 3)
                                            .contentShape(Rectangle())
                                            .onHover { hovering in
                                                if hovering {
                                                    NSCursor.resizeLeftRight.set()
                                                } else if resizingColIndex == nil {
                                                    NSCursor.arrow.set()
                                                }
                                            }
                                            .onTapGesture(count: 2) {
                                                autoFitColumn(at: colIdx)
                                            }
                                            .gesture(
                                                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                                    .onChanged { value in
                                                        if resizingColIndex != colIdx {
                                                            resizingColIndex = colIdx
                                                            resizeStartWidth = widthForColumn(colIdx)
                                                        }
                                                        let next = max(56, min(520, resizeStartWidth + value.translation.width / scale))
                                                        setColumnWidth(next, at: colIdx)
                                                    }
                                                    .onEnded { _ in
                                                        resizingColIndex = nil
                                                        NSCursor.arrow.set()
                                                    }
                                            )
                                    }
                                }
                            }
                            .background(theme.panelBackground)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.border).frame(height: 1)
                            }
                        }
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .focused($gridFocused)
                .onKeyPress { keyPress in
                    handleGridKeyPress(keyPress, filteredRows: filteredRows, colCount: colCount)
                }
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchStartScale == nil { pinchStartScale = scale }
                            let target = max(0.5, min(3.0, (pinchStartScale ?? 1.0) * value.magnification))
                            onPinchMagnify?(target)
                        }
                        .onEnded { _ in pinchStartScale = nil }
                )
                .onChange(of: scrollToRowNonce) { _, _ in
                    if let target = scrollTargetRow {
                        withAnimation(.easeOut(duration: 0.12)) {
                            scrollProxy.scrollTo(target)
                        }
                    }
                }
                }
            }

            // Bottom Sheet Switcher Bar + Live Column Quick Stats
            if !sheets.isEmpty && viewerTab == .table && !isLegacyXLS {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(Array(sheets.enumerated()), id: \.element.id) { idx, sh in
                                let isActive = (idx == selectedSheetIndex)
                                let isDirtySheet = modifiedSheetIDs.contains(sh.id)
                                Button {
                                    commitInlineEditIfNeeded()
                                    commitFormulaBarIfNeeded()
                                    selectedSheetIndex = idx
                                    document?.excelSelectedSheetIndex = idx
                                    sortColumn = nil
                                    selectedCell = nil
                                    editingCell = nil
                                    syncColumnWidthsForActiveSheet()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "tablecells")
                                            .font(.system(size: 9.5))
                                        Text(sh.name)
                                            .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                                        if isDirtySheet {
                                            Circle()
                                                .fill(theme.accent)
                                                .frame(width: 5, height: 5)
                                        }
                                    }
                                    .foregroundStyle(isActive ? theme.primaryText : theme.secondaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(isActive ? theme.accent.opacity(theme.isDark ? 0.28 : 0.16) : Color.clear)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke(isActive ? theme.accent.opacity(0.5) : Color.clear, lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.leading, 10)
                    }

                    if let coord = selectedCell, let stats = selectedColumnStats, stats.nonEmptyCount > 0 {
                        let colLetter = OfficeDocumentEngine.columnLetter(fromIndex: coord.colIndex)
                        HStack(spacing: 8) {
                            Text("Col \(colLetter)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.accent)
                            Text("Count \(stats.nonEmptyCount)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(theme.secondaryText)
                            if stats.numericCount > 0 {
                                Text("Sum \(formatStatNumber(stats.sum))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(theme.primaryText.opacity(0.88))
                                Text("Avg \(formatStatNumber(stats.average))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                                Text("Min \(formatStatNumber(stats.min))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                                Text("Max \(formatStatNumber(stats.max))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                        .padding(.horizontal, 10)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .frame(height: 30)
                .background(theme.panelBackground)
                .overlay(alignment: .top) {
                    Rectangle().fill(theme.border).frame(height: 1)
                }
            }
        }
        .background(theme.editorBackground)
        .background(
            ExcelGridShortcutBridge(
                isActive: viewerTab == .table && !isLegacyXLS && selectedCell != nil && editingCell == nil && !formulaBarFocused && !filterFocused,
                canUndo: !undoStack.isEmpty,
                onCopy: {
                    if let coord = selectedCell {
                        copyText(value(at: coord))
                    }
                },
                onPaste: {
                    pasteFromClipboard()
                },
                onUndo: {
                    performUndo()
                }
            )
            .frame(width: 0, height: 0)
        )
        .onAppear {
            reloadIfNeeded(force: false)
            registerExcelSaveHandler()
        }
        .onDisappear {
            commitInlineEditIfNeeded()
            commitFormulaBarIfNeeded()
            syncExcelDraftToDocument()
            document?.binarySaveHandler = nil
        }
        .onChange(of: fileURL) { _, _ in
            reloadIfNeeded(force: false)
            registerExcelSaveHandler()
        }
        .onChange(of: document?.binarySaveRequestRevision ?? 0) { _, _ in
            if hasUnsavedChanges {
                _ = saveWorkbookEdits()
            }
        }
        .onChange(of: document?.externalRevision ?? 0) { _, _ in
            reloadIfNeeded(force: true)
            quickLookReloadNonce += 1
        }
    }

    // MARK: - Cell Styling Helpers

    private func parseRGB(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        guard hex.count == 6, let val = UInt32(hex, radix: 16) else { return nil }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return (r, g, b)
    }

    private func excelFillTint(_ hex: String) -> Color? {
        guard let rgb = parseRGB(hex) else { return nil }
        let opacity = theme.isDark ? 0.24 : 0.55
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b).opacity(opacity)
    }

    private func cellBackgroundColor(isSelected: Bool, style: ExcelCellStyleInfo?) -> Color {
        if isSelected {
            return theme.accent.opacity(theme.isDark ? 0.20 : 0.12)
        }
        if let fillHex = style?.fillHex, let tint = excelFillTint(fillHex) {
            return tint
        }
        return Color.clear
    }

    private func cellForegroundColor(_ style: ExcelCellStyleInfo?) -> Color {
        guard let hex = style?.textColorHex, let rgb = parseRGB(hex) else {
            return theme.primaryText.opacity(0.92)
        }
        let luminance = 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b
        let saturation = max(rgb.r, rgb.g, rgb.b) - min(rgb.r, rgb.g, rgb.b)
        // Adapt default dark text on dark mode and light text on light mode
        if theme.isDark && luminance < 0.24 && saturation < 0.16 {
            return theme.primaryText.opacity(0.92)
        }
        if !theme.isDark && luminance > 0.88 && saturation < 0.12 {
            return theme.primaryText.opacity(0.92)
        }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    private static let statIntegerFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    private static let statDecimalFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        return f
    }()

    private func formatStatNumber(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        let formatter = (abs(value.rounded() - value) < 1e-9) ? Self.statIntegerFormatter : Self.statDecimalFormatter
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    // MARK: - Column Width Helpers

    private func widthForColumn(_ colIdx: Int) -> CGFloat {
        if colIdx >= 0 && colIdx < columnWidths.count {
            return columnWidths[colIdx]
        }
        return 130
    }

    private func setColumnWidth(_ width: CGFloat, at colIdx: Int) {
        guard colIdx >= 0 else { return }
        if colIdx >= columnWidths.count {
            columnWidths.append(contentsOf: Array(repeating: 130, count: colIdx - columnWidths.count + 1))
        }
        columnWidths[colIdx] = width
    }

    private func syncColumnWidthsForActiveSheet() {
        guard let sheet = activeSheet else {
            columnWidths = []
            return
        }
        if sheet.suggestedWidths.count == sheet.columnCount {
            columnWidths = sheet.suggestedWidths
        } else {
            columnWidths = OfficeDocumentEngine.autoColumnWidths(for: sheet.rows, columnCount: sheet.columnCount)
        }
    }

    private func autoFitColumn(at colIdx: Int) {
        guard let sheet = activeSheet, colIdx >= 0 && colIdx < sheet.columnCount else { return }
        let fitted = OfficeDocumentEngine.autoColumnWidth(for: sheet.rows, column: colIdx)
        setColumnWidth(fitted, at: colIdx)
    }

    private func autoFitAllColumns() {
        guard let sheet = activeSheet else { return }
        columnWidths = OfficeDocumentEngine.autoColumnWidths(for: sheet.rows, columnCount: sheet.columnCount)
    }

    // MARK: - Keyboard Navigation, Copy/Paste & Undo

    private func handleGridKeyPress(
        _ keyPress: KeyPress,
        filteredRows: [IndexedRow],
        colCount: Int
    ) -> KeyPress.Result {
        guard editingCell == nil && !formulaBarFocused && !filterFocused else {
            return .ignored
        }

        if keyPress.modifiers.contains(.command) {
            let lower = keyPress.characters.lowercased()
            if lower == "c" {
                if let coord = selectedCell {
                    copyText(value(at: coord))
                    return .handled
                }
                return .ignored
            }
            if lower == "v" {
                if selectedCell != nil {
                    pasteFromClipboard()
                    return .handled
                }
                return .ignored
            }
            if lower == "z" {
                if !undoStack.isEmpty {
                    performUndo()
                    return .handled
                }
                return .ignored
            }
            return .ignored
        }

        switch keyPress.key {
        case .upArrow:
            moveSelection(rowDelta: -1, colDelta: 0, in: filteredRows, colCount: colCount)
            return .handled
        case .downArrow:
            moveSelection(rowDelta: 1, colDelta: 0, in: filteredRows, colCount: colCount)
            return .handled
        case .leftArrow:
            moveSelection(rowDelta: 0, colDelta: -1, in: filteredRows, colCount: colCount)
            return .handled
        case .rightArrow:
            moveSelection(rowDelta: 0, colDelta: 1, in: filteredRows, colCount: colCount)
            return .handled
        case .tab:
            let backward = keyPress.modifiers.contains(.shift)
            moveSelectionTab(backward: backward, in: filteredRows, colCount: colCount)
            return .handled
        case .return:
            if let coord = selectedCell {
                beginInlineEdit(coord)
                return .handled
            }
            return .ignored
        case .delete, .deleteForward:
            if let coord = selectedCell {
                updateCell(coord, to: "")
                formulaBarText = ""
                return .handled
            }
            return .ignored
        default:
            return .ignored
        }
    }

    private func moveSelection(
        rowDelta: Int,
        colDelta: Int,
        in filteredRows: [IndexedRow],
        colCount: Int
    ) {
        guard !filteredRows.isEmpty && colCount > 0 else { return }
        guard let current = selectedCell else {
            selectCell(ExcelCellCoord(rowIndex: filteredRows[0].id, colIndex: 0))
            return
        }

        let currentVisIdx = filteredRows.firstIndex(where: { $0.id == current.rowIndex })
        let nextRowIdx: Int
        if let visIdx = currentVisIdx {
            let clampedVis = max(0, min(filteredRows.count - 1, visIdx + rowDelta))
            nextRowIdx = filteredRows[clampedVis].id
        } else {
            // Header row selected (row 0 when firstRowIsHeader is true)
            if rowDelta > 0 {
                nextRowIdx = filteredRows[0].id
            } else {
                nextRowIdx = current.rowIndex
            }
        }
        let nextCol = max(0, min(colCount - 1, current.colIndex + colDelta))
        selectCell(ExcelCellCoord(rowIndex: nextRowIdx, colIndex: nextCol))
        requestScrollToRow(nextRowIdx)
    }

    private func moveSelectionTab(backward: Bool, in filteredRows: [IndexedRow], colCount: Int) {
        guard !filteredRows.isEmpty && colCount > 0 else { return }
        guard let current = selectedCell else {
            selectCell(ExcelCellCoord(rowIndex: filteredRows[0].id, colIndex: 0))
            requestScrollToRow(filteredRows[0].id)
            return
        }
        let currentVisIdx = filteredRows.firstIndex(where: { $0.id == current.rowIndex }) ?? 0
        if backward {
            if current.colIndex > 0 {
                selectCell(ExcelCellCoord(rowIndex: current.rowIndex, colIndex: current.colIndex - 1))
            } else if currentVisIdx > 0 {
                let targetRow = filteredRows[currentVisIdx - 1].id
                selectCell(ExcelCellCoord(rowIndex: targetRow, colIndex: colCount - 1))
                requestScrollToRow(targetRow)
            }
        } else {
            if current.colIndex + 1 < colCount {
                selectCell(ExcelCellCoord(rowIndex: current.rowIndex, colIndex: current.colIndex + 1))
            } else if currentVisIdx + 1 < filteredRows.count {
                let targetRow = filteredRows[currentVisIdx + 1].id
                selectCell(ExcelCellCoord(rowIndex: targetRow, colIndex: 0))
                requestScrollToRow(targetRow)
            }
        }
    }

    private func requestScrollToRow(_ rowIdx: Int) {
        scrollTargetRow = rowIdx
        scrollToRowNonce += 1
    }

    private func pushUndoSnapshot() {
        undoStack.append(ExcelUndoSnapshot(
            sheets: sheets,
            modifiedSheetIDs: modifiedSheetIDs,
            columnWidths: columnWidths
        ))
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
    }

    private func performUndo() {
        guard let snapshot = undoStack.popLast() else { return }
        editingCell = nil
        sheets = snapshot.sheets
        modifiedSheetIDs = snapshot.modifiedSheetIDs
        columnWidths = snapshot.columnWidths
        document?.hasBinaryUnsavedChanges = !modifiedSheetIDs.isEmpty
        syncExcelDraftToDocument()
        if let coord = selectedCell, let sheet = activeSheet {
            if coord.rowIndex < sheet.rows.count && coord.colIndex < sheet.columnCount {
                formulaBarText = inspectorText(at: coord)
            } else {
                selectedCell = nil
                formulaBarText = ""
            }
        }
        updateStatusSummary()
        flashInline("Undid change")
    }

    private func pasteFromClipboard() {
        guard let coord = selectedCell,
              selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count,
              let clip = NSPasteboard.general.string(forType: .string) else { return }

        let grid = OfficeDocumentEngine.parseTSVForPaste(clip)
        guard !grid.isEmpty else { return }

        pushUndoSnapshot()

        let neededRows = coord.rowIndex + grid.count
        let maxPastedCols = grid.map(\.count).max() ?? 1
        let neededCols = max(sheets[selectedSheetIndex].columnCount, coord.colIndex + maxPastedCols)

        // Expand columns if needed
        if neededCols > sheets[selectedSheetIndex].columnCount {
            let added = neededCols - sheets[selectedSheetIndex].columnCount
            sheets[selectedSheetIndex].columnCount = neededCols
            for r in 0..<sheets[selectedSheetIndex].rows.count {
                sheets[selectedSheetIndex].rows[r].append(contentsOf: Array(repeating: "", count: added))
            }
            columnWidths.append(contentsOf: Array(repeating: 130, count: added))
        }

        // Expand rows if needed
        while sheets[selectedSheetIndex].rows.count < neededRows {
            sheets[selectedSheetIndex].rows.append(Array(repeating: "", count: neededCols))
        }

        for (rOff, pastedRow) in grid.enumerated() {
            for (cOff, rawVal) in pastedRow.enumerated() {
                let targetRow = coord.rowIndex + rOff
                let targetCol = coord.colIndex + cOff
                applyCellValueWithoutUndo(row: targetRow, col: targetCol, newValue: rawVal)
            }
        }

        formulaBarText = inspectorText(at: coord)
        markCurrentSheetDirty()
        let countLabel = grid.count == 1 && maxPastedCols == 1 ? "Pasted" : "Pasted \(grid.count)×\(maxPastedCols)"
        flashInline(countLabel)
    }

    // MARK: - Cell Selection, Editing & Persistence

    private func value(at coord: ExcelCellCoord) -> String {
        guard let sheet = activeSheet,
              coord.rowIndex >= 0 && coord.rowIndex < sheet.rows.count,
              coord.colIndex >= 0 && coord.colIndex < sheet.rows[coord.rowIndex].count else {
            return ""
        }
        return sheet.rows[coord.rowIndex][coord.colIndex]
    }

    private func formulaText(at coord: ExcelCellCoord) -> String? {
        guard let sheet = activeSheet else { return nil }
        return sheet.formulas[ParsedExcelSheet.cellKey(row: coord.rowIndex, col: coord.colIndex)]
    }

    private func inspectorText(at coord: ExcelCellCoord) -> String {
        if let f = formulaText(at: coord) {
            return "=\(f)"
        }
        return value(at: coord)
    }

    private func selectCell(_ coord: ExcelCellCoord) {
        selectedCell = coord
        formulaBarText = inspectorText(at: coord)
        gridFocused = true
    }

    private func beginInlineEdit(_ coord: ExcelCellCoord) {
        selectedCell = coord
        let currentInput = inspectorText(at: coord)
        formulaBarText = currentInput
        editingText = currentInput
        editingCell = coord
        DispatchQueue.main.async {
            inlineEditFocused = true
        }
    }

    private func commitInlineEditIfNeeded() {
        guard let coord = editingCell else { return }
        updateCell(coord, to: editingText)
        formulaBarText = inspectorText(at: coord)
        editingCell = nil
        gridFocused = true
    }

    private func commitFormulaBarIfNeeded() {
        guard let coord = selectedCell else { return }
        if formulaBarText != inspectorText(at: coord) {
            updateCell(coord, to: formulaBarText)
        }
    }

    private func applyCellValueWithoutUndo(row: Int, col: Int, newValue: String) {
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count,
              row >= 0 && row < sheets[selectedSheetIndex].rows.count,
              col >= 0 && col < sheets[selectedSheetIndex].rows[row].count else { return }

        let key = ParsedExcelSheet.cellKey(row: row, col: col)
        if newValue.hasPrefix("="), newValue.count > 1 {
            sheets[selectedSheetIndex].formulas[key] = String(newValue.dropFirst())
            sheets[selectedSheetIndex].editedFormulaKeys.insert(key)
            sheets[selectedSheetIndex].rows[row][col] = newValue
        } else {
            sheets[selectedSheetIndex].formulas.removeValue(forKey: key)
            sheets[selectedSheetIndex].editedFormulaKeys.remove(key)
            sheets[selectedSheetIndex].rows[row][col] = newValue
        }
    }

    private func updateCell(_ coord: ExcelCellCoord, to newValue: String) {
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count else { return }
        guard coord.rowIndex >= 0 && coord.rowIndex < sheets[selectedSheetIndex].rows.count else { return }
        guard coord.colIndex >= 0 && coord.colIndex < sheets[selectedSheetIndex].rows[coord.rowIndex].count else { return }

        guard inspectorText(at: coord) != newValue else { return }
        pushUndoSnapshot()
        applyCellValueWithoutUndo(row: coord.rowIndex, col: coord.colIndex, newValue: newValue)
        markCurrentSheetDirty()
    }

    // MARK: - Row & Column Structural Mutations

    private func shiftRowMetadata(in sheet: inout ParsedExcelSheet, pivotRow: Int, delta: Int) {
        var newFormulas: [String: String] = [:]
        for (k, v) in sheet.formulas {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && r == pivotRow { continue }
            let nextR = (r >= pivotRow) ? (r + delta) : r
            if nextR >= 0 { newFormulas[ParsedExcelSheet.cellKey(row: nextR, col: c)] = v }
        }
        sheet.formulas = newFormulas

        var newEdited = Set<String>()
        for k in sheet.editedFormulaKeys {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && r == pivotRow { continue }
            let nextR = (r >= pivotRow) ? (r + delta) : r
            if nextR >= 0 { newEdited.insert(ParsedExcelSheet.cellKey(row: nextR, col: c)) }
        }
        sheet.editedFormulaKeys = newEdited

        var newStyles: [String: ExcelCellStyleInfo] = [:]
        for (k, v) in sheet.cellStyles {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && r == pivotRow { continue }
            let nextR = (r >= pivotRow) ? (r + delta) : r
            if nextR >= 0 { newStyles[ParsedExcelSheet.cellKey(row: nextR, col: c)] = v }
        }
        sheet.cellStyles = newStyles

        var newXMLStyles: [String: String] = [:]
        for (k, v) in sheet.xmlStyleIndices {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && r == pivotRow { continue }
            let nextR = (r >= pivotRow) ? (r + delta) : r
            if nextR >= 0 { newXMLStyles[ParsedExcelSheet.cellKey(row: nextR, col: c)] = v }
        }
        sheet.xmlStyleIndices = newXMLStyles
    }

    private func shiftColMetadata(in sheet: inout ParsedExcelSheet, pivotCol: Int, delta: Int) {
        var newFormulas: [String: String] = [:]
        for (k, v) in sheet.formulas {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && c == pivotCol { continue }
            let nextC = (c >= pivotCol) ? (c + delta) : c
            if nextC >= 0 { newFormulas[ParsedExcelSheet.cellKey(row: r, col: nextC)] = v }
        }
        sheet.formulas = newFormulas

        var newEdited = Set<String>()
        for k in sheet.editedFormulaKeys {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && c == pivotCol { continue }
            let nextC = (c >= pivotCol) ? (c + delta) : c
            if nextC >= 0 { newEdited.insert(ParsedExcelSheet.cellKey(row: r, col: nextC)) }
        }
        sheet.editedFormulaKeys = newEdited

        var newStyles: [String: ExcelCellStyleInfo] = [:]
        for (k, v) in sheet.cellStyles {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && c == pivotCol { continue }
            let nextC = (c >= pivotCol) ? (c + delta) : c
            if nextC >= 0 { newStyles[ParsedExcelSheet.cellKey(row: r, col: nextC)] = v }
        }
        sheet.cellStyles = newStyles

        var newXMLStyles: [String: String] = [:]
        for (k, v) in sheet.xmlStyleIndices {
            let parts = k.split(separator: ":")
            guard parts.count == 2, let r = Int(parts[0]), let c = Int(parts[1]) else { continue }
            if delta < 0 && c == pivotCol { continue }
            let nextC = (c >= pivotCol) ? (c + delta) : c
            if nextC >= 0 { newXMLStyles[ParsedExcelSheet.cellKey(row: r, col: nextC)] = v }
        }
        sheet.xmlStyleIndices = newXMLStyles
    }

    private func addRowAtBottom() {
        commitInlineEditIfNeeded()
        commitFormulaBarIfNeeded()
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count else { return }
        pushUndoSnapshot()
        let cols = max(1, sheets[selectedSheetIndex].columnCount)
        sheets[selectedSheetIndex].columnCount = cols
        if columnWidths.count < cols {
            columnWidths.append(contentsOf: Array(repeating: 130, count: cols - columnWidths.count))
        }
        let newRowIndex = sheets[selectedSheetIndex].rows.count
        sheets[selectedSheetIndex].rows.append(Array(repeating: "", count: cols))
        markCurrentSheetDirty()
        requestScrollToRow(newRowIndex)
        beginInlineEdit(ExcelCellCoord(rowIndex: newRowIndex, colIndex: 0))
    }

    private func insertRow(at index: Int) {
        commitInlineEditIfNeeded()
        commitFormulaBarIfNeeded()
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count else { return }
        pushUndoSnapshot()
        let cols = max(1, sheets[selectedSheetIndex].columnCount)
        let safeIdx = max(0, min(index, sheets[selectedSheetIndex].rows.count))
        sheets[selectedSheetIndex].rows.insert(Array(repeating: "", count: cols), at: safeIdx)
        shiftRowMetadata(in: &sheets[selectedSheetIndex], pivotRow: safeIdx, delta: 1)
        markCurrentSheetDirty()
        selectCell(ExcelCellCoord(rowIndex: safeIdx, colIndex: 0))
        requestScrollToRow(safeIdx)
    }

    private func deleteRow(at index: Int) {
        commitInlineEditIfNeeded()
        commitFormulaBarIfNeeded()
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count,
              index >= 0 && index < sheets[selectedSheetIndex].rows.count else { return }
        pushUndoSnapshot()
        sheets[selectedSheetIndex].rows.remove(at: index)
        shiftRowMetadata(in: &sheets[selectedSheetIndex], pivotRow: index, delta: -1)
        if let sel = selectedCell {
            if sel.rowIndex == index {
                selectedCell = nil
                formulaBarText = ""
            } else if sel.rowIndex > index {
                selectCell(ExcelCellCoord(rowIndex: sel.rowIndex - 1, colIndex: sel.colIndex))
            }
        }
        markCurrentSheetDirty()
    }

    private func insertColumn(at index: Int) {
        commitInlineEditIfNeeded()
        commitFormulaBarIfNeeded()
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count else { return }
        pushUndoSnapshot()
        let currentCols = sheets[selectedSheetIndex].columnCount
        let safeIdx = max(0, min(index, currentCols))
        sheets[selectedSheetIndex].columnCount = currentCols + 1
        for r in 0..<sheets[selectedSheetIndex].rows.count {
            if safeIdx <= sheets[selectedSheetIndex].rows[r].count {
                sheets[selectedSheetIndex].rows[r].insert("", at: safeIdx)
            } else {
                sheets[selectedSheetIndex].rows[r].append("")
            }
        }
        shiftColMetadata(in: &sheets[selectedSheetIndex], pivotCol: safeIdx, delta: 1)
        if safeIdx <= columnWidths.count {
            columnWidths.insert(130, at: safeIdx)
        } else {
            columnWidths.append(130)
        }
        if let sc = sortColumn, sc >= safeIdx {
            sortColumn = sc + 1
        }
        markCurrentSheetDirty()
        if !sheets[selectedSheetIndex].rows.isEmpty {
            let targetRow = (firstRowIsHeader && sheets[selectedSheetIndex].rows.count > 1) ? 1 : 0
            selectCell(ExcelCellCoord(rowIndex: targetRow, colIndex: safeIdx))
        }
    }

    private func deleteColumn(at index: Int) {
        commitInlineEditIfNeeded()
        commitFormulaBarIfNeeded()
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count else { return }
        let currentCols = sheets[selectedSheetIndex].columnCount
        guard currentCols > 1, index >= 0 && index < currentCols else { return }
        pushUndoSnapshot()
        sheets[selectedSheetIndex].columnCount = currentCols - 1
        for r in 0..<sheets[selectedSheetIndex].rows.count {
            if index < sheets[selectedSheetIndex].rows[r].count {
                sheets[selectedSheetIndex].rows[r].remove(at: index)
            }
        }
        shiftColMetadata(in: &sheets[selectedSheetIndex], pivotCol: index, delta: -1)
        if index < columnWidths.count {
            columnWidths.remove(at: index)
        }
        if let sc = sortColumn {
            if sc == index { sortColumn = nil }
            else if sc > index { sortColumn = sc - 1 }
        }
        if let sel = selectedCell {
            if sel.colIndex == index {
                selectedCell = nil
                formulaBarText = ""
            } else if sel.colIndex > index {
                selectCell(ExcelCellCoord(rowIndex: sel.rowIndex, colIndex: sel.colIndex - 1))
            }
        }
        markCurrentSheetDirty()
    }

    private func syncExcelDraftToDocument() {
        guard !isLegacyXLS, !sheets.isEmpty else { return }
        document?.excelDraftSheets = sheets
        document?.excelModifiedSheetIDs = modifiedSheetIDs
        document?.excelSelectedSheetIndex = selectedSheetIndex
    }

    private func markCurrentSheetDirty() {
        guard selectedSheetIndex >= 0 && selectedSheetIndex < sheets.count else { return }
        modifiedSheetIDs.insert(sheets[selectedSheetIndex].id)
        document?.hasBinaryUnsavedChanges = true
        syncExcelDraftToDocument()
        updateStatusSummary()
    }

    private func registerExcelSaveHandler() {
        document?.binarySaveHandler = {
            guard hasUnsavedChanges else { return true }
            return saveWorkbookEdits()
        }
    }

    @discardableResult
    private func saveWorkbookEdits() -> Bool {
        commitInlineEditIfNeeded()
        commitFormulaBarIfNeeded()
        guard let fileURL, !modifiedSheetIDs.isEmpty else { return true }
        do {
            try OfficeDocumentEngine.saveExcelWorkbook(
                sheets: sheets,
                modifiedSheetIDs: modifiedSheetIDs,
                to: fileURL
            )
            for idx in sheets.indices {
                sheets[idx].editedFormulaKeys.removeAll()
            }
            modifiedSheetIDs.removeAll()
            undoStack.removeAll()
            document?.hasBinaryUnsavedChanges = false
            syncExcelDraftToDocument()
            quickLookReloadNonce += 1
            updateStatusSummary()
            onSavedBinaryFile?(fileURL, "Saved \(displayName)")
            flashInline("Saved")
            return true
        } catch {
            flashInline("Save failed: \(error.localizedDescription)")
            return false
        }
    }

    private func revertEdits() {
        editingCell = nil
        selectedCell = nil
        formulaBarText = ""
        undoStack.removeAll()
        modifiedSheetIDs.removeAll()
        document?.clearBinaryDrafts()
        reloadIfNeeded(force: true)
        flashInline("Reverted")
    }

    private func copyRow(at rowIdx: Int) {
        guard let sheet = activeSheet, rowIdx >= 0 && rowIdx < sheet.rows.count else { return }
        copyText(OfficeDocumentEngine.serializeTSV(rows: [sheet.rows[rowIdx]]))
    }

    private func copyColumn(at colIdx: Int) {
        guard let sheet = activeSheet, colIdx >= 0 && colIdx < sheet.columnCount else { return }
        let values = sheet.rows.map { row in
            colIdx < row.count ? row[colIdx] : ""
        }
        copyText(values.joined(separator: "\n"))
    }

    private func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedFeedback = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copiedFeedback = false
        }
    }

    private func flashInline(_ text: String) {
        statusFeedback = text
        Task {
            try? await Task.sleep(for: .seconds(2.0))
            if statusFeedback == text { statusFeedback = nil }
        }
    }

    private func updateStatusSummary() {
        if isLegacyXLS {
            document?.binaryStatusSummary = "Excel (.xls) · Read-Only"
        } else {
            let sheetLabel = sheets.count == 1 ? "1 sheet" : "\(sheets.count) sheets"
            document?.binaryStatusSummary = hasUnsavedChanges ? "Excel · \(sheetLabel) · Modified" : "Excel · \(sheetLabel)"
        }
    }

    private func reloadIfNeeded(force: Bool) {
        guard let fileURL, (force || loadedURL != fileURL) else { return }
        loadedURL = fileURL
        sortColumn = nil
        filterText = ""
        selectedCell = nil
        editingCell = nil
        formulaBarText = ""
        undoStack.removeAll()

        if !force, let draftSheets = document?.excelDraftSheets, !draftSheets.isEmpty {
            sheets = draftSheets
            modifiedSheetIDs = document?.excelModifiedSheetIDs ?? []
            selectedSheetIndex = max(0, min(document?.excelSelectedSheetIndex ?? 0, draftSheets.count - 1))
            isLegacyXLS = false
            loadError = nil
            isLoaded = true
            syncColumnWidthsForActiveSheet()
            updateStatusSummary()
            return
        }

        selectedSheetIndex = 0
        modifiedSheetIDs.removeAll()
        document?.clearBinaryDrafts()

        let loaded = OfficeDocumentEngine.loadExcelWorkbook(from: fileURL)
        sheets = loaded.sheets
        isLegacyXLS = loaded.isLegacyXLS
        loadError = loaded.errorMessage
        isLoaded = true
        if loaded.isLegacyXLS {
            viewerTab = .visual
        } else {
            syncExcelDraftToDocument()
        }
        syncColumnWidthsForActiveSheet()
        updateStatusSummary()
    }
}

// MARK: - Native PDF Document Preview & Annotator (PDFKit)

private struct PDFActionCommand: Equatable {
    enum Kind: Equatable {
        case nextPage
        case previousPage
        case fitWidth
        case highlightSelection
        case addNote(String)
        case save
    }
    let id = UUID()
    let kind: Kind
}

private final class PDFSaveBridge {
    var saveNow: (() -> Bool)?
}

public struct PDFDocumentPreviewView: View {
    public let document: EditorDocument?
    public let fileURL: URL?
    public let displayName: String
    public let theme: EditorTheme
    public let zoomScale: CGFloat
    public var onPinchMagnify: ((CGFloat) -> Void)? = nil
    public var onOpenScratchTab: ((String, String) -> Void)? = nil
    public var onSavedBinaryFile: ((URL, String) -> Void)? = nil

    @State private var currentPage: Int = 1
    @State private var pageCount: Int = 0
    @State private var hasUnsavedAnnotations: Bool = false
    @State private var actionCommand: PDFActionCommand? = nil
    @State private var reloadNonce: Int = 0
    @State private var showNotePopover: Bool = false
    @State private var noteDraftText: String = ""
    @State private var statusFeedback: String? = nil
    @State private var saveBridge = PDFSaveBridge()

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("PDF")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                if pageCount > 0 {
                    Text("Page \(currentPage) of \(pageCount)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                } else {
                    Text(displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }

                if hasUnsavedAnnotations {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 6, height: 6)
                        .help("Unsaved PDF annotations")
                }

                if let msg = statusFeedback {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.accent)
                        .lineLimit(1)
                }

                Spacer()

                if pageCount > 1 {
                    HStack(spacing: 2) {
                        Button {
                            actionCommand = PDFActionCommand(kind: .previousPage)
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10.5))
                                .foregroundStyle(currentPage > 1 ? theme.primaryText : theme.secondaryText.opacity(0.4))
                                .frame(width: 22, height: 20)
                        }
                        .buttonStyle(.plain)
                        .disabled(currentPage <= 1)
                        .help("Previous Page")

                        Button {
                            actionCommand = PDFActionCommand(kind: .nextPage)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10.5))
                                .foregroundStyle(currentPage < pageCount ? theme.primaryText : theme.secondaryText.opacity(0.4))
                                .frame(width: 22, height: 20)
                        }
                        .buttonStyle(.plain)
                        .disabled(currentPage >= pageCount)
                        .help("Next Page")
                    }
                    .padding(2)
                    .background(theme.tabInactiveBackground)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }

                Button {
                    actionCommand = PDFActionCommand(kind: .fitWidth)
                    onPinchMagnify?(1.0)
                } label: {
                    Image(systemName: "arrow.left.and.right.square")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Fit Width")

                // Highlight selected text
                Button {
                    actionCommand = PDFActionCommand(kind: .highlightSelection)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "highlighter")
                            .font(.system(size: 10.5))
                        Text("Highlight")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Highlight selected PDF text")

                // Add Note annotation popover
                Button {
                    noteDraftText = ""
                    showNotePopover = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "note.text.badge.plus")
                            .font(.system(size: 10.5))
                        Text("Note")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Add a note annotation to the current page")
                .popover(isPresented: $showNotePopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Add PDF Note (Page \(currentPage))")
                            .font(.system(size: 12, weight: .semibold))
                        TextEditor(text: $noteDraftText)
                            .font(.system(size: 12))
                            .frame(width: 240, height: 84)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
                        HStack {
                            Spacer()
                            Button("Cancel") { showNotePopover = false }
                                .keyboardShortcut(.cancelAction)
                            Button("Add Note") {
                                let trimmed = noteDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty {
                                    actionCommand = PDFActionCommand(kind: .addNote(trimmed))
                                }
                                showNotePopover = false
                            }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                            .disabled(noteDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(12)
                }

                if hasUnsavedAnnotations {
                    Button("Save") {
                        actionCommand = PDFActionCommand(kind: .save)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.accent.opacity(theme.isDark ? 0.35 : 0.22))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.accent.opacity(0.6), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .help("Save PDF annotations (⌘S)")
                }

                Menu {
                    if let fileURL, let onOpenScratchTab {
                        Button("Extract All Text to New Tab") {
                            if let pdf = PDFDocument(url: fileURL), let text = pdf.string, !text.isEmpty {
                                let base = fileURL.deletingPathExtension().lastPathComponent
                                onOpenScratchTab("\(base).txt", text)
                            }
                        }
                    }
                    if let fileURL {
                        Divider()
                        Button("Open in Preview") {
                            NSWorkspace.shared.open(fileURL)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More Actions")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            if let fileURL {
                SablePDFViewRepresentable(
                    fileURL: fileURL,
                    draftDocument: document?.pdfDraftDocument,
                    backgroundColor: NSColor(hex: theme.editorBackgroundHex),
                    zoomScale: max(0.5, min(3.0, zoomScale)),
                    reloadNonce: reloadNonce,
                    actionCommand: actionCommand,
                    saveBridge: saveBridge,
                    onDocumentLoaded: { loadedDoc in
                        document?.pdfDraftDocument = loadedDoc
                    },
                    onPageChanged: { current, total in
                        currentPage = current
                        pageCount = total
                        updatePDFStatusSummary(current: current, total: total)
                    },
                    onAnnotated: { msg, pdfDoc in
                        document?.pdfDraftDocument = pdfDoc
                        hasUnsavedAnnotations = true
                        document?.hasBinaryUnsavedChanges = true
                        updatePDFStatusSummary(current: currentPage, total: pageCount)
                        flashInline(msg)
                    },
                    onFeedback: { msg in
                        flashInline(msg)
                    },
                    onSaved: { url in
                        hasUnsavedAnnotations = false
                        document?.hasBinaryUnsavedChanges = false
                        updatePDFStatusSummary(current: currentPage, total: pageCount)
                        onSavedBinaryFile?(url, "Saved \(displayName)")
                        flashInline("Saved")
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("No PDF file selected")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.editorBackground)
        .onAppear {
            hasUnsavedAnnotations = document?.hasBinaryUnsavedChanges == true
            registerPDFSaveHandler()
        }
        .onDisappear {
            document?.binarySaveHandler = nil
        }
        .onChange(of: fileURL) { _, _ in
            hasUnsavedAnnotations = document?.hasBinaryUnsavedChanges == true
            currentPage = 1
            pageCount = 0
            registerPDFSaveHandler()
        }
        .onChange(of: document?.binarySaveRequestRevision ?? 0) { _, _ in
            if hasUnsavedAnnotations {
                _ = saveBridge.saveNow?()
            }
        }
        .onChange(of: document?.externalRevision ?? 0) { _, _ in
            hasUnsavedAnnotations = false
            document?.pdfDraftDocument = nil
            document?.hasBinaryUnsavedChanges = false
            reloadNonce += 1
        }
    }

    private func registerPDFSaveHandler() {
        document?.binarySaveHandler = {
            guard hasUnsavedAnnotations else { return true }
            return saveBridge.saveNow?() ?? false
        }
    }

    private func flashInline(_ text: String) {
        statusFeedback = text
        Task {
            try? await Task.sleep(for: .seconds(2.0))
            if statusFeedback == text { statusFeedback = nil }
        }
    }

    private func updatePDFStatusSummary(current: Int, total: Int) {
        let pageStr = total > 0 ? "Page \(current) of \(total)" : "PDF"
        document?.binaryStatusSummary = hasUnsavedAnnotations ? "PDF · \(pageStr) · Modified" : "PDF · \(pageStr)"
    }
}

private struct SablePDFViewRepresentable: NSViewRepresentable {
    let fileURL: URL
    let draftDocument: PDFDocument?
    let backgroundColor: NSColor
    let zoomScale: CGFloat
    let reloadNonce: Int
    let actionCommand: PDFActionCommand?
    let saveBridge: PDFSaveBridge
    let onDocumentLoaded: (PDFDocument) -> Void
    let onPageChanged: (Int, Int) -> Void
    let onAnnotated: (String, PDFDocument?) -> Void
    let onFeedback: (String) -> Void
    let onSaved: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onDocumentLoaded: onDocumentLoaded,
            onPageChanged: onPageChanged,
            onAnnotated: onAnnotated,
            onFeedback: onFeedback,
            onSaved: onSaved
        )
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.autoScales = true
        pdfView.backgroundColor = backgroundColor
        context.coordinator.attach(to: pdfView)
        context.coordinator.bindSaveBridge(saveBridge, pdfView: pdfView, fileURL: fileURL)
        context.coordinator.loadIfNeeded(pdfView: pdfView, url: fileURL, draftDocument: draftDocument, zoomScale: zoomScale, reloadNonce: reloadNonce)
        return pdfView
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        pdfView.backgroundColor = backgroundColor
        context.coordinator.bindSaveBridge(saveBridge, pdfView: pdfView, fileURL: fileURL)
        context.coordinator.loadIfNeeded(pdfView: pdfView, url: fileURL, draftDocument: draftDocument, zoomScale: zoomScale, reloadNonce: reloadNonce)
        context.coordinator.applyZoomIfNeeded(pdfView: pdfView, zoomScale: zoomScale)
        if let cmd = actionCommand {
            context.coordinator.handleCommand(cmd, on: pdfView, fileURL: fileURL)
        }
    }

    final class Coordinator: NSObject {
        private let onDocumentLoaded: (PDFDocument) -> Void
        private let onPageChanged: (Int, Int) -> Void
        private let onAnnotated: (String, PDFDocument?) -> Void
        private let onFeedback: (String) -> Void
        private let onSaved: (URL) -> Void
        private var lastURL: URL?
        private var lastReloadNonce: Int = -1
        private var lastZoomScale: CGFloat = 1.0
        private var baseScaleFactor: CGFloat = 1.0
        private var lastCommandID: UUID?
        private weak var observedView: PDFView?

        init(
            onDocumentLoaded: @escaping (PDFDocument) -> Void,
            onPageChanged: @escaping (Int, Int) -> Void,
            onAnnotated: @escaping (String, PDFDocument?) -> Void,
            onFeedback: @escaping (String) -> Void,
            onSaved: @escaping (URL) -> Void
        ) {
            self.onDocumentLoaded = onDocumentLoaded
            self.onPageChanged = onPageChanged
            self.onAnnotated = onAnnotated
            self.onFeedback = onFeedback
            self.onSaved = onSaved
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func attach(to pdfView: PDFView) {
            observedView = pdfView
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(pageDidChange(_:)),
                name: .PDFViewPageChanged,
                object: pdfView
            )
        }

        func bindSaveBridge(_ bridge: PDFSaveBridge, pdfView: PDFView, fileURL: URL) {
            bridge.saveNow = { [weak self, weak pdfView] in
                guard let self, let pdfView, let doc = pdfView.document else { return false }
                if doc.write(to: fileURL) {
                    self.onSaved(fileURL)
                    return true
                } else {
                    self.onFeedback("Failed to save PDF")
                    return false
                }
            }
        }

        func loadIfNeeded(pdfView: PDFView, url: URL, draftDocument: PDFDocument?, zoomScale: CGFloat, reloadNonce: Int) {
            guard lastURL != url || lastReloadNonce != reloadNonce else { return }
            let isExplicitReload = (lastURL == url && lastReloadNonce != -1 && lastReloadNonce != reloadNonce)
            lastURL = url
            lastReloadNonce = reloadNonce
            lastZoomScale = zoomScale
            let loadedDoc: PDFDocument? = isExplicitReload ? PDFDocument(url: url) : (draftDocument ?? PDFDocument(url: url))
            if let doc = loadedDoc {
                pdfView.document = doc
                pdfView.autoScales = true
                onDocumentLoaded(doc)
                DispatchQueue.main.async { [weak self, weak pdfView] in
                    guard let self, let pdfView else { return }
                    self.baseScaleFactor = max(0.25, pdfView.scaleFactorForSizeToFit)
                    if abs(zoomScale - 1.0) > 0.01 {
                        pdfView.autoScales = false
                        pdfView.scaleFactor = self.baseScaleFactor * zoomScale
                    }
                    self.reportPage(from: pdfView)
                }
            }
        }

        func applyZoomIfNeeded(pdfView: PDFView, zoomScale: CGFloat) {
            guard abs(zoomScale - lastZoomScale) > 0.005 else { return }
            lastZoomScale = zoomScale
            if baseScaleFactor <= 0.1 {
                baseScaleFactor = max(0.25, pdfView.scaleFactorForSizeToFit)
            }
            if abs(zoomScale - 1.0) < 0.005 {
                pdfView.autoScales = true
            } else {
                pdfView.autoScales = false
                pdfView.scaleFactor = baseScaleFactor * zoomScale
            }
        }

        func handleCommand(_ cmd: PDFActionCommand, on pdfView: PDFView, fileURL: URL) {
            guard lastCommandID != cmd.id else { return }
            lastCommandID = cmd.id

            switch cmd.kind {
            case .nextPage:
                pdfView.goToNextPage(nil)
                reportPage(from: pdfView)

            case .previousPage:
                pdfView.goToPreviousPage(nil)
                reportPage(from: pdfView)

            case .fitWidth:
                pdfView.autoScales = true
                baseScaleFactor = max(0.25, pdfView.scaleFactorForSizeToFit)

            case .highlightSelection:
                guard let selection = pdfView.currentSelection else {
                    onFeedback("Select text first to highlight")
                    return
                }
                var added = 0
                for lineSel in selection.selectionsByLine() {
                    for page in lineSel.pages {
                        let bounds = lineSel.bounds(for: page)
                        guard !bounds.isEmpty else { continue }
                        let highlight = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
                        highlight.color = NSColor.systemYellow.withAlphaComponent(0.45)
                        page.addAnnotation(highlight)
                        added += 1
                    }
                }
                if added > 0 {
                    pdfView.clearSelection()
                    onAnnotated("Highlighted", pdfView.document)
                } else {
                    onFeedback("Select text first to highlight")
                }

            case .addNote(let text):
                guard let page = pdfView.currentPage else { return }
                let pageBounds = page.bounds(for: .cropBox)
                let noteRect = CGRect(
                    x: max(24, pageBounds.maxX - 56),
                    y: max(24, pageBounds.maxY - 56),
                    width: 24,
                    height: 24
                )
                let note = PDFAnnotation(bounds: noteRect, forType: .text, withProperties: nil)
                note.contents = text
                note.color = NSColor.systemYellow
                page.addAnnotation(note)
                onAnnotated("Added note", pdfView.document)

            case .save:
                guard let doc = pdfView.document else { return }
                if doc.write(to: fileURL) {
                    onSaved(fileURL)
                } else {
                    onFeedback("Failed to save PDF")
                }
            }
        }

        @objc private func pageDidChange(_ notification: Notification) {
            guard let pdfView = observedView else { return }
            reportPage(from: pdfView)
        }

        private func reportPage(from pdfView: PDFView) {
            guard let doc = pdfView.document else {
                onPageChanged(0, 0)
                return
            }
            let total = doc.pageCount
            let idx: Int
            if let current = pdfView.currentPage {
                idx = doc.index(for: current) + 1
            } else {
                idx = total > 0 ? 1 : 0
            }
            DispatchQueue.main.async { [onPageChanged] in
                onPageChanged(idx, total)
            }
        }
    }
}
