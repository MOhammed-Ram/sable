import AppKit
import SwiftUI
import WebKit

/// Unified visual preview dispatcher for all preview-capable document formats.
public struct DocumentPreviewView: View {
    public let kind: DocumentPreviewKind
    public let document: EditorDocument?
    public let content: String
    public let fileURL: URL?
    public let workspaceRoot: URL?
    public let displayName: String
    public let theme: EditorTheme
    public var zoomScale: CGFloat = 1.0
    public var onPinchMagnify: ((CGFloat) -> Void)? = nil
    public var onOpenScratchTab: ((String, String) -> Void)? = nil
    public var onSavedBinaryFile: ((URL, String) -> Void)? = nil

    public init(
        kind: DocumentPreviewKind,
        document: EditorDocument? = nil,
        content: String,
        fileURL: URL?,
        workspaceRoot: URL? = nil,
        displayName: String,
        theme: EditorTheme,
        zoomScale: CGFloat = 1.0,
        onPinchMagnify: ((CGFloat) -> Void)? = nil,
        onOpenScratchTab: ((String, String) -> Void)? = nil,
        onSavedBinaryFile: ((URL, String) -> Void)? = nil
    ) {
        self.kind = kind
        self.document = document
        self.content = content
        self.fileURL = fileURL
        self.workspaceRoot = workspaceRoot
        self.displayName = displayName
        self.theme = theme
        self.zoomScale = zoomScale
        self.onPinchMagnify = onPinchMagnify
        self.onOpenScratchTab = onOpenScratchTab
        self.onSavedBinaryFile = onSavedBinaryFile
    }

