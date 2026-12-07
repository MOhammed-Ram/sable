import AppKit

/// High-performance AppKit NSTextView subclass with Sublime Text-style multi-cursor editing,
/// syntax highlighting, current-line highlight, bracket matching, and search match highlights.
public final class CodeTextView: NSTextView, NSLayoutManagerDelegate {
    public var theme: EditorTheme = .nativeDark {
        didSet { applyTheme() }
    }
    public var language: SyntaxLanguage = .plainText {
        didSet { scheduleSyntaxHighlight(immediate: true) }
    }
    public var editorFontName: String = "SF Mono" {
        didSet { applyFontAndParagraph() }
    }
    public var editorFontSize: CGFloat = 13.5 {
        didSet { applyFontAndParagraph() }
    }
    public var lineHeightMultiple: CGFloat = 1.26 {
        didSet { applyFontAndParagraph() }
    }
    public var showIndentGuides: Bool = true {
        didSet { needsDisplay = true }
    }
    public var showInvisibles: Bool = false {
        didSet { needsDisplay = true }
    }
    public var isLargeFileMode: Bool = false {
        didSet {
            if isLargeFileMode {
                currentTokens = []
                foldableRegions = []
                foldedStartLines.removeAll()
            }
        }
    }
    public var enableAutocomplete: Bool = true
    public var extraOpenDocumentsTextProvider: (() -> [String])?
    public var onToggleBookmarkAtLine: ((Int) -> Void)?
    public var tabWidth: Int = 4 {
        didSet { applyFontAndParagraph() }
    }
    public var useSpaces: Bool = true

    public var findMatchRanges: [NSRange] = [] {
        didSet { needsDisplay = true }
    }
    public var activeFindMatchRange: NSRange? {
        didSet { needsDisplay = true }
    }

    public weak var gutterView: LineNumberGutterView?
    public weak var minimapView: MinimapView?

    public var onTextChange: ((String) -> Void)?
    public var onCursorTelemetryChange: ((_ line: Int, _ col: Int, _ cursorCount: Int, _ selectedChars: Int, _ selectedLines: Int) -> Void)?
    public var onFocusGained: (() -> Void)?
    public var onContextMenuAction: ((EditorContextMenuAction) -> Void)?
    public var documentFileURL: URL?

    public enum EditorContextMenuAction {
        case findSelection(String)
        case findSelectionInFiles(String)
        case gotoSymbol
        case commandPalette
        case runActiveFile
        case openFolderInTerminal
        case revealInFinder
        case copyFilePath
        case toggleBookmark
        case formatJSON
        case minifyJSON
        case sortLinesAsc
        case sortLinesDesc
        case removeDuplicateLines
        case joinLines
        case trimTrailingWhitespace
        case transformCase(TextCaseStyle)
        case stripRTF
        case base64Encode
        case base64Decode
        case urlEncode
        case urlDecode
        case insertUUID
        case insertTimestamp
    }

    private let completionPopup = CompletionPopupController()
    private var completionPrefixRange: NSRange = NSRange(location: NSNotFound, length: 0)

    public private(set) var cursors: [CursorSelection] = [CursorSelection(caret: 0)]
    public private(set) var cachedLineCount: Int = 1
    public private(set) var currentTokens: [SyntaxToken] = []
    public private(set) var foldableRegions: [FoldableRegion] = []
    public private(set) var foldedStartLines: Set<Int> = []

    private var highlightWorkItem: DispatchWorkItem?
    private var caretBlinkTimer: Timer?
    private var caretVisible: Bool = true
    private var isProgrammaticEdit: Bool = false

