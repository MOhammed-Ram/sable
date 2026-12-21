import AppKit
import SwiftUI

private struct WorkspaceFocusedValueKey: FocusedValueKey {
    typealias Value = WorkspaceState
}

extension FocusedValues {
    var workspace: WorkspaceState? {
        get { self[WorkspaceFocusedValueKey.self] }
        set { self[WorkspaceFocusedValueKey.self] = newValue }
    }
}

@MainActor
final class SableAppDelegate: NSObject, NSApplicationDelegate {
    static let sharedWorkspace = WorkspaceState(restorePreviousSession: !SnapshotDirector.isActive)
    static var hasClaimedInitialWindow = false
    static var openWorkspaces: [WorkspaceState] = [sharedWorkspace]
    static weak var activeWorkspace: WorkspaceState?

    static var targetWorkspace: WorkspaceState {
        activeWorkspace ?? sharedWorkspace
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Self.sharedWorkspace.applyWindowAppearance()

        if SnapshotDirector.isActive {
            Task { @MainActor in
                await SnapshotDirector.run(workspace: Self.sharedWorkspace)
            }
            return
        }

        UpdateChecker.shared.checkAutomaticallyIfDue()

        let args = Array(CommandLine.arguments.dropFirst())
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            if arg == "--stdin-file", idx + 1 < args.count {
                let tmpPath = args[idx + 1]
                if let text = try? String(contentsOfFile: tmpPath, encoding: .utf8) {
                    Self.sharedWorkspace.openScratchBuffer(title: "stdin", content: text)
                    try? FileManager.default.removeItem(atPath: tmpPath)
                }
                idx += 2
                continue
            }
            if !arg.hasPrefix("-") {
                openCLIPathArgument(arg)
            }
            idx += 1
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.lastPathComponent.hasPrefix("sable-stdin-") && url.path.hasPrefix("/tmp/") {
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    Self.targetWorkspace.openScratchBuffer(title: "stdin", content: text)
                    try? FileManager.default.removeItem(at: url)
                }
                continue
            }
            openExternalURL(url, line: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillResignActive(_ notification: Notification) {
        for ws in Self.openWorkspaces {
            ws.handleApplicationWillResignActive()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        for ws in Self.openWorkspaces {
            ws.stopAllTerminals()
        }
        Self.sharedWorkspace.saveSessionNow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func openCLIPathArgument(_ raw: String) {
        let expanded = (raw as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: expanded) {
            openExternalURL(URL(fileURLWithPath: expanded), line: nil)
            return
        }
        if let colon = expanded.lastIndex(of: ":"),
           let lineNum = Int(expanded[expanded.index(after: colon)...]),
           lineNum >= 1 {
            let filePath = String(expanded[..<colon])
            if FileManager.default.fileExists(atPath: filePath) {
                openExternalURL(URL(fileURLWithPath: filePath), line: lineNum)
            }
        }
    }

    private func openExternalURL(_ url: URL, line: Int?) {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            if isDir.boolValue {
                Self.targetWorkspace.openFolder(url)
            } else {
                Self.targetWorkspace.openFile(url, line: line)
            }
        }
    }
}

private struct SableWindowRoot: View {
    @State private var workspace: WorkspaceState
    @Environment(\.controlActiveState) private var controlActiveState

    init() {
        if !SableAppDelegate.hasClaimedInitialWindow {
            SableAppDelegate.hasClaimedInitialWindow = true
            _workspace = State(initialValue: SableAppDelegate.sharedWorkspace)
        } else {
            let fresh = WorkspaceState(restorePreviousSession: false, includeWelcomeTab: false)
            SableAppDelegate.openWorkspaces.append(fresh)
            _workspace = State(initialValue: fresh)
        }
    }

    var body: some View {
        MainWindowView(workspace: workspace)
            .frame(minWidth: 760, minHeight: 480)
            .focusedValue(\.workspace, workspace)
            .handlesExternalEvents(preferring: Set(["*"]), allowing: Set(["*"]))
            .onAppear {
                SableAppDelegate.activeWorkspace = workspace
                workspace.applyWindowAppearance()
            }
            .onChange(of: controlActiveState) { _, newState in
                if newState == .key {
                    SableAppDelegate.activeWorkspace = workspace
                }
            }
            .onDisappear {
                if SableAppDelegate.activeWorkspace === workspace {
                    SableAppDelegate.activeWorkspace = nil
                }
                if workspace !== SableAppDelegate.sharedWorkspace {
                    SableAppDelegate.openWorkspaces.removeAll { $0 === workspace }
                }
            }
    }
}

private struct SableAppCommands: Commands {
    @FocusedValue(\.workspace) private var focusedWorkspace
    @Environment(\.openWindow) private var openWindow

    private var workspace: WorkspaceState {
        focusedWorkspace ?? SableAppDelegate.sharedWorkspace
    }

    var body: some Commands {
        let activeDoc = workspace.activeDocument
        let hasDoc = activeDoc != nil
        let previewKind = activeDoc?.previewKind
        let isReadOnly = activeDoc?.isReadOnly == true
        let isBinaryPreview = previewKind?.isBinaryPreviewOnly == true
        let isEditingCode = hasDoc && !isReadOnly && !(previewKind != nil && workspace.previewMode == .preview)
        let hasDiskFile = activeDoc?.fileURL != nil
        let hasMultiCursor = (activeDoc?.cursorCount ?? 1) > 1
        let isRTFDoc = activeDoc?.content.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{\\rtf") ?? false

        // Custom About Sable & Check for Updates menu items
        CommandGroup(replacing: .appInfo) {
            Button("About Sable") {
                openWindow(id: "about-sable")
            }
            Button("Check for Updates…") {
                Task { await UpdateChecker.shared.checkForUpdates(userInitiated: true) }
            }
        }

        // File menu
        CommandGroup(replacing: .newItem) {
            Button("New File") { workspace.newTab() }
                .keyboardShortcut("n", modifiers: .command)

            Button("New Window") {
                openWindow(id: "sable-workspace")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Button("Open Folder or File…") { workspace.openFolderPanel() }
                .keyboardShortcut("o", modifiers: .command)

            Menu("Open Recent") {
                if workspace.recentFolders.isEmpty && workspace.recentFiles.isEmpty {
                    Text("No Recent Items")
                } else {
                    if !workspace.recentFolders.isEmpty {
                        Section("Folders") {
                            ForEach(workspace.recentFolders, id: \.self) { folder in
                                Button(folder.lastPathComponent) {
                                    workspace.openFolder(folder)
                                }
                            }
                        }
                    }
                    if !workspace.recentFiles.isEmpty {
                        Section("Files") {
                            ForEach(workspace.recentFiles, id: \.self) { file in
                                Button(file.lastPathComponent) {
                                    workspace.openFile(file)
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Clear Menu") {
                        workspace.clearRecentItems()
                    }
                }
            }

            Divider()

            Button("Save") { workspace.saveActiveDocument() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!hasDoc || (isReadOnly && !(activeDoc?.hasBinaryUnsavedChanges == true)))

            Button("Save As…") { workspace.saveActiveDocumentAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!hasDoc || isReadOnly)

            Button("Reload from Disk") { workspace.reloadActiveDocumentFromDisk() }
                .disabled(!hasDiskFile)

            Divider()

            Button("Close Tab") { workspace.closeActiveTab() }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(!hasDoc)
        }

        // Selection, Multi-Cursor, Folding & Text Tools menu
        CommandMenu("Selection") {
            Button("Quick Add Next Occurrence") {
                workspace.performEditorAction(.selectNextOccurrence)
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(!isEditingCode)

            Button("Select All Occurrences") {
                workspace.performEditorAction(.selectAllOccurrences)
            }
            .keyboardShortcut("g", modifiers: [.command, .control])
            .disabled(!isEditingCode)

            Button("Split Selection into Lines") {
                workspace.performEditorAction(.splitSelectionIntoLines)
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(!isEditingCode)

            Divider()

            Button("Add Cursor Above") {
                workspace.performEditorAction(.addCursorAbove)
            }
            .keyboardShortcut(.upArrow, modifiers: [.control, .shift])
            .disabled(!isEditingCode)

            Button("Add Cursor Below") {
                workspace.performEditorAction(.addCursorBelow)
            }
            .keyboardShortcut(.downArrow, modifiers: [.control, .shift])
            .disabled(!isEditingCode)

            Button("Single Cursor") {
                workspace.performEditorAction(.collapseCursors)
            }
            .disabled(!isEditingCode || !hasMultiCursor)

            Divider()

            Button("Duplicate Line or Selection") {
                workspace.performEditorAction(.duplicateLine)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(!isEditingCode)

            Button("Toggle Line Comment") {
                workspace.performEditorAction(.toggleComment)
            }
            .keyboardShortcut("/", modifiers: .command)
            .disabled(!isEditingCode)

            Button("Join Lines") {
                workspace.performEditorAction(.joinLines)
            }
            .keyboardShortcut("j", modifiers: .command)
            .disabled(!isEditingCode)

            Button("Move Line Up") {
                workspace.performEditorAction(.moveLineUp)
            }
            .keyboardShortcut(.upArrow, modifiers: [.command, .control])
            .disabled(!isEditingCode)

            Button("Move Line Down") {
                workspace.performEditorAction(.moveLineDown)
            }
            .keyboardShortcut(.downArrow, modifiers: [.command, .control])
            .disabled(!isEditingCode)

            Divider()

            Menu("Code Folding") {
                Button("Fold Block") { workspace.performEditorAction(.foldBlock) }
                    .keyboardShortcut("[", modifiers: [.command, .option])
                Button("Unfold Block") { workspace.performEditorAction(.unfoldBlock) }
                    .keyboardShortcut("]", modifiers: [.command, .option])
                Button("Unfold All") { workspace.performEditorAction(.unfoldAll) }
                    .keyboardShortcut("0", modifiers: [.command, .option])
            }
            .disabled(!isEditingCode)

            Menu("Text Tools") {
                Button("Format JSON (Pretty)") { workspace.performEditorAction(.formatJSON) }
                Button("Minify JSON") { workspace.performEditorAction(.minifyJSON) }
                Divider()
                Button("Sort Lines (A → Z)") { workspace.performEditorAction(.sortLinesAsc) }
                Button("Sort Lines (Z → A)") { workspace.performEditorAction(.sortLinesDesc) }
                Button("Remove Duplicate Lines") { workspace.performEditorAction(.removeDuplicateLines) }
                Button("Trim Trailing Whitespace") { workspace.performEditorAction(.trimTrailingWhitespace) }
                if isRTFDoc {
                    Button("Convert RTF to Plain Text") { workspace.performEditorAction(.stripRTF) }
                }
                Divider()
                Button("Base64 Encode") { workspace.performEditorAction(.base64Encode) }
                Button("Base64 Decode") { workspace.performEditorAction(.base64Decode) }
                Button("URL Encode") { workspace.performEditorAction(.urlEncode) }
                Button("URL Decode") { workspace.performEditorAction(.urlDecode) }
                Divider()
                Button("Insert UUID") { workspace.performEditorAction(.insertUUID) }
                Button("Insert ISO Timestamp") { workspace.performEditorAction(.insertTimestamp) }
                Divider()
                Menu("Transform Case") {
                    ForEach(TextCaseStyle.allCases, id: \.self) { style in
                        Button(style.rawValue) {
                            workspace.performEditorAction(.transformCase(style))
                        }
                    }
                }
            }
            .disabled(!isEditingCode)

            Button("Edit Custom Snippets…") {
                workspace.openSnippetsFile()
            }
        }

        // Find menu
        CommandMenu("Find") {
            Button("Find…") {
                workspace.openFindPanel(withReplace: false)
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(!hasDoc || isBinaryPreview)

            Button("Find and Replace…") {
                workspace.openFindPanel(withReplace: true)
            }
            .keyboardShortcut("f", modifiers: [.command, .option])
            .disabled(!isEditingCode)

            Button("Find Next") {
                workspace.findNext()
            }
            .keyboardShortcut("g", modifiers: .command)
            .disabled(workspace.findMatches.isEmpty)

            Button("Find Previous") {
                workspace.findPrevious()
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(workspace.findMatches.isEmpty)

            Divider()

            Button("Find in Files…") {
                workspace.openProjectSearch()
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
        }

        // Goto & Bookmarks menu
        CommandMenu("Goto") {
            Button("Goto Anything…") {
                workspace.openGotoAnything(prefix: "")
            }
            .keyboardShortcut("p", modifiers: .command)

            Button("Command Palette…") {
                workspace.openCommandPalette()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])

            Divider()

            Button("Goto Symbol…") {
                workspace.openGotoAnything(prefix: "@")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!hasDoc || isBinaryPreview)

            Button("Goto Line…") {
                workspace.openGotoAnything(prefix: ":")
            }
            .keyboardShortcut("g", modifiers: .control)
            .disabled(!hasDoc || isBinaryPreview)

            Divider()

            let f2Key = KeyEquivalent(Character(UnicodeScalar(NSF2FunctionKey)!))
            let hasBookmarks = !(activeDoc?.bookmarkedLines.isEmpty ?? true)

            Button("Toggle Bookmark") {
                workspace.toggleBookmarkAtCurrentLine()
            }
            .keyboardShortcut(f2Key, modifiers: .command)
            .disabled(!isEditingCode)

            Button("Next Bookmark") {
                workspace.jumpToNextBookmark()
            }
            .keyboardShortcut(f2Key, modifiers: [])
            .disabled(!hasBookmarks)

            Button("Previous Bookmark") {
                workspace.jumpToPreviousBookmark()
            }
            .keyboardShortcut(f2Key, modifiers: .shift)
            .disabled(!hasBookmarks)

            Button("Clear Bookmarks") {
                workspace.clearBookmarks()
            }
            .disabled(!hasBookmarks)

            if workspace.activePane.tabs.count > 1 {
                Divider()

                Section("Switch Tab") {
                    ForEach(Array(workspace.activePane.tabs.prefix(9).enumerated()), id: \.element.id) { idx, doc in
                        Button {
                            workspace.selectTab(atOneBasedIndex: idx + 1)
                        } label: {
                            HStack {
                                Text(doc.displayName)
                                if workspace.activePane.activeDocument?.id == doc.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: .command)
                    }
                }
            }
        }

        // Git menu
        CommandMenu("Git") {
            if let current = workspace.gitBranch {
                Menu("Switch Branch (\(current))") {
                    ForEach(workspace.gitBranches, id: \.self) { branch in
                        Button {
                            if branch != current {
                                workspace.switchGitBranch(to: branch)
                            }
                        } label: {
                            HStack {
                                Text(branch)
                                if branch == current {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Button("Create New Branch…") {
                    workspace.showNewBranchSheet = true
                }
                Divider()
                Button("Fetch Remote") {
                    workspace.fetchGitRemote()
                }
                Button("Pull (Fast-Forward)") {
                    workspace.pullGitBranch()
                }
                Button("Refresh Git Status") {
                    workspace.refreshGitWorkspace()
                    workspace.refreshGitForActiveDocument()
                }
            } else {
                Text("Open a Git repository folder to manage branches")
            }
        }

        // Terminal menu
        CommandMenu("Terminal") {
            Button(workspace.showTerminal ? "Hide Terminal" : "Show Terminal") {
                workspace.toggleTerminal()
            }
            .keyboardShortcut("`", modifiers: .control)

            Button("New Terminal Tab") {
                workspace.newTerminalSession()
            }

            Divider()

            Button(activeDoc?.runnerLabel ?? "Run Active File / Script") {
                workspace.runActiveFileInTerminal()
            }
            .keyboardShortcut("b", modifiers: .command)
            .disabled(!(activeDoc?.canRunInTerminal ?? false))

            Button("Clear Terminal") {
                workspace.activeTerminalSession?.clear()
            }
            .disabled(workspace.activeTerminalSession == nil)

            Button("Restart Shell") {
                workspace.activeTerminalSession?.restart()
            }
            .disabled(workspace.activeTerminalSession == nil)
        }

        // Merge into macOS's native View menu (avoids duplicate View menu in menu bar)
        CommandGroup(after: .sidebar) {
            Button(workspace.isZenMode ? "Exit Zen Mode" : "Enter Zen Mode") {
                workspace.toggleZenMode()
            }
            .keyboardShortcut("f", modifiers: [.command, .control, .shift])

            Divider()

            Button(workspace.showSidebar ? "Hide Sidebar" : "Show Sidebar") {
                workspace.showSidebar.toggle()
            }
            .keyboardShortcut("\\", modifiers: .command)

            Button(workspace.showMinimap ? "Hide Minimap" : "Show Minimap") {
                workspace.showMinimap.toggle()
            }

            Button(workspace.wordWrap ? "Disable Word Wrap" : "Enable Word Wrap") {
                workspace.wordWrap.toggle()
            }
            .keyboardShortcut("z", modifiers: .option)

            Button(workspace.showIndentGuides ? "Hide Indent Guides" : "Show Indent Guides") {
                workspace.showIndentGuides.toggle()
            }

            Button(workspace.showInvisibles ? "Hide Invisible Whitespace" : "Show Invisible Whitespace") {
                workspace.showInvisibles.toggle()
            }

            if let previewKind, !isBinaryPreview {
                Menu("\(previewKind.shortName) View") {
                    ForEach(DocumentViewMode.allCases) { mode in
                        Button {
                            workspace.previewMode = mode
                        } label: {
                            HStack {
                                Text(mode == .preview && previewKind == .markdown ? "Reader" : mode.rawValue)
                                if workspace.previewMode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }

            Button(workspace.showPreview
                   ? "Hide \(previewKind?.shortName ?? "Document") Preview"
                   : "Show \(previewKind?.shortName ?? "Document") Preview") {
                workspace.showPreview.toggle()
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])
            .disabled(previewKind == nil || isBinaryPreview)

            Button(activeDoc?.followTail == true ? "Stop Following Tail" : "Follow Tail (tail -f)") {
                if let doc = activeDoc {
                    doc.followTail.toggle()
                    workspace.flashStatus(doc.followTail ? "Following tail of \(doc.displayName)" : "Stopped following tail")
                }
            }
            .disabled(!hasDiskFile || isBinaryPreview)

            Divider()

            Menu("Layout") {
                ForEach(SplitLayout.allCases) { layout in
                    Button {
                        workspace.setSplitLayout(layout)
                    } label: {
                        HStack {
                            Text(layout.rawValue)
                            if workspace.splitLayout == layout {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
                Button("Move Tab to Other Pane") {
                    workspace.moveActiveTabToOtherPane()
                }
                .disabled(!hasDoc)
            }

            Menu("Theme") {
                ForEach(EditorThemeID.allCases) { id in
                    Button {
                        workspace.themeID = id
                    } label: {
                        HStack {
                            Text(id.displayName)
                            if workspace.themeID == id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }

            Divider()

            Button("Zoom In") { workspace.zoomIn() }
                .keyboardShortcut("+", modifiers: .command)

            Button("Zoom Out") { workspace.zoomOut() }
                .keyboardShortcut("-", modifiers: .command)

            Button("Reset Zoom") { workspace.resetZoom() }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(workspace.zoomPercentage == 100)

            Menu("Zoom Mode") {
                ForEach(EditorZoomMode.allCases) { mode in
                    Button {
                        workspace.zoomMode = mode
                    } label: {
                        HStack {
                            Text(mode.displayName)
                            if workspace.zoomMode == mode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
        }

        // Useful Help menu links
        CommandGroup(replacing: .help) {
            Button("Command Palette & Shortcuts…") {
                workspace.openCommandPalette()
            }
            Divider()
            Button("Sable Website") {
                if let url = URL(string: "https://mohammed-ram.github.io/sable/") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("GitHub Repository") {
                if let url = URL(string: "https://github.com/MOhammed-Ram/sable") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Report an Issue…") {
                if let url = URL(string: "https://github.com/MOhammed-Ram/sable/issues") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

@main
struct SableApp: App {
    @NSApplicationDelegateAdaptor(SableAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(id: "sable-workspace") {
            SableWindowRoot()
        }
        .defaultSize(width: 1220, height: 780)
        .handlesExternalEvents(matching: Set<String>())
        .commands {
            SableAppCommands()
        }

        Window("About Sable", id: "about-sable") {
            AboutView(theme: SableAppDelegate.sharedWorkspace.theme)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .handlesExternalEvents(matching: Set<String>())

        Settings {
            SettingsView(workspace: SableAppDelegate.sharedWorkspace)
        }
    }
}
