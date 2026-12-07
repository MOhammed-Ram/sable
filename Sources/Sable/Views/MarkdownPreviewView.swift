import AppKit
import SwiftUI

public struct MarkdownPreviewView: View {
    public let markdown: String
    public let theme: EditorTheme

    public var body: some View {
        let blocks = MarkdownParser.parse(markdown)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(blocks) { block in
                    renderBlock(block)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.editorBackground)
    }

    @ViewBuilder
    private func renderBlock(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(_, let level, let text):
            VStack(alignment: .leading, spacing: 6) {
                richInlineText(text)
                    .font(.system(size: headingSize(for: level), weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                if level <= 2 {
                    Rectangle()
                        .fill(theme.border)
                        .frame(height: 1)
                }
            }
            .padding(.top, level == 1 ? 4 : 10)

        case .paragraph(_, let text):
            richInlineText(text)
                .font(.system(size: 13.5))
                .lineSpacing(5)
                .foregroundStyle(theme.primaryText.opacity(0.92))

        case .codeBlock(_, let lang, let code):
            MarkdownCodeBlockCard(language: lang, code: code, theme: theme)

        case .quote(_, let text):
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.accent)
                    .frame(width: 3)
                richInlineText(text)
                    .font(.system(size: 13.5))
                    .lineSpacing(4)
                    .foregroundStyle(theme.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.panelBackground.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 6))

        case .list(_, let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let checked = item.isChecked {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .font(.system(size: 12.5))
                                .foregroundStyle(checked ? theme.accent : theme.secondaryText)
                                .frame(width: 18, alignment: .trailing)
                        } else if item.isOrdered {
                            Text(item.marker)
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.accent)
                                .frame(minWidth: 22, alignment: .trailing)
                        } else {
                            Circle()
                                .fill(theme.accent.opacity(0.85))
                                .frame(width: 5, height: 5)
                                .padding(.leading, 8)
                                .padding(.trailing, 4)
                                .offset(y: -2)
                        }

                        richInlineText(item.text)
                            .font(.system(size: 13.5))
                            .lineSpacing(4)
                            .foregroundStyle(theme.primaryText.opacity(0.92))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(item.indentLevel) * 18)
                }
            }

        case .table(_, let headers, let alignments, let rows):
            MarkdownTableCard(
                headers: headers,
                alignments: alignments,
                rows: rows,
                theme: theme,
                inlineRenderer: { richInlineText($0) }
            )

        case .divider:
            Rectangle()
                .fill(theme.border)
                .frame(height: 1)
                .padding(.vertical, 6)
        }
    }

    private func headingSize(for level: Int) -> CGFloat {
        switch level {
        case 1: return 23
        case 2: return 18.5
        case 3: return 15.5
        case 4: return 14
        default: return 13.5
        }
    }

    /// Renders inline Markdown (**bold**, *italic*, ~~strike~~, `code`, [links]) with crisp
    /// contrast-styled inline code spans so filenames & symbols stand out clearly.
    private func richInlineText(_ raw: String) -> Text {
        // Split on inline backtick code spans first so we can style code with color + monospaced font
        let segments = splitInlineCodeSegments(raw)
        var result = Text("")
        let codeColor = Color(hex: theme.syntax.string)

        for seg in segments {
            if seg.isCode {
                result = result + Text(" \(seg.text) ")
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundColor(codeColor)
            } else {
                if var attr = try? AttributedString(
                    markdown: seg.text,
                    options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                ) {
                    // Tint links with theme accent
                    for run in attr.runs where run.link != nil {
                        attr[run.range].foregroundColor = theme.accent
                    }
                    result = result + Text(attr)
                } else {
                    result = result + Text(seg.text)
                }
            }
        }
        return result
    }

    private func splitInlineCodeSegments(_ text: String) -> [(text: String, isCode: Bool)] {
        var segments: [(String, Bool)] = []
        var buffer = ""
        var inCode = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            if chars[i] == "`" {
                if !buffer.isEmpty {
                    segments.append((buffer, inCode))
                    buffer = ""
                }
                inCode.toggle()
            } else {
                buffer.append(chars[i])
            }
            i += 1
        }
        if !buffer.isEmpty {
            segments.append((buffer, inCode))
        }
        return segments
    }
}