    public var body: some View {
        switch kind {
        case .markdown:
            MarkdownPreviewView(
                markdown: content,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .html:
            WebDocumentPreviewView(
                mode: .html,
                source: content,
                fileURL: fileURL,
                workspaceRoot: workspaceRoot,
                displayName: displayName,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .svg:
            WebDocumentPreviewView(
                mode: .svg,
                source: content,
                fileURL: fileURL,
                workspaceRoot: workspaceRoot,
                displayName: displayName,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .csv:
            TablePreviewView(
                source: content,
                delimiter: ",",
                badge: "CSV",
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .tsv:
            TablePreviewView(
                source: content,
                delimiter: "\t",
                badge: "TSV",
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .json:
            StructuredTreePreviewView(
                mode: .json,
                source: content,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .xml:
            StructuredTreePreviewView(
                mode: .xml,
                source: content,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .rtf:
            RTFPreviewView(
                source: content,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify
            )
        case .word:
            WordDocumentPreviewView(
                document: document,
                fileURL: fileURL,
                displayName: displayName,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify,
                onOpenScratchTab: onOpenScratchTab,
                onSavedBinaryFile: onSavedBinaryFile
            )
        case .excel:
            ExcelDocumentPreviewView(
                document: document,
                fileURL: fileURL,
                displayName: displayName,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify,
                onOpenScratchTab: onOpenScratchTab,
                onSavedBinaryFile: onSavedBinaryFile
            )
        case .pdf:
            PDFDocumentPreviewView(
                document: document,
                fileURL: fileURL,
                displayName: displayName,
                theme: theme,
                zoomScale: zoomScale,
                onPinchMagnify: onPinchMagnify,
                onOpenScratchTab: onOpenScratchTab,
                onSavedBinaryFile: onSavedBinaryFile
            )
        }
    }
}

// MARK: - Live HTML & SVG Preview (WebKit)

private enum WebPreviewMode {
    case html
    case svg
}

private enum SVGBackdropStyle: String, CaseIterable, Identifiable {
    case checker = "Checker"
    case dark = "Dark"
    case light = "Light"

    var id: String { rawValue }
}

private struct WebDocumentPreviewView: View {
    let mode: WebPreviewMode
    let source: String
    let fileURL: URL?
    let workspaceRoot: URL?
    let displayName: String
    let theme: EditorTheme
    let zoomScale: CGFloat
    let onPinchMagnify: ((CGFloat) -> Void)?

    @State private var reloadNonce: Int = 0
    @State private var svgBackdrop: SVGBackdropStyle = .checker

    private var scale: CGFloat {
        max(0.5, min(3.0, zoomScale))
    }

    private var renderedHTML: String {
        switch mode {
        case .html:
            return HTMLPreviewPreprocessor.prepare(
                html: source,
                fileURL: fileURL,
                workspaceRoot: workspaceRoot
            )
        case .svg:
            let bgCSS: String
            switch svgBackdrop {
            case .checker:
                bgCSS = """
                background-color: #25282e;
                background-image:
                    linear-gradient(45deg, #323740 25%, transparent 25%),
                    linear-gradient(-45deg, #323740 25%, transparent 25%),
                    linear-gradient(45deg, transparent 75%, #323740 75%),
                    linear-gradient(-45deg, transparent 75%, #323740 75%);
                background-size: 20px 20px;
                background-position: 0 0, 0 10px, 10px -10px, -10px 0px;
                """
            case .dark:
                bgCSS = "background: #181a1f;"
            case .light:
                bgCSS = "background: #ffffff;"
            }
            return """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            <style>
              html, body {
                margin: 0;
                padding: 0;
                width: 100%;
                height: 100%;
                \(bgCSS)
                display: flex;
                align-items: center;
                justify-content: center;
                overflow: auto;
              }
              .sable-svg-stage {
                padding: 28px;
                display: flex;
                align-items: center;
                justify-content: center;
                max-width: 100%;
                max-height: 100%;
                box-sizing: border-box;
              }
              .sable-svg-stage svg {
                max-width: 92vw;
                max-height: 86vh;
                height: auto;
                box-shadow: 0 4px 20px rgba(0,0,0,0.22);
              }
            </style>
            </head>
            <body>
              <div class="sable-svg-stage">
                \(source)
              </div>
            </body>
            </html>
            """
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(mode == .html ? "HTML" : "SVG")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                if mode == .svg, let dims = StructuredTreeParser.extractSVGDimensions(from: source) {
                    Text(dims)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                } else {
                    Text(displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer()

                if mode == .svg {
                    HStack(spacing: 2) {
                        ForEach(SVGBackdropStyle.allCases) { style in
                            Button(style.rawValue) {
                                svgBackdrop = style
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: svgBackdrop == style ? .semibold : .regular))
                            .foregroundStyle(svgBackdrop == style ? theme.primaryText : theme.secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(svgBackdrop == style ? theme.accent.opacity(theme.isDark ? 0.28 : 0.16) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(2)
                    .background(theme.tabInactiveBackground)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }

                Button {
                    reloadNonce += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Reload Preview")

                Button {
                    openInExternalBrowser()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 10.5))
                        Text("Browser")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open in Default Browser")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            SableWebViewRepresentable(
                html: renderedHTML,
                baseURL: fileURL?.deletingLastPathComponent(),
                drawsBackground: mode == .html,
                zoomScale: scale,
                reloadNonce: reloadNonce,
                onPageZoomChanged: onPinchMagnify
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(mode == .html ? Color.white : theme.editorBackground)
    }

    private func openInExternalBrowser() {
        if let fileURL {
            NSWorkspace.shared.open(fileURL)
            return
        }
        let ext = mode == .svg ? "svg" : "html"
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-preview.\(ext)")
        try? source.write(to: tmp, atomically: true, encoding: .utf8)
        NSWorkspace.shared.open(tmp)
    }
}

private struct SableWebViewRepresentable: NSViewRepresentable {
    let html: String
    let baseURL: URL?
    let drawsBackground: Bool
    let zoomScale: CGFloat
    let reloadNonce: Int
    let onPageZoomChanged: ((CGFloat) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> ZoomablePreviewWebView {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        let webView = ZoomablePreviewWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = false
        webView.setValue(drawsBackground, forKey: "drawsBackground")
        webView.pageZoom = Double(zoomScale)
        webView.onPageZoomChanged = onPageZoomChanged
        context.coordinator.loadIfNeeded(webView: webView, html: html, baseURL: baseURL, reloadNonce: reloadNonce)
        return webView
    }

    func updateNSView(_ webView: ZoomablePreviewWebView, context: Context) {
        webView.onPageZoomChanged = onPageZoomChanged
        webView.setValue(drawsBackground, forKey: "drawsBackground")
        let targetZoom = Double(zoomScale)
        if abs(webView.pageZoom - targetZoom) > 0.005 {
            webView.pageZoom = targetZoom
        }
        context.coordinator.loadIfNeeded(webView: webView, html: html, baseURL: baseURL, reloadNonce: reloadNonce)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private var lastHTML: String = ""
        private var lastBaseURL: URL? = nil
        private var lastReloadNonce: Int = -1
        private var pendingLoadWorkItem: DispatchWorkItem?
        private let tempPreviewURL: URL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-live-preview-\(UUID().uuidString).html")

        deinit {
            try? FileManager.default.removeItem(at: tempPreviewURL)
        }

        private func performLoad(webView: WKWebView, html: String, baseURL: URL?) {
            // Write to a local temp HTML file and load via loadFileURL(allowingReadAccessTo: "/")
            // so WebKit permits local CSS, JS, fonts, and images from the project directory.
            do {
                try html.write(to: tempPreviewURL, atomically: true, encoding: .utf8)
                webView.loadFileURL(tempPreviewURL, allowingReadAccessTo: URL(fileURLWithPath: "/"))
            } catch {
                webView.loadHTMLString(html, baseURL: baseURL)
            }
        }

        func loadIfNeeded(webView: WKWebView, html: String, baseURL: URL?, reloadNonce: Int) {
            let needsReload = (html != lastHTML) || (baseURL != lastBaseURL) || (reloadNonce != lastReloadNonce)
            guard needsReload else { return }

            let isInitialLoad = (lastReloadNonce == -1) || (reloadNonce != lastReloadNonce)
            lastHTML = html
            lastBaseURL = baseURL
            lastReloadNonce = reloadNonce

            pendingLoadWorkItem?.cancel()
            if isInitialLoad {
                performLoad(webView: webView, html: html, baseURL: baseURL)
            } else {
                // Slight debounce while typing in Split mode to avoid flickering on every keystroke
                let work = DispatchWorkItem { [weak self, weak webView] in
                    guard let self, let webView else { return }
                    self.performLoad(webView: webView, html: html, baseURL: baseURL)
                }
                pendingLoadWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" || scheme == "mailto" {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

// MARK: - CSV / TSV Table Preview

private struct TablePreviewView: View {
    let source: String
    let delimiter: Character
    let badge: String
    let theme: EditorTheme
    let zoomScale: CGFloat
    let onPinchMagnify: ((CGFloat) -> Void)?

    @State private var firstRowIsHeader: Bool = true
    @State private var filterText: String = ""
    @State private var sortColumn: Int? = nil
    @State private var sortAscending: Bool = true
    @State private var copiedFeedback: Bool = false
    @State private var pinchStartScale: CGFloat? = nil

    private let maxVisibleRows = 500

    private var scale: CGFloat {
        max(0.5, min(3.0, zoomScale))
    }

    var body: some View {
        let parsed = DelimitedTableParser.parse(source, delimiter: delimiter)
        let headers: [String] = {
            guard parsed.columnCount > 0 else { return [] }
            if firstRowIsHeader, let first = parsed.rows.first {
                return first
            }
            return (1...parsed.columnCount).map { "Col \($0)" }
        }()

        let rawDataRows: [[String]] = {
            guard !parsed.rows.isEmpty else { return [] }
            return firstRowIsHeader ? Array(parsed.rows.dropFirst()) : parsed.rows
        }()

        let filteredRows: [[String]] = {
            let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matching = q.isEmpty
                ? rawDataRows
                : rawDataRows.filter { row in row.contains { $0.lowercased().contains(q) } }

            guard let col = sortColumn, col < parsed.columnCount else { return matching }
            return matching.sorted { lhs, rhs in
                let a = lhs[col]
                let b = rhs[col]
                if let na = Double(a), let nb = Double(b) {
                    return sortAscending ? (na < nb) : (na > nb)
                }
                let cmp = a.localizedStandardCompare(b)
                return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
        }()

        let visibleRows = Array(filteredRows.prefix(maxVisibleRows))

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(badge)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Text("\(filteredRows.count) rows × \(parsed.columnCount) cols")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryText)
                    TextField("Filter rows…", text: $filterText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.primaryText)
                        .frame(width: 140)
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

                Menu {
                    Button("Copy Table (TSV for Excel / Sheets)") {
                        copyTableText(OfficeDocumentEngine.serializeTSV(rows: parsed.rows))
                    }
                    Button("Copy Table (CSV)") {
                        copyTableText(OfficeDocumentEngine.serializeCSV(rows: parsed.rows))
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
                .help("Copy table to clipboard")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            if parsed.rows.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tablecells")
                        .font(.system(size: 22))
                        .foregroundStyle(theme.secondaryText.opacity(0.6))
                    Text("Empty \(badge) file")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Header Row
                        HStack(spacing: 0) {
                            Text("#")
                                .font(.system(size: 11 * scale, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.secondaryText)
                                .frame(width: 44 * scale, alignment: .trailing)
                                .padding(.horizontal, 8 * scale)
                                .padding(.vertical, 7 * scale)
                                .overlay(alignment: .trailing) {
                                    Rectangle().fill(theme.border).frame(width: 1)
                                }

                            ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, title in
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
                                        Text(title.isEmpty ? "Col \(colIdx + 1)" : title)
                                            .font(.system(size: 12 * scale, weight: .semibold))
                                            .foregroundStyle(theme.primaryText)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if sortColumn == colIdx {
                                            Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                                                .font(.system(size: 9 * scale, weight: .semibold))
                                                .foregroundStyle(theme.accent)
                                        }
                                    }
                                    .frame(width: 150 * scale, alignment: .leading)
                                    .padding(.horizontal, 10 * scale)
                                    .padding(.vertical, 7 * scale)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .overlay(alignment: .trailing) {
                                    Rectangle().fill(theme.border).frame(width: 1)
                                }
                            }
                        }
                        .background(theme.panelBackground)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(theme.border).frame(height: 1)
                        }

                        // Data Rows
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(visibleRows.enumerated()), id: \.offset) { rowIdx, row in
                                HStack(spacing: 0) {
                                    Text("\(rowIdx + 1)")
                                        .font(.system(size: 11 * scale, design: .monospaced))
                                        .foregroundStyle(theme.secondaryText.opacity(0.75))
                                        .frame(width: 44 * scale, alignment: .trailing)
                                        .padding(.horizontal, 8 * scale)
                                        .padding(.vertical, 6 * scale)
                                        .overlay(alignment: .trailing) {
                                            Rectangle().fill(theme.border.opacity(0.6)).frame(width: 1)
                                        }

                                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                        Text(cell)
                                            .font(.system(size: 12 * scale))
                                            .foregroundStyle(theme.primaryText.opacity(0.92))
                                            .lineLimit(2)
                                            .frame(width: 150 * scale, alignment: .leading)
                                            .padding(.horizontal, 10 * scale)
                                            .padding(.vertical, 6 * scale)
                                            .overlay(alignment: .trailing) {
                                                Rectangle().fill(theme.border.opacity(0.5)).frame(width: 1)
                                            }
                                            .contextMenu {
                                                Button("Copy Cell") {
                                                    copyTableText(cell)
                                                }
                                                Button("Copy Row (TSV)") {
                                                    copyTableText(OfficeDocumentEngine.serializeTSV(rows: [row]))
                                                }
                                            }
                                    }
                                }
                                .background(rowIdx.isMultiple(of: 2) ? Color.clear : theme.panelBackground.opacity(0.42))
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(theme.border.opacity(0.5)).frame(height: 1)
                                }
                            }
                        }
                        .textSelection(.enabled)

                        if filteredRows.count > maxVisibleRows {
                            Text("Showing first \(maxVisibleRows) of \(filteredRows.count) rows — use the filter box to narrow results.")
                                .font(.system(size: 11 * scale))
                                .foregroundStyle(theme.secondaryText)
                                .padding(12 * scale)
                        }
                    }
                    .padding(12 * scale)
                }
            }
        }
        .background(theme.editorBackground)
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    if pinchStartScale == nil { pinchStartScale = scale }
                    let target = max(0.5, min(3.0, (pinchStartScale ?? 1.0) * value.magnification))
                    onPinchMagnify?(target)
                }
                .onEnded { _ in pinchStartScale = nil }
        )
    }

    private func copyTableText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedFeedback = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copiedFeedback = false
        }
    }
}

// MARK: - Interactive JSON & XML Tree Preview

private enum StructuredTreeMode {
    case json
    case xml

    var badge: String {
        switch self {
        case .json: return "JSON"
        case .xml: return "XML"
        }
    }
}

private struct FlattenedTreeRow: Identifiable {
    let id: String
    let node: StructuredTreeNode
    let depth: Int
    let isExpanded: Bool
}

private struct StructuredTreePreviewView: View {
    let mode: StructuredTreeMode
    let source: String
    let theme: EditorTheme
    let zoomScale: CGFloat
    let onPinchMagnify: ((CGFloat) -> Void)?

    @State private var collapsedIDs: Set<String> = []
    @State private var searchQuery: String = ""
    @State private var copiedNodeID: String? = nil
    @State private var pinchStartScale: CGFloat? = nil

    private var scale: CGFloat {
        max(0.5, min(3.0, zoomScale))
    }

    var body: some View {
        let parsed = (mode == .json)
            ? StructuredTreeParser.parseJSON(source)
            : StructuredTreeParser.parseXML(source)

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rows = flatten(nodes: parsed.roots, depth: 0, query: query)

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(mode.badge)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                if parsed.errorMessage != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Text("Syntax error")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                } else {
                    Text("\(parsed.totalNodeCount) nodes")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                }

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryText)
                    TextField("Filter keys or values…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.primaryText)
                        .frame(width: 150)
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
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

                Button {
                    collapsedIDs.removeAll()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Expand All")

                Button {
                    var allContainers = Set<String>()
                    collectContainers(parsed.roots, into: &allContainers)
                    // Keep top-level root expanded for orientation
                    if let rootID = parsed.roots.first?.id {
                        allContainers.remove(rootID)
                    }
                    collapsedIDs = allContainers
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Collapse All")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            if let err = parsed.errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Unable to parse \(mode.badge)")
                            .font(.system(size: 13 * scale, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                    }
                    Text(err)
                        .font(.system(size: 12 * scale, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                        .textSelection(.enabled)
                }
                .padding(18 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(rows) { row in
                            treeRowView(row)
                        }
                    }
                    .padding(.horizontal, 12 * scale)
                    .padding(.vertical, 10 * scale)
                }
            }
        }
        .background(theme.editorBackground)
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    if pinchStartScale == nil { pinchStartScale = scale }
                    let target = max(0.5, min(3.0, (pinchStartScale ?? 1.0) * value.magnification))
                    onPinchMagnify?(target)
                }
                .onEnded { _ in pinchStartScale = nil }
        )
    }

    private func treeRowView(_ row: FlattenedTreeRow) -> some View {
        let node = row.node
        let isCopied = (copiedNodeID == node.id)

        return HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
            if node.isContainer {
                Button {
                    if collapsedIDs.contains(node.id) {
                        collapsedIDs.remove(node.id)
                    } else {
                        collapsedIDs.insert(node.id)
                    }
                } label: {
                    Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5 * scale, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 14 * scale, height: 14 * scale)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Spacer().frame(width: 14 * scale)
            }

            Text(node.key)
                .font(.system(size: 12.5 * scale, weight: .medium, design: .monospaced))
                .foregroundStyle(Color(hex: mode == .xml ? theme.syntax.keyword : theme.syntax.property))

            if !node.attributes.isEmpty {
                HStack(spacing: 4 * scale) {
                    ForEach(Array(node.attributes.prefix(4).enumerated()), id: \.offset) { _, attr in
                        Text("\(attr.name)=\"\(attr.value)\"")
                            .font(.system(size: 11 * scale, design: .monospaced))
                            .foregroundStyle(Color(hex: theme.syntax.type))
                            .padding(.horizontal, 5 * scale)
                            .padding(.vertical, 1)
                            .background(theme.panelBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }

            if mode == .json {
                Text(":")
                    .font(.system(size: 12 * scale, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
            }

            if !node.summary.isEmpty {
                Text(node.summary)
                    .font(.system(size: 12.5 * scale, design: .monospaced))
                    .foregroundStyle(valueColor(for: node.kind))
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.rawValue, forType: .string)
                copiedNodeID = node.id
                Task {
                    try? await Task.sleep(for: .seconds(1.1))
                    if copiedNodeID == node.id { copiedNodeID = nil }
                }
            } label: {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10 * scale))
                    .foregroundStyle(isCopied ? theme.accent : theme.secondaryText.opacity(0.55))
            }
            .buttonStyle(.plain)
            .help("Copy Value (\(node.path))")
        }
        .padding(.leading, CGFloat(row.depth) * 16 * scale)
        .padding(.vertical, 3.5 * scale)
        .padding(.horizontal, 6 * scale)
        .background(Color.clear)
    }

    private func valueColor(for kind: StructuredValueKind) -> Color {
        switch kind {
        case .string: return Color(hex: theme.syntax.string)
        case .number: return Color(hex: theme.syntax.number)
        case .boolean, .null: return Color(hex: theme.syntax.keyword)
        case .object, .array: return theme.secondaryText
        case .element: return theme.primaryText.opacity(0.9)
        }
    }

    private func collectContainers(_ nodes: [StructuredTreeNode], into set: inout Set<String>) {
        for n in nodes where n.isContainer {
            set.insert(n.id)
            collectContainers(n.children, into: &set)
        }
    }

    private func matchesFilter(_ node: StructuredTreeNode, query: String) -> Bool {
        if query.isEmpty { return true }
        if node.key.lowercased().contains(query) || node.summary.lowercased().contains(query) {
            return true
        }
        if node.attributes.contains(where: { $0.name.lowercased().contains(query) || $0.value.lowercased().contains(query) }) {
            return true
        }
        return node.children.contains { matchesFilter($0, query: query) }
    }

    private func flatten(nodes: [StructuredTreeNode], depth: Int, query: String) -> [FlattenedTreeRow] {
        var result: [FlattenedTreeRow] = []
        for node in nodes {
            guard matchesFilter(node, query: query) else { continue }
            let isExpanded = !query.isEmpty || !collapsedIDs.contains(node.id)
            result.append(FlattenedTreeRow(id: node.id, node: node, depth: depth, isExpanded: isExpanded))
            if node.isContainer && isExpanded {
                result.append(contentsOf: flatten(nodes: node.children, depth: depth + 1, query: query))
            }
        }
        return result
    }
}

// MARK: - Rich Text (RTF) Preview

private struct RTFPreviewView: View {
    let source: String
    let theme: EditorTheme
    let zoomScale: CGFloat
    let onPinchMagnify: ((CGFloat) -> Void)?

    @State private var pinchStartScale: CGFloat? = nil

    private var scale: CGFloat {
        max(0.5, min(3.0, zoomScale))
    }

    var body: some View {
        let nsAttributed: NSAttributedString? = {
            guard let data = source.data(using: .utf8) else { return nil }
            return try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            )
        }()

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("RTF")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(theme.isDark ? 0.18 : 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text("Formatted Rich Text")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            if let nsAttributed {
                let adapted = OfficeDocumentEngine.themeAdaptedAttributedString(nsAttributed, theme: theme)
                ScrollView {
                    Group {
                        if let swiftAttr = try? AttributedString(adapted, including: \.appKit) {
                            Text(swiftAttr)
                                .scaleEffect(scale, anchor: .topLeading)
                                .textSelection(.enabled)
                                .frame(maxWidth: 820, alignment: .leading)
                        } else {
                            Text(adapted.string)
                                .font(.system(size: 13.5 * scale))
                                .foregroundStyle(theme.primaryText)
                                .textSelection(.enabled)
                                .frame(maxWidth: 820, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("Unable to render RTF document.")
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.editorBackground)
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    if pinchStartScale == nil { pinchStartScale = scale }
                    let target = max(0.5, min(3.0, (pinchStartScale ?? 1.0) * value.magnification))
                    onPinchMagnify?(target)
                }
                .onEnded { _ in pinchStartScale = nil }
        )
    }
}
