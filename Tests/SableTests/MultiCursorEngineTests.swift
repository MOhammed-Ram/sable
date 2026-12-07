import XCTest
@testable import Sable

final class MultiCursorEngineTests: XCTestCase {
    func testSelectNextOccurrenceAndSimultaneousEdit() {
        let text = "let foo = 1\nlet bar = foo + foo"
        // Start caret inside first "foo" at index 5
        var cursors = [CursorSelection(caret: 5)]

        // First ⌘D selects word "foo"
        cursors = MultiCursorEngine.selectNextOccurrence(in: text, cursors: cursors)
        XCTAssertEqual(cursors.count, 1)
        XCTAssertEqual((text as NSString).substring(with: cursors[0].nsRange), "foo")

        // Second ⌘D selects second "foo"
        cursors = MultiCursorEngine.selectNextOccurrence(in: text, cursors: cursors)
        XCTAssertEqual(cursors.count, 2)

        // Third ⌘D selects third "foo"
        cursors = MultiCursorEngine.selectNextOccurrence(in: text, cursors: cursors)
        XCTAssertEqual(cursors.count, 3)

        // Typing "count" replaces all three simultaneously
        let edited = MultiCursorEngine.insertText("count", in: text, cursors: cursors)
        XCTAssertEqual(edited.text, "let count = 1\nlet bar = count + count")
        XCTAssertEqual(edited.cursors.count, 3)

        // Backspace removes 't' from all three simultaneously
        let backspaced = MultiCursorEngine.deleteBackward(in: edited.text, cursors: edited.cursors)
        XCTAssertEqual(backspaced.text, "let coun = 1\nlet bar = coun + coun")
    }

    func testSplitSelectionIntoLinesAndMultiLinePaste() {
        let text = "alpha\nbeta\ngamma"
        let full = [CursorSelection(anchor: 0, head: text.count)]
        let split = MultiCursorEngine.splitSelectionIntoLines(in: text, cursors: full)
        XCTAssertEqual(split.count, 3)

        let pasted = MultiCursorEngine.insertText(" 1\n 2\n 3", in: text, cursors: split)
        XCTAssertEqual(pasted.text, "alpha 1\nbeta 2\ngamma 3")
    }

    func testToggleCommentAndDuplicateLine() {
        let text = "    let a = 1\n    let b = 2"
        let cursors = [CursorSelection(anchor: 0, head: text.count)]

        let commented = MultiCursorEngine.toggleComment(in: text, cursors: cursors, prefix: "//")
        XCTAssertEqual(commented.text, "    // let a = 1\n    // let b = 2")

        let uncommented = MultiCursorEngine.toggleComment(in: commented.text, cursors: commented.cursors, prefix: "//")
        XCTAssertEqual(uncommented.text, text)

        let duplicated = MultiCursorEngine.duplicateLines(in: "hello\nworld", cursors: [CursorSelection(caret: 2)])
        XCTAssertEqual(duplicated.text, "hello\nhello\nworld")
    }
}
