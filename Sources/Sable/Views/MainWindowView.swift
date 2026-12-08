import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct MainWindowView: View {
    @Bindable public var workspace: WorkspaceState
    @Bindable private var updater = UpdateChecker.shared
    @State private var dragStartSidebarWidth: CGFloat? = nil
    @State private var newBranchName: String = ""

    public var body: some View {
        let theme = workspace.theme

        ZStack {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if workspace.showSidebar && !workspace.isZenMode {
                        SidebarView(workspace: workspace)
                            .frame(width: workspace.sidebarWidth)
                            .clipped()

                        sidebarResizeDivider(theme: theme)
                    }

                    VStack(spacing: 0) {
                        if updater.shouldShowBanner, let update = updater.availableUpdate {
                            updateAvailableBanner(update: update, theme: theme)
                        }

                        if let doc = workspace.activeDocument, doc.hasExternalChange {
                            externalChangeBanner(for: doc, theme: theme)
                        }

                        if workspace.isZenMode {
                            HStack(spacing: 0) {
                                Spacer(minLength: 40)
                                SplitEditorArea(workspace: workspace)
                                    .frame(maxWidth: 940, maxHeight: .infinity)
                                Spacer(minLength: 40)
                            }
                            .background(theme.editorBackground)
                        } else {
                            SplitEditorArea(workspace: workspace)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        switch workspace.bottomPanelMode {
                        case .none:
                            EmptyView()
                        case .find:
                            FindReplaceBar(workspace: workspace, showReplace: false)
                        case .findAndReplace:
                            FindReplaceBar(workspace: workspace, showReplace: true)
                        case .projectSearch:
                            ProjectSearchPanel(workspace: workspace)
                        }

                        if workspace.showTerminal && !workspace.isZenMode {
                            TerminalPanelView(workspace: workspace)
                        }
                    }
                    .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                }

                if workspace.showStatusBar && !workspace.isZenMode {
                    StatusBarView(workspace: workspace)
                }
            }
            .background(theme.windowBackground)

            if workspace.isZenMode {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            workspace.toggleZenMode()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                    .font(.system(size: 10))
                                Text("Exit Zen")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(theme.secondaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(theme.panelBackground.opacity(0.9))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                        .padding(.trailing, 14)
                    }
                    Spacer()
                }
            }

            if workspace.overlayMode != .none {
                OverlayPaletteView(workspace: workspace, mode: workspace.overlayMode)
            }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .onAppear {
            workspace.applyWindowAppearance()
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleFileDrop(providers)
        }
        .sheet(item: $workspace.activeDiffSession) { _ in
            DiffViewerSheet(session: $workspace.activeDiffSession, theme: theme)
        }
        .sheet(isPresented: $workspace.showNewBranchSheet) {
            newBranchSheet(theme: theme)
        }
        .sheet(isPresented: $updater.showUpdateSheet) {
            UpdateSheetView(updater: updater, theme: theme)
        }
        .navigationTitle(windowTitle)
    }

    private func updateAvailableBanner(update: ReleaseUpdateInfo, theme: EditorTheme) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(theme.accent)
            Text("Sable \(update.tagName) is available (you have v\(updater.currentVersion)).")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
            Spacer()
            Button("View & Update") {
                updater.showUpdateSheet = true
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accent)
            .controlSize(.small)

            Button("Later") {
                updater.dismissedBannerVersion = update.version
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(theme.panelBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.border).frame(height: 1)
        }
    }

    private func newBranchSheet(theme: EditorTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(theme.accent)
                Text("Create & Switch Branch")
                    .font(.system(size: 14, weight: .semibold))
            }

            TextField("feature/my-branch", text: $newBranchName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
                .onSubmit {
                    submitNewBranch()
                }

            HStack {
                Spacer()
                Button("Cancel") {
                    newBranchName = ""
                    workspace.showNewBranchSheet = false
                }
                .keyboardShortcut(.escape, modifiers: [])

                Button("Create Branch") {
                    submitNewBranch()
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .disabled(newBranchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func submitNewBranch() {
        let name = newBranchName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        newBranchName = ""
        workspace.showNewBranchSheet = false
        workspace.createGitBranch(named: name)
    }

    private func sidebarResizeDivider(theme: EditorTheme) -> some View {
        ZStack {
            Rectangle()
                .fill(theme.border)
                .frame(width: 1)
        }
        .frame(width: 6)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragStartSidebarWidth == nil {
                        dragStartSidebarWidth = workspace.sidebarWidth
                    }
                    let base = dragStartSidebarWidth ?? workspace.sidebarWidth
                    workspace.sidebarWidth = max(150, min(340, base + value.translation.width))
                }
                .onEnded { _ in
                    dragStartSidebarWidth = nil
                }
        )
    }

    private func externalChangeBanner(for doc: EditorDocument, theme: EditorTheme) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Color.orange)
            Text("\"\(doc.displayName)\" changed on disk while you have unsaved edits.")
                .font(.system(size: 12))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
            Spacer()
            Button("Reload from Disk") {
                workspace.reloadActiveDocumentFromDisk()
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accent)
            .controlSize(.small)

            Button("Keep Mine") {
                workspace.dismissExternalChangeBanner()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(theme.panelBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.border).frame(height: 1)
        }
    }

    private var windowTitle: String {
        if let doc = workspace.activeDocument {
            let folderSuffix = workspace.rootFolderURL.map { " — \($0.lastPathComponent)" } ?? ""
            return "\(doc.displayName)\(doc.isDirty ? " •" : "")\(folderSuffix)"
        }
        return workspace.rootFolderURL?.lastPathComponent ?? "Sable"
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                Task { @MainActor in
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                        if isDir.boolValue {
                            workspace.openFolder(url)
                        } else {
                            workspace.openFile(url)
                        }
                    }
                }
            }
        }
        return handled
    }
}
