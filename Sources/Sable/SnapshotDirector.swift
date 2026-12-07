import AppKit
import Foundation

/// Hidden marketing mode: `Sable --snapshot <outputDir> --snapshot-root <repoDir>`
/// Drives the real UI through a few scenarios and saves window screenshots as PNG.
/// User settings and the saved session are left untouched.
@MainActor
enum SnapshotDirector {
    nonisolated static let outputDir: URL? = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            return URL(fileURLWithPath: args[i + 1])
        }
        return nil
    }()

    nonisolated static let repoRoot: URL? = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot-root"), i + 1 < args.count {
            return URL(fileURLWithPath: args[i + 1])
        }
        return nil
    }()

    nonisolated static var isActive: Bool { outputDir != nil }

    static func run(workspace: WorkspaceState) async {
        guard let outputDir else { return }
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let defaultsDomain = Bundle.main.bundleIdentifier ?? "com.sable.editor"
        let savedDefaults = UserDefaults.standard.persistentDomain(forName: defaultsDomain)

        let demoDir = URL(fileURLWithPath: "/tmp/sable-demo")
        writeDemoFiles(to: demoDir)

        guard let window = await waitForMainWindow() else {
            NSApp.terminate(nil)
            return
        }
        window.setContentSize(NSSize(width: 1360, height: 860))
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        workspace.themeID = .nativeDark
        workspace.showMinimap = true
        workspace.showSidebar = true
        workspace.sidebarWidth = 215
        workspace.showIndentGuides = true
        workspace.showInvisibles = false
        workspace.wordWrap = false

        let root = repoRoot ?? demoDir
        workspace.openFolder(root)
        let engineDir = root.appendingPathComponent("Sources/Sable/Engine")
        let heroFile = engineDir.appendingPathComponent("FuzzyMatcher.swift")
        workspace.openFile(engineDir.appendingPathComponent("MultiCursorEngine.swift"))
        workspace.openFile(engineDir.appendingPathComponent("SyntaxHighlighter.swift"))
        workspace.openFile(heroFile)
        await pause(1400)

        // 1. Hero: dark theme + multi-cursor selection
        if let doc = workspace.activeDocument {
            let ns = doc.content as NSString
            let r = ns.range(of: "queryChars")
            if r.location != NSNotFound {
                let lc = MultiCursorEngine.lineAndColumn(at: r.location, in: doc.content)
                doc.pendingNavigation = EditorDocument.NavigationRequest(line: lc.line, column: lc.column, range: r)
                await pause(700)
                workspace.performEditorAction(.selectAllOccurrences)
            }
        }
        await pause(700)
        capture(window, name: "hero-dark.png")

        // 2. Goto Anything palette
        workspace.performEditorAction(.collapseCursors)
        workspace.openGotoAnything(prefix: "engine")
        await pause(900)
        capture(window, name: "goto-anything.png")
        workspace.dismissOverlay()
        await pause(400)

        // 3. Integrated terminal running a script
        workspace.openFile(demoDir.appendingPathComponent("fib.py"))
        await pause(700)
        workspace.runActiveFileInTerminal()
        await pause(3200)
        capture(window, name: "terminal.png")
        workspace.showTerminal = false
        await pause(300)

        // 4. Light theme
        workspace.themeID = .nativeLight
        workspace.openFile(heroFile)
        await pause(1100)
        capture(window, name: "light.png")

        // 5. Mariana + live Markdown preview
        workspace.themeID = .mariana
        workspace.openFile(demoDir.appendingPathComponent("NOTES.md"))
        workspace.showMarkdownPreview = true
        await pause(1300)
        capture(window, name: "markdown-mariana.png")

        // Restore the user's preferences exactly as they were
        if let savedDefaults {
            UserDefaults.standard.setPersistentDomain(savedDefaults, forName: defaultsDomain)
        } else {
            UserDefaults.standard.removePersistentDomain(forName: defaultsDomain)
        }
        workspace.stopAllTerminals()
        NSApp.terminate(nil)
    }

    private static func waitForMainWindow() async -> NSWindow? {
        for _ in 0..<60 {
            if let w = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) && $0.contentView != nil }) {
                return w
            }
            await pause(100)
        }
        return nil
    }

    private static func pause(_ ms: Int) async {
        try? await Task.sleep(for: .milliseconds(ms))
    }

    private static func capture(_ window: NSWindow, name: String) {
        guard let outputDir, let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let rect = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
        view.cacheDisplay(in: rect, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: outputDir.appendingPathComponent(name))
        }
    }

    private static func writeDemoFiles(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let python = #"""
        from time import perf_counter

        CYAN, GREEN, DIM, RESET = "\033[36m", "\033[32m", "\033[2m", "\033[0m"


        def fib(n: int) -> int:
            a, b = 0, 1
            for _ in range(n):
                a, b = b, a + b
            return a


        start = perf_counter()
        for i in range(1, 13):
            print(f"{CYAN}fib({i:>2}){RESET} = {GREEN}{fib(i)}{RESET}")
        print(f"{DIM}finished in {(perf_counter() - start) * 1000:.2f} ms{RESET}")
        """#
        try? python.write(to: dir.appendingPathComponent("fib.py"), atomically: true, encoding: .utf8)

        let notes = """
        # Release checklist

        Quick notes for shipping **Sable 1.0** on macOS.

        | Check | Status | Size |
        | --- | --- | ---: |
        | Unit tests | `18 / 18` passing | — |
        | arm64 archive | Signed & verified | `1.4 MB` |
        | Disk image | Ready for release | `1.9 MB` |

        ## Before tagging

        1. **Run tests** with `swift test` and confirm zero warnings.
        2. **Build release** via `./scripts/build-app.sh release`.
        3. **Smoke-test** terminal, Goto Anything, and Markdown tables.

        - [x] Native macOS Dark & Light themes
        - [x] GFM tables, ordered lists, and checklists

        > Keep the download under 2 MB. Native apps should feel instant.

        ```bash
        ./scripts/build-app.sh release
        open build/Sable.app
        ```
        """
        try? notes.write(to: dir.appendingPathComponent("NOTES.md"), atomically: true, encoding: .utf8)
    }
}
