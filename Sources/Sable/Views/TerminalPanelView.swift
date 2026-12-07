import AppKit
import SwiftUI

public final class TerminalOutputTextView: NSTextView {
    public weak var session: TerminalSession?
    public var terminalFont: NSFont = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
    public var caretColor: NSColor = .systemBlue
    public var onClearShortcut: (() -> Void)?

    public override var acceptsFirstResponder: Bool { true }

    public override func keyDown(with event: NSEvent) {
        guard let session else { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Allow native Cmd shortcuts (Copy, Paste, Select All, Clear, etc.)
        if flags.contains(.command) {
            if let chars = event.charactersIgnoringModifiers?.lowercased() {
                switch chars {
                case "c":
                    if selectedRange().length > 0 {
                        copy(nil)
                        return
                    }
                case "v":
                    if let clip = NSPasteboard.general.string(forType: .string) {
                        session.sendText(clip)
                        return
                    }
                case "a":
                    selectAll(nil)
                    return
                case "k":
                    onClearShortcut?()
                    return
                default:
                    break
                }
            }
            // Let window/menu Cmd shortcuts bubble up (⌘B, ⌘P, ⌘S, etc.)
            nextResponder?.keyDown(with: event)
            return
        }

        // Ctrl+A..Z -> ASCII 0x01..0x1A (Ctrl+C = 0x03, Ctrl+D = 0x04, Ctrl+L = 0x0C)
        if flags.contains(.control), let chars = event.charactersIgnoringModifiers?.lowercased(), let scalar = chars.unicodeScalars.first {
            let v = scalar.value
            if v >= 97 && v <= 122 { // a..z
                session.sendBytes([UInt8(v - 96)])
                return
            }
            if v == 91 { // Ctrl+[ -> ESC
                session.sendBytes([0x1B])
                return
            }
        }

        switch event.keyCode {
        case 36, 76: // Return / Keypad Enter
            session.sendBytes([0x0D])
        case 51: // Backspace / Delete
            session.sendBytes([0x7F])
        case 117: // Forward Delete
            session.sendText("\u{1B}[3~")
        case 48: // Tab
            session.sendBytes([0x09])
        case 53: // Escape
            session.sendBytes([0x1B])
        case 126: // Up arrow
            session.sendText("\u{1B}[A")
        case 125: // Down arrow
            session.sendText("\u{1B}[B")
        case 124: // Right arrow
            session.sendText("\u{1B}[C")
        case 123: // Left arrow
            session.sendText("\u{1B}[D")
        case 115: // Home
            session.sendText("\u{1B}[H")
        case 119: // End
            session.sendText("\u{1B}[F")
        default:
            if let str = event.characters, !str.isEmpty {
                session.sendText(str)
            }
        }
    }

    public override func paste(_ sender: Any?) {
        if let clip = NSPasteboard.general.string(forType: .string) {
            session?.sendText(clip)
        }
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(title: "Terminal")
        menu.autoenablesItems = false

        let copyItem = NSMenuItem(title: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
        copyItem.target = self
        copyItem.isEnabled = selectedRange().length > 0
        menu.addItem(copyItem)

        let pasteItem = NSMenuItem(title: "Paste", action: #selector(paste(_:)), keyEquivalent: "")
        pasteItem.target = self
        pasteItem.isEnabled = NSPasteboard.general.string(forType: .string) != nil
        menu.addItem(pasteItem)

        let selectAllItem = NSMenuItem(title: "Select All", action: #selector(selectAll(_:)), keyEquivalent: "")
        selectAllItem.target = self
        menu.addItem(selectAllItem)

        menu.addItem(.separator())

        let clearItem = NSMenuItem(title: "Clear Terminal", action: #selector(ctxClearTerminal), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        let restartItem = NSMenuItem(title: "Restart Shell", action: #selector(ctxRestartShell), keyEquivalent: "")
        restartItem.target = self
        menu.addItem(restartItem)

        if session != nil {
            menu.addItem(.separator())
            let finderItem = NSMenuItem(title: "Reveal Working Folder in Finder", action: #selector(ctxRevealWorkingDir), keyEquivalent: "")
            finderItem.target = self
            menu.addItem(finderItem)
        }

        return menu
    }

    @objc private func ctxClearTerminal() {
        onClearShortcut?()
    }

    @objc private func ctxRestartShell() {
        Task { @MainActor in
            session?.restart()
        }
    }

    @objc private func ctxRevealWorkingDir() {
        Task { @MainActor in
            if let dir = session?.workingDirectory {
                NSWorkspace.shared.activateFileViewerSelecting([dir])
            }
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let session, window?.firstResponder === self else { return }
        guard let lm = layoutManager, let tc = textContainer else { return }

        // Draw subtle cursor block at end of current prompt/line
        let ns = string as NSString
        let targetOffset = caretOffset(for: session, in: ns)
        let origin = textContainerOrigin
        let charW = max(7, ("M" as NSString).size(withAttributes: [.font: terminalFont]).width)
        let lineH = max(14, terminalFont.ascender - terminalFont.descender + 3)

        let caretRect: NSRect
        if ns.length == 0 {
            caretRect = NSRect(x: origin.x, y: origin.y, width: charW, height: lineH)
        } else if targetOffset < ns.length {
            let gIdx = lm.glyphIndexForCharacter(at: targetOffset)
            let lineRect = lm.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
            let loc = lm.location(forGlyphAt: gIdx)
            caretRect = NSRect(x: origin.x + lineRect.minX + loc.x, y: origin.y + lineRect.minY, width: charW, height: lineRect.height)
        } else {
            let lastIdx = ns.length - 1
            if ns.character(at: lastIdx) == 10 {
                let extra = lm.extraLineFragmentRect
                caretRect = NSRect(x: origin.x + extra.minX, y: origin.y + extra.minY, width: charW, height: max(lineH, extra.height))
            } else {
                let gIdx = lm.glyphIndexForCharacter(at: lastIdx)
                let glyphRect = lm.boundingRect(forGlyphRange: NSRange(location: gIdx, length: 1), in: tc)
                let lineRect = lm.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil, withoutAdditionalLayout: true)
                caretRect = NSRect(x: origin.x + glyphRect.maxX, y: origin.y + lineRect.minY, width: charW, height: lineRect.height)
            }
        }

        caretColor.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: caretRect, xRadius: 1.5, yRadius: 1.5).fill()
    }

    private func caretOffset(for session: TerminalSession, in ns: NSString) -> Int {
        let lines = session.buffer.lines
        let targetRow = max(0, min(session.buffer.cursorRow, max(0, lines.count - 1)))
        var offset = 0
        for r in 0..<targetRow {
            offset += (String(lines[r].map(\.character)) as NSString).length + 1
        }
        if targetRow < lines.count {
            let rowChars = lines[targetRow]
            let col = min(session.buffer.cursorCol, rowChars.count)
            if col > 0 {
                offset += (String(rowChars[0..<col].map(\.character)) as NSString).length
            }
        }
        return min(offset, ns.length)
    }
}

public final class TerminalScrollContainerView: NSView {
    public let scrollView = NSScrollView()
    public let textView: TerminalOutputTextView

    public override init(frame frameRect: NSRect) {
        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        let tc = NSTextContainer(size: NSSize(width: 800, height: 10_000_000))
        tc.widthTracksTextView = true
        lm.addTextContainer(tc)
        storage.addLayoutManager(lm)
        self.textView = TerminalOutputTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 220), textContainer: tc)
        super.init(frame: frameRect)
        setup()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setup() {
        wantsLayer = true
        clipsToBounds = true

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.documentView = textView

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = true
        textView.textContainerInset = NSSize(width: 10, height: 8)
        textView.minSize = NSSize(width: 200, height: 100)
        textView.maxSize = NSSize(width: 10_000_000, height: 10_000_000)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]

        addSubview(scrollView)
    }

    public override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        scrollView.frame = bounds
        let contentW = max(120, scrollView.contentSize.width)
        textView.frame.size.width = contentW
        textView.textContainer?.containerSize = NSSize(width: contentW, height: 10_000_000)

        let charW = max(6, ("M" as NSString).size(withAttributes: [.font: textView.terminalFont]).width)
        let lineH = max(14, textView.terminalFont.ascender - textView.terminalFont.descender + 4)
        let cols = max(20, Int((contentW - 24) / charW))
        let rows = max(4, Int((bounds.height - 16) / lineH))
        textView.session?.resize(cols: cols, rows: rows)
    }
}

public struct TerminalViewRepresentable: NSViewRepresentable {
    public let session: TerminalSession
    public let theme: EditorTheme
    public let fontName: String
    public let fontSize: CGFloat
    public let revision: Int
    public let focusToken: UUID

    public final class Coordinator {
        var lastSessionID: UUID?
        var lastRevision: Int = -1
        var lastThemeID: EditorThemeID?
        var lastFontKey: String = ""
        var lastFocusToken: UUID?
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: TerminalScrollContainerView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 600, height: proposal.height ?? 220)
    }

    public func makeNSView(context: Context) -> TerminalScrollContainerView {
        let view = TerminalScrollContainerView(frame: .zero)
        view.textView.session = session
        view.textView.onClearShortcut = { [weak session] in
            Task { @MainActor in
                session?.clear()
            }
        }
        return view
    }

    public func updateNSView(_ view: TerminalScrollContainerView, context: Context) {
        let coord = context.coordinator
        let tv = view.textView
        tv.session = session

        let termSize = max(10.5, fontSize - 1.0)
        let font: NSFont = {
            if fontName == "SF Mono", let sf = NSFont(name: "SFMono-Regular", size: termSize) {
                return sf
            }
            return NSFont(name: fontName, size: termSize) ?? NSFont.monospacedSystemFont(ofSize: termSize, weight: .regular)
        }()
        let fontKey = "\(fontName)-\(termSize)"

        let needsRerender = (coord.lastSessionID != session.id)
            || (coord.lastRevision != revision)
            || (coord.lastThemeID != theme.id)
            || (coord.lastFontKey != fontKey)

        if coord.lastThemeID != theme.id {
            coord.lastThemeID = theme.id
            let bg = theme.isDark ? theme.editorBackgroundNS.blended(withFraction: 0.14, of: .black) ?? theme.editorBackgroundNS : theme.editorBackgroundNS
            view.scrollView.backgroundColor = bg
            tv.backgroundColor = bg
            tv.caretColor = theme.caretNS
        }

        if coord.lastFontKey != fontKey {
            coord.lastFontKey = fontKey
            tv.terminalFont = font
        }

        if needsRerender {
            coord.lastSessionID = session.id
            coord.lastRevision = revision
            let attr = session.buffer.renderAttributedString(theme: theme, font: font)
            tv.textStorage?.setAttributedString(attr)
            if let lm = tv.layoutManager, let tc = tv.textContainer {
                lm.ensureLayout(for: tc)
            }
            tv.scrollToEndOfDocument(nil)
            tv.needsDisplay = true
        }

        if coord.lastFocusToken != focusToken {
            coord.lastFocusToken = focusToken
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
            }
        }
    }
}