    private var editorFont: NSFont {
        if editorFontName == "SF Mono" {
            if let sfMono = NSFont(name: "SFMono-Regular", size: editorFontSize) {
                return sfMono
            }
            return NSFont.monospacedSystemFont(ofSize: editorFontSize, weight: .regular)
        }
        if let custom = NSFont(name: editorFontName, size: editorFontSize) {
            return custom
        }
        return NSFont.monospacedSystemFont(ofSize: editorFontSize, weight: .regular)
    }

    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        isEditable = true
        isSelectable = true
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        usesFindBar = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        drawsBackground = true
        textContainerInset = NSSize(width: 8, height: 10)
        layoutManager?.delegate = self
        completionPopup.onSelect = { [weak self] candidate in
            self?.acceptCompletionCandidate(candidate)
        }
        applyFontAndParagraph()
        applyTheme()
        startCaretBlinkTimer()
    }

    public override func resignFirstResponder() -> Bool {
        completionPopup.hide()
        return super.resignFirstResponder()
    }

    deinit {
        caretBlinkTimer?.invalidate()
    }

    private func startCaretBlinkTimer() {
        caretBlinkTimer?.invalidate()
        caretBlinkTimer = Timer.scheduledTimer(withTimeInterval: 0.52, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.cursors.count > 1 && self.window?.firstResponder === self {
                self.caretVisible.toggle()
                self.needsDisplay = true
            } else {
                self.caretVisible = true
            }
        }
    }

    private func resetCaretBlink() {
        caretVisible = true
    }

    public override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            resetCaretBlink()
            onFocusGained?()
            needsDisplay = true
        }
        return ok
    }

    // MARK: - Appearance & Content Loading

    public func applyTheme() {
        backgroundColor = theme.editorBackgroundNS
        insertionPointColor = theme.caretNS
        selectedTextAttributes = [
            .backgroundColor: theme.selectionNS
        ]
        gutterView?.theme = theme
        gutterView?.editorFont = editorFont
        scheduleSyntaxHighlight(immediate: true)
        needsDisplay = true
    }

    public func applyFontAndParagraph() {
        let font = editorFont
        self.font = font
        let paragraph = makeParagraphStyle()
        defaultParagraphStyle = paragraph
        typingAttributes = [
            .font: font,
            .foregroundColor: NSColor(hex: theme.syntax.text),
            .paragraphStyle: paragraph
        ]
        if let storage = textStorage, storage.length > 0 {
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttribute(.font, value: font, range: full)
            storage.addAttribute(.paragraphStyle, value: paragraph, range: full)
            storage.endEditing()
        }
        gutterView?.editorFont = font
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    private func makeParagraphStyle() -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: editorFont]).width
        p.defaultTabInterval = spaceWidth * CGFloat(max(1, tabWidth))
        p.tabStops = []
        p.lineHeightMultiple = lineHeightMultiple
        return p
    }

    public func loadDocumentText(_ text: String, language: SyntaxLanguage, resetCursor: Bool = true) {
        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }

        self.language = language
        if resetCursor {
            foldedStartLines.removeAll()
        }
        if self.string != text {
            self.string = text
        }
        recomputeLineCount()
        foldableRegions = CodeFoldingEngine.detectRegions(in: text, language: language)
        if resetCursor {
            cursors = [CursorSelection(caret: 0)]
            setSelectedRange(NSRange(location: 0, length: 0))
        } else {
            cursors = MultiCursorEngine.normalize(cursors, textLength: (text as NSString).length)
            if let first = cursors.first {
                setSelectedRange(first.nsRange)
            }
        }
        invalidateFoldingLayout()
        scheduleSyntaxHighlight(immediate: true)
        emitCursorTelemetry()
        gutterView?.updateRequiredWidth()
        gutterView?.needsDisplay = true
    }

    // MARK: - Non-Destructive Code Folding

    public var activeFoldedRegions: [FoldableRegion] {
        foldableRegions.filter { foldedStartLines.contains($0.startLine) }
    }

    public func toggleFold(atLine line: Int) {
        if foldedStartLines.contains(line) {
            foldedStartLines.remove(line)
        } else if foldableRegions.contains(where: { $0.startLine == line }) {
            foldedStartLines.insert(line)
        }
        invalidateFoldingLayout()
    }

    public func foldCurrentBlock() {
        let curLine = MultiCursorEngine.lineAndColumn(at: selectedRange().location, in: string).line
        // Find innermost foldable region containing curLine
        let containing = foldableRegions
            .filter { $0.startLine <= curLine && $0.endLine >= curLine && !foldedStartLines.contains($0.startLine) }
            .sorted { $0.startLine > $1.startLine }
        if let target = containing.first {
            foldedStartLines.insert(target.startLine)
            let targetOffset = MultiCursorEngine.offset(forLine: target.startLine, column: 1, in: string)
            applyCursors([CursorSelection(caret: targetOffset)], scrollToLast: false)
            invalidateFoldingLayout()
        }
    }

    public func unfoldCurrentBlock() {
        let curLine = MultiCursorEngine.lineAndColumn(at: selectedRange().location, in: string).line
        let matching = foldableRegions
            .filter { foldedStartLines.contains($0.startLine) && $0.startLine <= curLine && $0.endLine >= curLine }
            .sorted { $0.startLine > $1.startLine }
        if let target = matching.first {
            foldedStartLines.remove(target.startLine)
            invalidateFoldingLayout()
        }
    }

    public func unfoldAllBlocks() {
        guard !foldedStartLines.isEmpty else { return }
        foldedStartLines.removeAll()
        invalidateFoldingLayout()
    }

    private func invalidateFoldingLayout() {
        guard let lm = layoutManager, let storage = textStorage else { return }
        let full = NSRange(location: 0, length: storage.length)
        if full.length > 0 {
            lm.invalidateGlyphs(forCharacterRange: full, changeInLength: 0, actualCharacterRange: nil)
            lm.invalidateLayout(forCharacterRange: full, actualCharacterRange: nil)
            if let tc = textContainer {
                lm.ensureLayout(for: tc)
            }
        }
        enclosingScrollView?.superview?.needsLayout = true
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    public func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard !foldedStartLines.isEmpty else { return 0 }
        let hiddenRanges = activeFoldedRegions.map(\.hiddenCharRange)
        guard !hiddenRanges.isEmpty else { return 0 }

        let count = glyphRange.length
        var modified = false
        var newProps = Array(UnsafeBufferPointer(start: props, count: count))

        for i in 0..<count {
            let charIdx = charIndexes[i]
            for r in hiddenRanges {
                if charIdx >= r.location && charIdx < NSMaxRange(r) {
                    newProps[i] = .null
                    modified = true
                    break
                }
            }
        }

        if modified {
            layoutManager.setGlyphs(glyphs, properties: &newProps, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
            return count
        }
        return 0
    }

    public func applyTextTransform(_ transform: (String) -> String) {
        let sel = selectedRange()
        let ns = string as NSString
        if sel.length > 0 && cursors.count <= 1 {
            let slice = ns.substring(with: sel)
            let transformed = transform(slice)
            guard transformed != slice else { return }
            if shouldChangeText(in: sel, replacementString: transformed) {
                textStorage?.replaceCharacters(in: sel, with: transformed)
                didChangeText()
                setSelectedRange(NSRange(location: sel.location, length: (transformed as NSString).length))
            }
        } else {
            let transformed = transform(string)
            guard transformed != string else { return }
            let full = NSRange(location: 0, length: ns.length)
            if shouldChangeText(in: full, replacementString: transformed) {
                textStorage?.replaceCharacters(in: full, with: transformed)
                didChangeText()
            }
        }
    }

    public func navigateTo(line: Int, column: Int = 1, selectRange: NSRange? = nil) {
        let ns = string as NSString
        let targetRange: NSRange
        if let selectRange, selectRange.location + selectRange.length <= ns.length {
            targetRange = selectRange
        } else {
            let offset = MultiCursorEngine.offset(forLine: line, column: column, in: string)
            targetRange = NSRange(location: offset, length: 0)
        }
        cursors = [CursorSelection(range: targetRange)]
        setSelectedRange(targetRange)
        scrollRangeToVisible(targetRange)
        showFindIndicator(for: targetRange)
        emitCursorTelemetry()
        needsDisplay = true
    }

    // MARK: - Syntax Highlighting

    public func scheduleSyntaxHighlight(immediate: Bool = false) {
        highlightWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.performSyntaxHighlight()
        }
        highlightWorkItem = work
        if immediate {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.035, execute: work)
        }
    }

    private func performSyntaxHighlight() {
        guard let storage = textStorage else { return }
        let text = string
        let length = storage.length
        let font = editorFont
        let paragraph = makeParagraphStyle()
        let palette = theme.syntax
        let baseColor = NSColor(hex: palette.text)

        let full = NSRange(location: 0, length: length)

        // Large File Fast Path (> 1.5 MB): skip regex tokenization & minimap rebuilds for instant performance
        if isLargeFileMode || text.utf8.count >= EditorDocument.largeFileThresholdBytes {
            currentTokens = []
            foldableRegions = []
            storage.beginEditing()
            if length > 0 {
                storage.addAttributes([
                    .font: font,
                    .foregroundColor: baseColor,
                    .paragraphStyle: paragraph
                ], range: full)
            }
            storage.endEditing()
            typingAttributes = [
                .font: font,
                .foregroundColor: baseColor,
                .paragraphStyle: paragraph
            ]
            gutterView?.updateRequiredWidth()
            gutterView?.needsDisplay = true
            needsDisplay = true
            return
        }

        let tokens = SyntaxHighlighter.shared.tokenize(text, language: language)
        currentTokens = tokens

        storage.beginEditing()
        if length > 0 {
            storage.addAttributes([
                .font: font,
                .foregroundColor: baseColor,
                .paragraphStyle: paragraph
            ], range: full)

            for token in tokens {
                if token.range.location + token.range.length <= length {
                    let color = SyntaxHighlighter.shared.color(for: token.kind, palette: palette)
                    storage.addAttribute(.foregroundColor, value: color, range: token.range)
                }
            }
        }
        storage.endEditing()

        typingAttributes = [
            .font: font,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraph
        ]

        minimapView?.rebuild(from: text, tokens: tokens, theme: theme)
        foldableRegions = CodeFoldingEngine.detectRegions(in: text, language: language)
        if let layoutManager, let textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }
        enclosingScrollView?.superview?.needsLayout = true
        gutterView?.updateRequiredWidth()
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    public func insertLiteralAtCursors(_ text: String) {
        if cursors.count > 1 {
            let res = MultiCursorEngine.insertText(text, in: string, cursors: cursors)
            commitEngineEdit(res)
        } else {
            super.insertText(text, replacementRange: selectedRange())
        }
    }

    public func triggerCompletionPopup(explicit: Bool = false) {
        guard enableAutocomplete, !isLargeFileMode, cursors.count <= 1, let window else {
            completionPopup.hide()
            return
        }
        let sel = selectedRange()
        guard sel.length == 0 else {
            completionPopup.hide()
            return
        }
        let ns = string as NSString
        let pos = min(sel.location, ns.length)

        // Scan backwards for identifier prefix
        var start = pos
        while start > 0 {
            let ch = ns.character(at: start - 1)
            if ch == 95 || (UnicodeScalar(ch).map { CharacterSet.alphanumerics.contains($0) } ?? false) {
                start -= 1
            } else {
                break
            }
        }
        let prefixRange = NSRange(location: start, length: pos - start)
        let prefix = ns.substring(with: prefixRange)

        guard (explicit && prefix.count >= 1) || prefix.count >= 2 else {
            completionPopup.hide()
            return
        }

        let extraTexts = extraOpenDocumentsTextProvider?() ?? []
        let candidates = CompletionEngine.suggestions(
            prefix: prefix,
            in: string,
            extraDocumentsText: extraTexts,
            language: language
        )
        guard !candidates.isEmpty else {
            completionPopup.hide()
            return
        }

        completionPrefixRange = prefixRange
        let screenRect = firstRect(forCharacterRange: NSRange(location: pos, length: 0), actualRange: nil)
        completionPopup.show(items: candidates, belowScreenRect: screenRect, parentWindow: window, theme: theme)
    }

    private func acceptCompletionCandidate(_ candidate: CompletionCandidate) {
        let ns = string as NSString
        guard completionPrefixRange.location != NSNotFound,
              completionPrefixRange.location + completionPrefixRange.length <= ns.length else {
            return
        }
        if shouldChangeText(in: completionPrefixRange, replacementString: candidate.insertionText) {
            textStorage?.replaceCharacters(in: completionPrefixRange, with: candidate.insertionText)
            didChangeText()
            let newCaret = completionPrefixRange.location + (candidate.insertionText as NSString).length
            setSelectedRange(NSRange(location: newCaret, length: 0))
        }
        completionPrefixRange = NSRange(location: NSNotFound, length: 0)
    }

    // MARK: - Multi-Cursor Public Actions

    public func selectNextOccurrence() {
        let updated = MultiCursorEngine.selectNextOccurrence(in: string, cursors: currentEffectiveCursors())
        applyCursors(updated, scrollToLast: true)
    }

    public func selectAllOccurrences() {
        let updated = MultiCursorEngine.selectAllOccurrences(in: string, cursors: currentEffectiveCursors())
        applyCursors(updated, scrollToLast: false)
    }

    public func splitSelectionIntoLines() {
        let updated = MultiCursorEngine.splitSelectionIntoLines(in: string, cursors: currentEffectiveCursors())
        applyCursors(updated, scrollToLast: false)
    }

    public func addCursorAbove() {
        let updated = MultiCursorEngine.addCursorVertically(in: string, cursors: currentEffectiveCursors(), deltaLines: -1)
        applyCursors(updated, scrollToLast: false)
    }

    public func addCursorBelow() {
        let updated = MultiCursorEngine.addCursorVertically(in: string, cursors: currentEffectiveCursors(), deltaLines: 1)
        applyCursors(updated, scrollToLast: true)
    }

    public func collapseToPrimaryCursor() {
        guard let first = cursors.first else { return }
        applyCursors([CursorSelection(caret: first.head)], scrollToLast: false)
    }

    public func duplicateCurrentLines() {
        let res = MultiCursorEngine.duplicateLines(in: string, cursors: currentEffectiveCursors())
        commitEngineEdit(res)
    }

    public func toggleCommentOnCurrentLines() {
        let prefix = language.lineCommentPrefix ?? "//"
        let res = MultiCursorEngine.toggleComment(in: string, cursors: currentEffectiveCursors(), prefix: prefix)
        commitEngineEdit(res)
    }

    public func moveCurrentLineUp() {
        let res = MultiCursorEngine.moveLines(in: string, cursors: currentEffectiveCursors(), up: true)
        commitEngineEdit(res)
    }

    public func moveCurrentLineDown() {
        let res = MultiCursorEngine.moveLines(in: string, cursors: currentEffectiveCursors(), up: false)
        commitEngineEdit(res)
    }

    private func currentEffectiveCursors() -> [CursorSelection] {
        if cursors.count > 1 {
            return cursors
        }
        return [CursorSelection(range: selectedRange())]
    }

    private func applyCursors(_ newCursors: [CursorSelection], scrollToLast: Bool) {
        let normalized = MultiCursorEngine.normalize(newCursors, textLength: (string as NSString).length)
        cursors = normalized
        if let primary = normalized.first {
            setSelectedRange(primary.nsRange)
        }
        if scrollToLast, let last = normalized.last {
            scrollRangeToVisible(last.nsRange)
        }
        resetCaretBlink()
        emitCursorTelemetry()
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    private func commitEngineEdit(_ result: MultiCursorEditResult) {
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        guard shouldChangeText(in: fullRange, replacementString: result.text) else { return }
        isProgrammaticEdit = true
        textStorage?.replaceCharacters(in: fullRange, with: result.text)
        didChangeText()
        isProgrammaticEdit = false

        cursors = result.cursors
        if let primary = result.cursors.first {
            setSelectedRange(primary.nsRange)
        }
        recomputeLineCount()
        onTextChange?(string)
        scheduleSyntaxHighlight()
        resetCaretBlink()
        emitCursorTelemetry()
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    // MARK: - Mouse & Keyboard Handling

    public override func mouseDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.option) || flags.contains(.command) {
            let point = convert(event.locationInWindow, from: nil)
            let charIndex = characterIndexForInsertion(at: point)
            let updated = MultiCursorEngine.toggleCursor(at: charIndex, in: string, cursors: currentEffectiveCursors())
            window?.makeFirstResponder(self)
            applyCursors(updated, scrollToLast: false)
            return
        }

        // Standard click collapses multi-cursor back to single cursor
        completionPopup.hide()
        cursors = [CursorSelection(range: selectedRange())]
        super.mouseDown(with: event)
        cursors = [CursorSelection(range: selectedRange())]
        emitCursorTelemetry()
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    public override func setSelectedRange(_ charRange: NSRange, affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelectingFlag)
        if cursors.count <= 1 && !isProgrammaticEdit {
            cursors = [CursorSelection(range: charRange)]
        }
        emitCursorTelemetry()
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    public override func didChangeText() {
        super.didChangeText()
        guard !isProgrammaticEdit else { return }
        recomputeLineCount()
        if cursors.count <= 1 {
            cursors = [CursorSelection(range: selectedRange())]
        }
        onTextChange?(string)
        scheduleSyntaxHighlight()
        emitCursorTelemetry()
        gutterView?.needsDisplay = true
        needsDisplay = true
    }

    public override func insertText(_ string: Any, replacementRange: NSRange) {
        let inserted: String
        if let s = string as? String {
            inserted = s
        } else if let attr = string as? NSAttributedString {
            inserted = attr.string
        } else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }

        if cursors.count > 1 {
            let res = MultiCursorEngine.insertText(inserted, in: self.string, cursors: cursors)
            commitEngineEdit(res)
            return
        }

        // Auto-close brackets & quotes for crisp coding feel
        let pairs: [String: String] = ["(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'", "`": "`"]
        if let closing = pairs[inserted], selectedRange().length == 0 {
            let curLoc = selectedRange().location
            let ns = self.string as NSString
            // Skip over existing closing quote if typing it directly
            if (inserted == "\"" || inserted == "'" || inserted == "`") && curLoc < ns.length {
                let nextChar = ns.substring(with: NSRange(location: curLoc, length: 1))
                if nextChar == inserted {
                    setSelectedRange(NSRange(location: curLoc + 1, length: 0))
                    return
                }
            }
            super.insertText(inserted + closing, replacementRange: replacementRange)
            setSelectedRange(NSRange(location: curLoc + 1, length: 0))
            return
        }

        super.insertText(string, replacementRange: replacementRange)

        // Show autocomplete popup after typing identifier chars
        if inserted.count == 1, let scalar = inserted.unicodeScalars.first,
           CharacterSet.alphanumerics.contains(scalar) || scalar == "_" {
            triggerCompletionPopup(explicit: false)
        } else {
            completionPopup.hide()
        }
    }

    public override func insertNewline(_ sender: Any?) {
        if cursors.count > 1 {
            let res = MultiCursorEngine.insertText("\n", in: string, cursors: cursors)
            commitEngineEdit(res)
            return
        }

        // Auto-indent matching current line (+ extra indent after '{' or ':')
        let ns = string as NSString
        let sel = selectedRange()
        let lineRange = ns.lineRange(for: NSRange(location: min(sel.location, ns.length), length: 0))
        let lineBeforeCaret = ns.substring(with: NSRange(location: lineRange.location, length: max(0, sel.location - lineRange.location)))
        let indent = String(lineBeforeCaret.prefix(while: { $0 == " " || $0 == "\t" }))
        let trimmedBefore = lineBeforeCaret.trimmingCharacters(in: .whitespaces)
        let extraIndent = (trimmedBefore.hasSuffix("{") || trimmedBefore.hasSuffix(":"))
            ? (useSpaces ? String(repeating: " ", count: tabWidth) : "\t")
            : ""

        super.insertText("\n" + indent + extraIndent, replacementRange: sel)
    }

    public override func insertTab(_ sender: Any?) {
        let indentUnit = useSpaces ? String(repeating: " ", count: tabWidth) : "\t"
        if cursors.count > 1 {
            let res = MultiCursorEngine.insertText(indentUnit, in: string, cursors: cursors)
            commitEngineEdit(res)
            return
        }
        super.insertText(indentUnit, replacementRange: selectedRange())
    }

    public override func deleteBackward(_ sender: Any?) {
        if cursors.count > 1 {
            let res = MultiCursorEngine.deleteBackward(in: string, cursors: cursors)
            commitEngineEdit(res)
            return
        }
        super.deleteBackward(sender)
    }

    public override func deleteForward(_ sender: Any?) {
        if cursors.count > 1 {
            let res = MultiCursorEngine.deleteForward(in: string, cursors: cursors)
            commitEngineEdit(res)
            return
        }
        super.deleteForward(sender)
    }

    public override func cancelOperation(_ sender: Any?) {
        if cursors.count > 1 {
            collapseToPrimaryCursor()
        } else {
            super.cancelOperation(sender)
        }
    }

    public override func copy(_ sender: Any?) {
        if cursors.count > 1 {
            let ns = string as NSString
            let pieces = cursors.map { cur -> String in
                if !cur.isEmpty {
                    return ns.substring(with: cur.nsRange)
                }
                let lr = ns.lineRange(for: NSRange(location: cur.head, length: 0))
                return ns.substring(with: lr).trimmingCharacters(in: .newlines)
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(pieces.joined(separator: "\n"), forType: .string)
            return
        }
        super.copy(sender)
    }

    public override func paste(_ sender: Any?) {
        if cursors.count > 1, let clip = NSPasteboard.general.string(forType: .string) {
            let res = MultiCursorEngine.insertText(clip, in: string, cursors: cursors)
            commitEngineEdit(res)
            return
        }
        super.paste(sender)
    }

    public override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Ctrl+Space triggers autocomplete explicitly
        if flags.contains(.control) && event.keyCode == 49 {
            triggerCompletionPopup(explicit: true)
            return
        }

        // Route navigation & acceptance when autocomplete popup is open
        if completionPopup.isVisible {
            switch event.keyCode {
            case 126: // Up
                completionPopup.moveSelection(delta: -1)
                return
            case 125: // Down
                completionPopup.moveSelection(delta: 1)
                return
            case 48, 36, 76: // Tab or Enter
                if completionPopup.acceptSelected() { return }
            case 53: // Escape
                completionPopup.hide()
                return
            default:
                break
            }
        }

        // Ctrl+Shift+Up / Down adds cursors vertically
        if flags.contains([.control, .shift]) {
            if event.keyCode == 126 { // Up
                addCursorAbove()
                return
            } else if event.keyCode == 125 { // Down
                addCursorBelow()
                return
            }
        }

        // Ctrl+Cmd+Up / Down moves active line
        if flags.contains([.control, .command]) {
            if event.keyCode == 126 {
                moveCurrentLineUp()
                return
            } else if event.keyCode == 125 {
                moveCurrentLineDown()
                return
            }
        }

        // Multi-cursor arrow movement
        if cursors.count > 1 {
            let extending = flags.contains(.shift)
            switch event.keyCode {
            case 123: // Left
                let dir: CursorMoveDirection = flags.contains(.command) ? .lineStart : (flags.contains(.option) ? .wordLeft : .left)
                applyCursors(MultiCursorEngine.moveCursors(dir, extendingSelection: extending, in: string, cursors: cursors), scrollToLast: false)
                return
            case 124: // Right
                let dir: CursorMoveDirection = flags.contains(.command) ? .lineEnd : (flags.contains(.option) ? .wordRight : .right)
                applyCursors(MultiCursorEngine.moveCursors(dir, extendingSelection: extending, in: string, cursors: cursors), scrollToLast: false)
                return
            case 126: // Up
                applyCursors(MultiCursorEngine.moveCursors(.up, extendingSelection: extending, in: string, cursors: cursors), scrollToLast: false)
                return
            case 125: // Down
                applyCursors(MultiCursorEngine.moveCursors(.down, extendingSelection: extending, in: string, cursors: cursors), scrollToLast: false)
                return
            case 53: // Escape
                collapseToPrimaryCursor()
                return
            default:
                break
            }
        }

        super.keyDown(with: event)
    }

    // MARK: - Custom Background & Multi-Cursor Drawing

    public override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)

        guard let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let ns = string as NSString

        // 1. Highlight active line(s)
        let activeCursors = currentEffectiveCursors()
        var highlightedLineStarts = Set<Int>()
        theme.currentLineNS.setFill()
        for cur in activeCursors {
            let safeLoc = min(cur.head, ns.length)
            let lr = ns.lineRange(for: NSRange(location: safeLoc, length: 0))
            guard highlightedLineStarts.insert(lr.location).inserted else { continue }
            let lineRect: NSRect
            if lr.location < ns.length {
                let gIdx = layoutManager.glyphIndexForCharacter(at: lr.location)
                lineRect = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
            } else {
                lineRect = layoutManager.extraLineFragmentRect
            }
            if lineRect.height > 0 {
                NSRect(x: 0, y: lineRect.minY + origin.y, width: bounds.width, height: lineRect.height).fill()
            }
        }

        // 2. Highlight matching brackets
        if let pair = matchingBracketPair(in: ns, caretOffset: activeCursors.first?.head ?? 0) {
            theme.bracketMatchNS.setFill()
            for idx in [pair.0, pair.1] {
                let gRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: idx, length: 1), actualCharacterRange: nil)
                var br = layoutManager.boundingRect(forGlyphRange: gRange, in: textContainer)
                br.origin.x += origin.x
                br.origin.y += origin.y
                NSBezierPath(roundedRect: br, xRadius: 2, yRadius: 2).fill()
            }
        }

        // 3. Highlight Find matches
        if !findMatchRanges.isEmpty {
            for r in findMatchRanges where r.location + r.length <= ns.length {
                let isActive = (r == activeFindMatchRange)
                let color = isActive ? theme.activeFindMatchNS : theme.findMatchNS
                color.setFill()
                let gRange = layoutManager.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
                var mr = layoutManager.boundingRect(forGlyphRange: gRange, in: textContainer)
                mr.origin.x += origin.x
                mr.origin.y += origin.y
                NSBezierPath(roundedRect: mr, xRadius: 2, yRadius: 2).fill()
            }
        }

        // 4. Multi-cursor selection highlights (draw for cursors 1..N; primary is drawn natively unless multi)
        if cursors.count > 1 {
            theme.selectionNS.setFill()
            for cur in cursors where !cur.isEmpty && cur.upper <= ns.length {
                let gRange = layoutManager.glyphRange(forCharacterRange: cur.nsRange, actualCharacterRange: nil)
                layoutManager.enumerateEnclosingRects(
                    forGlyphRange: gRange,
                    withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                    in: textContainer
                ) { selRect, _ in
                    var adjusted = selRect
                    adjusted.origin.x += origin.x
                    adjusted.origin.y += origin.y
                    adjusted.fill()
                }
            }
        }

        // 5. Indent guides (subtle vertical hairlines at each tab stop)
        if showIndentGuides && ns.length > 0 {
            drawIndentGuides(in: rect, ns: ns, layoutManager: layoutManager, textContainer: textContainer, origin: origin)
        }
    }

    private func drawIndentGuides(
        in dirtyRect: NSRect,
        ns: NSString,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        origin: NSPoint
    ) {
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: editorFont]).width
        let indentUnitWidth = spaceWidth * CGFloat(max(1, tabWidth))
        guard indentUnitWidth > 2 else { return }

        let visibleRect = NSRect(
            x: 0,
            y: max(0, dirtyRect.minY - origin.y),
            width: max(1, bounds.width),
            height: max(1, dirtyRect.height + origin.y * 2)
        )
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        let guideColor = theme.borderNS.withAlphaComponent(theme.isDark ? 0.55 : 0.45)
        guideColor.setFill()

        var pos = charRange.location
        if pos > 0 && pos < ns.length {
            pos = ns.lineRange(for: NSRange(location: pos, length: 0)).location
        }
        let maxChar = NSMaxRange(charRange)
        while pos < maxChar && pos < ns.length {
            let lr = ns.lineRange(for: NSRange(location: pos, length: 0))
            var spaces = 0
            var idx = lr.location
            let end = lr.location + lr.length
            while idx < end {
                let c = ns.character(at: idx)
                if c == 32 { spaces += 1 }
                else if c == 9 { spaces += tabWidth }
                else { break }
                idx += 1
            }

            let levels = spaces / max(1, tabWidth)
            if levels > 0 {
                let gIdx = layoutManager.glyphIndexForCharacter(at: lr.location)
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
                if lineRect.height > 0 {
                    for level in 1...levels {
                        let x = floor(origin.x + CGFloat(level - 1) * indentUnitWidth + 0.5)
                        NSRect(x: x, y: lineRect.minY + origin.y, width: 1, height: lineRect.height).fill()
                    }
                }
            }

            let next = lr.location + lr.length
            if next <= pos { break }
            pos = next
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        guard let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let ns = string as NSString

        // Draw subtle whitespace invisibles if enabled
        if showInvisibles && ns.length > 0 {
            drawInvisibleCharacters(in: dirtyRect, ns: ns, layoutManager: layoutManager, textContainer: textContainer, origin: origin)
        }

        // Draw fold pills (`··· N lines`) at the end of folded lines
        if !foldedStartLines.isEmpty {
            drawFoldPills(ns: ns, layoutManager: layoutManager, textContainer: textContainer, origin: origin)
        }

        // Draw crisp carets for all secondary cursors (and primary when multi-cursor is active)
        guard cursors.count > 1, caretVisible, window?.firstResponder === self else { return }

        theme.caretNS.setFill()
        for cur in cursors {
            let caretRect = caretRectForOffset(cur.head, ns: ns, layoutManager: layoutManager, textContainer: textContainer, origin: origin)
            caretRect.fill()
        }
    }

    private func drawInvisibleCharacters(
        in dirtyRect: NSRect,
        ns: NSString,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        origin: NSPoint
    ) {
        let visibleRect = NSRect(
            x: 0,
            y: max(0, dirtyRect.minY - origin.y),
            width: max(1, bounds.width),
            height: max(1, dirtyRect.height + origin.y * 2)
        )
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: editorFont,
            .foregroundColor: theme.gutterTextNS.withAlphaComponent(0.5)
        ]

        let maxIdx = min(ns.length, NSMaxRange(charRange))
        var i = charRange.location
        while i < maxIdx {
            let ch = ns.character(at: i)
            if ch == 32 || ch == 9 {
                let gIdx = layoutManager.glyphIndexForCharacter(at: i)
                if gIdx < layoutManager.numberOfGlyphs && layoutManager.propertyForGlyph(at: gIdx) != .null {
                    let lineRect = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
                    let loc = layoutManager.location(forGlyphAt: gIdx)
                    let symbol: NSString = ch == 32 ? "·" : "→"
                    symbol.draw(at: NSPoint(x: origin.x + lineRect.minX + loc.x, y: origin.y + lineRect.minY), withAttributes: attrs)
                }
            }
            i += 1
        }
    }

    private func drawFoldPills(
        ns: NSString,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        origin: NSPoint
    ) {
        let pillFont = NSFont.monospacedSystemFont(ofSize: max(10, editorFontSize - 2), weight: .medium)
        let pillAttrs: [NSAttributedString.Key: Any] = [
            .font: pillFont,
            .foregroundColor: NSColor(hex: theme.accentHex)
        ]
        for region in activeFoldedRegions {
            let charPos = max(0, min(region.hiddenCharRange.location - 1, ns.length - 1))
            let gIdx = layoutManager.glyphIndexForCharacter(at: charPos)
            guard gIdx < layoutManager.numberOfGlyphs else { continue }
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
            let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: gIdx, length: 1), in: textContainer)
            let label = " ··· \(region.foldedLineCount) lines " as NSString
            let size = label.size(withAttributes: pillAttrs)
            let pillRect = NSRect(
                x: origin.x + glyphRect.maxX + 6,
                y: origin.y + lineRect.minY + (lineRect.height - size.height) / 2.0,
                width: size.width + 6,
                height: size.height + 2
            )
            NSColor(hex: theme.accentHex, alpha: 0.16).setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 4, yRadius: 4).fill()
            label.draw(at: NSPoint(x: pillRect.minX + 3, y: pillRect.minY + 1), withAttributes: pillAttrs)
        }
    }

    private func caretRectForOffset(
        _ offset: Int,
        ns: NSString,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        origin: NSPoint
    ) -> NSRect {
        let clamped = max(0, min(offset, ns.length))
        if ns.length == 0 {
            let h = editorFont.ascender - editorFont.descender + 3
            return NSRect(x: origin.x, y: origin.y, width: 2, height: h)
        }
        if clamped < ns.length {
            let gIdx = layoutManager.glyphIndexForCharacter(at: clamped)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
            let loc = layoutManager.location(forGlyphAt: gIdx)
            return NSRect(x: origin.x + lineRect.minX + loc.x, y: origin.y + lineRect.minY, width: 2, height: lineRect.height)
        } else {
            let lastChar = ns.character(at: ns.length - 1)
            if lastChar == 10 {
                let extra = layoutManager.extraLineFragmentRect
                return NSRect(x: origin.x + extra.minX, y: origin.y + extra.minY, width: 2, height: max(14, extra.height))
            }
            let gIdx = layoutManager.glyphIndexForCharacter(at: ns.length - 1)
            let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: gIdx, length: 1), in: textContainer)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
            return NSRect(x: origin.x + glyphRect.maxX, y: origin.y + lineRect.minY, width: 2, height: lineRect.height)
        }
    }

    // MARK: - Custom Context Menu

    public override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(title: "Editor")
        menu.autoenablesItems = false

        let sel = selectedRange()
        let ns = string as NSString
        let hasSelection = sel.length > 0 && sel.location + sel.length <= ns.length
        let selectedSnippet: String = {
            guard hasSelection else { return "" }
            let raw = ns.substring(with: sel)
            return raw.contains("\n") ? "" : String(raw.prefix(80))
        }()

        func addItem(_ title: String, action: Selector, key: String = "", enabled: Bool = true, represented: Any? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.isEnabled = enabled
            item.representedObject = represented
            menu.addItem(item)
        }

        // Standard clipboard
        addItem("Cut", action: #selector(cut(_:)), enabled: hasSelection)
        addItem("Copy", action: #selector(copy(_:)), enabled: hasSelection || cursors.count > 1)
        addItem("Paste", action: #selector(paste(_:)), enabled: NSPasteboard.general.string(forType: .string) != nil)
        addItem("Select All", action: #selector(selectAll(_:)), enabled: ns.length > 0)

        menu.addItem(.separator())

        // Multi-cursor & search
        addItem("Quick Add Next Occurrence", action: #selector(ctxSelectNextOccurrence))
        addItem("Select All Occurrences", action: #selector(ctxSelectAllOccurrences))
        if !selectedSnippet.isEmpty {
            addItem("Find \"\(selectedSnippet)\"", action: #selector(ctxFindSelection), represented: selectedSnippet)
            addItem("Find \"\(selectedSnippet)\" in Files…", action: #selector(ctxFindSelectionInFiles), represented: selectedSnippet)
        }
        addItem("Goto Symbol…", action: #selector(ctxGotoSymbol))

        menu.addItem(.separator())

        // Code editing
        addItem("Toggle Line Comment", action: #selector(ctxToggleComment))
        addItem("Duplicate Line / Selection", action: #selector(ctxDuplicateLine))
        addItem("Join Lines", action: #selector(ctxJoinLines))
        addItem("Toggle Bookmark", action: #selector(ctxToggleBookmark))

        // Transform submenu
        let transformMenu = NSMenu(title: "Transform")
        let transformItems: [(String, EditorContextMenuAction)] = [
            ("Format JSON (Pretty)", .formatJSON),
            ("Minify JSON", .minifyJSON),
            ("Sort Lines (A → Z)", .sortLinesAsc),
            ("Sort Lines (Z → A)", .sortLinesDesc),
            ("Remove Duplicate Lines", .removeDuplicateLines),
            ("Trim Trailing Whitespace", .trimTrailingWhitespace),
            ("Base64 Encode", .base64Encode),
            ("Base64 Decode", .base64Decode),
            ("URL Encode", .urlEncode),
            ("URL Decode", .urlDecode),
            ("Insert UUID", .insertUUID),
            ("Insert ISO Timestamp", .insertTimestamp)
        ]
        for (idx, pair) in transformItems.enumerated() {
            if idx == 2 || idx == 6 || idx == 10 { transformMenu.addItem(.separator()) }
            let item = NSMenuItem(title: pair.0, action: #selector(ctxDispatchAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = pair.1
            transformMenu.addItem(item)
        }
        if string.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{\\rtf") {
            let rtfItem = NSMenuItem(title: "Convert RTF to Plain Text", action: #selector(ctxDispatchAction(_:)), keyEquivalent: "")
            rtfItem.target = self
            rtfItem.representedObject = EditorContextMenuAction.stripRTF
            transformMenu.addItem(rtfItem)
        }
        transformMenu.addItem(.separator())
        for style in TextCaseStyle.allCases {
            let item = NSMenuItem(title: style.rawValue, action: #selector(ctxDispatchAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = EditorContextMenuAction.transformCase(style)
            transformMenu.addItem(item)
        }
        let transformParent = NSMenuItem(title: "Transform", action: nil, keyEquivalent: "")
        transformParent.submenu = transformMenu
        menu.addItem(transformParent)

        // Code Folding submenu
        let foldMenu = NSMenu(title: "Code Folding")
        let f1 = NSMenuItem(title: "Fold Block", action: #selector(ctxFoldBlock), keyEquivalent: "")
        f1.target = self
        let f2 = NSMenuItem(title: "Unfold Block", action: #selector(ctxUnfoldBlock), keyEquivalent: "")
        f2.target = self
        let f3 = NSMenuItem(title: "Unfold All", action: #selector(ctxUnfoldAll), keyEquivalent: "")
        f3.target = self
        foldMenu.addItem(f1)
        foldMenu.addItem(f2)
        foldMenu.addItem(f3)
        let foldParent = NSMenuItem(title: "Code Folding", action: nil, keyEquivalent: "")
        foldParent.submenu = foldMenu
        menu.addItem(foldParent)

        menu.addItem(.separator())

        // Run & File actions
        addItem("Run in Terminal", action: #selector(ctxRunActiveFile))
        if documentFileURL != nil {
            addItem("Open Folder in Terminal", action: #selector(ctxOpenFolderInTerminal))
            addItem("Reveal in Finder", action: #selector(ctxRevealInFinder))
            addItem("Copy File Path", action: #selector(ctxCopyFilePath))
        }

        menu.addItem(.separator())
        addItem("Command Palette…", action: #selector(ctxCommandPalette))

        return menu
    }

    @objc private func ctxSelectNextOccurrence() { selectNextOccurrence() }
    @objc private func ctxSelectAllOccurrences() { selectAllOccurrences() }
    @objc private func ctxToggleComment() { toggleCommentOnCurrentLines() }
    @objc private func ctxDuplicateLine() { duplicateCurrentLines() }
    @objc private func ctxToggleBookmark() { onContextMenuAction?(.toggleBookmark) }
    @objc private func ctxFoldBlock() { foldCurrentBlock() }
    @objc private func ctxUnfoldBlock() { unfoldCurrentBlock() }
    @objc private func ctxUnfoldAll() { unfoldAllBlocks() }
    @objc private func ctxJoinLines() { onContextMenuAction?(.joinLines) }
    @objc private func ctxGotoSymbol() { onContextMenuAction?(.gotoSymbol) }
    @objc private func ctxCommandPalette() { onContextMenuAction?(.commandPalette) }
    @objc private func ctxRunActiveFile() { onContextMenuAction?(.runActiveFile) }
    @objc private func ctxOpenFolderInTerminal() { onContextMenuAction?(.openFolderInTerminal) }
    @objc private func ctxRevealInFinder() { onContextMenuAction?(.revealInFinder) }
    @objc private func ctxCopyFilePath() { onContextMenuAction?(.copyFilePath) }

    @objc private func ctxFindSelection(_ sender: NSMenuItem) {
        if let q = sender.representedObject as? String {
            onContextMenuAction?(.findSelection(q))
        }
    }

    @objc private func ctxFindSelectionInFiles(_ sender: NSMenuItem) {
        if let q = sender.representedObject as? String {
            onContextMenuAction?(.findSelectionInFiles(q))
        }
    }

    @objc private func ctxDispatchAction(_ sender: NSMenuItem) {
        if let action = sender.representedObject as? EditorContextMenuAction {
            onContextMenuAction?(action)
        }
    }

    // MARK: - Telemetry & Utilities

    public func activeLineNumbers() -> Set<Int> {
        let active = currentEffectiveCursors()
        var set = Set<Int>()
        for cur in active {
            set.insert(MultiCursorEngine.lineAndColumn(at: cur.head, in: string).line)
        }
        return set
    }

    private func recomputeLineCount() {
        let ns = string as NSString
        var lines = 1
        for i in 0..<ns.length where ns.character(at: i) == 10 {
            lines += 1
        }
        cachedLineCount = lines
    }

    private func emitCursorTelemetry() {
        let active = currentEffectiveCursors()
        let primary = active.first ?? CursorSelection(caret: 0)
        let lc = MultiCursorEngine.lineAndColumn(at: primary.head, in: string)
        let totalSelectedChars = active.reduce(0) { $0 + $1.length }
        var selectedLines = 0
        if totalSelectedChars > 0 {
            let ns = string as NSString
            let slice = ns.substring(with: primary.nsRange)
            selectedLines = slice.components(separatedBy: "\n").count
        }
        onCursorTelemetryChange?(lc.line, lc.column, active.count, totalSelectedChars, selectedLines)
    }

    private func matchingBracketPair(in ns: NSString, caretOffset: Int) -> (Int, Int)? {
        guard ns.length > 0 else { return nil }
        let openers: [unichar: unichar] = [40: 41, 91: 93, 123: 125] // () [] {}
        let closers: [unichar: unichar] = [41: 40, 93: 91, 125: 123]

        let candidates = [caretOffset - 1, caretOffset].filter { $0 >= 0 && $0 < ns.length }
        for idx in candidates {
            let ch = ns.character(at: idx)
            if let close = openers[ch] {
                var depth = 0
                var i = idx + 1
                let limit = min(ns.length, idx + 8000)
                while i < limit {
                    let c = ns.character(at: i)
                    if c == ch { depth += 1 }
                    else if c == close {
                        if depth == 0 { return (idx, i) }
                        depth -= 1
                    }
                    i += 1
                }
            } else if let open = closers[ch] {
                var depth = 0
                var i = idx - 1
                let limit = max(0, idx - 8000)
                while i >= limit {
                    let c = ns.character(at: i)
                    if c == ch { depth += 1 }
                    else if c == open {
                        if depth == 0 { return (i, idx) }
                        depth -= 1
                    }
                    i -= 1
                }
            }
        }
        return nil
    }
}