private struct MarkdownTableCard: View {
    let headers: [String]
    let alignments: [MarkdownColumnAlignment]
    let rows: [[String]]
    let theme: EditorTheme
    let inlineRenderer: (String) -> Text

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                // Header row
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, header in
                        inlineRenderer(header)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                            .multilineTextAlignment(textAlignment(for: colIdx))
                            .frame(minWidth: 90, maxWidth: 360, alignment: frameAlignment(for: colIdx))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .overlay(alignment: .trailing) {
                                if colIdx < headers.count - 1 {
                                    Rectangle().fill(theme.border).frame(width: 1)
                                }
                            }
                    }
                }
                .background(theme.panelBackground)

                Rectangle().fill(theme.border).frame(height: 1)

                // Body rows
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cell in
                            inlineRenderer(cell)
                                .font(.system(size: 12.5))
                                .lineSpacing(3)
                                .foregroundStyle(theme.primaryText.opacity(0.9))
                                .multilineTextAlignment(textAlignment(for: colIdx))
                                .frame(minWidth: 90, maxWidth: 360, alignment: frameAlignment(for: colIdx))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .overlay(alignment: .trailing) {
                                    if colIdx < row.count - 1 {
                                        Rectangle().fill(theme.border.opacity(0.65)).frame(width: 1)
                                    }
                                }
                        }
                    }
                    .background(rowIdx.isMultiple(of: 2) ? Color.clear : theme.panelBackground.opacity(0.45))

                    if rowIdx < rows.count - 1 {
                        Rectangle().fill(theme.border.opacity(0.65)).frame(height: 1)
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func frameAlignment(for col: Int) -> Alignment {
        guard col < alignments.count else { return .leading }
        switch alignments[col] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func textAlignment(for col: Int) -> TextAlignment {
        guard col < alignments.count else { return .leading }
        switch alignments[col] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

private struct MarkdownCodeBlockCard: View {
    let language: String
    let code: String
    let theme: EditorTheme
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.4))
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10))
                        Text(copied ? "Copied" : "Copy")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(copied ? theme.accent : theme.secondaryText)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.tabBarBackground)

            Rectangle().fill(theme.border).frame(height: 1)

            ScrollView(.horizontal, showsIndicators: false) {
                highlightedCodeText()
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(3)
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.panelBackground)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func highlightedCodeText() -> Text {
        let lang = detectSyntaxLanguage(from: language)
        guard lang != .plainText else {
            return Text(code).foregroundColor(theme.primaryText)
        }
        let tokens = SyntaxHighlighter.shared.tokenize(code, language: lang)
        let ns = code as NSString
        var result = Text("")
        var pos = 0

        for tok in tokens {
            guard tok.range.location >= pos && NSMaxRange(tok.range) <= ns.length else { continue }
            if tok.range.location > pos {
                let plain = ns.substring(with: NSRange(location: pos, length: tok.range.location - pos))
                result = result + Text(plain).foregroundColor(theme.primaryText)
            }
            let piece = ns.substring(with: tok.range)
            let nsColor = SyntaxHighlighter.shared.color(for: tok.kind, palette: theme.syntax)
            result = result + Text(piece).foregroundColor(Color(nsColor))
            pos = NSMaxRange(tok.range)
        }
        if pos < ns.length {
            let tail = ns.substring(from: pos)
            result = result + Text(tail).foregroundColor(theme.primaryText)
        }
        return result
    }

    private func detectSyntaxLanguage(from tag: String) -> SyntaxLanguage {
        switch tag.lowercased() {
        case "swift": return .swift
        case "js", "javascript", "jsx": return .javascript
        case "ts", "typescript", "tsx": return .typescript
        case "py", "python": return .python
        case "rs", "rust": return .rust
        case "go", "golang": return .go
        case "c", "cpp", "c++", "h": return .c
        case "json", "jsonc": return .json
        case "html", "xml", "svg": return .html
        case "css", "scss": return .css
        case "sh", "bash", "zsh", "shell": return .shell
        case "yml", "yaml": return .yaml
        case "sql": return .sql
        default: return .plainText
        }
    }
}
