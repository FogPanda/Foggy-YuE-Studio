import XCTest
@testable import YuEStudio

final class SongTrimTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongTrimTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testNormalizedClampsRangesAndEnforcesMinimumLength() {
        let full = SongTrim.normalized(start: -5, end: 100, duration: 60)
        XCTAssertEqual(full, SongTrim(start: 0, end: 60))
        XCTAssertFalse(full!.isEffective(duration: 60))

        let clampedStart = SongTrim.normalized(start: 59.9, end: 60, duration: 60)
        XCTAssertEqual(clampedStart, SongTrim(start: 59.5, end: 60))

        let shortcut = SongTrim.normalized(start: 10, end: 2, duration: 60)
        XCTAssertEqual(shortcut, SongTrim(start: 10, end: 10.5))

        let clampedEnd = SongTrim.normalized(start: 2, end: 99, duration: 12)
        XCTAssertEqual(clampedEnd, SongTrim(start: 2, end: 12))
        XCTAssertTrue(clampedEnd!.isEffective(duration: 12))

        XCTAssertNil(SongTrim.normalized(start: 0, end: 0.2, duration: 0.2))
        XCTAssertNil(SongTrim.normalized(start: .nan, end: 10, duration: 60))
        XCTAssertNil(SongTrim.normalized(start: 0, end: .infinity, duration: 60))
    }

    func testEffectiveRangeFallsBackToWholeSong() {
        let whole = SongTrim.range(for: SongTrim(start: 0, end: 30), duration: 30)
        XCTAssertEqual(whole.start, 0)
        XCTAssertEqual(whole.end, 30)

        let trimmed = SongTrim.range(for: SongTrim(start: 2, end: 12), duration: 30)
        XCTAssertEqual(trimmed.start, 2)
        XCTAssertEqual(trimmed.end, 12)

        let stale = SongTrim.range(for: SongTrim(start: 2, end: 90), duration: 30)
        XCTAssertEqual(stale.start, 2)
        XCTAssertEqual(stale.end, 30)

        let invalid = SongTrim.range(for: SongTrim(start: .nan, end: 5), duration: 30)
        XCTAssertEqual(invalid.start, 0)
        XCTAssertEqual(invalid.end, 30)

        let noDuration = SongTrim.range(for: SongTrim(start: 2, end: 12), duration: 0)
        XCTAssertEqual(noDuration.start, 0)
        XCTAssertEqual(noDuration.end, 0)
    }

    func testSaveLoadAndRemoveRoundTrip() throws {
        let trim = SongTrim(start: 1.5, end: 3.25)
        try SongTrim.save(trim, in: directory)
        XCTAssertEqual(SongTrim.load(in: directory, duration: 10), trim)

        // A trim past the end is clamped to the song's length.
        try SongTrim.save(SongTrim(start: 1, end: 99), in: directory)
        XCTAssertEqual(SongTrim.load(in: directory, duration: 5), SongTrim(start: 1, end: 5))

        // A full-length range is treated as no trim at all.
        try SongTrim.save(SongTrim(start: 0, end: 5), in: directory)
        XCTAssertNil(SongTrim.load(in: directory, duration: 5))

        try SongTrim.save(trim, in: directory)
        try SongTrim.remove(in: directory)
        XCTAssertNil(SongTrim.load(in: directory, duration: 10))
        XCTAssertNoThrow(try SongTrim.remove(in: directory))
    }

    func testMalformedSidecarIsIgnored() throws {
        try Data("not json".utf8).write(to: SongTrim.fileURL(in: directory))
        XCTAssertNil(SongTrim.load(in: directory, duration: 30))
        try Data(#"{"start": "oops", "end": 4}"#.utf8).write(to: SongTrim.fileURL(in: directory))
        XCTAssertNil(SongTrim.load(in: directory, duration: 30))
    }

    func testWaveformReturnsNormalizedPeaks() throws {
        let audio = directory.appendingPathComponent("tone.flac")
        try AudioFixture.writeTone(to: audio, seconds: 2)
        let peaks = SongTrim.waveform(for: audio, buckets: 64)
        XCTAssertEqual(peaks.count, 64)
        XCTAssertEqual(peaks.max() ?? 0, 1, accuracy: 0.001)
        XCTAssertTrue(peaks.allSatisfy { $0 > 0.1 })
        XCTAssertTrue(SongTrim.waveform(for: directory.appendingPathComponent("missing.flac")).isEmpty)
    }

    func testSongIsTrimmedOnlyWhenRangeIsEffective() {
        var song = Song(run: "run", index: 1, path: directory.appendingPathComponent("audio.flac").path,
                        score: "", seconds: 30, seed: 1, truncated: false, status: .ready)
        XCTAssertFalse(song.isTrimmed)
        song.trim = SongTrim(start: 0, end: 30)
        XCTAssertFalse(song.isTrimmed)
        song.trim = SongTrim(start: 2, end: 12)
        XCTAssertTrue(song.isTrimmed)
        XCTAssertEqual(song.effectiveTrim, SongTrim(start: 2, end: 12))
        song.status = .stalled
        XCTAssertFalse(song.isTrimmed)
    }
}
