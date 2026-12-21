import SwiftUI
import UniformTypeIdentifiers

public struct TabBarView: View {
    @Bindable public var pane: EditorPane
    @Bindable public var workspace: WorkspaceState
    public let isPaneFocused: Bool

    @State private var draggedTabID: UUID? = nil

    public var body: some View {
        let theme = workspace.theme

        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: theme.usesNativeVibrancy ? 2 : 1) {
                    ForEach(pane.tabs) { doc in
                        TabItemView(
                            document: doc,
                            isActive: pane.activeDocument?.id == doc.id,
                            isPaneFocused: isPaneFocused,
                            theme: theme,
                            onSelect: {
                                workspace.activePaneID = pane.id
                                pane.activeDocumentID = doc.id
                                workspace.refreshFindMatches()
                                workspace.refreshGitForActiveDocument()
                                workspace.scheduleSessionSave()
                            },
                            onClose: {
                                workspace.closeTab(doc, in: pane)
                            }
                        )
                        .onDrag {
                            draggedTabID = doc.id
                            return NSItemProvider(object: doc.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [.text],
                            delegate: TabReorderDropDelegate(
                                targetID: doc.id,
                                draggedTabID: $draggedTabID,
                                pane: pane,
                                workspace: workspace
                            )
                        )
                        .contextMenu {
                            Button("Close Tab") {
                                workspace.closeTab(doc, in: pane)
                            }
                            Button("Close Other Tabs") {
                                workspace.closeOtherTabs(keeping: doc, in: pane)
                            }
                            .disabled(pane.tabs.count <= 1)

                            Button("Close Tabs to the Right") {
                                workspace.closeTabsToRight(of: doc, in: pane)
                            }
                            .disabled(pane.tabs.last?.id == doc.id)

                            Divider()

                            Button("Move Tab to Other Pane") {
                                workspace.activePaneID = pane.id
                                pane.activeDocumentID = doc.id
                                workspace.moveActiveTabToOtherPane()
                            }

                            if let active = workspace.activeDocument,
                               active.id != doc.id,
                               !active.isBinaryPreviewOnly,
                               !doc.isBinaryPreviewOnly {
                                Button("Compare with Active Tab") {
                                    workspace.compareDocuments(active, doc)
                                }
                            }

                            if doc.canRunInTerminal {
                                Button(doc.runnerLabel ?? "Run in Terminal") {
                                    workspace.activePaneID = pane.id
                                    pane.activeDocumentID = doc.id
                                    workspace.runActiveFileInTerminal()
                                }
                            }

                            Divider()

                            Button("Copy File Name") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(doc.displayName, forType: .string)
                                workspace.flashStatus("Copied \(doc.displayName)")
                            }

                            if let url = doc.fileURL {
                                Button("Copy File Path") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(url.path, forType: .string)
                                    workspace.flashStatus("Copied path")
                                }
                                Button("Open Folder in Terminal") {
                                    workspace.openDirectoryInTerminal(url.deletingLastPathComponent())
                                }
                                Button("Reveal in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, theme.usesNativeVibrancy ? 6 : 2)
                .padding(.top, theme.usesNativeVibrancy ? 4 : 3)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                if let activeDoc = pane.activeDocument, let label = activeDoc.runnerLabel {
                    Button {
                        workspace.activePaneID = pane.id
                        workspace.runActiveFileInTerminal()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9))
                            Text("Run")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(theme.accent.opacity(theme.isDark ? 0.24 : 0.14))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.accent.opacity(0.45), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("\(label) (⌘B)")
                }

                if let previewKind = pane.activeDocument?.previewKind, !previewKind.isBinaryPreviewOnly {
                    HStack(spacing: 1) {
                        viewModeButton(.source, icon: "doc.text", help: "\(previewKind.shortName) Source", theme: theme)
                        viewModeButton(.split, icon: "rectangle.split.2x1", help: "Split \(previewKind.shortName) Preview (⇧⌘V)", theme: theme)
                        viewModeButton(.preview, icon: previewKind.sfSymbolName, help: previewKind.previewModeTitle, theme: theme)
                    }
                    .padding(2)
                    .background(theme.tabInactiveBackground)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                Button {
                    workspace.newTab(in: pane)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New Tab (⌘N)")

                if pane.id == workspace.primaryPane.id {
                    Menu {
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
                    } label: {
                        Image(systemName: splitSymbolName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 24, height: 24)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Split Layout")
                }
            }
            .padding(.trailing, 8)
        }
        .frame(height: 34)
        .background(theme.tabBarBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.border)
                .frame(height: 1)
        }
    }

    private var splitSymbolName: String {
        switch workspace.splitLayout {
        case .single: return "rectangle"
        case .twoColumns: return "rectangle.split.2x1"
        case .twoRows: return "rectangle.split.1x2"
        }
    }

    private func viewModeButton(_ mode: DocumentViewMode, icon: String, help: String, theme: EditorTheme) -> some View {
        let isSelected = workspace.previewMode == mode
        return Button {
            workspace.previewMode = mode
        } label: {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isSelected ? theme.primaryText : theme.secondaryText)
                .frame(width: 22, height: 18)
                .background(isSelected ? theme.accent.opacity(theme.isDark ? 0.35 : 0.2) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

@MainActor
private struct TabReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggedTabID: UUID?
    let pane: EditorPane
    let workspace: WorkspaceState

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggedTabID, draggedID != targetID else { return }
        withAnimation(.easeInOut(duration: 0.14)) {
            workspace.moveTab(draggedID: draggedID, before: targetID, in: pane)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedTabID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}

private struct TabItemView: View {
    let document: EditorDocument
    let isActive: Bool
    let isPaneFocused: Bool
    let theme: EditorTheme
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: document.previewKind?.sfSymbolName ?? document.language.sfSymbolName)
                .font(.system(size: 10.5))
                .foregroundStyle(isActive ? theme.accent : theme.secondaryText)

            Text(document.displayName)
                .font(.system(size: 12, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? theme.primaryText : theme.secondaryText)
                .lineLimit(1)

            Button(action: onClose) {
                ZStack {
                    if document.isDirty && !isHovering {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 6, height: 6)
                    } else {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .opacity(isHovering || isActive ? 0.85 : 0)
                    }
                }
                .frame(width: 16, height: 16)
                .background(
                    Circle()
                        .fill(isHovering ? theme.primaryText.opacity(0.1) : Color.clear)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .frame(height: 30)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 6,
                bottomLeadingRadius: theme.usesNativeVibrancy ? 6 : 0,
                bottomTrailingRadius: theme.usesNativeVibrancy ? 6 : 0,
                topTrailingRadius: 6
            )
            .fill(isActive ? theme.tabActiveBackground : (isHovering ? theme.tabInactiveBackground.opacity(0.85) : theme.tabInactiveBackground))
        )
        .overlay(alignment: .top) {
            if isActive && !theme.usesNativeVibrancy {
                Rectangle()
                    .fill(isPaneFocused ? theme.accent : theme.secondaryText.opacity(0.4))
                    .frame(height: 2)
                    .padding(.horizontal, 4)
            }
        }
        .overlay {
            if isActive && theme.usesNativeVibrancy {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(theme.border, lineWidth: 0.75)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { onSelect() }
    }
}
