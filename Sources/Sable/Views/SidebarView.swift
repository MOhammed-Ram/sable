import AppKit
import SwiftUI

public struct SidebarView: View {
    @Bindable public var workspace: WorkspaceState
    @State private var expandedDirectories: Set<URL> = []
    @State private var inlinePrompt: SidebarInlinePrompt? = nil
    @State private var promptInput: String = ""

    private enum SidebarInlinePrompt {
        case newFile(directory: URL)
        case newFolder(directory: URL)
        case rename(target: URL)

        var icon: String {
            switch self {
            case .newFile: return "doc.badge.plus"
            case .newFolder: return "folder.badge.plus"
            case .rename: return "pencil"
            }
        }

        var placeholder: String {
            switch self {
            case .newFile: return "filename.swift"
            case .newFolder: return "folder-name"
            case .rename: return "new-name"
            }
        }
    }

    public var body: some View {
        let theme = workspace.theme

        ZStack {
            if theme.usesNativeVibrancy && !SnapshotDirector.isActive {
                VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            } else {
                theme.sidebarBackground
            }

            VStack(spacing: 0) {
                // Open Files Section
                sectionHeader("Open Files", trailing: {
                    Button {
                        workspace.newTab()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("New File (⌘N)")
                })

                VStack(spacing: 1) {
                    ForEach(workspace.allOpenDocuments) { doc in
                        OpenFileRow(
                            document: doc,
                            isActive: workspace.activeDocument?.id == doc.id,
                            theme: theme,
                            onSelect: {
                                if workspace.primaryPane.tabs.contains(where: { $0.id == doc.id }) {
                                    workspace.activePaneID = workspace.primaryPane.id
                                    workspace.primaryPane.activeDocumentID = doc.id
                                } else if workspace.secondaryPane.tabs.contains(where: { $0.id == doc.id }) {
                                    workspace.activePaneID = workspace.secondaryPane.id
                                    workspace.secondaryPane.activeDocumentID = doc.id
                                }
                                workspace.refreshFindMatches()
                            },
                            onClose: {
                                if workspace.primaryPane.tabs.contains(where: { $0.id == doc.id }) {
                                    workspace.closeTab(doc, in: workspace.primaryPane)
                                }
                                if workspace.secondaryPane.tabs.contains(where: { $0.id == doc.id }) {
                                    workspace.closeTab(doc, in: workspace.secondaryPane)
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)

                Divider()
                    .overlay(theme.border)

                // Folders Section
                sectionHeader(workspace.rootFolderURL?.lastPathComponent ?? "Folders", trailing: {
                    HStack(spacing: 8) {
                        if let root = workspace.rootFolderURL {
                            Button {
                                inlinePrompt = .newFile(directory: root)
                                promptInput = ""
                            } label: {
                                Image(systemName: "doc.badge.plus")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("New File in Folder")

                            Button {
                                inlinePrompt = .newFolder(directory: root)
                                promptInput = ""
                            } label: {
                                Image(systemName: "folder.badge.plus")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("New Subfolder")

                            Button {
                                workspace.refreshFileTree()
                                workspace.refreshGitWorkspace()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("Refresh Folder")
                        }

                        Button {
                            workspace.openFolderPanel()
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .help("Open Folder (⌘O)")
                    }
                })

                if let prompt = inlinePrompt {
                    HStack(spacing: 6) {
                        Image(systemName: prompt.icon)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.accent)
                        TextField(prompt.placeholder, text: $promptInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.primaryText)
                            .onSubmit {
                                switch prompt {
                                case .newFile(let dir):
                                    workspace.createNewFileInWorkspace(named: promptInput, inside: dir)
                                case .newFolder(let dir):
                                    workspace.createNewFolderInWorkspace(named: promptInput, inside: dir)
                                case .rename(let target):
                                    workspace.renameFileOrFolder(at: target, to: promptInput)
                                }
                                inlinePrompt = nil
                                promptInput = ""
                            }
                        Button {
                            inlinePrompt = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.panelBackground)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.accent.opacity(0.6), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }

                if workspace.rootFolderURL == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No folder open")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryText)

                        Button {
                            workspace.openFolderPanel()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "folder")
                                    .font(.system(size: 11, weight: .medium))
                                Text("Open Folder")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(theme.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(theme.tabInactiveBackground)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)

                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(workspace.fileTree) { node in
                                FileTreeRowView(
                                    node: node,
                                    depth: 0,
                                    workspace: workspace,
                                    expandedDirectories: $expandedDirectories,
                                    onRequestNewFile: { dir in
                                        inlinePrompt = .newFile(directory: dir)
                                        promptInput = ""
                                    },
                                    onRequestNewFolder: { dir in
                                        inlinePrompt = .newFolder(directory: dir)
                                        promptInput = ""
                                    },
                                    onRequestRename: { url in
                                        inlinePrompt = .rename(target: url)
                                        promptInput = url.lastPathComponent
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 12)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sectionHeader<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(workspace.theme.secondaryText)
                .lineLimit(1)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
}

private struct OpenFileRow: View {
    let document: EditorDocument
    let isActive: Bool
    let theme: EditorTheme
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onClose) {
                ZStack {
                    if document.isDirty && !isHovering {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 6, height: 6)
                    } else {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                            .opacity(isHovering ? 1 : 0)
                    }
                }
                .frame(width: 14, height: 14)
            }
            .buttonStyle(.plain)

            Image(systemName: document.language.sfSymbolName)
                .font(.system(size: 11))
                .foregroundStyle(isActive ? theme.accent : theme.secondaryText)

            Text(document.displayName)
                .font(.system(size: 12, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? theme.primaryText : theme.primaryText.opacity(0.82))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isActive ? theme.accent.opacity(theme.isDark ? 0.2 : 0.14) : (isHovering ? theme.primaryText.opacity(0.06) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { onSelect() }
    }
}

private struct FileTreeRowView: View {
    let node: FileTreeNode
    let depth: Int
    @Bindable var workspace: WorkspaceState
    @Binding var expandedDirectories: Set<URL>
    let onRequestNewFile: (URL) -> Void
    let onRequestNewFolder: (URL) -> Void
    let onRequestRename: (URL) -> Void

    @State private var isHovering = false

    private var isExpanded: Bool {
        expandedDirectories.contains(node.url)
    }

    private var isActiveFile: Bool {
        !node.isDirectory && workspace.activeDocument?.fileURL?.standardizedFileURL == node.url.standardizedFileURL
    }

    var body: some View {
        let theme = workspace.theme

        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                if node.isDirectory {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 11)
                    Image(systemName: isExpanded ? "folder.fill" : "folder")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.accent.opacity(0.9))
                } else {
                    Spacer().frame(width: 11)
                    Image(systemName: SyntaxLanguage.detect(for: node.url).sfSymbolName)
                        .font(.system(size: 11))
                        .foregroundStyle(isActiveFile ? theme.accent : theme.secondaryText)
                }

                Text(node.name)
                    .font(.system(size: 12, weight: isActiveFile ? .medium : .regular))
                    .foregroundStyle(isActiveFile ? theme.primaryText : theme.primaryText.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                if !node.isDirectory, let badge = workspace.gitFileBadges[node.url.standardizedFileURL.path] {
                    Text(badge.rawValue)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(gitBadgeColor(badge))
                }
            }
            .padding(.leading, CGFloat(depth) * 13 + 6)
            .padding(.trailing, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isActiveFile ? theme.accent.opacity(theme.isDark ? 0.22 : 0.14) : (isHovering ? theme.primaryText.opacity(0.06) : Color.clear))
            )
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .onTapGesture {
                if node.isDirectory {
                    if isExpanded {
                        expandedDirectories.remove(node.url)
                    } else {
                        expandedDirectories.insert(node.url)
                    }
                } else {
                    workspace.openFile(node.url)
                }
            }
            .contextMenu {
                if node.isDirectory {
                    Button("New File Here…") {
                        expandedDirectories.insert(node.url)
                        onRequestNewFile(node.url)
                    }
                    Button("New Folder Here…") {
                        expandedDirectories.insert(node.url)
                        onRequestNewFolder(node.url)
                    }
                    Button("Open in Integrated Terminal") {
                        workspace.openDirectoryInTerminal(node.url)
                    }
                    Button("Find in This Folder…") {
                        workspace.searchInDirectory(node.url)
                    }
                    Divider()
                    Button("Rename…") {
                        onRequestRename(node.url)
                    }
                    Button("Duplicate") {
                        workspace.duplicateFileOrFolder(at: node.url)
                    }
                    Button("Copy Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(node.url.path, forType: .string)
                        workspace.flashStatus("Copied folder path")
                    }
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([node.url])
                    }
                    Divider()
                    Button("Move to Trash", role: .destructive) {
                        workspace.moveFileToTrash(node.url)
                    }
                } else {
                    Button("Open") {
                        workspace.openFile(node.url)
                    }
                    Button("Open in Secondary Split") {
                        if workspace.splitLayout == .single {
                            workspace.setSplitLayout(.twoColumns)
                        }
                        workspace.openFile(node.url, in: workspace.secondaryPane)
                    }
                    if workspace.activeDocument != nil {
                        Button("Compare with Active Tab") {
                            workspace.compareFileWithActive(node.url)
                        }
                    }
                    if TerminalSession.runCommandForFile(at: node.url) != nil {
                        Button("Run in Terminal") {
                            workspace.runFileInTerminal(node.url)
                        }
                    }
                    Divider()
                    Button("Rename…") {
                        onRequestRename(node.url)
                    }
                    Button("Duplicate") {
                        workspace.duplicateFileOrFolder(at: node.url)
                    }
                    Button("Copy Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(node.url.path, forType: .string)
                        workspace.flashStatus("Copied file path")
                    }
                    if let root = workspace.rootFolderURL, node.url.path.hasPrefix(root.path) {
                        Button("Copy Relative Path") {
                            let rel = String(node.url.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(rel, forType: .string)
                            workspace.flashStatus("Copied relative path")
                        }
                    }
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([node.url])
                    }
                    Divider()
                    Button("Move to Trash", role: .destructive) {
                        workspace.moveFileToTrash(node.url)
                    }
                }
            }

            if node.isDirectory && isExpanded, let children = node.children {
                ForEach(children) { child in
                    FileTreeRowView(
                        node: child,
                        depth: depth + 1,
                        workspace: workspace,
                        expandedDirectories: $expandedDirectories,
                        onRequestNewFile: onRequestNewFile,
                        onRequestNewFolder: onRequestNewFolder,
                        onRequestRename: onRequestRename
                    )
                }
            }
        }
    }

    private func gitBadgeColor(_ badge: GitFileBadge) -> Color {
        switch badge {
        case .modified: return Color.orange
        case .added, .untracked: return Color.green
        case .deleted: return Color.red
        }
    }
}
