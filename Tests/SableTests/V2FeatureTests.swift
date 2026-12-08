import XCTest
@testable import Sable

final class V2FeatureTests: XCTestCase {
    func testTextTransformUtilities() throws {
        XCTAssertEqual(TextTransformEngine.sortLines("banana\nApple\ncherry\n"), "Apple\nbanana\ncherry\n")
        XCTAssertEqual(TextTransformEngine.removeDuplicateLines("a\nb\na\nc\nb"), "a\nb\nc")
        XCTAssertEqual(TextTransformEngine.trimTrailingWhitespace("hello   \nworld\t\t\n"), "hello\nworld\n")
        XCTAssertEqual(TextTransformEngine.joinLines("one\n  two \n\n three"), "one two three")

        XCTAssertEqual(TextTransformEngine.transformCase("hello_world_test", to: .camelCase), "helloWorldTest")
        XCTAssertEqual(TextTransformEngine.transformCase("helloWorldTest", to: .snakeCase), "hello_world_test")
        XCTAssertEqual(TextTransformEngine.transformCase("helloWorldTest", to: .kebabCase), "hello-world-test")

        let formatted = try TextTransformEngine.formatJSON("{\"b\":1,\"a\":2}", pretty: true)
        XCTAssertTrue(formatted.contains("\n"))
        let minified = try TextTransformEngine.formatJSON(formatted, pretty: false)
        XCTAssertFalse(minified.contains("\n"))

        XCTAssertEqual(TextTransformEngine.wordCount(in: "one two\nthree  four"), 4)
        XCTAssertEqual(TextTransformEngine.lineCount(in: "a\nb\nc"), 3)
    }

    func testCodeFoldingDetection() {
        let swiftCode = """
        struct Example {
            func greet() {
                print("hi")
            }
        }
        """
        let regions = CodeFoldingEngine.detectRegions(in: swiftCode, language: .swift)
        XCTAssertEqual(regions.count, 2)
        XCTAssertEqual(regions[0].startLine, 1)
        XCTAssertEqual(regions[0].endLine, 5)
        XCTAssertEqual(regions[1].startLine, 2)
        XCTAssertEqual(regions[1].endLine, 4)

        let md = """
        # Title
        Intro text
        ## Sub
        Body
        # Next
        Done
        """
        let mdRegions = CodeFoldingEngine.detectRegions(in: md, language: .markdown)
        XCTAssertTrue(mdRegions.contains(where: { $0.startLine == 1 && $0.endLine == 4 }))
        XCTAssertTrue(mdRegions.contains(where: { $0.startLine == 3 && $0.endLine == 4 }))
    }

    func testGitUnifiedZeroDiffParsing() {
        let diff = """
        diff --git a/demo.swift b/demo.swift
        --- a/demo.swift
        +++ b/demo.swift
        @@ -3,0 +4,2 @@
        +let added1 = 1
        +let added2 = 2
        @@ -10,1 +12,1 @@
        -let old = 1
        +let updated = 2
        @@ -20,2 +21,0 @@
        -let gone1 = 1
        -let gone2 = 2
        """
        let parsed = GitService.parseUnifiedZeroDiff(diff)
        XCTAssertEqual(parsed[4], .added)
        XCTAssertEqual(parsed[5], .added)
        XCTAssertEqual(parsed[12], .modified)
        XCTAssertEqual(parsed[21], .deleted)
    }

    func testSessionPersistenceRoundTrip() {
        let tmp = URL(fileURLWithPath: "/tmp/sable-test-session-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let doc = PersistedDocument(
            fileURLPath: nil,
            untitledTitle: "scratchpad",
            content: "Hot exit preserves unsaved notes!",
            languageRaw: SyntaxLanguage.markdown.rawValue,
            cursorLine: 1,
            cursorColumn: 5,
            tabWidth: 4,
            useSpaces: true
        )
        let session = PersistedSession(
            rootFolderPath: "/tmp",
            recentFolders: ["/tmp"],
            recentFiles: [],
            splitLayoutRaw: SplitLayout.twoColumns.rawValue,
            activePaneIndex: 0,
            primaryPane: PersistedPane(tabs: [doc], activeTabIndex: 0),
            secondaryPane: PersistedPane(tabs: [], activeTabIndex: 0)
        )

        SessionStore.save(session, to: tmp)
        let loaded = SessionStore.load(from: tmp)
        XCTAssertEqual(loaded?.primaryPane.tabs.first?.content, "Hot exit preserves unsaved notes!")
        XCTAssertEqual(loaded?.splitLayoutRaw, SplitLayout.twoColumns.rawValue)
    }

