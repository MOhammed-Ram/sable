import SwiftUI

public struct StatusBarView: View {
    @Bindable public var workspace: WorkspaceState

    public var body: some View {
        let theme = workspace.theme
        let doc = workspace.activeDocument

        HStack(spacing: 14) {
            // Sidebar toggle
            Button {
                workspace.showSidebar.toggle()
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 11))
                    .foregroundStyle(workspace.showSidebar ? theme.primaryText : theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Toggle Sidebar (⌘\\)")

            // Terminal toggle
            Button {
                workspace.toggleTerminal()
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 11))
                    .foregroundStyle(workspace.showTerminal ? theme.accent : theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Toggle Terminal (⌃`)")

            // Interactive Git branch switcher
            if let branch = workspace.gitBranch {
                Menu {
                    Section("Switch Branch") {
                        ForEach(workspace.gitBranches, id: \.self) { b in
                            Button {
                                if b != branch {
                                    workspace.switchGitBranch(to: b)
                                }
                            } label: {
                                HStack {
                                    Text(b)
                                    if b == branch {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                    Button("New Branch…") {
                        workspace.showNewBranchSheet = true
                    }
                    Button("Fetch Remote") {
                        workspace.fetchGitRemote()
                    }
                    Button("Pull (Fast-Forward)") {
                        workspace.pullGitBranch()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 10))
                        Text(branch)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(theme.primaryText.opacity(0.88))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Switch Git Branch")
            }

            // Cursor telemetry (text documents) or viewer label (binary Office/PDF)
            if let doc {
                if doc.isBinaryPreviewOnly {
                    Text(doc.binaryStatusSummary ?? "\(doc.previewKind?.shortName ?? "Document") · Preview")
                        .font(.system(size: 11))
                        .foregroundStyle(doc.hasBinaryUnsavedChanges ? theme.accent : theme.secondaryText)
                } else {
                    Button {
                        workspace.openGotoAnything(prefix: ":")
                    } label: {
                        Text(cursorStatusText(for: doc))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(doc.cursorCount > 1 ? theme.accent : theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Go to Line (⌃G)")

                    Text(doc.isLargeFile ? "\(doc.lineCount) ln · Large File" : "\(doc.lineCount) ln · \(doc.wordCount) words")
                        .font(.system(size: 11))
                        .foregroundStyle(doc.isLargeFile ? Color.orange : theme.secondaryText.opacity(0.85))

                    if doc.fileURL != nil {
                        Button {
                            doc.followTail.toggle()
                            workspace.flashStatus(doc.followTail ? "Following tail of \(doc.displayName)" : "Stopped following tail")
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.down.to.line")
                                    .font(.system(size: 10))
                                if doc.followTail {
                                    Text("Tail")
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                            }
                            .foregroundStyle(doc.followTail ? theme.accent : theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .help("Toggle Follow Tail (tail -f)")
                    }
                }
            }

            if let message = workspace.statusMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.accent)
                    .lineLimit(1)
            }

            Spacer()

            // Right metadata & selectors
            if let doc, !doc.isBinaryPreviewOnly {
                Menu {
                    Button("Spaces: 2") { doc.useSpaces = true; doc.tabWidth = 2 }
                    Button("Spaces: 4") { doc.useSpaces = true; doc.tabWidth = 4 }
                    Button("Tabs: 4") { doc.useSpaces = false; doc.tabWidth = 4 }
                } label: {
                    Text(doc.useSpaces ? "Spaces: \(doc.tabWidth)" : "Tab Size: \(doc.tabWidth)")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Menu {
                    ForEach(LineEnding.allCases, id: \.self) { ending in
                        Button {
                            doc.convertLineEnding(to: ending)
                            workspace.flashStatus("Converted line endings to \(ending.rawValue)")
                        } label: {
                            HStack {
                                Text(ending.rawValue)
                                if doc.lineEnding == ending {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(doc.lineEnding.rawValue)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Convert Line Endings (LF / CRLF)")

                Menu {
                    ForEach(SyntaxLanguage.allCases) { lang in
                        Button {
                            doc.language = lang
                        } label: {
                            HStack {
                                Text(lang.rawValue)
                                if doc.language == lang {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(doc.language.rawValue)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.primaryText.opacity(0.88))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Zoom indicator & quick mode switcher
            Menu {
                Button("Zoom In (⌘+)") { workspace.zoomIn() }
                Button("Zoom Out (⌘−)") { workspace.zoomOut() }
                Button("Reset Zoom (⌘0)") { workspace.resetZoom() }
                Divider()
                Section("Zoom Mode") {
                    ForEach(EditorZoomMode.allCases) { mode in
                        Button {
                            workspace.zoomMode = mode
                            workspace.flashStatus("Zoom mode: \(mode.displayName)")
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
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 9.5))
                    Text("\(workspace.zoomPercentage)%")
                        .font(.system(size: 11, design: .monospaced))
                }
                .foregroundStyle(workspace.zoomPercentage != 100 ? theme.accent : theme.secondaryText)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Canvas / Font Zoom (\(workspace.zoomMode.displayName))")

            Menu {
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
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 10))
                    Text(workspace.themeID.shortName)
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(theme.primaryText.opacity(0.88))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Switch Theme (Mariana, Monokai, Native macOS)")

            Button {
                workspace.showMinimap.toggle()
            } label: {
                Image(systemName: "map")
                    .font(.system(size: 11))
                    .foregroundStyle(workspace.showMinimap ? theme.accent : theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Toggle Minimap")
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(theme.statusBarBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.border).frame(height: 1)
        }
    }

    private func cursorStatusText(for doc: EditorDocument) -> String {
        var parts: [String] = []
        if doc.cursorCount > 1 {
            parts.append("\(doc.cursorCount) cursors")
        } else {
            parts.append("Ln \(doc.cursorLine), Col \(doc.cursorColumn)")
        }
        if doc.selectedCharCount > 0 {
            if doc.selectedLineCount > 1 {
                parts.append("(\(doc.selectedLineCount) lines, \(doc.selectedCharCount) chars)")
            } else {
                parts.append("(\(doc.selectedCharCount) selected)")
            }
        }
        return parts.joined(separator: " ")
    }
}
