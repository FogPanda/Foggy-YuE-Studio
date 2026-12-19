import XCTest
@testable import YuEStudio

final class LyricsFollowTests: XCTestCase {
    func testLinesAreTimedProportionallyToLength() {
        let lyrics = "[Verse]\nShort line\nA much longer line with many more words in it\n\n[Chorus]\nLa la"
        let lines = LyricsTimeline.build(lyrics, duration: 100)
        XCTAssertEqual(lines.map(\.text), ["[Verse]", "Short line", "A much longer line with many more words in it", "[Chorus]", "La la"])
        XCTAssertTrue(lines[0].isSection)
        XCTAssertEqual(lines[0].start, lines[1].start, accuracy: 0.001)
        XCTAssertEqual(lines[3].start, lines[4].start, accuracy: 0.001)

        let timed = lines.filter(\.timed)
        XCTAssertEqual(timed.count, 3)
        let first = lines[1], second = lines[2], third = lines[4]
        XCTAssertEqual(first.start, 0, accuracy: 0.001)
        XCTAssertEqual(first.end, second.start, accuracy: 0.001)
        XCTAssertEqual(second.end, third.start, accuracy: 0.001)
        XCTAssertEqual(third.end, 100, accuracy: 0.001)
        // The long line occupies more time than the short ones.
        XCTAssertGreaterThan(second.end - second.start, first.end - first.start)
    }

    func testPauseMarkersKeepTimeAndInstrumentalSectionsGetRoom() {
        let lyrics = "[Intro]\nFirst line\nSecond line\n[Outro]"
        let lines = LyricsTimeline.build(lyrics, duration: 60)
        XCTAssertEqual(lines.count, 4)
        XCTAssertTrue(lines[0].isPause)
        XCTAssertTrue(lines[0].timed)
        XCTAssertTrue(lines[3].isPause)
        XCTAssertTrue(lines[3].timed)
        XCTAssertEqual(lines[0].start, 0, accuracy: 0.001)
        XCTAssertEqual(lines[3].end, 60, accuracy: 0.001)
        // Intro and outro share the non-sung time; the two sung lines sit between them.
        XCTAssertGreaterThan(lines[0].end - lines[0].start, 0)
        XCTAssertEqual(lines[1].start, lines[0].end, accuracy: 0.001)
        XCTAssertEqual(lines[2].start, lines[1].end, accuracy: 0.001)
        XCTAssertEqual(lines[3].start, lines[2].end, accuracy: 0.001)
    }

    func testEmptyAndMarkerOnlyLyricsAreUntimed() {
        XCTAssertTrue(LyricsTimeline.build("", duration: 100).isEmpty)
        XCTAssertTrue(LyricsTimeline.build("   \n\n  ", duration: 100).isEmpty)

        let sections = LyricsTimeline.build("[Verse]\n[Chorus]", duration: 100)
        XCTAssertEqual(sections.count, 2)
        XCTAssertFalse(sections.contains(where: \.timed))
        XCTAssertNil(LyricsTimeline.activeIndex(at: 10, in: sections))
    }