    @MainActor
    func testCompactSidebarDefaultAndTabReorder() {
        let ws = WorkspaceState(restorePreviousSession: false)
        XCTAssertLessThanOrEqual(ws.sidebarWidth, 220)

        ws.newTab()
        ws.newTab()
        let firstID = ws.primaryPane.tabs[0].id
        let thirdID = ws.primaryPane.tabs[2].id
        ws.moveTab(draggedID: thirdID, before: firstID, in: ws.primaryPane)
        XCTAssertEqual(ws.primaryPane.tabs[0].id, thirdID)
    }

    @MainActor
    func testANSITerminalBufferAndScriptRunner() {
        let buf = ANSITerminalBuffer()
        buf.feed("\u{1B}[1;32mOK\u{1B}[0m hello\r\nprogress 50%\rprogress 100%\u{1B}[K\r\n")
        buf.feed("\u{1B}]7;file://localhost/tmp/demo\u{07}")

        XCTAssertEqual(buf.lines[0].map(\.character), Array("OK hello"))
        XCTAssertTrue(buf.lines[0][0].style.isBold)
        XCTAssertNotNil(buf.lines[0][0].style.foregroundHex)
        XCTAssertEqual(String(buf.lines[1].map(\.character)), "progress 100%")
        XCTAssertEqual(buf.reportedDirectory, "/tmp/demo")

        XCTAssertEqual(
            TerminalSession.runCommandForFile(at: URL(fileURLWithPath: "/tmp/my script.py")),
            "python3 '/tmp/my script.py'"
        )
        XCTAssertEqual(
            TerminalSession.runCommandForFile(at: URL(fileURLWithPath: "/tmp/app.mjs")),
            "node '/tmp/app.mjs'"
        )
        XCTAssertEqual(
            TerminalSession.runCommandForFile(at: URL(fileURLWithPath: "/tmp/run.sh")),
            "bash '/tmp/run.sh'"
        )
        XCTAssertEqual(
            TerminalSession.runnerLabel(for: URL(fileURLWithPath: "/tmp/demo.py"), language: .python),
            "Run Python"
        )
        XCTAssertEqual(
            TerminalSession.runnerLabel(for: nil, language: .swift),
            "Run Swift"
        )
        XCTAssertNil(
            TerminalSession.runnerLabel(for: URL(fileURLWithPath: "/tmp/notes.txt"), language: .plainText)
        )
        XCTAssertNil(
            TerminalSession.runnerLabel(for: URL(fileURLWithPath: "/tmp/data.json"), language: .json)
        )
    }

    func testDiffEngineAndCompletionEngine() {
        let diff = DiffEngine.diff(left: "a\nb\nc\nd", right: "a\nB\nc\nd\ne")
        XCTAssertEqual(diff.modifiedCount, 1)
        XCTAssertEqual(diff.addedCount, 1)
        XCTAssertEqual(diff.removedCount, 0)

        let suggestions = CompletionEngine.suggestions(
            prefix: "fun",
            in: "func myCustomFunction() {}",
            language: .swift
        )
        XCTAssertTrue(suggestions.contains(where: { $0.kind == .snippet && $0.label == "func" }))
        XCTAssertTrue(suggestions.contains(where: { $0.label == "myCustomFunction" }))
    }

    func testDevTransformsAndLineEndings() {
        let b64 = TextTransformEngine.base64Encode("Sable Editor")
        XCTAssertEqual(TextTransformEngine.base64Decode(b64), "Sable Editor")

        let urlEnc = TextTransformEngine.urlEncode("hello world&a=1")
        XCTAssertEqual(TextTransformEngine.urlDecode(urlEnc), "hello world&a=1")

        XCTAssertEqual(TextTransformEngine.convertLineEndings("a\nb\n", to: .crlf), "a\r\nb\r\n")
        XCTAssertEqual(TextTransformEngine.convertLineEndings("a\r\nb\r\n", to: .lf), "a\nb\n")
    }

    @MainActor
    func testBookmarksAndZenMode() {
        let ws = WorkspaceState(restorePreviousSession: false)
        ws.activeDocument?.cursorLine = 5
        ws.toggleBookmarkAtCurrentLine()
        XCTAssertTrue(ws.activeDocument?.bookmarkedLines.contains(5) == true)

        ws.activeDocument?.cursorLine = 1
        ws.jumpToNextBookmark()
        XCTAssertEqual(ws.activeDocument?.pendingNavigation?.line, 5)

        let beforeSidebar = ws.showSidebar
        ws.toggleZenMode()
        XCTAssertTrue(ws.isZenMode)
        XCTAssertFalse(ws.showSidebar)
        XCTAssertFalse(ws.showStatusBar)

        ws.toggleZenMode()
        XCTAssertFalse(ws.isZenMode)
        XCTAssertEqual(ws.showSidebar, beforeSidebar)
    }

