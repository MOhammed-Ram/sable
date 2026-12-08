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

    func testMultiFormatPreviewDetectionAndParsers() {
        // Extension & content detection
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/index.html"), language: .html, content: ""), .html)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/logo.svg"), language: .html, content: ""), .svg)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/data.csv"), language: .plainText, content: ""), .csv)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/data.tsv"), language: .plainText, content: ""), .tsv)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/pkg.jsonc"), language: .json, content: ""), .json)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/Info.plist"), language: .html, content: ""), .xml)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/note.rtf"), language: .plainText, content: ""), .rtf)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: nil, language: .plainText, content: "<!DOCTYPE html><html><body>Hi</body></html>"), .html)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: nil, language: .plainText, content: "<svg viewBox=\"0 0 24 24\"></svg>"), .svg)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: nil, language: .plainText, content: "{\\rtf1\\ansi Hello}"), .rtf)
        XCTAssertNil(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/main.swift"), language: .swift, content: "let x = 1"))

        // RFC-4180 CSV parser (quoted commas & escaped quotes)
        let csv = "Name,Role,Note\r\n\"Ada, Lovelace\",Engineer,\"Writes \"\"fast\"\" code\"\r\nBob,Designer,Clean UI\n"
        let table = DelimitedTableParser.parse(csv, delimiter: ",")
        XCTAssertEqual(table.columnCount, 3)
        XCTAssertEqual(table.rows.count, 3)
        XCTAssertEqual(table.rows[1], ["Ada, Lovelace", "Engineer", "Writes \"fast\" code"])

        // JSONC comment stripping + tree parsing (bool vs number vs null)
        let jsonc = """
        {
          // comment
          "active": true,
          "count": 42,
          "empty": null,
          "items": ["a", "b"]
        }
        """
        let jsonTree = StructuredTreeParser.parseJSON(jsonc)
        XCTAssertNil(jsonTree.errorMessage)
        XCTAssertEqual(jsonTree.roots.count, 1)
        let children = jsonTree.roots[0].children
        XCTAssertEqual(children.first(where: { $0.key == "active" })?.kind, .boolean)
        XCTAssertEqual(children.first(where: { $0.key == "count" })?.kind, .number)
        XCTAssertEqual(children.first(where: { $0.key == "empty" })?.kind, .null)
        XCTAssertEqual(children.first(where: { $0.key == "items" })?.children.count, 2)

        // XML tree parsing + attributes
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <project version="2"><name lang="en">Sable</name><target>macOS</target></project>
        """
        let xmlTree = StructuredTreeParser.parseXML(xml)
        XCTAssertNil(xmlTree.errorMessage)
        XCTAssertEqual(xmlTree.roots.first?.key, "<project>")
        XCTAssertEqual(xmlTree.roots.first?.attributes.first?.name, "version")
        XCTAssertEqual(xmlTree.roots.first?.children.count, 2)
        XCTAssertEqual(xmlTree.roots.first?.children.first?.summary, "Sable")

        // SVG dimension extraction
        XCTAssertEqual(StructuredTreeParser.extractSVGDimensions(from: "<svg viewBox=\"0 0 512 256\"></svg>"), "512 × 256")

        // HTML local asset, stylesheet inlining, Vite module CSS discovery, & <base> preprocessing
        let tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sable-html-test-\(UUID().uuidString)", isDirectory: true)
        let docsDir = tmpRoot.appendingPathComponent("docs", isDirectory: true)
        let publicDir = tmpRoot.appendingPathComponent("public", isDirectory: true)
        let srcDir = tmpRoot.appendingPathComponent("src", isDirectory: true)
        try? FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: publicDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let cssFile = publicDir.appendingPathComponent("site.css")
        let baseCSS = srcDir.appendingPathComponent("base.css")
        let docsCSS = srcDir.appendingPathComponent("docs.css")
        let docsTS = srcDir.appendingPathComponent("docs.ts")
        let logoFile = publicDir.appendingPathComponent("logo.svg")
        try? "body { color: #111; }".write(to: cssFile, atomically: true, encoding: .utf8)
        try? ":root { --bg: #fafafa; }".write(to: baseCSS, atomically: true, encoding: .utf8)
        try? "@import './base.css';\nh1 { font-family: system-ui; }".write(to: docsCSS, atomically: true, encoding: .utf8)
        try? "import './docs.css';\nconsole.log('ready');".write(to: docsTS, atomically: true, encoding: .utf8)
        try? "<svg></svg>".write(to: logoFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let rawHTML = """
        <!doctype html>
        <html>
          <head>
            <link rel="stylesheet" crossorigin href="/site.css">
            <script type="module" src="/src/docs.ts"></script>
          </head>
          <body><img src="/logo.svg"></body>
        </html>
        """
        let prepared = HTMLPreviewPreprocessor.prepare(
            html: rawHTML,
            fileURL: docsDir.appendingPathComponent("index.html"),
            workspaceRoot: tmpRoot
        )
        XCTAssertTrue(prepared.contains("<base href=\"\(docsDir.absoluteString)"))
        XCTAssertTrue(prepared.contains("body { color: #111; }"))
        XCTAssertTrue(prepared.contains("--bg: #fafafa"))
        XCTAssertTrue(prepared.contains("font-family: system-ui"))
        XCTAssertTrue(prepared.contains("src=\"\(logoFile.absoluteString)\""))
    }
}
