import AppKit

/// Fast, crisp line number gutter with Git diff markers and clickable code-folding chevrons.
public final class LineNumberGutterView: NSView {
    public weak var textView: CodeTextView?
    public var theme: EditorTheme = .nativeDark {
        didSet { needsDisplay = true }
    }
    public var editorFont: NSFont = .monospacedSystemFont(ofSize: 13.5, weight: .regular) {
        didSet {
            updateRequiredWidth()
            needsDisplay = true
        }
    }
    public var gitDiffLines: [Int: GitLineStatus] = [:] {
        didSet { needsDisplay = true }
    }
    public var bookmarkedLines: Set<Int> = [] {
        didSet { needsDisplay = true }
    }
    public var onToggleBookmarkLine: ((Int) -> Void)?

    private var foldHitRects: [(line: Int, rect: NSRect)] = []
    private var lineHitRects: [(line: Int, rect: NSRect)] = []

    public override var isFlipped: Bool { true }

    private var currentMagnification: CGFloat {
        max(0.25, textView?.enclosingScrollView?.magnification ?? 1.0)
    }

    public var requiredWidth: CGFloat {
        let lineCount = max(1, textView?.cachedLineCount ?? 1)
        let digits = max(3, String(lineCount).count)
        let digitWidth = ceil(("8" as NSString).size(withAttributes: [.font: gutterFont]).width)
        return max(54 * currentMagnification, CGFloat(digits) * digitWidth + 34 * currentMagnification)
    }

