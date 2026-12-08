import SwiftUI

public struct OverlayPaletteView: View {
    @Bindable public var workspace: WorkspaceState
    public let mode: OverlayMode

    @State private var query: String
    @State private var selectedIndex: Int = 0
    @FocusState private var isInputFocused: Bool

    public init(workspace: WorkspaceState, mode: OverlayMode) {
        self.workspace = workspace
        self.mode = mode
        if case .gotoAnything(let prefix) = mode {
            self._query = State(initialValue: prefix)
        } else {
            self._query = State(initialValue: "")
        }
    }

    private struct PaletteItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String?
        let badge: String?
        let icon: String
        let matchedIndices: [Int]
        let score: Int
        let action: () -> Void
    }

    public var body: some View {
        let theme = workspace.theme
        let items = buildItems()

        ZStack(alignment: .top) {
            Color.black.opacity(theme.isDark ? 0.28 : 0.14)
                .ignoresSafeArea()
                .onTapGesture {
                    workspace.dismissOverlay()
                }

            VStack(spacing: 0) {
                // Input field
                HStack(spacing: 10) {
                    Image(systemName: iconForMode)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.accent)

                    TextField(placeholderForMode, text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(theme.primaryText)
                        .focused($isInputFocused)
                        .onSubmit {
                            executeSelection(from: items)
                        }
                        .onChange(of: query) { _, _ in
                            selectedIndex = 0
                        }

                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }

                    Text("esc")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(theme.tabInactiveBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(theme.panelBackground)

                Divider().overlay(theme.border)

                if items.isEmpty {
                    HStack {
                        Text(emptyMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryText)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .background(theme.panelBackground)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                    let isSelected = idx == selectedIndex
                                    HStack(spacing: 10) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 12))
                                            .foregroundStyle(isSelected ? theme.accent : theme.secondaryText)
                                            .frame(width: 16)

                                        VStack(alignment: .leading, spacing: 2) {
                                            highlightedText(item.title, indices: item.matchedIndices, theme: theme, isSelected: isSelected)
                                                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                                .lineLimit(1)

                                            if let sub = item.subtitle, !sub.isEmpty {
                                                Text(sub)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(theme.secondaryText)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                            }
                                        }

                                        Spacer(minLength: 8)

                                        if let badge = item.badge {
                                            Text(badge)
                                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                .foregroundStyle(theme.secondaryText)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(theme.tabInactiveBackground)
                                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(isSelected ? theme.accent.opacity(theme.isDark ? 0.22 : 0.14) : Color.clear)
                                    .contentShape(Rectangle())
                                    .id(idx)
                                    .onTapGesture {
                                        item.action()
                                        workspace.dismissOverlay()
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 340)
                        .background(theme.panelBackground)
                        .onChange(of: selectedIndex) { _, newIdx in
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }
            }
            .frame(width: 560)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(theme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(theme.isDark ? 0.35 : 0.16), radius: 8, y: 4)
            .padding(.top, 56)
            .onKeyPress(.upArrow) {
                if !items.isEmpty {
                    selectedIndex = (selectedIndex - 1 + items.count) % items.count
                }
                return .handled
            }
            .onKeyPress(.downArrow) {
                if !items.isEmpty {
                    selectedIndex = (selectedIndex + 1) % items.count
                }
                return .handled
            }
            .onKeyPress(.escape) {
                workspace.dismissOverlay()
                return .handled
            }
        }
        .onAppear {
            if case .gotoAnything(let prefix) = mode {
                query = prefix
            } else {
                query = ""
            }
            selectedIndex = 0
            DispatchQueue.main.async {
                isInputFocused = true
            }
        }
    }

    private var iconForMode: String {
        switch mode {
        case .commandPalette: return "command"
        case .gotoAnything:
            if query.hasPrefix(":") { return "number" }
            if query.hasPrefix("@") { return "curlybraces" }
            return "magnifyingglass"
        case .none: return "magnifyingglass"
        }
    }

    private var placeholderForMode: String {
        switch mode {
        case .commandPalette:
            return "Type a command, theme, or syntax..."
        case .gotoAnything:
            return "Goto Anything — file name, :line, or @symbol"
        case .none:
            return ""
        }
    }

    private var emptyMessage: String {
        switch mode {
        case .commandPalette: return "No matching commands"
        case .gotoAnything: return "No matching files or symbols"
        case .none: return ""
        }
    }

    private func executeSelection(from items: [PaletteItem]) {
        guard !items.isEmpty else {
            workspace.dismissOverlay()
            return
        }
        let idx = max(0, min(selectedIndex, items.count - 1))
        items[idx].action()
        workspace.dismissOverlay()
    }

    private func highlightedText(_ text: String, indices: [Int], theme: EditorTheme, isSelected: Bool) -> Text {
        let indexSet = Set(indices)
        let chars = Array(text)
        var result = Text("")
        for (i, ch) in chars.enumerated() {
            let s = String(ch)
            if indexSet.contains(i) {
                result = result + Text(s).foregroundColor(theme.accent).bold()
            } else {
                result = result + Text(s).foregroundColor(isSelected ? theme.primaryText : theme.primaryText.opacity(0.9))
            }
        }
        return result
    }

    // MARK: - Data Building

    private func buildItems() -> [PaletteItem] {
        switch mode {
        case .none:
            return []
        case .commandPalette:
            return buildCommandItems()
        case .gotoAnything:
            return buildGotoAnythingItems()
        }
    }

    private func buildGotoAnythingItems() -> [PaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)

        // 1. Goto Line (`:123`)
        if trimmed.hasPrefix(":") {
            let lineStr = String(trimmed.dropFirst())
            if let lineNum = Int(lineStr), lineNum >= 1 {
                return [
                    PaletteItem(
                        id: "goto-line-\(lineNum)",
                        title: "Go to Line \(lineNum)",
                        subtitle: workspace.activeDocument?.displayName ?? "Active File",
                        badge: ":\(lineNum)",
                        icon: "arrow.right.to.line",
                        matchedIndices: [],
                        score: 1000,
                        action: {
                            workspace.activeDocument?.pendingNavigation = EditorDocument.NavigationRequest(line: lineNum)
                        }
                    )
                ]
            } else {
                return [
                    PaletteItem(
                        id: "goto-line-hint",
                        title: "Type a line number after ':'",
                        subtitle: workspace.activeDocument?.displayName,
                        badge: ":line",
                        icon: "number",
                        matchedIndices: [],
                        score: 0,
                        action: {}
                    )
                ]
            }
        }

        // 2. Goto Symbol (`@symbol`)
        if trimmed.hasPrefix("@") {
            guard let doc = workspace.activeDocument else { return [] }
            let symQuery = String(trimmed.dropFirst())
            let symbols = SearchEngine.extractSymbols(in: doc.content, language: doc.language)
            var matched: [PaletteItem] = []
            for sym in symbols {
                if let m = FuzzyMatcher.match(query: symQuery, target: sym.name) {
                    matched.append(
                        PaletteItem(
                            id: sym.id,
                            title: sym.name,
                            subtitle: "\(doc.displayName) · Line \(sym.line)",
                            badge: sym.kind,
                            icon: "curlybraces",
                            matchedIndices: m.matchedIndices,
                            score: m.score,
                            action: {
                                doc.pendingNavigation = EditorDocument.NavigationRequest(line: sym.line)
                            }
                        )
                    )
                }
            }
            if !symQuery.isEmpty {
                matched.sort { $0.score > $1.score }
            }
            return Array(matched.prefix(80))
        }

        // 3. File + optional `:line` (`Foo.swift:42`)
        var fileQuery = trimmed
        var targetLine: Int? = nil
        if let colonIdx = trimmed.lastIndex(of: ":"),
           let parsedLine = Int(trimmed[trimmed.index(after: colonIdx)...]),
           parsedLine >= 1 {
            fileQuery = String(trimmed[..<colonIdx])
            targetLine = parsedLine
        }

        var results: [PaletteItem] = []
        var seenPaths = Set<String>()

        // Open buffers first
        for doc in workspace.allOpenDocuments {
            let key = doc.fileURL?.standardizedFileURL.path ?? "buffer:\(doc.id.uuidString)"
            seenPaths.insert(key)
            let name = doc.displayName
            let rel = doc.fileURL != nil ? relativePath(for: doc.fileURL!) : name
            let matchOnName = FuzzyMatcher.match(query: fileQuery, target: name)
            let matchOnRel = matchOnName == nil ? FuzzyMatcher.match(query: fileQuery, target: rel) : nil
            if let m = matchOnName ?? matchOnRel {
                results.append(
                    PaletteItem(
                        id: "open-\(doc.id.uuidString)",
                        title: name,
                        subtitle: doc.fileURL != nil ? rel : "Open Buffer",
                        badge: targetLine.map { ":\($0)" } ?? "Open",
                        icon: doc.language.sfSymbolName,
                        matchedIndices: matchOnName != nil ? m.matchedIndices : [],
                        score: m.score + (matchOnName != nil ? 45 : 25),
                        action: {
                            if let url = doc.fileURL {
                                workspace.openFile(url, line: targetLine)
                            } else {
                                workspace.primaryPane.activeDocumentID = doc.id
                                if let targetLine {
                                    doc.pendingNavigation = EditorDocument.NavigationRequest(line: targetLine)
                                }
                            }
                        }
                    )
                )
            }
        }

        // Workspace files
        for url in workspace.indexedFiles {
            let stdPath = url.standardizedFileURL.path
            if seenPaths.contains(stdPath) { continue }
            let rel = relativePath(for: url)
            if let m = FuzzyMatcher.match(query: fileQuery, target: rel) {
                let lang = SyntaxLanguage.detect(for: url)
                results.append(
                    PaletteItem(
                        id: "file-\(stdPath)",
                        title: rel,
                        subtitle: nil,
                        badge: targetLine.map { ":\($0)" },
                        icon: lang.sfSymbolName,
                        matchedIndices: m.matchedIndices,
                        score: m.score,
                        action: {
                            workspace.openFile(url, line: targetLine)
                        }
                    )
                )
            }
        }

        results.sort { $0.score > $1.score }
        return Array(results.prefix(60))
    }

    private func buildCommandItems() -> [PaletteItem] {
        var commands: [(id: String, title: String, subtitle: String, badge: String?, icon: String, action: () -> Void)] = [
            ("cmd.new", "File: New Tab", "Create a new empty buffer", "⌘N", "doc.badge.plus", { workspace.newTab() }),
            ("cmd.open", "File: Open Folder or File", "Open a project folder or document", "⌘O", "folder", { workspace.openFolderPanel() }),
            ("cmd.save", "File: Save", "Save the active document", "⌘S", "square.and.arrow.down", { workspace.saveActiveDocument() }),
            ("cmd.saveas", "File: Save As...", "Save active document to a new path", "⇧⌘S", "square.and.arrow.down.on.square", { workspace.saveActiveDocumentAs() }),
            ("cmd.close", "File: Close Tab", "Close the active tab", "⌘W", "xmark.square", { workspace.closeActiveTab() }),

            ("cmd.goto", "Goto: Anything (Files)", "Fuzzy jump to any file in workspace", "⌘P", "magnifyingglass", { workspace.openGotoAnything(prefix: "") }),
            ("cmd.gotosym", "Goto: Symbol in File", "Fuzzy jump to functions, types, or headings", "⌘R", "curlybraces", { workspace.openGotoAnything(prefix: "@") }),
            ("cmd.gotoline", "Goto: Line Number", "Jump to a specific line in active file", "⌃G", "number", { workspace.openGotoAnything(prefix: ":") }),

            ("cmd.find", "Search: Find in File", "Open in-file search bar", "⌘F", "magnifyingglass", { workspace.openFindPanel(withReplace: false) }),
            ("cmd.replace", "Search: Find and Replace", "Open in-file find & replace bar", "⌥⌘F", "arrow.2.squarepath", { workspace.openFindPanel(withReplace: true) }),
            ("cmd.projsearch", "Search: Find in Files", "Search across all files in workspace", "⇧⌘F", "doc.text.magnifyingglass", { workspace.openProjectSearch() }),

            ("cmd.mc.next", "Selection: Quick Add Next Occurrence", "Add next matching selection for multi-cursor", "⌘D", "text.cursor", { workspace.performEditorAction(.selectNextOccurrence) }),
            ("cmd.mc.all", "Selection: Select All Occurrences", "Select every occurrence of current word", "⌃⌘G", "text.cursor", { workspace.performEditorAction(.selectAllOccurrences) }),
            ("cmd.mc.split", "Selection: Split into Lines", "Place a cursor on each selected line", "⇧⌘L", "list.bullet", { workspace.performEditorAction(.splitSelectionIntoLines) }),
            ("cmd.edit.dup", "Edit: Duplicate Line or Selection", "Duplicate current line(s) below", "⇧⌘D", "plus.square.on.square", { workspace.performEditorAction(.duplicateLine) }),
            ("cmd.edit.comment", "Edit: Toggle Line Comment", "Comment or uncomment selected lines", "⌘/", "text.bubble", { workspace.performEditorAction(.toggleComment) }),
            ("cmd.edit.moveup", "Edit: Move Line Up", "Swap current line with line above", "⌃⌘↑", "arrow.up", { workspace.performEditorAction(.moveLineUp) }),
            ("cmd.edit.movedown", "Edit: Move Line Down", "Swap current line with line below", "⌃⌘↓", "arrow.down", { workspace.performEditorAction(.moveLineDown) }),
            ("cmd.edit.join", "Edit: Join Lines", "Join selected lines or buffer into one line", "⌘J", "arrow.right.to.line", { workspace.performEditorAction(.joinLines) }),

            ("cmd.fold.fold", "Code Folding: Fold Block", "Collapse the current indented block or section", "⌥⌘[", "chevron.right", { workspace.performEditorAction(.foldBlock) }),
            ("cmd.fold.unfold", "Code Folding: Unfold Block", "Expand the current folded block", "⌥⌘]", "chevron.down", { workspace.performEditorAction(.unfoldBlock) }),
            ("cmd.fold.unfoldall", "Code Folding: Unfold All", "Expand all folded blocks in active file", "⌥⌘0", "arrow.up.and.down", { workspace.performEditorAction(.unfoldAll) }),

            ("cmd.tool.jsonpretty", "JSON: Format / Pretty-Print", "Format JSON with indentation and sorted keys", nil, "curlybraces", { workspace.performEditorAction(.formatJSON) }),
            ("cmd.tool.jsonmin", "JSON: Minify", "Compact JSON onto a single line", nil, "curlybraces", { workspace.performEditorAction(.minifyJSON) }),
            ("cmd.tool.sortasc", "Text: Sort Lines (A → Z)", "Sort lines alphabetically ascending", nil, "arrow.up.arrow.down", { workspace.performEditorAction(.sortLinesAsc) }),
            ("cmd.tool.sortdesc", "Text: Sort Lines (Z → A)", "Sort lines alphabetically descending", nil, "arrow.up.arrow.down", { workspace.performEditorAction(.sortLinesDesc) }),
            ("cmd.tool.dedupe", "Text: Remove Duplicate Lines", "Keep only unique lines in order", nil, "line.3.horizontal.decrease", { workspace.performEditorAction(.removeDuplicateLines) }),
            ("cmd.tool.trim", "Text: Trim Trailing Whitespace", "Strip trailing spaces and tabs from every line", nil, "scissors", { workspace.performEditorAction(.trimTrailingWhitespace) }),
            ("cmd.tool.rtf", "Text: Convert RTF to Plain Text", "Extract readable plain text from raw RTF source", nil, "doc.plaintext", { workspace.performEditorAction(.stripRTF) }),
            ("cmd.tool.b64enc", "Transform: Base64 Encode", "Encode selection or buffer to Base64", nil, "lock", { workspace.performEditorAction(.base64Encode) }),
            ("cmd.tool.b64dec", "Transform: Base64 Decode", "Decode Base64 selection or buffer", nil, "lock.open", { workspace.performEditorAction(.base64Decode) }),
            ("cmd.tool.urlenc", "Transform: URL Encode", "Percent-encode selection or buffer", nil, "link", { workspace.performEditorAction(.urlEncode) }),
            ("cmd.tool.urldec", "Transform: URL Decode", "Decode percent-encoded text", nil, "link", { workspace.performEditorAction(.urlDecode) }),
            ("cmd.tool.uuid", "Insert: Generate UUID", "Insert a new lowercase UUID at cursor(s)", nil, "number", { workspace.performEditorAction(.insertUUID) }),
            ("cmd.tool.timestamp", "Insert: ISO Timestamp", "Insert current UTC ISO-8601 timestamp", nil, "clock", { workspace.performEditorAction(.insertTimestamp) }),
            ("cmd.tool.snippets", "Snippets: Edit Custom snippets.json", "Customize tab-completion snippets", nil, "text.badge.plus", { workspace.openSnippetsFile() }),
            ("cmd.file.reload", "File: Reload from Disk", "Discard changes and reload active file from disk", nil, "arrow.clockwise", { workspace.reloadActiveDocumentFromDisk() }),
            ("cmd.app.updates", "Sable: Check for Updates…", "Check GitHub Releases for a newer version", nil, "arrow.down.circle", {
                Task { await UpdateChecker.shared.checkForUpdates(userInitiated: true) }
            }),

            ("cmd.bm.toggle", "Bookmark: Toggle on Current Line", "Add or remove bookmark dot in gutter", "⌘F2", "bookmark", { workspace.toggleBookmarkAtCurrentLine() }),
            ("cmd.bm.next", "Bookmark: Next Bookmark", "Jump to next bookmarked line", "F2", "bookmark.fill", { workspace.jumpToNextBookmark() }),
            ("cmd.bm.prev", "Bookmark: Previous Bookmark", "Jump to previous bookmarked line", "⇧F2", "bookmark.fill", { workspace.jumpToPreviousBookmark() }),
            ("cmd.bm.clear", "Bookmark: Clear All in File", "Remove all bookmarks in active tab", nil, "bookmark.slash", { workspace.clearBookmarks() }),

            ("cmd.view.zen", "View: Toggle Zen / Distraction-Free Mode", "Hide chrome and center editor for deep focus", "⌃⇧⌘F", "arrow.up.left.and.arrow.down.right", { workspace.toggleZenMode() }),
            ("cmd.view.tail", "View: Toggle Follow Tail (tail -f)", "Auto-scroll to bottom as file updates on disk", nil, "arrow.down.to.line", {
                if let doc = workspace.activeDocument {
                    doc.followTail.toggle()
                    workspace.flashStatus(doc.followTail ? "Following tail of \(doc.displayName)" : "Stopped following tail")
                }
            }),
            ("cmd.view.sidebar", "View: Toggle Sidebar", "Show or hide the folder sidebar", "⌘\\", "sidebar.left", { workspace.showSidebar.toggle() }),
            ("cmd.term.toggle", "Terminal: Toggle Integrated Terminal", "Show or hide the built-in shell drawer", "⌃`", "terminal", { workspace.toggleTerminal() }),
            ("cmd.term.new", "Terminal: New Terminal Tab", "Open an additional shell tab in the drawer", nil, "plus.rectangle", { workspace.newTerminalSession() }),
            ("cmd.term.run", "Terminal: Run Active Script / File", "Run the current file or scratchpad in Terminal", "⌘B", "play.fill", { workspace.runActiveFileInTerminal() }),
            ("cmd.term.clear", "Terminal: Clear Output", "Clear the active terminal buffer", "⌘K", "trash", { workspace.activeTerminalSession?.clear() }),
            ("cmd.view.minimap", "View: Toggle Minimap", "Show or hide the code minimap", nil, "map", { workspace.showMinimap.toggle() }),
            ("cmd.view.wrap", "View: Toggle Word Wrap", "Wrap long lines to editor width", "⌥Z", "text.word.spacing", { workspace.wordWrap.toggle() }),
            ("cmd.view.guides", "View: Toggle Indent Guides", "Show or hide vertical indentation guides", nil, "increase.indent", { workspace.showIndentGuides.toggle() }),
            ("cmd.view.invisibles", "View: Toggle Invisible Whitespace", "Show dots for spaces and arrows for tabs", nil, "eye", { workspace.showInvisibles.toggle() }),
            ("cmd.view.mdpreview", "View: Toggle Document Preview", "Live preview for Markdown, HTML, SVG, CSV/TSV, JSON, XML, and RTF", "⇧⌘V", "doc.richtext", { workspace.showPreview.toggle() }),
            ("cmd.view.zoomin", "View: Zoom In", "Zoom in (\(workspace.zoomMode.displayName))", "⌘+", "plus.magnifyingglass", { workspace.zoomIn() }),
            ("cmd.view.zoomout", "View: Zoom Out", "Zoom out (\(workspace.zoomMode.displayName))", "⌘-", "minus.magnifyingglass", { workspace.zoomOut() }),
            ("cmd.view.zoomreset", "View: Reset Zoom (100%)", "Reset zoom to default", "⌘0", "1.magnifyingglass", { workspace.resetZoom() }),
            ("cmd.view.zoommode.canvas", "Zoom Mode: Canvas Zoom (Scale View)", "Zoom canvas like a web page without changing font size", workspace.zoomMode == .canvas ? "Active" : nil, "arrow.up.left.and.arrow.down.right", { workspace.zoomMode = .canvas }),
            ("cmd.view.zoommode.font", "Zoom Mode: Font Size (Reflow Text)", "Change editor font size when zooming", workspace.zoomMode == .fontSize ? "Active" : nil, "textformat.size", { workspace.zoomMode = .fontSize }),
            ("cmd.split.move", "Layout: Move Tab to Other Pane", "Send active tab to the adjacent split pane", nil, "rectangle.split.2x1", { workspace.moveActiveTabToOtherPane() })
        ]

        // Compare active tab with another open tab
        if let active = workspace.activeDocument {
            for other in workspace.allOpenDocuments where other.id != active.id {
                commands.append((
                    "cmd.diff.\(other.id.uuidString)",
                    "Compare: \(active.displayName) ↔ \(other.displayName)",
                    "Open side-by-side diff viewer",
                    nil,
                    "arrow.left.arrow.right.square",
                    { workspace.compareDocuments(active, other) }
                ))
            }
        }

        // Git Branch switching & remote actions
        if let currentBranch = workspace.gitBranch {
            commands.append((
                "cmd.git.newbranch",
                "Git: Create New Branch…",
                "Create and switch to a new local branch",
                nil,
                "arrow.triangle.branch",
                { workspace.showNewBranchSheet = true }
            ))
            commands.append((
                "cmd.git.fetch",
                "Git: Fetch Remote",
                "Fetch updates from all remotes",
                nil,
                "arrow.down.circle",
                { workspace.fetchGitRemote() }
            ))
            commands.append((
                "cmd.git.pull",
                "Git: Pull Current Branch",
                "Fast-forward pull on \(currentBranch)",
                nil,
                "arrow.down.doc",
                { workspace.pullGitBranch() }
            ))
            for branch in workspace.gitBranches {
                commands.append((
                    "cmd.git.branch.\(branch)",
                    "Git: Switch Branch → \(branch)",
                    "Checkout local branch \(branch)",
                    branch == currentBranch ? "Active" : nil,
                    "arrow.triangle.branch",
                    {
                        if branch != currentBranch {
                            workspace.switchGitBranch(to: branch)
                        }
                    }
                ))
            }
        }

        // Case transforms
        for style in TextCaseStyle.allCases {
            commands.append((
                "cmd.case.\(style.rawValue)",
                "Transform Case: \(style.rawValue)",
                "Convert selection (or buffer) to \(style.rawValue)",
                nil,
                "textformat",
                { workspace.performEditorAction(.transformCase(style)) }
            ))
        }

        // Split layouts
        for layout in SplitLayout.allCases {
            commands.append((
                "cmd.layout.\(layout.rawValue)",
                "Layout: \(layout.rawValue)",
                "Switch editor pane layout to \(layout.rawValue)",
                workspace.splitLayout == layout ? "Active" : nil,
                "rectangle.split.2x1",
                { workspace.setSplitLayout(layout) }
            ))
        }

        // Themes
        for themeID in EditorThemeID.allCases {
            commands.append((
                "cmd.theme.\(themeID.rawValue)",
                "Theme: \(themeID.displayName)",
                themeID.theme.usesNativeVibrancy ? "Translucent macOS sidebar & SF Mono" : "Dark editor chrome & syntax palette",
                workspace.themeID == themeID ? "Active" : nil,
                "paintpalette",
                { workspace.themeID = themeID }
            ))
        }

        // Syntax languages
        for lang in SyntaxLanguage.allCases {
            commands.append((
                "cmd.syntax.\(lang.rawValue)",
                "Set Syntax: \(lang.rawValue)",
                "Change syntax highlighting for active tab",
                workspace.activeDocument?.language == lang ? "Active" : nil,
                lang.sfSymbolName,
                { workspace.activeDocument?.language = lang }
            ))
        }

        var matched: [PaletteItem] = []
        for cmd in commands {
            if let m = FuzzyMatcher.match(query: query, target: cmd.title) {
                matched.append(
                    PaletteItem(
                        id: cmd.id,
                        title: cmd.title,
                        subtitle: cmd.subtitle,
                        badge: cmd.badge,
                        icon: cmd.icon,
                        matchedIndices: m.matchedIndices,
                        score: m.score,
                        action: cmd.action
                    )
                )
            }
        }
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            matched.sort { $0.score > $1.score }
        }
        return matched
    }

    private func relativePath(for url: URL) -> String {
        guard let root = workspace.rootFolderURL else { return url.lastPathComponent }
        let rootPath = root.path
        if url.path.hasPrefix(rootPath) {
            return String(url.path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return url.lastPathComponent
    }
}
