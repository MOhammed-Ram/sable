import XCTest
@testable import Sable

final class SyntaxAndSearchTests: XCTestCase {
    func testSwiftSyntaxHighlighting() {
        let code = """
        // Comment with func inside
        struct Demo {
            let value = "hello"
            func compute() -> Int { return 42 }
        }
        """
        let tokens = SyntaxHighlighter.shared.tokenize(code, language: .swift)
        XCTAssertTrue(tokens.contains(where: { $0.kind == .comment }))
        XCTAssertTrue(tokens.contains(where: { $0.kind == .keyword }))
        XCTAssertTrue(tokens.contains(where: { $0.kind == .string }))
        XCTAssertTrue(tokens.contains(where: { $0.kind == .number }))
        XCTAssertTrue(tokens.contains(where: { $0.kind == .type }))
        XCTAssertTrue(tokens.contains(where: { $0.kind == .function }))

        // Ensure keywords inside comments are not double-tokenized
        let commentToken = tokens.first(where: { $0.kind == .comment })!
        let overlappingKeyword = tokens.first {
            $0.kind == .keyword && NSIntersectionRange($0.range, commentToken.range).length > 0
        }
        XCTAssertNil(overlappingKeyword)
    }

    func testRegexFindReplaceAndSymbolExtraction() {
        let code = """
        struct Alpha {}
        func betaOne() {}
        func betaTwo() {}
        """
        let matches = SearchEngine.findMatches(in: code, query: "beta\\w+", options: SearchOptions(useRegex: true))
        XCTAssertEqual(matches.count, 2)
        XCTAssertEqual(matches[0].line, 2)
        XCTAssertEqual(matches[1].line, 3)

        let replaced = SearchEngine.replaceAll(in: code, query: "beta", replacement: "gamma", options: SearchOptions())
        XCTAssertEqual(replaced.count, 2)
        XCTAssertTrue(replaced.text.contains("gammaOne"))

        let symbols = SearchEngine.extractSymbols(in: code, language: .swift)
        XCTAssertEqual(symbols.map(\.name), ["Alpha", "betaOne", "betaTwo"])
    }

    @MainActor
    func testEditorLayoutProducesNonEmptyGlyphsAndDefaultNativeTheme() {
        let composite = EditorCompositeNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        composite.textView.loadDocumentText("import Foundation\nlet x = 42\nprint(x)", language: .swift)
        composite.layout()

        let lm = composite.textView.layoutManager!
        let tc = composite.textView.textContainer!
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc)
        XCTAssertGreaterThan(used.width, 20)
        XCTAssertGreaterThan(used.height, 20)
        XCTAssertGreaterThan(lm.numberOfGlyphs, 0)

        // Verify Native macOS Dark is default and no theme name contains "Sublime"
        let ws = WorkspaceState()
        XCTAssertEqual(ws.themeID, .nativeDark)
        for themeID in EditorThemeID.allCases {
            XCTAssertFalse(themeID.displayName.localizedCaseInsensitiveContains("sublime"))
            XCTAssertFalse(themeID.shortName.localizedCaseInsensitiveContains("sublime"))
        }
    }
}
