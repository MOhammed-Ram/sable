import SwiftUI

public struct ProjectSearchPanel: View {
    @Bindable public var workspace: WorkspaceState
    @FocusState private var isQueryFocused: Bool

    public var body: some View {
        let theme = workspace.theme
        let totalMatches = workspace.projectSearchResults.reduce(0) { $0 + $1.matches.count }

        VStack(spacing: 0) {
            // Controls row
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    optionToggle(".*", isOn: $workspace.projectSearchOptions.useRegex, help: "Regular Expression", theme: theme)
                    optionToggle("Aa", isOn: $workspace.projectSearchOptions.caseSensitive, help: "Case Sensitive", theme: theme)
                    optionToggle("W", isOn: $workspace.projectSearchOptions.wholeWord, help: "Whole Word", theme: theme)
                }

                HStack(spacing: 6) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                    TextField("Find in Files", text: $workspace.projectSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .focused($isQueryFocused)
                        .onSubmit {
                            workspace.runProjectSearch()
                        }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(theme.editorBackground)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                    TextField("Where (e.g. .swift, Sources/)", text: $workspace.projectSearchFilter)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.primaryText)
                        .onSubmit {
                            workspace.runProjectSearch()
                        }
                }
                .frame(width: 190)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(theme.editorBackground)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                Button("Find") {
                    workspace.runProjectSearch()
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .controlSize(.small)

                Button {
                    workspace.closeBottomPanel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Close (Esc)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider().overlay(theme.border)

            // Results summary + list
            if workspace.isSearchingProject {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Searching workspace...")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                    Spacer()
                }
                .padding(12)
                .frame(height: 180, alignment: .top)
            } else if workspace.projectSearchResults.isEmpty {
                HStack {
                    Text(workspace.projectSearchQuery.isEmpty ? "Enter a search term and press Return to search across project files." : "No matches found.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                    Spacer()
                }
                .padding(12)
                .frame(height: 150, alignment: .top)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("\(totalMatches) match\(totalMatches == 1 ? "" : "es") in \(workspace.projectSearchResults.count) file\(workspace.projectSearchResults.count == 1 ? "" : "s")")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(workspace.projectSearchResults) { fileResult in
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 6) {
                                        Image(systemName: SyntaxLanguage.detect(for: fileResult.fileURL).sfSymbolName)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(theme.accent)
                                        Text(fileResult.relativePath)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(theme.primaryText)
                                        Text("\(fileResult.matches.count)")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(theme.secondaryText)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(theme.tabInactiveBackground)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.top, 6)
                                    .padding(.bottom, 2)

                                    ForEach(fileResult.matches) { match in
                                        HStack(spacing: 8) {
                                            Text("\(match.line)")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(theme.secondaryText)
                                                .frame(width: 40, alignment: .trailing)

                                            Text(match.linePreview)
                                                .font(.system(size: 12, design: .monospaced))
                                                .foregroundStyle(theme.primaryText.opacity(0.9))
                                                .lineLimit(1)
                                                .truncationMode(.tail)

                                            Spacer()
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 3)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            if FileManager.default.fileExists(atPath: fileResult.fileURL.path) {
                                                workspace.openFile(fileResult.fileURL, line: match.line, column: match.column)
                                            } else if let doc = workspace.allOpenDocuments.first(where: { $0.displayName == fileResult.relativePath }) {
                                                workspace.primaryPane.activeDocumentID = doc.id
                                                doc.pendingNavigation = EditorDocument.NavigationRequest(line: match.line, column: match.column, range: match.range)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    .frame(height: 190)
                }
            }
        }
        .background(theme.panelBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.border).frame(height: 1)
        }
        .onAppear {
            isQueryFocused = true
        }
        .onKeyPress(.escape) {
            workspace.closeBottomPanel()
            return .handled
        }
    }

    private func optionToggle(_ label: String, isOn: Binding<Bool>, help: String, theme: EditorTheme) -> some View {
        Button {
            isOn.wrappedValue.toggle()
            workspace.runProjectSearch()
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
}
