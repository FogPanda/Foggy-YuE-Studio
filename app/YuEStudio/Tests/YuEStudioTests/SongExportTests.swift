import XCTest
import AVFoundation
@testable import YuEStudio

final class SongExportTests: XCTestCase {
    private var directory: URL!
    private var songDir: URL!
    private var audio: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongExportTests-\(UUID().uuidString)")
        songDir = directory.appendingPathComponent("run/song1")
        try FileManager.default.createDirectory(at: songDir, withIntermediateDirectories: true)
        audio = songDir.appendingPathComponent("audio.flac")
        try Data("fake flac".utf8).write(to: audio)
        let request: [String: Any] = [
            "style": "warm piano, 88 BPM",
            "lyrics": "[Verse]\nQuiet street\n\n[Chorus]\nHold the light",
            "cot": "full",
            "seed": 42,
        ]
        try JSONSerialization.data(withJSONObject: request).write(to: songDir.appendingPathComponent("request.json"))
        try JSONSerialization.data(withJSONObject: ["instrumental": true]).write(to: songDir.appendingPathComponent("result.json"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeSong(title: String = "Quiet: Night/1", score: String = "X:1\nT:Quiet\nK:C\n") -> Song {
        Song(run: "run", index: 1, path: audio.path, score: score, seconds: 12.5, seed: 42,
             truncated: false, status: .ready, quality: "draft", title: title)
    }

    func testLyricsAndDetailsReadSavedRequest() {
        let song = makeSong()
        XCTAssertEqual(SongExport.lyrics(for: song), "[Verse]\nQuiet street\n\n[Chorus]\nHold the light")
        let details = SongExport.details(for: song)
        XCTAssertTrue(details.contains("Title: Quiet: Night/1"))
        XCTAssertTrue(details.contains("Seed: 42"))
        XCTAssertTrue(details.contains("Length: 12.5 seconds"))
        XCTAssertTrue(details.contains("Quality: draft"))
        XCTAssertTrue(details.contains("Planning: full"))
        XCTAssertTrue(details.contains("Instrumental: yes"))
        XCTAssertTrue(details.contains("Style: warm piano, 88 BPM"))
    }

    func testMissingRequestGivesEmptyLyricsAndDefaultDetails() {
        try? FileManager.default.removeItem(at: songDir.appendingPathComponent("request.json"))
        let song = makeSong(title: "")
        XCTAssertEqual(SongExport.lyrics(for: song), "")
        let details = SongExport.details(for: song)
        XCTAssertTrue(details.contains("Title: Song 1"))
        XCTAssertTrue(details.contains("Instrumental: yes"))
        XCTAssertTrue(details.contains("Planning: full"))
    }

    func testExportPackageWritesAudioLyricsScoreAndDetailsWithoutOverwriting() throws {
        let song = makeSong()
        let exportRoot = directory.appendingPathComponent("Exports")
        let first = try SongExport.exportPackage(song, to: exportRoot)
        XCTAssertEqual(first.lastPathComponent, "Quiet- Night-1")
        XCTAssertEqual(try Data(contentsOf: first.appendingPathComponent("audio.flac")), Data("fake flac".utf8))
        XCTAssertEqual(try String(contentsOf: first.appendingPathComponent("lyrics.txt"), encoding: .utf8),
                       "[Verse]\nQuiet street\n\n[Chorus]\nHold the light")
        XCTAssertEqual(try String(contentsOf: first.appendingPathComponent("score.abc"), encoding: .utf8), song.score)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.appendingPathComponent("details.txt").path))

        let second = try SongExport.exportPackage(song, to: exportRoot)
        XCTAssertEqual(second.lastPathComponent, "Quiet- Night-1 2")
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.appendingPathComponent("audio.flac").path))
    }

    func testExportPackageOmitsEmptyLyricsAndScore() throws {
        try? FileManager.default.removeItem(at: songDir.appendingPathComponent("request.json"))
        let song = makeSong(score: "")
        let destination = try SongExport.exportPackage(song, to: directory.appendingPathComponent("Exports"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("lyrics.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("score.abc").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("details.txt").path))
    }

    func testDetailsIncludeTrimRange() throws {
        var song = makeSong()
        song.seconds = 30
        song.trim = SongTrim(start: 2, end: 12.5)
        let details = SongExport.details(for: song)
        XCTAssertTrue(details.contains("Trim: 2.00–12.50 seconds (10.50 seconds selected)"))
    }

    func testTrimmedExportWritesOnlySelectedRange() throws {
        let realDir = directory.appendingPathComponent("trimmed")
        let source = realDir.appendingPathComponent("audio.flac")
        try AudioFixture.writeTone(to: source, seconds: 3)
        var song = Song(run: "run", index: 2, path: source.path, score: "", seconds: 3, seed: 7,
                        truncated: false, status: .ready, quality: "full", title: "Tone")
        song.trim = SongTrim(start: 0.5, end: 2.0)

        let flac = directory.appendingPathComponent("out.flac")
        try SongExport.exportAudio(song, to: flac)
        XCTAssertEqual(try AudioFixture.duration(of: flac), 1.5, accuracy: 0.02)

        let wav = directory.appendingPathComponent("out.wav")
        try SongExport.exportAudio(song, to: wav)
        XCTAssertEqual(try AudioFixture.duration(of: wav), 1.5, accuracy: 0.02)
        let wavFile = try AVAudioFile(forReading: wav)
        XCTAssertEqual(wavFile.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int, 16)

        // The original audio is untouched.
        XCTAssertEqual(try AudioFixture.duration(of: source), 3.0, accuracy: 0.02)

        let packageRoot = directory.appendingPathComponent("Exports")
        let package = try SongExport.exportPackage(song, to: packageRoot)
        XCTAssertEqual(try AudioFixture.duration(of: package.appendingPathComponent("audio.flac")), 1.5, accuracy: 0.02)
        let details = try String(contentsOf: package.appendingPathComponent("details.txt"), encoding: .utf8)
        XCTAssertTrue(details.contains("Trim: 0.50–2.00 seconds"))
    }

    func testExportPackageRollsBackWhenAudioIsMissing() throws {
        try FileManager.default.removeItem(at: audio)
        let song = makeSong()
        let exportRoot = directory.appendingPathComponent("Exports")
        XCTAssertThrowsError(try SongExport.exportPackage(song, to: exportRoot))
        XCTAssertFalse(FileManager.default.fileExists(atPath: exportRoot.appendingPathComponent("Quiet- Night-1").path))
    }
}
