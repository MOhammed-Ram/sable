import AppKit

/// Lightweight, non-activating floating NSPanel for fast identifier, keyword, and snippet completion.
@MainActor
public final class CompletionPopupController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private let panel: NSPanel
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()

    public private(set) var items: [CompletionCandidate] = []
    public var onSelect: ((CompletionCandidate) -> Void)?
    public var theme: EditorTheme = .nativeDark

    public var isVisible: Bool { panel.isVisible }

    public override init() {
        self.panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 290, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = true

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("completion"))
        col.width = 280
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableClicked)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = 7
        scrollView.layer?.borderWidth = 1

        panel.contentView = scrollView
    }

    public func show(
        items: [CompletionCandidate],
        belowScreenRect caretScreenRect: NSRect,
        parentWindow: NSWindow,
        theme: EditorTheme
    ) {
        self.items = items
        self.theme = theme
        guard !items.isEmpty else {
            hide()
            return
        }

        scrollView.layer?.backgroundColor = NSColor(hex: theme.panelBackgroundHex).cgColor
        scrollView.layer?.borderColor = theme.borderNS.cgColor

        let visibleRows = min(items.count, 8)
        let height = CGFloat(visibleRows) * 25 + 6
        let width: CGFloat = 290

        var originY = caretScreenRect.minY - height - 4
        if let screenFrame = parentWindow.screen?.visibleFrame, originY < screenFrame.minY {
            originY = caretScreenRect.maxY + 4
        }
        let originX = caretScreenRect.minX

        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        tableView.scrollRowToVisible(0)

        if panel.parent !== parentWindow {
            parentWindow.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    public func hide() {
        if let parent = panel.parent {
            parent.removeChildWindow(panel)
        }
        panel.orderOut(nil)
        items = []
    }

    public func moveSelection(delta: Int) {
        guard !items.isEmpty else { return }
        let current = tableView.selectedRow
        let next = (current + delta + items.count) % items.count
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    public func acceptSelected() -> Bool {
        guard isVisible, !items.isEmpty else { return false }
        let row = max(0, min(tableView.selectedRow, items.count - 1))
        let chosen = items[row]
        hide()
        onSelect?(chosen)
        return true
    }

    @objc private func tableClicked() {
        _ = acceptSelected()
    }

    // MARK: - NSTableViewDataSource & Delegate

    public func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]

        let cell = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 24))

        let badge = NSTextField(labelWithString: badgeChar(for: item.kind))
        badge.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
        badge.textColor = badgeColor(for: item.kind)
        badge.alignment = .center
        badge.frame = NSRect(x: 8, y: 4, width: 16, height: 16)

        let label = NSTextField(labelWithString: item.label)
        label.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        label.textColor = NSColor(hex: theme.primaryTextHex)
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 28, y: 3, width: 156, height: 18)

        let detail = NSTextField(labelWithString: item.detail)
        detail.font = NSFont.systemFont(ofSize: 10.5)
        detail.textColor = NSColor(hex: theme.secondaryTextHex)
        detail.alignment = .right
        detail.lineBreakMode = .byTruncatingTail
        detail.frame = NSRect(x: 186, y: 4, width: 86, height: 16)

        cell.addSubview(badge)
        cell.addSubview(label)
        cell.addSubview(detail)
        return cell
    }

    private func badgeChar(for kind: CompletionCandidate.Kind) -> String {
        switch kind {
        case .snippet: return "S"
        case .keyword: return "K"
        case .word: return "W"
        }
    }

    private func badgeColor(for kind: CompletionCandidate.Kind) -> NSColor {
        switch kind {
        case .snippet: return NSColor(hex: theme.accentHex)
        case .keyword: return NSColor(hex: theme.syntax.keyword)
        case .word: return NSColor(hex: theme.secondaryTextHex)
        }
    }
}
