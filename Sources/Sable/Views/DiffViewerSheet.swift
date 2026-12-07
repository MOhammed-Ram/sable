import SwiftUI

public struct DiffSession: Identifiable, Equatable {
    public let id = UUID()
    public var leftTitle: String
    public var leftText: String
    public var rightTitle: String
    public var rightText: String
}

public struct DiffViewerSheet: View {
    @Binding public var session: DiffSession?
    public let theme: EditorTheme

    @State private var onlyShowChanges: Bool = false

    public var body: some View {
        if let current = session {
            let result = DiffEngine.diff(left: current.leftText, right: current.rightText)
            let rows = onlyShowChanges ? result.rows.filter { $0.kind != .unchanged } : result.rows

            VStack(spacing: 0) {
                // Header
                HStack(spacing: 12) {
                    Image(systemName: "arrow.left.arrow.right.square")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.accent)

                    Text("Compare Files")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)

                    HStack(spacing: 8) {
                        statBadge("+\(result.addedCount)", color: .green)
                        statBadge("~\(result.modifiedCount)", color: .orange)
                        statBadge("-\(result.removedCount)", color: .red)
                    }

                    Spacer()

                    Toggle("Only Changes", isOn: $onlyShowChanges)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryText)

                    Button {
                        session = DiffSession(
                            leftTitle: current.rightTitle,
                            leftText: current.rightText,
                            rightTitle: current.leftTitle,
                            rightText: current.leftText
                        )
                    } label: {
                        Label("Swap", systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Done") {
                        session = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                    .controlSize(.small)
                    .keyboardShortcut(.escape, modifiers: [])
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.panelBackground)

                Divider().overlay(theme.border)

                // Column Headers
                HStack(spacing: 0) {
                    Text(current.leftTitle)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)

                    Rectangle().fill(theme.border).frame(width: 1)

                    Text(current.rightTitle)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .background(theme.tabBarBackground)

                Divider().overlay(theme.border)

                if rows.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 24))
                            .foregroundStyle(Color.green)
                        Text("Files are identical")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.editorBackground)
                } else {
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { row in
                                HStack(spacing: 0) {
                                    diffCell(
                                        lineNum: row.leftLineNumber,
                                        text: row.leftText,
                                        bg: leftColor(for: row.kind)
                                    )

                                    Rectangle()
                                        .fill(theme.border)
                                        .frame(width: 1)

                                    diffCell(
                                        lineNum: row.rightLineNumber,
                                        text: row.rightText,
                                        bg: rightColor(for: row.kind)
                                    )
                                }
                            }
                        }
                        .frame(minWidth: 900)
                    }
                    .background(theme.editorBackground)
                }
            }
            .frame(minWidth: 920, minHeight: 560)
            .preferredColorScheme(theme.isDark ? .dark : .light)
        }
    }

    private func diffCell(lineNum: Int?, text: String, bg: Color) -> some View {
        HStack(spacing: 8) {
            Text(lineNum.map(String.init) ?? "")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.secondaryText)
                .frame(width: 38, alignment: .trailing)

            Text(text.isEmpty ? " " : text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(bg)
    }

    private func leftColor(for kind: DiffLineKind) -> Color {
        switch kind {
        case .removed: return Color.red.opacity(theme.isDark ? 0.22 : 0.14)
        case .modified: return Color.orange.opacity(theme.isDark ? 0.18 : 0.12)
        default: return Color.clear
        }
    }

    private func rightColor(for kind: DiffLineKind) -> Color {
        switch kind {
        case .added: return Color.green.opacity(theme.isDark ? 0.22 : 0.14)
        case .modified: return Color.orange.opacity(theme.isDark ? 0.18 : 0.12)
        default: return Color.clear
        }
    }

    private func statBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
