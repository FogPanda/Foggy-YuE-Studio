import XCTest
@testable import YuEStudio

final class PromptLibraryTests: XCTestCase {
    private var directory: URL!
    private var promptURL: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PromptLibraryTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        promptURL = directory.appendingPathComponent("song-prompts.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSaveListReplaceAndDeleteRoundTrip() throws {
        let first = try PromptStore.save(name: "Rainy piano", style: "warm piano, 88 BPM",
                                         lyrics: "[Verse]\nrain", cot: "full", instrumental: false, at: promptURL)
        let second = try PromptStore.save(name: "Neon bass", style: "synth bass",
                                          lyrics: "", cot: "melody", instrumental: true, at: promptURL)
        XCTAssertEqual(PromptStore.all(at: promptURL).count, 2)

        // Saving under an existing name (ignoring case) replaces that prompt's contents.
        let replaced = try PromptStore.save(name: "rainy PIANO", style: "different words",
                                            lyrics: "updated", cot: "off", instrumental: true, at: promptURL)
        XCTAssertEqual(replaced.id, first.id)
        let all = PromptStore.all(at: promptURL)
        XCTAssertEqual(all.count, 2)
        let loaded = try XCTUnwrap(all.first { $0.id == first.id })
        XCTAssertEqual(loaded.name, "rainy PIANO")
        XCTAssertEqual(loaded.style, "different words")
        XCTAssertEqual(loaded.lyrics, "updated")
        XCTAssertEqual(loaded.cot, "off")
        XCTAssertTrue(loaded.instrumental)

        try PromptStore.delete(id: second.id, at: promptURL)
        XCTAssertEqual(PromptStore.all(at: promptURL).map(\.id), [first.id])
        XCTAssertThrowsError(try PromptStore.delete(id: second.id, at: promptURL)) { error in
            XCTAssertEqual(error as? PromptStore.Failure, .notFound(second.id))
        }
    }

    func testSaveRejectsAnEmptyNameAndMissingFileIsEmpty() throws {
        XCTAssertEqual(PromptStore.all(at: promptURL), [])
        XCTAssertThrowsError(try PromptStore.save(name: "   \n", style: "s", lyrics: "l",
                                                  cot: "full", instrumental: false, at: promptURL)) { error in
            XCTAssertEqual(error as? PromptStore.Failure, .emptyName)
        }
    }

    func testSongPromptDraftReadsTheSavedRequestAndInstrumentalChoice() throws {
        let run = directory.appendingPathComponent("20261214-120000")
        let songDir = run.appendingPathComponent("song1")
        try FileManager.default.createDirectory(at: songDir, withIntermediateDirectories: true)
        try Data().write(to: songDir.appendingPathComponent("audio.flac"))
        let tags = "Instrumental, no vocals, no singing, "
        let request: [String: Any] = [
            "style": tags + "warm piano", "lyrics": "[Verse]", "cot": "full", "seed": 42
        ]
        try JSONSerialization.data(withJSONObject: request).write(to: songDir.appendingPathComponent("request.json"))
        try JSONSerialization.data(withJSONObject: ["instrumental": true, "title": "Quiet"]).write(to: songDir.appendingPathComponent("result.json"))

        let song = try XCTUnwrap(Song.scan(directory).first)
        let draft = try XCTUnwrap(song.promptDraft())
        XCTAssertEqual(draft.name, "Quiet")
        XCTAssertEqual(draft.style, "warm piano")
        XCTAssertEqual(draft.lyrics, "[Verse]")
        XCTAssertEqual(draft.cot, "full")
        XCTAssertTrue(draft.instrumental)
    }

    func testSongPromptDraftIsNilWithoutARequest() {
        let run = directory.appendingPathComponent("20261214-120000")
        let songDir = run.appendingPathComponent("song1")
        XCTAssertNoThrow(try FileManager.default.createDirectory(at: songDir, withIntermediateDirectories: true))
        XCTAssertNoThrow(try Data().write(to: songDir.appendingPathComponent("audio.flac")))
        let song = Song.scan(directory).first!
        XCTAssertNil(song.promptDraft())
    }

    func testFavoritesTogglePersistAndRemove() throws {
        let suite = "FavoritesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertTrue(SongFavorites.paths(defaults: defaults).isEmpty)
        XCTAssertTrue(SongFavorites.toggle("/tmp/run/song1/audio.flac", defaults: defaults))
        XCTAssertTrue(SongFavorites.contains("/tmp/run/song1/audio.flac", defaults: defaults))
        XCTAssertTrue(SongFavorites.toggle("/tmp/run/song2/audio.flac", defaults: defaults))
        XCTAssertEqual(SongFavorites.paths(defaults: defaults).count, 2)
        XCTAssertFalse(SongFavorites.toggle("/tmp/run/song1/audio.flac", defaults: defaults))
        XCTAssertFalse(SongFavorites.contains("/tmp/run/song1/audio.flac", defaults: defaults))
        SongFavorites.remove("/tmp/run/song2/audio.flac", defaults: defaults)
        XCTAssertTrue(SongFavorites.paths(defaults: defaults).isEmpty)
    }

    func testExportCopiesAudioWritesScoreAndBuildsSafeNames() throws {
        let songDir = directory.appendingPathComponent("song1")
        try FileManager.default.createDirectory(at: songDir, withIntermediateDirectories: true)
        let audio = songDir.appendingPathComponent("audio.flac")
        try Data("fake flac".utf8).write(to: audio)
        let song = Song(run: "run", index: 1, path: audio.path, score: "X:1\nT:Test\nK:C\n",
                        seconds: 12, seed: 7, truncated: false, status: .ready, title: "Neon: Night/1")

        let exported = directory.appendingPathComponent("export.flac")
        try SongExport.exportAudio(song, to: exported)
        XCTAssertEqual(try Data(contentsOf: exported), Data("fake flac".utf8))
        // Exporting over an existing file replaces it.
        try Data("old".utf8).write(to: exported)
        try SongExport.exportAudio(song, to: exported)
        XCTAssertEqual(try Data(contentsOf: exported), Data("fake flac".utf8))

        let scoreURL = directory.appendingPathComponent("score.abc")
        try SongExport.write(song.score, to: scoreURL)
        XCTAssertEqual(try String(contentsOf: scoreURL, encoding: .utf8), song.score)
        XCTAssertEqual(SongExport.fileName(song, suffix: "", extension: "flac"), "Neon- Night-1.flac")
    }
}
