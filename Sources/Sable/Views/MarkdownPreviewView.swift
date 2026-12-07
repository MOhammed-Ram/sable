import SwiftUI

public struct MarkdownPreviewView: View {
    public let markdown: String
    public let theme: EditorTheme

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case paragraph(id: Int, text: String)
        case codeBlock(id: Int, lang: String, code: String)
        case quote(id: Int, text: String)
        case bullet(id: Int, text: String)
        case divider(id: Int)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .paragraph(let id, _),
                 .codeBlock(let id, _, _),
                 .quote(let id, _),
                 .bullet(let id, _),
                 .divider(let id):
                return id
            }
        }
    }

    public var body: some View {
        let blocks = parseBlocks(markdown)

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(blocks) { block in
                    renderBlock(block)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .background(theme.editorBackground)
    }

    @ViewBuilder
    private func renderBlock(_ block: Block) -> some View {
        switch block {
        case .heading(_, let level, let text):
            inlineMarkdown(text)
                .font(.system(size: headingSize(for: level), weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .padding(.top, level == 1 ? 4 : 8)
                .overlay(alignment: .bottom) {
                    if level <= 2 {
                        Rectangle()
                            .fill(theme.border)
                            .frame(height: 1)
                            .offset(y: 6)
                    }
                }
                .padding(.bottom, level <= 2 ? 4 : 0)

        case .paragraph(_, let text):
            inlineMarkdown(text)
                .font(.system(size: 13.5))
                .lineSpacing(4)
                .foregroundStyle(theme.primaryText.opacity(0.92))

        case .codeBlock(_, let lang, let code):
            VStack(alignment: .leading, spacing: 6) {
                if !lang.isEmpty {
                    Text(lang)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.panelBackground)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))

        case .quote(_, let text):
            HStack(spacing: 10) {
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: 3)
                inlineMarkdown(text)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryText)
            }
            .padding(.vertical, 2)

        case .bullet(_, let text):
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(theme.accent.opacity(0.85))
                    .frame(width: 5, height: 5)
                    .padding(.top, 6)
                inlineMarkdown(text)
                    .font(.system(size: 13.5))
                    .lineSpacing(3)
                    .foregroundStyle(theme.primaryText.opacity(0.92))
            }
            .padding(.leading, 6)

        case .divider:
            Rectangle()
                .fill(theme.border)
                .frame(height: 1)
                .padding(.vertical, 6)
        }
    }

    private func inlineMarkdown(_ text: String) -> Text {
        if let attr = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attr)
        }
        return Text(text)
    }

    private func headingSize(for level: Int) -> CGFloat {
        switch level {
        case 1: return 22
        case 2: return 18
        case 3: return 15.5
        default: return 14
        }
    }

    private func parseBlocks(_ source: String) -> [Block] {
        let lines = source.components(separatedBy: "\n")
        var blocks: [Block] = []
        var id = 0
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Fenced code block
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                i += 1
                blocks.append(.codeBlock(id: id, lang: lang, code: codeLines.joined(separator: "\n")))
                id += 1
                continue
            }

            // Horizontal rule
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                blocks.append(.divider(id: id))
                id += 1
                i += 1
                continue
            }

            // Heading
            if trimmed.hasPrefix("#") {
                let hashes = trimmed.prefix(while: { $0 == "#" }).count
                if hashes <= 6 && trimmed.dropFirst(hashes).hasPrefix(" ") {
                    let text = String(trimmed.dropFirst(hashes + 1))
                    blocks.append(.heading(id: id, level: hashes, text: text))
                    id += 1
                    i += 1
                    continue
                }
            }

            // Blockquote
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count && lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    let content = lines[i].trimmingCharacters(in: .whitespaces).dropFirst().trimmingCharacters(in: .whitespaces)
                    quoteLines.append(content)
                    i += 1
                }
                blocks.append(.quote(id: id, text: quoteLines.joined(separator: "\n")))
                id += 1
                continue
            }

            // Bullet list item
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                blocks.append(.bullet(id: id, text: String(trimmed.dropFirst(2))))
                id += 1
                i += 1
                continue
            }

            // Paragraph
            var paraLines: [String] = [trimmed]
            i += 1
            while i < lines.count {
                let next = lines[i].trimmingCharacters(in: .whitespaces)
                if next.isEmpty || next.hasPrefix("#") || next.hasPrefix("```") || next.hasPrefix(">") || next.hasPrefix("- ") || next.hasPrefix("* ") {
                    break
                }
                paraLines.append(next)
                i += 1
            }
            blocks.append(.paragraph(id: id, text: paraLines.joined(separator: " ")))
            id += 1
        }
        return blocks
    }
}
