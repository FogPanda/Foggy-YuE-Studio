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

    func testTruncationAlsoComesFromTokens() throws {
        let dir = root.appendingPathComponent("run/song1")
        try write("", to: dir.appendingPathComponent("audio.flac"))
        try write(#"{"truncated": true}"#, to: dir.appendingPathComponent("tokens.json"))
        let songs = Song.scan(root)
        XCTAssertEqual(songs.count, 1)
        XCTAssertTrue(songs[0].truncated)
    }
}
