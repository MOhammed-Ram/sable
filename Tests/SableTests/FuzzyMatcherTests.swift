import XCTest
@testable import Sable

final class FuzzyMatcherTests: XCTestCase {
    func testExactAndSubsequenceMatch() {
        let exact = FuzzyMatcher.match(query: "Theme.swift", target: "Sources/Sable/Models/Theme.swift")
        XCTAssertNotNil(exact)

        let fuzzy = FuzzyMatcher.match(query: "tsw", target: "Sources/Sable/Models/Theme.swift")
        XCTAssertNotNil(fuzzy)
        XCTAssertEqual(fuzzy?.matchedIndices.count, 3)

        let miss = FuzzyMatcher.match(query: "zzz", target: "Sources/Sable/Models/Theme.swift")
        XCTAssertNil(miss)
    }

    func testBasenameAndConsecutiveRanking() {
        let better = FuzzyMatcher.match(query: "editor", target: "Sources/Editor.swift")!
        let worse = FuzzyMatcher.match(query: "editor", target: "e_x_d_x_i_x_t_x_o_x_r.txt")!
        XCTAssertGreaterThan(better.score, worse.score)
    }
}
