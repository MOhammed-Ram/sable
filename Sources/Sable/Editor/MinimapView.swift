import AppKit

/// Sublime-inspired hardware-fast code minimap rendered in CoreGraphics.
/// Draws miniature syntax-colored line blocks and an interactive viewport slider.
public final class MinimapView: NSView {
    public weak var textView: CodeTextView?
    public var theme: EditorTheme = .nativeDark {
        didSet { needsDisplay = true }
    }

    public struct MinimapLine {
        public let spans: [(startCol: Int, length: Int, color: NSColor)]
    }

    private var cachedLines: [MinimapLine] = []
    private var isDraggingViewport: Bool = false

    public override var isFlipped: Bool { true }

    public func rebuild(from text: String, tokens: [SyntaxToken], theme: EditorTheme) {
        self.theme = theme
        let ns = text as NSString
        let palette = theme.syntax
        let defaultColor = NSColor(hex: palette.text, alpha: 0.42)

        var lines: [MinimapLine] = []
        lines.reserveCapacity(min(2000, max(32, text.count / 30)))

        var tokenIdx = 0
        var pos = 0
        let maxLines = 2500

        while pos <= ns.length && lines.count < maxLines {
            let lineRange = ns.lineRange(for: NSRange(location: min(pos, ns.length), length: 0))
            var contentEnd = lineRange.location + lineRange.length
            if contentEnd > lineRange.location && ns.character(at: contentEnd - 1) == 10 {
                contentEnd -= 1
            }

            // Advance token pointer past previous lines
            while tokenIdx < tokens.count && NSMaxRange(tokens[tokenIdx].range) <= lineRange.location {
                tokenIdx += 1
            }

            var spans: [(Int, Int, NSColor)] = []
            var cursor = lineRange.location
            let lineCap = min(contentEnd, lineRange.location + 110)

            // Skip leading whitespace for visual indentation
            while cursor < lineCap {
                let c = ns.character(at: cursor)
                if c == 32 || c == 9 {
                    cursor += 1
                } else {
                    break
                }
            }

            var localTokIdx = tokenIdx
            while cursor < lineCap {
                // Skip spaces between words so minimap shows realistic code rhythm
                if ns.character(at: cursor) == 32 || ns.character(at: cursor) == 9 {
                    cursor += 1
                    continue
                }

                // Check if inside a syntax token
                while localTokIdx < tokens.count && NSMaxRange(tokens[localTokIdx].range) <= cursor {
                    localTokIdx += 1
                }

                if localTokIdx < tokens.count && tokens[localTokIdx].range.location <= cursor {
                    let tok = tokens[localTokIdx]
                    let spanEnd = min(lineCap, NSMaxRange(tok.range))
                    let col = cursor - lineRange.location
                    let len = spanEnd - cursor
                    if len > 0 {
                        let colColor = SyntaxHighlighter.shared.color(for: tok.kind, palette: palette).withAlphaComponent(0.65)
                        spans.append((col, len, colColor))
                    }
                    cursor = spanEnd
                } else {
                    let nextTokStart = (localTokIdx < tokens.count) ? min(lineCap, tokens[localTokIdx].range.location) : lineCap
                    var runEnd = cursor
                    while runEnd < nextTokStart && ns.character(at: runEnd) != 32 && ns.character(at: runEnd) != 9 {
                        runEnd += 1
                    }
                    let col = cursor - lineRange.location
                    let len = runEnd - cursor
                    if len > 0 {
                        spans.append((col, len, defaultColor))
                    }
                    cursor = max(runEnd, cursor + 1)
                }
            }

            lines.append(MinimapLine(spans: spans))
            let next = lineRange.location + lineRange.length
            if next <= pos { break }
            pos = next
        }

        cachedLines = lines
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        theme.editorBackgroundNS.setFill()
        dirtyRect.fill()

        // Left subtle border
        theme.borderNS.withAlphaComponent(0.45).setFill()
        NSRect(x: 0, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()

        guard !cachedLines.isEmpty else { return }

        let lineHeight: CGFloat = 2.6
        let lineGap: CGFloat = 0.8
        let strideY = lineHeight + lineGap
        let paddingLeft: CGFloat = 8
        let paddingTop: CGFloat = 8
        let charWidth: CGFloat = 1.25
        let maxContentWidth = bounds.width - paddingLeft - 6

        // Compute virtual scroll offset for very long files
        let totalMinimapHeight = CGFloat(cachedLines.count) * strideY + paddingTop * 2
        let visibleViewport = viewportMetrics(totalMinimapHeight: totalMinimapHeight)

        // Draw miniature syntax-colored code bars
        let startLine = max(0, Int((visibleViewport.minimapScrollOffset - paddingTop) / strideY))
        let visibleLineCount = Int(bounds.height / strideY) + 2
        let endLine = min(cachedLines.count, startLine + visibleLineCount)

        for idx in startLine..<endLine {
            let y = paddingTop + CGFloat(idx) * strideY - visibleViewport.minimapScrollOffset
            if y + lineHeight < 0 || y > bounds.height { continue }
            for span in cachedLines[idx].spans {
                let x = paddingLeft + CGFloat(span.startCol) * charWidth
                if x >= bounds.width - 4 { break }
                let w = min(CGFloat(span.length) * charWidth, maxContentWidth - CGFloat(span.startCol) * charWidth)
                if w <= 0 { continue }
                span.color.setFill()
                NSRect(x: x, y: y, width: max(1.2, w), height: 1.8).fill()
            }
        }

        // Draw Sublime-style viewport highlight rectangle
        let vpRect = visibleViewport.viewportRect
        theme.minimapViewportNS.setFill()
        vpRect.fill()

        theme.accentHex == 0 ? () : NSColor(hex: theme.accentHex, alpha: 0.25).setStroke()
        let borderPath = NSBezierPath(rect: vpRect.insetBy(dx: 0.5, dy: 0.5))
        borderPath.lineWidth = 1
        borderPath.stroke()
    }

    private struct ViewportMetrics {
        let minimapScrollOffset: CGFloat
        let viewportRect: NSRect
    }

    private func viewportMetrics(totalMinimapHeight: CGFloat) -> ViewportMetrics {
        guard let textView, let scrollView = textView.enclosingScrollView else {
            return ViewportMetrics(minimapScrollOffset: 0, viewportRect: NSRect(x: 1, y: 0, width: bounds.width - 1, height: min(80, bounds.height)))
        }
        let docHeight = max(1, textView.bounds.height)
        let visRect = scrollView.contentView.bounds
        let maxScroll = max(1, docHeight - visRect.height)
        let scrollRatio = max(0, min(1, visRect.minY / maxScroll))

        let scale = totalMinimapHeight / docHeight
        let vpHeight = max(24, min(bounds.height, visRect.height * scale))

        if totalMinimapHeight <= bounds.height {
            let vpY = min(max(0, visRect.minY * scale), max(0, totalMinimapHeight - vpHeight))
            return ViewportMetrics(
                minimapScrollOffset: 0,
                viewportRect: NSRect(x: 1, y: vpY, width: bounds.width - 1, height: vpHeight)
            )
        } else {
            let maxMinimapOffset = totalMinimapHeight - bounds.height
            let minimapOffset = scrollRatio * maxMinimapOffset
            let vpY = scrollRatio * max(0, bounds.height - vpHeight)
            return ViewportMetrics(
                minimapScrollOffset: minimapOffset,
                viewportRect: NSRect(x: 1, y: vpY, width: bounds.width - 1, height: vpHeight)
            )
        }
    }

    // MARK: - Interactive Click / Drag Scrolling

    public override func mouseDown(with event: NSEvent) {
        isDraggingViewport = true
        scrollToPoint(convert(event.locationInWindow, from: nil))
    }

    public override func mouseDragged(with event: NSEvent) {
        guard isDraggingViewport else { return }
        scrollToPoint(convert(event.locationInWindow, from: nil))
    }

    public override func mouseUp(with event: NSEvent) {
        isDraggingViewport = false
    }

    private func scrollToPoint(_ point: NSPoint) {
        guard let textView, let scrollView = textView.enclosingScrollView else { return }
        let docHeight = max(1, textView.bounds.height)
        let visHeight = scrollView.contentView.bounds.height
        let maxScroll = max(0, docHeight - visHeight)
        let fraction = max(0, min(1, point.y / max(1, bounds.height)))
        let targetY = fraction * maxScroll
        scrollView.contentView.scroll(to: NSPoint(x: scrollView.contentView.bounds.minX, y: targetY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        needsDisplay = true
    }
}
