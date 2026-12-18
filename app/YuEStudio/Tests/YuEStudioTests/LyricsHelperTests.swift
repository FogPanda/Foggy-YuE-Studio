import XCTest
@testable import YuEStudio

final class LyricsHelperTests: XCTestCase {
    func testStatsCountsSectionsLinesWordsAndSyllables() {
        let lyrics = """
        [Verse]
        Hello there
        Sing with me

        [Chorus]
        Morning light
        """
        let stats = LyricsHelper.stats(lyrics)
        XCTAssertEqual(stats.sections, ["Verse", "Chorus"])
        XCTAssertEqual(stats.lineCount, 3)
        XCTAssertEqual(stats.wordCount, 7)
        XCTAssertEqual(stats.syllableCount, 9)
        XCTAssertTrue(stats.summary.contains("3 lines"))
        XCTAssertTrue(stats.summary.contains("2 sections"))
        XCTAssertTrue(stats.summary.contains("7 words"))
    }

    func testEmptyLyricsHaveZeroStatsAndHelpfulSummary() {
        let stats = LyricsHelper.stats("   \n\n  ")
        XCTAssertEqual(stats.sections, [])
        XCTAssertEqual(stats.lineCount, 0)
        XCTAssertEqual(stats.wordCount, 0)
        XCTAssertEqual(stats.syllableCount, 0)
        XCTAssertTrue(stats.summary.contains("no sections yet"))
    }

    func testSyllableEstimateHandlesCommonWords() {
        XCTAssertEqual(LyricsHelper.syllableEstimate("hello"), 2)
        XCTAssertEqual(LyricsHelper.syllableEstimate("there"), 1)
        XCTAssertEqual(LyricsHelper.syllableEstimate("table"), 2)
        XCTAssertEqual(LyricsHelper.syllableEstimate("night"), 1)
        XCTAssertEqual(LyricsHelper.syllableEstimate(""), 0)
    }

    func testInsertingSectionAddsSpacingWithoutTrailingWhitespaceDuplication() {
        XCTAssertEqual(LyricsHelper.inserting(section: "Verse", into: ""), "[Verse]\n")
        XCTAssertEqual(LyricsHelper.inserting(section: "Chorus", into: "[Verse]\nHello\n\n"),
                       "[Verse]\nHello\n\n[Chorus]\n")
    }
}