    private var gutterFont: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: max(8, (editorFont.pointSize - 1.5) * currentMagnification), weight: .regular)
    }

    public func updateRequiredWidth() {
        let target = requiredWidth
        if abs(frame.width - target) > 0.5 {
            invalidateIntrinsicContentSize()
            superview?.needsLayout = true
        }
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        for item in foldHitRects where item.rect.contains(point) {
            textView?.toggleFold(atLine: item.line)
            return
        }
        for item in lineHitRects where item.rect.contains(point) {
            onToggleBookmarkLine?(item.line)
            return
        }
        super.mouseDown(with: event)
    }

    public override func draw(_ dirtyRect: NSRect) {
        foldHitRects.removeAll(keepingCapacity: true)
        lineHitRects.removeAll(keepingCapacity: true)

        theme.gutterBackgroundNS.setFill()
        dirtyRect.fill()

        // Subtle right separator line
        theme.borderNS.withAlphaComponent(0.55).setFill()
        NSRect(x: bounds.width - 1, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()

        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer,
              let scrollView = textView.enclosingScrollView else {
            return
        }

        let visibleRect = scrollView.contentView.bounds
        let mag = max(0.25, scrollView.magnification)
        let textOriginY = textView.textContainerOrigin.y
        let nsString = textView.string as NSString

        layoutManager.ensureLayout(for: textContainer)

        let activeLineNumbers = textView.activeLineNumbers()
        let foldableStartLines = Set(textView.foldableRegions.map(\.startLine))
        let foldedStartLines = textView.foldedStartLines
        let foldedHiddenRanges = textView.activeFoldedRegions.map(\.hiddenCharRange)

        let scaledFont = gutterFont
        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: scaledFont,
            .foregroundColor: theme.gutterTextNS
        ]
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: scaledFont.pointSize, weight: .semibold),
            .foregroundColor: theme.gutterActiveTextNS
        ]

        // Handle completely empty buffer cleanly
        if nsString.length == 0 {
            let lineH = max(16, editorFont.ascender - editorFont.descender + 4) * mag
            let y = (textOriginY - visibleRect.minY) * mag
            theme.currentLineNS.withAlphaComponent(0.7).setFill()
            NSRect(x: 0, y: y, width: bounds.width - 1, height: lineH).fill()
            let numStr = "1" as NSString
            let size = numStr.size(withAttributes: activeAttrs)
            numStr.draw(at: NSPoint(x: bounds.width - size.width - 18 * mag, y: y + (lineH - size.height) / 2.0), withAttributes: activeAttrs)
            return
        }

        let containerVisibleRect = NSRect(
            x: 0,
            y: max(0, visibleRect.minY - textOriginY),
            width: max(1, visibleRect.width),
            height: max(1, visibleRect.height + textOriginY * 2)
        )
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerVisibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        var lineNumber = 1
        var scanIdx = 0
        while scanIdx < charRange.location && scanIdx < nsString.length {
            if nsString.character(at: scanIdx) == 10 {
                lineNumber += 1
            }
            scanIdx += 1
        }

        var charIndex = charRange.location
        if charIndex > 0 && charIndex <= nsString.length {
            let lr = nsString.lineRange(for: NSRange(location: min(charIndex, nsString.length - 1), length: 0))
            charIndex = lr.location
        }

        let maxChar = NSMaxRange(charRange)
        while charIndex <= maxChar {
            let lineRange = nsString.lineRange(for: NSRange(location: min(charIndex, nsString.length), length: 0))

            // Skip lines hidden inside a folded block
            let isHiddenByFold = foldedHiddenRanges.contains { r in
                lineRange.location >= r.location && lineRange.location < NSMaxRange(r)
            }

            if !isHiddenByFold {
                let lineRect: NSRect
                if lineRange.location < nsString.length {
                    let gIdx = layoutManager.glyphIndexForCharacter(at: lineRange.location)
                    lineRect = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
                } else {
                    lineRect = layoutManager.extraLineFragmentRect
                }

                if lineRect.height > 0 {
                    let y = (lineRect.minY + textOriginY - visibleRect.minY) * mag
                    let scaledH = lineRect.height * mag
                    let isActive = activeLineNumbers.contains(lineNumber)

                    if isActive {
                        theme.currentLineNS.withAlphaComponent(0.7).setFill()
                        NSRect(x: 0, y: y, width: bounds.width - 1, height: scaledH).fill()
                    }

                    // Git diff gutter bar on the left edge
                    if let status = gitDiffLines[lineNumber] {
                        drawGitMarker(status: status, y: y, height: scaledH)
                    }

                    // Bookmark dot indicator
                    if bookmarkedLines.contains(lineNumber) {
                        NSColor(hex: theme.accentHex).setFill()
                        let dotSize = max(4, 6 * mag)
                        let dotRect = NSRect(x: 7 * mag, y: y + (scaledH - dotSize) / 2.0, width: dotSize, height: dotSize)
                        NSBezierPath(ovalIn: dotRect).fill()
                    }

                    let chevronBand = 16 * mag
                    lineHitRects.append((lineNumber, NSRect(x: 0, y: y, width: bounds.width - chevronBand, height: scaledH)))

                    let numStr = "\(lineNumber)" as NSString
                    let attrs = isActive ? activeAttrs : normalAttrs
                    let size = numStr.size(withAttributes: attrs)
                    let drawPoint = NSPoint(
                        x: bounds.width - size.width - 18 * mag,
                        y: y + (scaledH - size.height) / 2.0
                    )
                    numStr.draw(at: drawPoint, withAttributes: attrs)

                    // Fold chevron indicator on right side of gutter
                    if foldableStartLines.contains(lineNumber) {
                        let isFolded = foldedStartLines.contains(lineNumber)
                        let chevronRect = NSRect(x: bounds.width - chevronBand, y: y, width: 14 * mag, height: scaledH)
                        foldHitRects.append((lineNumber, chevronRect))
                        drawFoldChevron(in: chevronRect, folded: isFolded)
                    }
                }
            }

            let nextIndex = NSMaxRange(lineRange)
            if nextIndex <= charIndex { break }
            charIndex = nextIndex
            lineNumber += 1

            if charIndex == nsString.length && nsString.length > 0 && nsString.character(at: nsString.length - 1) == 10 {
                let extraRect = layoutManager.extraLineFragmentRect
                if extraRect.height > 0 {
                    let y = (extraRect.minY + textOriginY - visibleRect.minY) * mag
                    let scaledH = extraRect.height * mag
                    let isActive = activeLineNumbers.contains(lineNumber)
                    if isActive {
                        theme.currentLineNS.withAlphaComponent(0.7).setFill()
                        NSRect(x: 0, y: y, width: bounds.width - 1, height: scaledH).fill()
                    }
                    let numStr = "\(lineNumber)" as NSString
                    let attrs = isActive ? activeAttrs : normalAttrs
                    let size = numStr.size(withAttributes: attrs)
                    numStr.draw(at: NSPoint(x: bounds.width - size.width - 18 * mag, y: y + (scaledH - size.height) / 2.0), withAttributes: attrs)
                }
                break
            }
        }
    }

    private func drawGitMarker(status: GitLineStatus, y: CGFloat, height: CGFloat) {
        switch status {
        case .added:
            NSColor(srgbRed: 0.30, green: 0.78, blue: 0.45, alpha: 0.9).setFill()
            NSRect(x: 2, y: y + 1, width: 2.5, height: max(2, height - 2)).fill()
        case .modified:
            NSColor(srgbRed: 0.25, green: 0.62, blue: 0.98, alpha: 0.9).setFill()
            NSRect(x: 2, y: y + 1, width: 2.5, height: max(2, height - 2)).fill()
        case .deleted:
            NSColor(srgbRed: 0.94, green: 0.36, blue: 0.36, alpha: 0.95).setFill()
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: 2, y: y + height - 3))
            tri.line(to: NSPoint(x: 7, y: y + height))
            tri.line(to: NSPoint(x: 2, y: y + height + 3))
            tri.close()
            tri.fill()
        }
    }

    private func drawFoldChevron(in rect: NSRect, folded: Bool) {
        let cx = rect.midX
        let cy = rect.midY
        let path = NSBezierPath()
        if folded {
            path.move(to: NSPoint(x: cx - 2.5, y: cy - 3.5))
            path.line(to: NSPoint(x: cx + 2.5, y: cy))
            path.line(to: NSPoint(x: cx - 2.5, y: cy + 3.5))
        } else {
            path.move(to: NSPoint(x: cx - 3.5, y: cy - 2))
            path.line(to: NSPoint(x: cx, y: cy + 2.5))
            path.line(to: NSPoint(x: cx + 3.5, y: cy - 2))
        }
        let color = folded ? NSColor(hex: theme.accentHex) : theme.gutterTextNS.withAlphaComponent(0.75)
        color.setStroke()
        path.lineWidth = 1.3
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}