    func testGFMMarkdownParserTablesOrderedListsAndChecklists() {
        let md = """
        # Plan

        | Measure | Value |
        | --- | ---: |
        | Size | 1.4 MB |
        | Tests | 18 |

        Three causes:

        1. **First item.** Wrapped continuation line
           still belongs to item one.
        2. **Second item.** With `AGENTS.md` inline code.
        3. **Third item.**

        - [x] Done task
        - [ ] Pending task
        """
        let blocks = MarkdownParser.parse(md)

        // Verify GFM Table block parsed cleanly with 2 headers, 2 rows, and right alignment on col 2
        let table = blocks.first {
            if case .table = $0 { return true }
            return false
        }
        guard case let .table(_, headers, alignments, rows) = table else {
            return XCTFail("Expected parsed GFM table block")
        }
        XCTAssertEqual(headers, ["Measure", "Value"])
        XCTAssertEqual(alignments, [.leading, .trailing])
        XCTAssertEqual(rows, [["Size", "1.4 MB"], ["Tests", "18"]])

        // Verify ordered list has 3 separate items with continuation joined on item 1
        let listBlocks = blocks.compactMap { block -> [MarkdownListItem]? in
            if case .list(_, let items) = block { return items }
            return nil
        }
        XCTAssertEqual(listBlocks.count, 2)
        XCTAssertEqual(listBlocks[0].count, 3)
        XCTAssertTrue(listBlocks[0][0].isOrdered)
        XCTAssertEqual(listBlocks[0][0].marker, "1.")
        XCTAssertTrue(listBlocks[0][0].text.contains("still belongs to item one."))
        XCTAssertEqual(listBlocks[0][1].marker, "2.")
        XCTAssertEqual(listBlocks[0][2].marker, "3.")

        // Verify task checklist items
        XCTAssertEqual(listBlocks[1].count, 2)
        XCTAssertEqual(listBlocks[1][0].isChecked, true)
        XCTAssertEqual(listBlocks[1][1].isChecked, false)
    }

    @MainActor
    func testCanvasZoomDefaultAndFontSizeZoomMode() {
        UserDefaults.standard.removeObject(forKey: "sable.zoomMode")
        let ws = WorkspaceState(restorePreviousSession: false)

        // Default mode is Canvas Zoom — zooming scales canvas without altering fontSize
        XCTAssertEqual(ws.zoomMode, .canvas)
        let originalFontSize = ws.fontSize
        ws.zoomIn()
        ws.zoomIn()
        XCTAssertEqual(ws.fontSize, originalFontSize)
        XCTAssertEqual(ws.zoomPercentage, 120)

        let composite = EditorCompositeNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        composite.textView.loadDocumentText("line 1\nline 2\nline 3", language: .plainText)
        composite.layout()
        let baseGutterW = composite.gutterView.requiredWidth
        composite.setCanvasMagnification(1.5)
        XCTAssertEqual(composite.scrollView.magnification, 1.5, accuracy: 0.01)
        XCTAssertGreaterThan(composite.gutterView.requiredWidth, baseGutterW)

        // Switching to Font Size mode resets canvasZoom to 1.0 and scales fontSize directly
        ws.zoomMode = .fontSize
        XCTAssertEqual(ws.canvasZoom, 1.0, accuracy: 0.001)
        ws.zoomIn()
        XCTAssertEqual(ws.fontSize, originalFontSize + 1)
        ws.resetZoom()
        XCTAssertEqual(ws.fontSize, 13.5)
    }

    @MainActor
    func testUpdateCheckerSemVerAndSHA256() {
        XCTAssertTrue(UpdateChecker.isVersion("v1.1.0", newerThan: "1.0.0"))
        XCTAssertTrue(UpdateChecker.isVersion("1.10.0", newerThan: "1.2.0"))
        XCTAssertTrue(UpdateChecker.isVersion("2.0.0", newerThan: "1.9.9"))
        XCTAssertFalse(UpdateChecker.isVersion("1.1.0", newerThan: "1.1.0"))
        XCTAssertFalse(UpdateChecker.isVersion("1.0.9", newerThan: "1.1.0"))

        let sample = Data("sable-release".utf8)
        let hash = UpdateChecker.sha256Hex(of: sample)
        XCTAssertEqual(hash.count, 64)

        let sums = """
        \(hash)  Sable-v1.1.0-macOS-arm64.zip
        0000000000000000000000000000000000000000000000000000000000000000  other.dmg
        """
        XCTAssertEqual(UpdateChecker.expectedSHA256(forFileName: "Sable-v1.1.0-macOS-arm64.zip", in: sums), hash)
        XCTAssertNil(UpdateChecker.expectedSHA256(forFileName: "missing.zip", in: sums))
    }
}
