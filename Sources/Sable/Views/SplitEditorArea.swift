import SwiftUI

public struct SplitEditorArea: View {
    @Bindable public var workspace: WorkspaceState

    public var body: some View {
        switch workspace.splitLayout {
        case .single:
            EditorPaneView(pane: workspace.primaryPane, workspace: workspace)
        case .twoColumns:
            HSplitView {
                EditorPaneView(pane: workspace.primaryPane, workspace: workspace)
                    .frame(minWidth: 260)
                EditorPaneView(pane: workspace.secondaryPane, workspace: workspace)
                    .frame(minWidth: 260)
            }
        case .twoRows:
            VSplitView {
                EditorPaneView(pane: workspace.primaryPane, workspace: workspace)
                    .frame(minHeight: 160)
                EditorPaneView(pane: workspace.secondaryPane, workspace: workspace)
                    .frame(minHeight: 160)
            }
        }
    }
}

private struct EditorPaneView: View {
    @Bindable var pane: EditorPane
    @Bindable var workspace: WorkspaceState

    private var isFocused: Bool {
        workspace.activePaneID == pane.id
    }

    var body: some View {
        let theme = workspace.theme

        VStack(spacing: 0) {
            TabBarView(pane: pane, workspace: workspace, isPaneFocused: isFocused)
                .frame(height: 34)
                .layoutPriority(1)
                .zIndex(1)

            if let doc = pane.activeDocument {
                let previewZoomScale: CGFloat = workspace.zoomMode == .canvas
                    ? workspace.canvasZoom
                    : (workspace.fontSize / 13.5)

                if let previewKind = doc.previewKind, (previewKind.isBinaryPreviewOnly || workspace.previewMode == .preview) {
                    DocumentPreviewView(
                        kind: previewKind,
                        document: doc,
                        content: doc.content,
                        fileURL: doc.fileURL,
                        workspaceRoot: workspace.rootFolderURL,
                        displayName: doc.displayName,
                        theme: theme,
                        zoomScale: previewZoomScale,
                        onPinchMagnify: { newScale in
                            if workspace.zoomMode == .canvas {
                                workspace.canvasZoom = newScale
                            } else {
                                workspace.fontSize = max(10, min(32, 13.5 * newScale))
                            }
                        },
                        onOpenScratchTab: { title, text in
                            workspace.openScratchBuffer(title: title, content: text)
                        },
                        onSavedBinaryFile: { url, msg in
                            workspace.markBinaryFileSaved(at: url, message: msg)
                        }
                    )
                    .id(doc.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let previewKind = doc.previewKind, workspace.previewMode == .split {
                    HSplitView {
                        EditorPaneContainer(paneID: pane.id, document: doc, workspace: workspace)
                            .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            .background(theme.editorBackground)

                        DocumentPreviewView(
                            kind: previewKind,
                            document: doc,
                            content: doc.content,
                            fileURL: doc.fileURL,
                            workspaceRoot: workspace.rootFolderURL,
                            displayName: doc.displayName,
                            theme: theme,
                            zoomScale: previewZoomScale,
                            onPinchMagnify: { newScale in
                                if workspace.zoomMode == .canvas {
                                    workspace.canvasZoom = newScale
                                } else {
                                    workspace.fontSize = max(10, min(32, 13.5 * newScale))
                                }
                            },
                            onOpenScratchTab: { title, text in
                                workspace.openScratchBuffer(title: title, content: text)
                            },
                            onSavedBinaryFile: { url, msg in
                                workspace.markBinaryFileSaved(at: url, message: msg)
                            }
                        )
                        .id(doc.id)
                        .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    EditorPaneContainer(paneID: pane.id, document: doc, workspace: workspace)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .background(theme.editorBackground)
                }
            } else {
                emptyPaneState(theme: theme)
            }
        }
        .background(theme.editorBackground)
        .onTapGesture {
            if workspace.activePaneID != pane.id {
                workspace.activePaneID = pane.id
            }
        }
    }

    @ViewBuilder
    private func emptyPaneState(theme: EditorTheme) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(theme.secondaryText.opacity(0.6))

            Text("Sable")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.primaryText.opacity(0.85))

            VStack(spacing: 6) {
                shortcutHint("New File", shortcut: "⌘N", theme: theme)
                shortcutHint("Open Folder or File", shortcut: "⌘O", theme: theme)
                shortcutHint("Goto Anything", shortcut: "⌘P", theme: theme)
                shortcutHint("Command Palette", shortcut: "⇧⌘P", theme: theme)
            }
            .padding(.top, 4)

            HStack(spacing: 10) {
                Button("New File") { workspace.newTab(in: pane) }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                Button("Open Folder") { workspace.openFolderPanel() }
                    .buttonStyle(.bordered)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.editorBackground)
    }

    private func shortcutHint(_ label: String, shortcut: String, theme: EditorTheme) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryText)
                .frame(width: 140, alignment: .trailing)

            Text(shortcut)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.primaryText.opacity(0.85))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(theme.panelBackground)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(theme.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .frame(width: 56, alignment: .leading)
        }
    }
}