    func testActiveIndexFollowsTheClockAndClampsAtTheEnds() {
        let lines = LyricsTimeline.build("One two\nThree four\nFive six", duration: 90)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: -5, in: lines), 0)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: 0, in: lines), 0)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: 10, in: lines), 0)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: 30, in: lines), 1)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: 45, in: lines), 1)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: 60, in: lines), 2)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: 90, in: lines), 2)
        XCTAssertEqual(LyricsTimeline.activeIndex(at: 500, in: lines), 2)
    }

    func testOffsetLabelShowsSignAndZero() {
        XCTAssertEqual(LyricsTimeline.offsetLabel(0), "0.0 s")
        XCTAssertEqual(LyricsTimeline.offsetLabel(0.01), "0.0 s")
        XCTAssertEqual(LyricsTimeline.offsetLabel(1.5), "+1.5 s")
        XCTAssertEqual(LyricsTimeline.offsetLabel(-2), "-2.0 s")
    }

    func testLyricLinesTolerateWhitespaceAndLongGlitchyText() {
        let lyrics = "  [Verse]  \r\n  Hello   world  \r\n\r\n" + String(repeating: "la ", count: 200)
        let lines = LyricsTimeline.build(lyrics, duration: 120)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].text, "[Verse]")
        XCTAssertEqual(lines[1].text, "Hello   world")
        let timed = lines.filter(\.timed)
        XCTAssertEqual(timed.last?.end ?? -1, 120, accuracy: 0.001)
        // A repeated huge line stays bounded inside the duration.
        for line in lines where line.timed {
            XCTAssertGreaterThanOrEqual(line.start, 0)
            XCTAssertLessThanOrEqual(line.end, 120.0001)
        }
    }

    func testSyncMovesTheLineStartToTheCurrentClockAndClamps() {
        // The highlighted line starts at 40 s; playback is already at 46 s, so it is 6 s ahead.
        XCTAssertEqual(LyricsTimeline.syncedOffset(lineStart: 40, playbackTime: 46), -6, accuracy: 0.001)
        XCTAssertEqual(LyricsTimeline.syncedOffset(lineStart: 70, playbackTime: 62), 8, accuracy: 0.001)
        XCTAssertEqual(LyricsTimeline.syncedOffset(lineStart: 0, playbackTime: 500), -30, accuracy: 0.001)
        XCTAssertEqual(LyricsTimeline.syncedOffset(lineStart: 500, playbackTime: 0), 30, accuracy: 0.001)
    }
}

final class LyricOffsetStoreTests: XCTestCase {
    private var url: URL!

    override func setUpWithError() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricOffsetStoreTests-\(UUID().uuidString)/lyric-offsets.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func testMissingFileMeansZeroForEverySong() {
        XCTAssertTrue(LyricOffsetStore.all(at: url).isEmpty)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/a.flac", at: url), 0)
    }

    func testOffsetSurvivesAReopenAndIsKeyedBySongPath() {
        LyricOffsetStore.setOffset(-4.5, for: "/songs/a.flac", at: url)
        LyricOffsetStore.setOffset(2, for: "/songs/b.flac", at: url)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/a.flac", at: url), -4.5, accuracy: 0.001)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/b.flac", at: url), 2, accuracy: 0.001)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/c.flac", at: url), 0)
    }

    func testNearZeroClearsTheEntryAndTheFileStaysReadable() {
        LyricOffsetStore.setOffset(3, for: "/songs/a.flac", at: url)
        LyricOffsetStore.setOffset(0.01, for: "/songs/a.flac", at: url)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/a.flac", at: url), 0)
        XCTAssertTrue(LyricOffsetStore.all(at: url).isEmpty)
    }

    func testOffsetsAreClampedToTheSliderRange() {
        LyricOffsetStore.setOffset(400, for: "/songs/a.flac", at: url)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/a.flac", at: url), 30, accuracy: 0.001)
        LyricOffsetStore.setOffset(-400, for: "/songs/a.flac", at: url)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/a.flac", at: url), -30, accuracy: 0.001)
    }

    func testEmptyPathsAndInvalidValuesAreIgnored() throws {
        LyricOffsetStore.setOffset(5, for: "", at: url)
        XCTAssertTrue(LyricOffsetStore.all(at: url).isEmpty)
        XCTAssertEqual(LyricOffsetStore.offset(for: "", at: url), 0)

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let raw: [String: Any] = [
            "/songs/good.flac": 6,
            "/songs/zero.flac": 0.01,
            "/songs/huge.flac": 900,
            "/songs/text.flac": "not a number",
            "": 2,
        ]
        try JSONSerialization.data(withJSONObject: raw).write(to: url)
        let all = LyricOffsetStore.all(at: url)
        XCTAssertEqual(all["/songs/good.flac"] ?? 0, 6, accuracy: 0.001)
        XCTAssertEqual(all["/songs/huge.flac"] ?? 0, 30, accuracy: 0.001)
        XCTAssertNil(all["/songs/zero.flac"])
        XCTAssertNil(all["/songs/text.flac"])
        XCTAssertNil(all[""])
    }

    func testUnreadableFileIsTreatedAsEmpty() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(LyricOffsetStore.all(at: url).isEmpty)
        XCTAssertEqual(LyricOffsetStore.offset(for: "/songs/a.flac", at: url), 0)
    }
}
