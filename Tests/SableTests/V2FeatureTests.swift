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

    @MainActor
    func testOfficeWordExcelAndPDFSupport() throws {
        // 1. Format detection & binary-preview flag
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/spec.docx"), language: .plainText, content: ""), .word)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/legacy.doc"), language: .plainText, content: ""), .word)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/budget.xlsx"), language: .plainText, content: ""), .excel)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/old.xls"), language: .plainText, content: ""), .excel)
        XCTAssertEqual(DocumentPreviewKind.detect(fileURL: URL(fileURLWithPath: "/tmp/manual.pdf"), language: .plainText, content: ""), .pdf)
        XCTAssertTrue(DocumentPreviewKind.word.isBinaryPreviewOnly)
        XCTAssertTrue(DocumentPreviewKind.excel.isBinaryPreviewOnly)
        XCTAssertTrue(DocumentPreviewKind.pdf.isBinaryPreviewOnly)
        XCTAssertFalse(DocumentPreviewKind.markdown.isBinaryPreviewOnly)

        // 2. Column index & Excel serial date utilities
        XCTAssertEqual(OfficeDocumentEngine.columnIndex(fromCellRef: "A1"), 0)
        XCTAssertEqual(OfficeDocumentEngine.columnIndex(fromCellRef: "C12"), 2)
        XCTAssertEqual(OfficeDocumentEngine.columnIndex(fromCellRef: "AA5"), 26)
        XCTAssertEqual(OfficeDocumentEngine.formatExcelSerialDate(46374), "2026-12-18")

        let fm = FileManager.default
        let tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-office-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpRoot) }

        // 3. Real .docx round-trip via AppKit .officeOpenXML
        let docxURL = tmpRoot.appendingPathComponent("sample.docx")
        let sourceAttr = NSAttributedString(
            string: "Sable Word Specification",
            attributes: [.foregroundColor: NSColor.black]
        )
        let docxData = try sourceAttr.data(
            from: NSRange(location: 0, length: sourceAttr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
        )
        try docxData.write(to: docxURL)

        let parsedWord = OfficeDocumentEngine.loadWordDocument(from: docxURL)
        XCTAssertNil(parsedWord.errorMessage)
        XCTAssertTrue(parsedWord.plainText.contains("Sable Word Specification"))
        XCTAssertEqual(parsedWord.wordCount, 3)

        let adaptedDark = OfficeDocumentEngine.themeAdaptedAttributedString(parsedWord.attributedString, theme: .nativeDark)
        let adaptedColor = adaptedDark.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertNotNil(adaptedColor)
        if let rgb = adaptedColor?.usingColorSpace(.sRGB) {
            XCTAssertGreaterThan(rgb.redComponent, 0.5)
        }

        // 4. Real multi-sheet .xlsx archive with shared strings, sparse column, boolean, and date style
        let xlsxStage = tmpRoot.appendingPathComponent("xlsx_src", isDirectory: true)
        try fm.createDirectory(at: xlsxStage.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: xlsxStage.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)

        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>
            <sheet name="Sales" sheetId="1" r:id="rId1"/>
            <sheet name="Notes" sheetId="2" r:id="rId2"/>
          </sheets>
        </workbook>
        """
        let relsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
        </Relationships>
        """
        let sharedStringsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="3" uniqueCount="3">
          <si><t>Item</t></si>
          <si><t>Widget, Pro</t></si>
          <si><r><t>Hello </t></r><r><t>World</t></r></si>
        </sst>
        """
        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <cellXfs count="2">
            <xf numFmtId="0"/>
            <xf numFmtId="14"/>
          </cellXfs>
        </styleSheet>
        """
        let sheet1XML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1">
              <c r="A1" t="s"><v>0</v></c>
              <c r="C1" t="inlineStr"><is><t>Active</t></is></c>
              <c r="D1" t="inlineStr"><is><t>Date</t></is></c>
            </row>
            <row r="2">
              <c r="A2" t="s"><v>1</v></c>
              <c r="B2"><v>42</v></c>
              <c r="C2" t="b"><v>1</v></c>
              <c r="D2" s="1"><v>46374</v></c>
            </row>
          </sheetData>
        </worksheet>
        """
        let sheet2XML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1"><c r="A1" t="s"><v>2</v></c></row>
          </sheetData>
        </worksheet>
        """

        try workbookXML.write(to: xlsxStage.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)
        try relsXML.write(to: xlsxStage.appendingPathComponent("xl/_rels/workbook.xml.rels"), atomically: true, encoding: .utf8)
        try sharedStringsXML.write(to: xlsxStage.appendingPathComponent("xl/sharedStrings.xml"), atomically: true, encoding: .utf8)
        try stylesXML.write(to: xlsxStage.appendingPathComponent("xl/styles.xml"), atomically: true, encoding: .utf8)
        try sheet1XML.write(to: xlsxStage.appendingPathComponent("xl/worksheets/sheet1.xml"), atomically: true, encoding: .utf8)
        try sheet2XML.write(to: xlsxStage.appendingPathComponent("xl/worksheets/sheet2.xml"), atomically: true, encoding: .utf8)

        let xlsxURL = tmpRoot.appendingPathComponent("sample.xlsx")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProc.currentDirectoryURL = xlsxStage
        zipProc.arguments = ["-qr", xlsxURL.path, "xl"]
        try zipProc.run()
        zipProc.waitUntilExit()
        XCTAssertEqual(zipProc.terminationStatus, 0)

        let wb = OfficeDocumentEngine.loadExcelWorkbook(from: xlsxURL)
        XCTAssertNil(wb.errorMessage)
        XCTAssertFalse(wb.isLegacyXLS)
        XCTAssertEqual(wb.sheets.map(\.name), ["Sales", "Notes"])
        XCTAssertEqual(wb.sheets[0].columnCount, 4)
        XCTAssertEqual(wb.sheets[0].rows[0], ["Item", "", "Active", "Date"])
        XCTAssertEqual(wb.sheets[0].rows[1], ["Widget, Pro", "42", "TRUE", "2026-12-18"])
        XCTAssertEqual(wb.sheets[1].rows[0], ["Hello World"])

        let csv = OfficeDocumentEngine.serializeCSV(rows: wb.sheets[0].rows)
        XCTAssertTrue(csv.contains("\"Widget, Pro\",42,TRUE,2026-12-18"))

        // 5. Read-only protection: save() must never overwrite a binary Office file
        let originalBytes = try Data(contentsOf: xlsxURL)
        let loadedDoc = try EditorDocument.load(from: xlsxURL)
        XCTAssertTrue(loadedDoc.isReadOnly)
        XCTAssertTrue(loadedDoc.isBinaryPreviewOnly)
        XCTAssertFalse(loadedDoc.isDirty)
        loadedDoc.content = "corrupted"
        try loadedDoc.save()
        let afterSaveBytes = try Data(contentsOf: xlsxURL)
        XCTAssertEqual(originalBytes, afterSaveBytes)

        // 6. Excel in-place XML patching round-trip (edit cell + add row, preserve untouched Sheet 2)
        XCTAssertEqual(OfficeDocumentEngine.columnLetter(fromIndex: 0), "A")
        XCTAssertEqual(OfficeDocumentEngine.columnLetter(fromIndex: 2), "C")
        XCTAssertEqual(OfficeDocumentEngine.columnLetter(fromIndex: 26), "AA")
        XCTAssertEqual(OfficeDocumentEngine.serializeTSV(rows: [["A", "B"], ["1", "2"]]), "A\tB\n1\t2")

        var editedSheets = wb.sheets
        editedSheets[0].rows[1][1] = "99"
        editedSheets[0].rows.append(["New Item", "7", "FALSE", "2026-12-19"])
        try OfficeDocumentEngine.saveExcelWorkbook(
            sheets: editedSheets,
            modifiedSheetIDs: [editedSheets[0].id],
            to: xlsxURL
        )

        let reloadedWB = OfficeDocumentEngine.loadExcelWorkbook(from: xlsxURL)
        XCTAssertNil(reloadedWB.errorMessage)
        XCTAssertEqual(reloadedWB.sheets.map(\.name), ["Sales", "Notes"])
        XCTAssertEqual(reloadedWB.sheets[0].rows.count, 3)
        XCTAssertEqual(reloadedWB.sheets[0].rows[1][1], "99")
        XCTAssertEqual(reloadedWB.sheets[0].rows[2], ["New Item", "7", "FALSE", "2026-12-19"])
        XCTAssertEqual(reloadedWB.sheets[1].rows[0], ["Hello World"])

        // 7. Word .docx save round-trip + OOXML HTML rendering + binary dirty flag
        let updatedWordAttr = NSAttributedString(string: "Updated Sable Spec")
        try OfficeDocumentEngine.saveWordDocument(updatedWordAttr, to: docxURL)
        let reloadedWord = OfficeDocumentEngine.loadWordDocument(from: docxURL)
        XCTAssertNil(reloadedWord.errorMessage)
        XCTAssertTrue(reloadedWord.plainText.contains("Updated Sable Spec"))

        let htmlOutDir = tmpRoot.appendingPathComponent("docx_html_out", isDirectory: true)
        let renderedIndex = try OfficeDocumentEngine.renderDocxToHTMLBundle(
            from: docxURL,
            into: htmlOutDir,
            deskBackgroundHex: 0x1E1E1E
        )
        let renderedHTML = try String(contentsOf: renderedIndex, encoding: .utf8)
        XCTAssertTrue(renderedHTML.contains("Updated Sable Spec"))
        XCTAssertTrue(renderedHTML.contains("width: 816px"))

        loadedDoc.hasBinaryUnsavedChanges = true
        XCTAssertTrue(loadedDoc.isDirty)
    }

    func testExcelFormulasStylesStatsAutoWidthAndTSVPaste() throws {
        // 1. Numeric detection, column stats, auto-widths, and TSV paste parsing
        XCTAssertTrue(OfficeDocumentEngine.isNumericDisplayValue("1,234.50"))
        XCTAssertTrue(OfficeDocumentEngine.isNumericDisplayValue("$49.99"))
        XCTAssertTrue(OfficeDocumentEngine.isNumericDisplayValue("12.5%"))
        XCTAssertFalse(OfficeDocumentEngine.isNumericDisplayValue("2026-12-19"))
        XCTAssertFalse(OfficeDocumentEngine.isNumericDisplayValue("00123"))
        XCTAssertFalse(OfficeDocumentEngine.isNumericDisplayValue("Widget"))

        let sampleRows: [[String]] = [
            ["Item", "Price", "Note"],
            ["Alpha", "$10.50", "Short"],
            ["Beta", "20", "A much longer description that widens the column nicely"],
            ["Gamma", "1,000", ""],
            ["Delta", "N/A", "Ignored in numeric stats"]
        ]
        let stats = OfficeDocumentEngine.columnStats(in: sampleRows, column: 1, skipHeader: true)
        XCTAssertEqual(stats.nonEmptyCount, 4)
        XCTAssertEqual(stats.numericCount, 3)
        XCTAssertEqual(stats.sum, 1030.5, accuracy: 0.0001)
        XCTAssertEqual(stats.average, 343.5, accuracy: 0.0001)
        XCTAssertEqual(stats.min, 10.5, accuracy: 0.0001)
        XCTAssertEqual(stats.max, 1000.0, accuracy: 0.0001)

        let widths = OfficeDocumentEngine.autoColumnWidths(for: sampleRows, columnCount: 3)
        XCTAssertEqual(widths.count, 3)
        XCTAssertTrue(widths.allSatisfy { $0 >= 72 && $0 <= 320 })
        XCTAssertGreaterThan(widths[2], widths[0])

        let pasted = OfficeDocumentEngine.parseTSVForPaste("A\t10\r\nB\t20\r\n")
        XCTAssertEqual(pasted, [["A", "10"], ["B", "20"]])

        // 2. Real .xlsx with styles (bold, RGB fill, RGB text color) and <f> formulas
        let fm = FileManager.default
        let tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-xlsx-rich-test-\(UUID().uuidString)", isDirectory: true)
        let stage = tmpRoot.appendingPathComponent("src", isDirectory: true)
        try fm.createDirectory(at: stage.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: stage.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpRoot) }

        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets><sheet name="Budget" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
        """
        let relsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """
        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <fonts count="2">
            <font><name val="Calibri"/></font>
            <font><b/><color rgb="FF1F4E79"/></font>
          </fonts>
          <fills count="3">
            <fill><patternFill patternType="none"/></fill>
            <fill><patternFill patternType="gray125"/></fill>
            <fill><patternFill patternType="solid"><fgColor rgb="FFD9E1F2"/></patternFill></fill>
          </fills>
          <cellXfs count="2">
            <xf numFmtId="0" fontId="0" fillId="0"/>
            <xf numFmtId="0" fontId="1" fillId="2" applyFont="1" applyFill="1"/>
          </cellXfs>
        </styleSheet>
        """
        let sheet1XML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <cols><col min="1" max="1" width="24"/></cols>
          <sheetData>
            <row r="1">
              <c r="A1" s="1" t="inlineStr"><is><t>Item</t></is></c>
              <c r="B1" s="1" t="inlineStr"><is><t>Amount</t></is></c>
            </row>
            <row r="2">
              <c r="A2" t="inlineStr"><is><t>Server</t></is></c>
              <c r="B2"><v>120</v></c>
            </row>
            <row r="3">
              <c r="A3" t="inlineStr"><is><t>Total</t></is></c>
              <c r="B3" s="1"><f>SUM(B2:B2)</f><v>120</v></c>
            </row>
          </sheetData>
        </worksheet>
        """

        try workbookXML.write(to: stage.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)
        try relsXML.write(to: stage.appendingPathComponent("xl/_rels/workbook.xml.rels"), atomically: true, encoding: .utf8)
        try stylesXML.write(to: stage.appendingPathComponent("xl/styles.xml"), atomically: true, encoding: .utf8)
        try sheet1XML.write(to: stage.appendingPathComponent("xl/worksheets/sheet1.xml"), atomically: true, encoding: .utf8)

        let xlsxURL = tmpRoot.appendingPathComponent("budget.xlsx")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProc.currentDirectoryURL = stage
        zipProc.arguments = ["-qr", xlsxURL.path, "xl"]
        try zipProc.run()
        zipProc.waitUntilExit()
        XCTAssertEqual(zipProc.terminationStatus, 0)

        let wb = OfficeDocumentEngine.loadExcelWorkbook(from: xlsxURL)
        XCTAssertNil(wb.errorMessage)
        let sheet = try XCTUnwrap(wb.sheets.first)

        // Verify style extraction (bold + fill + text color)
        let headerStyle = sheet.cellStyles[ParsedExcelSheet.cellKey(row: 0, col: 0)]
        XCTAssertEqual(headerStyle?.isBold, true)
        XCTAssertEqual(headerStyle?.fillHex, "D9E1F2")
        XCTAssertEqual(headerStyle?.textColorHex, "1F4E79")

        // Verify formula extraction + cached value display
        let totalKey = ParsedExcelSheet.cellKey(row: 2, col: 1)
        XCTAssertEqual(sheet.formulas[totalKey], "SUM(B2:B2)")
        XCTAssertEqual(sheet.rows[2][1], "120")

        // Verify untouched formula + cached value survive saving another edited cell, AND new formula saves cleanly
        var edited = wb.sheets
        edited[0].rows[1][1] = "150"
        edited[0].rows.append(["Double", "=B2*2"])
        let newFormulaKey = ParsedExcelSheet.cellKey(row: 3, col: 1)
        edited[0].formulas[newFormulaKey] = "B2*2"
        edited[0].editedFormulaKeys.insert(newFormulaKey)

        try OfficeDocumentEngine.saveExcelWorkbook(
            sheets: edited,
            modifiedSheetIDs: [edited[0].id],
            to: xlsxURL
        )

        let reloaded = OfficeDocumentEngine.loadExcelWorkbook(from: xlsxURL)
        let reloadedSheet = try XCTUnwrap(reloaded.sheets.first)
        XCTAssertEqual(reloadedSheet.rows[1][1], "150")
        XCTAssertEqual(reloadedSheet.formulas[totalKey], "SUM(B2:B2)")
        XCTAssertEqual(reloadedSheet.rows[2][1], "120") // untouched cached value preserved
        XCTAssertEqual(reloadedSheet.formulas[newFormulaKey], "B2*2")
        XCTAssertEqual(reloadedSheet.rows[3][1], "=B2*2") // newly written formula has no stale cached value
        XCTAssertEqual(reloadedSheet.cellStyles[ParsedExcelSheet.cellKey(row: 0, col: 0)]?.isBold, true)
    }

    @MainActor
    func testExcelBlankRowsDateSerialsShiftedStylesAndBinarySaveHandler() throws {
        // 1. ISO date <-> Excel 1900 serial date round-trip
        XCTAssertEqual(OfficeDocumentEngine.excelSerialDate(fromISO: "2026-12-18"), 46374)
        XCTAssertEqual(OfficeDocumentEngine.formatExcelSerialDate(46374), "2026-12-18")
        XCTAssertNil(OfficeDocumentEngine.excelSerialDate(fromISO: "2026-02-31"))
        XCTAssertNil(OfficeDocumentEngine.excelSerialDate(fromISO: "not-a-date"))

        // 2. Sparse sheet with intermediate blank row 2 + date cell in row 3
        let fm = FileManager.default
        let tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-xlsx-audit-test-\(UUID().uuidString)", isDirectory: true)
        let stage = tmpRoot.appendingPathComponent("src", isDirectory: true)
        try fm.createDirectory(at: stage.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: stage.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpRoot) }

        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets><sheet name="Schedule" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
        """
        let relsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """
        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <fonts count="2">
            <font><name val="Calibri"/></font>
            <font><b/></font>
          </fonts>
          <cellXfs count="3">
            <xf numFmtId="0" fontId="0"/>
            <xf numFmtId="14" fontId="0"/>
            <xf numFmtId="0" fontId="1" applyFont="1"/>
          </cellXfs>
        </styleSheet>
        """
        let sheet1XML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1">
              <c r="A1" s="2" t="inlineStr"><is><t>Milestone</t></is></c>
              <c r="B1" s="2" t="inlineStr"><is><t>Due</t></is></c>
            </row>
            <row r="3">
              <c r="A3" t="inlineStr"><is><t>Launch</t></is></c>
              <c r="B3" s="1"><v>46374</v></c>
            </row>
          </sheetData>
        </worksheet>
        """

        try workbookXML.write(to: stage.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)
        try relsXML.write(to: stage.appendingPathComponent("xl/_rels/workbook.xml.rels"), atomically: true, encoding: .utf8)
        try stylesXML.write(to: stage.appendingPathComponent("xl/styles.xml"), atomically: true, encoding: .utf8)
        try sheet1XML.write(to: stage.appendingPathComponent("xl/worksheets/sheet1.xml"), atomically: true, encoding: .utf8)

        let xlsxURL = tmpRoot.appendingPathComponent("schedule.xlsx")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProc.currentDirectoryURL = stage
        zipProc.arguments = ["-qr", xlsxURL.path, "xl"]
        try zipProc.run()
        zipProc.waitUntilExit()
        XCTAssertEqual(zipProc.terminationStatus, 0)

        let wb = OfficeDocumentEngine.loadExcelWorkbook(from: xlsxURL)
        let sheet = try XCTUnwrap(wb.sheets.first)
        // Intermediate blank row 2 must be preserved so Launch remains at index 2 (Excel row 3)
        XCTAssertEqual(sheet.rows.count, 3)
        XCTAssertEqual(sheet.rows[1], ["", ""])
        XCTAssertEqual(sheet.rows[2], ["Launch", "2026-12-18"])
        XCTAssertEqual(sheet.xmlStyleIndices[ParsedExcelSheet.cellKey(row: 2, col: 1)], "1")

        // Edit A3 and save — verify B3 stays numeric Excel serial date <v>46374</v> (not inlineStr)
        var edited = wb.sheets
        edited[0].rows[2][0] = "Public Launch"
        try OfficeDocumentEngine.saveExcelWorkbook(sheets: edited, modifiedSheetIDs: [edited[0].id], to: xlsxURL)

        let checkDir = tmpRoot.appendingPathComponent("verify", isDirectory: true)
        try fm.createDirectory(at: checkDir, withIntermediateDirectories: true)
        let unzipProc = Process()
        unzipProc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzipProc.arguments = ["-qq", "-o", xlsxURL.path, "-d", checkDir.path]
        try unzipProc.run()
        unzipProc.waitUntilExit()
        let savedXML = try String(contentsOf: checkDir.appendingPathComponent("xl/worksheets/sheet1.xml"), encoding: .utf8)
        XCTAssertTrue(savedXML.contains("<row r=\"3\">"))
        XCTAssertTrue(savedXML.contains("<v>46374</v>"))
        XCTAssertFalse(savedXML.contains("2026-12-18"))

        // 3. Binary save handler fires synchronously via WorkspaceState.saveActiveDocument()
        let ws = WorkspaceState(restorePreviousSession: false)
        ws.openFile(xlsxURL)
        let activeDoc = try XCTUnwrap(ws.activeDocument)
        XCTAssertTrue(activeDoc.isBinaryPreviewOnly)
        var handlerCalled = false
        activeDoc.hasBinaryUnsavedChanges = true
        activeDoc.binarySaveHandler = {
            handlerCalled = true
            activeDoc.hasBinaryUnsavedChanges = false
            return true
        }
        ws.saveActiveDocument()
        XCTAssertTrue(handlerCalled)
        XCTAssertFalse(activeDoc.isDirty)
    }

    @MainActor
    func testExcelCalcChainRemovalDateFormulaAndInactiveDraftSave() throws {
        let fm = FileManager.default
        let tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sable-xlsx-calcchain-test-\(UUID().uuidString)", isDirectory: true)
        let stage = tmpRoot.appendingPathComponent("src", isDirectory: true)
        try fm.createDirectory(at: stage.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: stage.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpRoot) }

        let contentTypesXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/calcChain.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.calcChain+xml"/>
        </Types>
        """
        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets><sheet name="Dates" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
        """
        let relsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/calcChain" Target="calcChain.xml"/>
        </Relationships>
        """
        let calcChainXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <calcChain xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><c r="B2" i="1"/></calcChain>
        """
        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <cellXfs count="2">
            <xf numFmtId="0"/>
            <xf numFmtId="14"/>
          </cellXfs>
        </styleSheet>
        """
        let sheet1XML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1">
              <c r="A1" t="inlineStr"><is><t>Label</t></is></c>
              <c r="B1" t="inlineStr"><is><t>FormulaDate</t></is></c>
            </row>
            <row r="2">
              <c r="A2" t="inlineStr"><is><t>Original</t></is></c>
              <c r="B2" s="1"><f>TODAY()</f><v>46374</v></c>
            </row>
          </sheetData>
        </worksheet>
        """

        try contentTypesXML.write(to: stage.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try workbookXML.write(to: stage.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)
        try relsXML.write(to: stage.appendingPathComponent("xl/_rels/workbook.xml.rels"), atomically: true, encoding: .utf8)
        try calcChainXML.write(to: stage.appendingPathComponent("xl/calcChain.xml"), atomically: true, encoding: .utf8)
        try stylesXML.write(to: stage.appendingPathComponent("xl/styles.xml"), atomically: true, encoding: .utf8)
        try sheet1XML.write(to: stage.appendingPathComponent("xl/worksheets/sheet1.xml"), atomically: true, encoding: .utf8)

        let xlsxURL = tmpRoot.appendingPathComponent("dates.xlsx")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProc.currentDirectoryURL = stage
        zipProc.arguments = ["-qr", xlsxURL.path, "."]
        try zipProc.run()
        zipProc.waitUntilExit()
        XCTAssertEqual(zipProc.terminationStatus, 0)

        // Simulate inactive tab: attach Excel draft directly on EditorDocument with binarySaveHandler == nil
        let doc = try EditorDocument.load(from: xlsxURL)
        var wbSheets = OfficeDocumentEngine.loadExcelWorkbook(from: xlsxURL).sheets
        wbSheets[0].rows[1][0] = "Edited While Inactive"
        doc.excelDraftSheets = wbSheets
        doc.excelModifiedSheetIDs = [wbSheets[0].id]
        doc.hasBinaryUnsavedChanges = true
        doc.binarySaveHandler = nil

        let saved = try doc.saveBinaryDraft()
        XCTAssertTrue(saved)
        XCTAssertFalse(doc.isDirty)

        // Verify calcChain.xml and its references were stripped AND untouched date formula kept numeric serial <v>46374</v>
        let verifyDir = tmpRoot.appendingPathComponent("verify", isDirectory: true)
        try fm.createDirectory(at: verifyDir, withIntermediateDirectories: true)
        let unzipProc = Process()
        unzipProc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzipProc.arguments = ["-qq", "-o", xlsxURL.path, "-d", verifyDir.path]
        try unzipProc.run()
        unzipProc.waitUntilExit()

        XCTAssertFalse(fm.fileExists(atPath: verifyDir.appendingPathComponent("xl/calcChain.xml").path))
        let ctAfter = try String(contentsOf: verifyDir.appendingPathComponent("[Content_Types].xml"), encoding: .utf8)
        let relsAfter = try String(contentsOf: verifyDir.appendingPathComponent("xl/_rels/workbook.xml.rels"), encoding: .utf8)
        let sheetAfter = try String(contentsOf: verifyDir.appendingPathComponent("xl/worksheets/sheet1.xml"), encoding: .utf8)
        XCTAssertFalse(ctAfter.lowercased().contains("calcchain"))
        XCTAssertFalse(relsAfter.lowercased().contains("calcchain"))
        XCTAssertTrue(sheetAfter.contains("<f>TODAY()</f><v>46374</v>"))
        XCTAssertTrue(sheetAfter.contains("Edited While Inactive"))
    }
}
