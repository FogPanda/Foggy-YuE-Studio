import XCTest
@testable import YuEStudio

final class SongScanTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongScanTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func testMissingRootIsEmpty() {
        XCTAssertEqual(Song.scan(root.appendingPathComponent("absent")), [])
    }

    func testReadyAndStalledSongsAreScanned() throws {
        let run = root.appendingPathComponent("20261214-120000")
        let ready = run.appendingPathComponent("song1")
        try write("", to: ready.appendingPathComponent("audio.flac"))
        try write(#"{"seed": 42, "style": "warm"}"#, to: ready.appendingPathComponent("request.json"))
        try write(#"{"audio_seconds": 61.5, "title": "Neon", "quality": "draft", "truncated": {"a": true}}"#,
                  to: ready.appendingPathComponent("result.json"))
        try write("X:1\nK:C\n", to: ready.appendingPathComponent("score.abc"))

        let stalled = run.appendingPathComponent("song2")
        try write("", to: stalled.appendingPathComponent("semantic.npy"))
        try write("{}", to: stalled.appendingPathComponent("plan_manifest.json"))
        try write(#"{"frames": 500.0, "title": "Tokens only"}"#, to: stalled.appendingPathComponent("tokens.json"))

        // A folder with neither audio nor tokens is ignored.
        try FileManager.default.createDirectory(at: run.appendingPathComponent("song3"), withIntermediateDirectories: true)

        let songs = Song.scan(root).sorted { $0.index < $1.index }
        XCTAssertEqual(songs.count, 2)

        XCTAssertEqual(songs[0].run, "20261214-120000")
        XCTAssertEqual(songs[0].status, .ready)
        XCTAssertEqual(songs[0].seed, 42)
        XCTAssertEqual(songs[0].seconds, 61.5)
        XCTAssertEqual(songs[0].title, "Neon")
        XCTAssertEqual(songs[0].quality, "draft")
        XCTAssertTrue(songs[0].truncated)
        XCTAssertEqual(songs[0].score, "X:1\nK:C\n")
        XCTAssertEqual(URL(fileURLWithPath: songs[0].path).resolvingSymlinksInPath().path,
                       ready.appendingPathComponent("audio.flac").resolvingSymlinksInPath().path)
        XCTAssertEqual(songs[1].status, .stalled)
        XCTAssertEqual(songs[1].seconds, 20)          // frames / 25
        XCTAssertEqual(songs[1].title, "Tokens only")
        XCTAssertEqual(songs[1].seed, 0)
        XCTAssertFalse(songs[1].truncated)
        XCTAssertFalse(songs[1].hasRequest)
    }

    func testScanReadsSavedTrimAndIgnoresFullRangeTrim() throws {
        let dir = root.appendingPathComponent("run/song1")
        try write("", to: dir.appendingPathComponent("audio.flac"))
        try write(#"{"audio_seconds": 30, "seed": 9}"#, to: dir.appendingPathComponent("result.json"))
        try SongTrim.save(SongTrim(start: 2, end: 12), in: dir)

        var songs = Song.scan(root)
        XCTAssertEqual(songs.count, 1)
        XCTAssertEqual(songs[0].trim, SongTrim(start: 2, end: 12))
        XCTAssertTrue(songs[0].isTrimmed)
        XCTAssertEqual(songs[0].effectiveTrim, SongTrim(start: 2, end: 12))

        try SongTrim.save(SongTrim(start: 0, end: 30), in: dir)
        songs = Song.scan(root)
        XCTAssertNil(songs[0].trim)
        XCTAssertFalse(songs[0].isTrimmed)
    }

    func testTruncationAlsoComesFromTokens() throws {
        let dir = root.appendingPathComponent("run/song1")
        try write("", to: dir.appendingPathComponent("audio.flac"))
        try write(#"{"truncated": true}"#, to: dir.appendingPathComponent("tokens.json"))
        let songs = Song.scan(root)
        XCTAssertEqual(songs.count, 1)
        XCTAssertTrue(songs[0].truncated)
    }

    func testScanKeepsSavedStageTimingsForEstimates() throws {
        let dir = root.appendingPathComponent("run/song1")
        try write("", to: dir.appendingPathComponent("audio.flac"))
        try write(#"{"audio_seconds": 271.36, "ode_steps": 32, "quality": "full", "model": "m4.6", "timing": {"semantic": {"seconds": 281.01}, "nar_seconds": 664.06, "vae_seconds": 241.11}}"#,
                  to: dir.appendingPathComponent("result.json"))
        let songs = Song.scan(root)
        XCTAssertEqual(songs.count, 1)
        XCTAssertEqual(songs[0].steps, 32)
        XCTAssertEqual(songs[0].tokenSeconds, 281.01, accuracy: 0.001)
        XCTAssertEqual(songs[0].synthSeconds, 664.06, accuracy: 0.001)
        XCTAssertEqual(songs[0].decodeSeconds, 241.11, accuracy: 0.001)
        XCTAssertEqual(songs[0].model, "m4.6")

        let tokenOnly = root.appendingPathComponent("run/song2")
        try write("", to: tokenOnly.appendingPathComponent("semantic.npy"))
        try write("{}", to: tokenOnly.appendingPathComponent("plan_manifest.json"))
        try write(#"{"frames": 500.0, "steps": 8, "quality": "draft", "timing": {"seconds": 90.5}}"#,
                  to: tokenOnly.appendingPathComponent("tokens.json"))
        let all = Song.scan(root).sorted { $0.index < $1.index }
        XCTAssertEqual(all[1].status, .stalled)
        XCTAssertEqual(all[1].steps, 8)
        XCTAssertEqual(all[1].tokenSeconds, 90.5, accuracy: 0.001)
        XCTAssertEqual(all[1].synthSeconds, 0)
    }
}