public struct TerminalPanelView: View {
    @Bindable public var workspace: WorkspaceState
    @State private var dragStartHeight: CGFloat? = nil

    public var body: some View {
        let theme = workspace.theme

        VStack(spacing: 0) {
            // Top draggable resize handle
            ZStack {
                Rectangle()
                    .fill(theme.border)
                    .frame(height: 1)
            }
            .frame(height: 6)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeUpDown.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartHeight == nil {
                            dragStartHeight = workspace.terminalHeight
                        }
                        let base = dragStartHeight ?? workspace.terminalHeight
                        workspace.terminalHeight = max(120, min(560, base - value.translation.height))
                    }
                    .onEnded { _ in
                        dragStartHeight = nil
                    }
            )

            // Compact Terminal Header Bar
            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.accent)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(workspace.terminalSessions.enumerated()), id: \.element.id) { idx, session in
                            let isActive = workspace.activeTerminalID == session.id
                            HStack(spacing: 5) {
                                Text("\(session.title) \(idx + 1)")
                                    .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                                    .foregroundStyle(isActive ? theme.primaryText : theme.secondaryText)

                                if workspace.terminalSessions.count > 1 {
                                    Button {
                                        workspace.closeTerminalSession(session)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(theme.secondaryText)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(isActive ? theme.tabActiveBackground : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(isActive ? theme.border : Color.clear, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                workspace.activeTerminalID = session.id
                                workspace.focusTerminal()
                            }
                        }
                    }
                }

                if let active = workspace.activeTerminalSession {
                    Text(active.workingDirectory.lastPathComponent)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                // Quick action buttons
                HStack(spacing: 4) {
                    Button {
                        workspace.runActiveFileInTerminal()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9.5))
                            Text("Run")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.accent.opacity(theme.isDark ? 0.25 : 0.16))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.accent.opacity(0.45), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Run Active Script (⌘B)")

                    headerIcon("plus", help: "New Terminal Tab", theme: theme) {
                        workspace.newTerminalSession()
                    }

                    headerIcon("trash", help: "Clear Terminal (⌘K)", theme: theme) {
                        workspace.activeTerminalSession?.clear()
                    }

                    headerIcon("arrow.clockwise", help: "Restart Shell", theme: theme) {
                        workspace.activeTerminalSession?.restart()
                    }

                    headerIcon("xmark", help: "Hide Terminal (⌃`)", theme: theme) {
                        workspace.showTerminal = false
                        workspace.performEditorAction(.focusEditor)
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.panelBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border).frame(height: 1)
            }

            if let session = workspace.activeTerminalSession {
                TerminalViewRepresentable(
                    session: session,
                    theme: theme,
                    fontName: workspace.fontName,
                    fontSize: workspace.fontSize,
                    revision: session.outputRevision,
                    focusToken: workspace.terminalFocusToken
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: workspace.terminalHeight)
        .background(theme.editorBackground)
    }

    private func headerIcon(_ symbol: String, help: String, theme: EditorTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
