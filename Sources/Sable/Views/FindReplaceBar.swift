import SwiftUI

public struct FindReplaceBar: View {
    @Bindable public var workspace: WorkspaceState
    public let showReplace: Bool

    @FocusState private var isFindFocused: Bool

    public var body: some View {
        let theme = workspace.theme

        VStack(spacing: 6) {
            // Find row
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    optionToggle(".*", isOn: $workspace.findOptions.useRegex, help: "Regular Expression", theme: theme)
                    optionToggle("Aa", isOn: $workspace.findOptions.caseSensitive, help: "Case Sensitive", theme: theme)
                    optionToggle("W", isOn: $workspace.findOptions.wholeWord, help: "Whole Word", theme: theme)
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)

                    TextField("Find", text: $workspace.findQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .focused($isFindFocused)
                        .onSubmit {
                            workspace.findNext()
                        }

                    if !workspace.findQuery.isEmpty {
                        Text(matchCountLabel)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(workspace.findMatches.isEmpty ? Color.red.opacity(0.85) : theme.secondaryText)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(theme.editorBackground)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                HStack(spacing: 4) {
                    barIconButton("chevron.up", help: "Previous Match", theme: theme) {
                        workspace.findPrevious()
                    }
                    barIconButton("chevron.down", help: "Next Match", theme: theme) {
                        workspace.findNext()
                    }
                    barIconButton("xmark", help: "Close (Esc)", theme: theme) {
                        workspace.closeBottomPanel()
                    }
                }
            }

            // Replace row
            if showReplace {
                HStack(spacing: 8) {
                    Spacer().frame(width: 82)

                    HStack(spacing: 6) {
                        Image(systemName: "arrow.2.squarepath")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText)

                        TextField("Replace", text: $workspace.replaceQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(theme.primaryText)
                            .onSubmit {
                                workspace.replaceCurrentMatch()
                            }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(theme.editorBackground)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    HStack(spacing: 6) {
                        Button("Replace") {
                            workspace.replaceCurrentMatch()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Replace All") {
                            workspace.replaceAllMatches()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.panelBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.border).frame(height: 1)
        }
        .onAppear {
            isFindFocused = true
        }
        .onKeyPress(.escape) {
            workspace.closeBottomPanel()
            return .handled
        }
    }

    private var matchCountLabel: String {
        if workspace.findMatches.isEmpty {
            return "No results"
        }
        let current = min(workspace.activeFindMatchIndex + 1, workspace.findMatches.count)
        return "\(current) of \(workspace.findMatches.count)"
    }

    private func optionToggle(_ label: String, isOn: Binding<Bool>, help: String, theme: EditorTheme) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(isOn.wrappedValue ? theme.accent : theme.secondaryText)
                .frame(width: 24, height: 22)
                .background(isOn.wrappedValue ? theme.accent.opacity(0.18) : Color.clear)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(isOn.wrappedValue ? theme.accent.opacity(0.5) : theme.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func barIconButton(_ symbol: String, help: String, theme: EditorTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .frame(width: 24, height: 24)
                .background(theme.tabInactiveBackground)
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
