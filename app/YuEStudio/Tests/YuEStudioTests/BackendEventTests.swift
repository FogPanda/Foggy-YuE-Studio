import XCTest
@testable import YuEStudio

@MainActor
final class BackendEventTests: XCTestCase {
    private let songPath = "/tmp/yue-run/song1/audio.flac"

    func testReadyMarksTheWorkerConnectedAndStoresTheRuntime() {
        let backend = Backend()
        XCTAssertFalse(backend.connected)
        backend.apply(.ready(WorkerRuntime(protocolVersion: 1, model: "m", engine: "mlx", vaeTileFrames: 512)))
        XCTAssertTrue(backend.connected)
        XCTAssertEqual(backend.runtime?.engine, "mlx")
        XCTAssertEqual(backend.runtime?.vaeTileFrames, 512)
    }

    func testQueueCompletionCallbackFiresWhenLastSongFinishes() {
        let backend = Backend()
        var events: [(Int, Bool, String?)] = []
        backend.onQueueStateChanged = { events.append(($0, $1, $2)) }

        backend.apply(.started(output: "/tmp/yue-run", title: "Neon",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1)]))
        XCTAssertEqual(events.last?.0, 1)
        XCTAssertEqual(events.last?.1, false)

        backend.apply(.song(path: songPath, index: 1, score: "", seconds: 10, seed: 1,
                            truncated: false, quality: "full", engine: "mlx", title: "Neon"))
        XCTAssertEqual(events.last?.0, 0)
        XCTAssertEqual(events.last?.1, true)
        XCTAssertEqual(events.last?.2, "Neon · song 1")
    }

    func testCancellingLastSongDoesNotRaiseFinishedAlert() {
        let backend = Backend()
        var finished = false
        backend.onQueueStateChanged = { _, done, _ in if done { finished = true } }
        backend.apply(.started(output: "/tmp/yue-run", title: "",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1)]))
        backend.cancel(backend.songs[0])
        backend.apply(.stage(path: songPath, stage: "cancelled", detail: "", engine: nil, priority: nil))
        XCTAssertFalse(finished)
    }

    func testFailedLastSongFinishesWithGenericMessage() {
        let backend = Backend()
        var events: [(Int, Bool, String?)] = []
        backend.onQueueStateChanged = { events.append(($0, $1, $2)) }

        backend.apply(.started(output: "/tmp/yue-run", title: "Neon",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1)]))
        backend.apply(.stage(path: songPath, stage: "failed", detail: "out of memory", engine: nil, priority: nil))
        XCTAssertEqual(events.last?.0, 0)
        XCTAssertEqual(events.last?.1, true)
        XCTAssertNil(events.last?.2)
    }

    func testMoveWaitingSongUpdatesOrderImmediatelyAndSkipsRunning() {
        let backend = Backend()
        backend.connected = true
        let room = FileManager.default.temporaryDirectory.appendingPathComponent("BackendEventTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: room) }
        let paths = (1...3).map { room.appendingPathComponent("run/song\($0)/audio.flac").path }
        backend.apply(.started(output: room.appendingPathComponent("run").path, title: "", songs: paths.enumerated().map {
            WorkerEvent.QueuedSong(path: $0.element, index: $0.offset + 1, seed: $0.offset + 1, priority: $0.offset + 1)
        }))
        backend.apply(.waiting(path: paths[0], waiting: false))

        backend.moveWaitingSong(paths[2], up: true)
        XCTAssertEqual(backend.songs.map(\.priority), [1, 3, 2])
        XCTAssertEqual(QueueOrder.waiting(backend.songs).map(\.path), [paths[2], paths[1]])

        // The song is now first among the waiting ones; asking again changes nothing.
        backend.moveWaitingSong(paths[2], up: true)
        XCTAssertEqual(backend.songs.map(\.priority), [1, 3, 2])
    }

    func testWaitingReorderedAndPausedUpdateTheQueueState() {
        let backend = Backend()
        let room = FileManager.default.temporaryDirectory.appendingPathComponent("BackendEventTests-\(UUID().uuidString)")
        let first = room.appendingPathComponent("run/song1/audio.flac").path
        let second = room.appendingPathComponent("run/song2/audio.flac").path
        defer { try? FileManager.default.removeItem(at: room) }
        backend.apply(.started(output: room.appendingPathComponent("run").path, title: "Neon", songs: [
            WorkerEvent.QueuedSong(path: first, index: 1, seed: 1, priority: 1, steps: 32, quality: "full"),
            WorkerEvent.QueuedSong(path: second, index: 2, seed: 2, priority: 2, steps: 8, quality: "draft"),
        ]))
        XCTAssertEqual(backend.songs.map(\.steps), [32, 8])
        XCTAssertEqual(backend.songs.map(\.quality), ["full", "draft"])
        XCTAssertTrue(backend.songs.allSatisfy { $0.waiting })
        XCTAssertNotNil(backend.songs[0].stageStartedAt)

        backend.apply(.stage(path: first, stage: "tokens", detail: "generating song tokens", engine: "mlx", priority: 1))
        backend.apply(.waiting(path: first, waiting: false))
        XCTAssertFalse(backend.songs[0].waiting)
        XCTAssertNotNil(backend.songs[0].stageStartedAt)

        backend.apply(.waiting(path: second, waiting: true))
        XCTAssertTrue(backend.songs[1].waiting)

        backend.apply(.reordered(songs: [WorkerEvent.ReorderedSong(path: second, priority: 1),
                                         WorkerEvent.ReorderedSong(path: first, priority: 2)]))
        XCTAssertEqual(backend.songs.map(\.priority), [2, 1])

        backend.apply(.paused(true))
        XCTAssertTrue(backend.queuePaused)
        backend.apply(.paused(false))
        XCTAssertFalse(backend.queuePaused)
    }

    func testSongEventReadsSavedTimingsBesideTheAudio() throws {
        let room = FileManager.default.temporaryDirectory.appendingPathComponent("BackendEventTests-\(UUID().uuidString)")
        let dir = room.appendingPathComponent("run/song1")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: room) }
        let audio = dir.appendingPathComponent("audio.flac")
        try Data("x".utf8).write(to: audio)
        let result: [String: Any] = [
            "audio_seconds": 271.36, "ode_steps": 32, "model": "goldhub/YuE2-RS-FTW-4.6B_v2",
            "timing": ["semantic": ["seconds": 281.01], "nar_seconds": 664.06, "vae_seconds": 241.11],
        ]
        try JSONSerialization.data(withJSONObject: result).write(to: dir.appendingPathComponent("result.json"))

        let backend = Backend()
        backend.apply(.started(output: room.appendingPathComponent("run").path, title: "",
                               songs: [WorkerEvent.QueuedSong(path: audio.path, index: 1, seed: 1, priority: 1)]))
        backend.apply(.song(path: audio.path, index: 1, score: "", seconds: 271.36, seed: 1,
                            truncated: false, quality: "full", engine: "mlx", title: ""))
        let song = backend.songs[0]
        XCTAssertEqual(song.status, .ready)
        XCTAssertEqual(song.steps, 32)
        XCTAssertEqual(song.tokenSeconds, 281.01, accuracy: 0.001)
        XCTAssertEqual(song.synthSeconds, 664.06, accuracy: 0.001)
        XCTAssertEqual(song.decodeSeconds, 241.11, accuracy: 0.001)
        XCTAssertEqual(song.model, "goldhub/YuE2-RS-FTW-4.6B_v2")
        XCTAssertEqual(song.quality, "full")
    }

    func testCancellingOneOfTwoSongsStillAnnouncesTheOther() {
        let backend = Backend()
        let secondPath = "/tmp/yue-run/song2/audio.flac"
        var events: [(Int, Bool, String?)] = []
        backend.onQueueStateChanged = { events.append(($0, $1, $2)) }

        backend.apply(.started(output: "/tmp/yue-run", title: "Neon", songs: [
            WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1),
            WorkerEvent.QueuedSong(path: secondPath, index: 2, seed: 2, priority: 2),
        ]))
        backend.cancel(backend.songs[0])
        backend.apply(.stage(path: songPath, stage: "cancelled", detail: "", engine: nil, priority: nil))
        XCTAssertEqual(events.last?.0, 1)
        XCTAssertEqual(events.last?.1, false)

        backend.apply(.song(path: secondPath, index: 2, score: "", seconds: 10, seed: 2,
                            truncated: false, quality: "full", engine: "mlx", title: "Neon"))
        XCTAssertEqual(events.last?.0, 0)
        XCTAssertEqual(events.last?.1, true)
        XCTAssertEqual(events.last?.2, "Neon · song 2")
    }

    func testStopWhileIdleDoesNotSuppressNextRun() {
        let backend = Backend()
        var finished = false
        backend.onQueueStateChanged = { _, done, _ in if done { finished = true } }

        backend.stop()
        backend.apply(.started(output: "/tmp/yue-run", title: "",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1)]))
        backend.apply(.song(path: songPath, index: 1, score: "", seconds: 10, seed: 1,
                            truncated: false, quality: "full", engine: "mlx", title: ""))
        XCTAssertTrue(finished)
    }

    func testStartedStageProgressAndSongShapeOneRow() {
        let backend = Backend()
        backend.apply(.started(output: "/tmp/yue-run", title: "Neon",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 42, priority: 1)]))
        XCTAssertEqual(backend.songs.count, 1)
        XCTAssertEqual(backend.songs[0].status, .queued)
        XCTAssertEqual(backend.songs[0].title, "Neon")
        XCTAssertTrue(backend.busy)

        backend.apply(.stage(path: songPath, stage: "tokens", detail: "step 3", engine: "mlx", priority: nil))
        XCTAssertEqual(backend.songs[0].status, .tokens)
        XCTAssertEqual(backend.songs[0].engine, "mlx")

        backend.apply(.progress(path: songPath, fraction: 0.5, detail: "step 4", gflops: 120))
        XCTAssertEqual(backend.songs[0].fraction, 0.5)
        XCTAssertEqual(backend.songs[0].detail, "step 4")
        XCTAssertEqual(backend.songs[0].gflops, 120)

        backend.apply(.song(path: songPath, index: 1, score: "X:1", seconds: 61.5, seed: 42,
                            truncated: true, quality: "draft", engine: "mlx", title: "Neon"))
        XCTAssertEqual(backend.songs[0].status, .ready)
        XCTAssertEqual(backend.songs[0].seconds, 61.5)
        XCTAssertTrue(backend.songs[0].truncated)
        XCTAssertEqual(backend.songs[0].quality, "draft")
        XCTAssertFalse(backend.busy)
    }

    func testAFailedStageMarksTheRowFailed() {
        let backend = Backend()
        backend.apply(.started(output: "/tmp/yue-run", title: "",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1)]))
        backend.apply(.stage(path: songPath, stage: "failed", detail: "", engine: nil, priority: nil))
        XCTAssertEqual(backend.songs[0].status, .failed)
        XCTAssertFalse(backend.busy)
    }

    func testAStageForAnUnknownPathIsIgnored() {
        let backend = Backend()
        backend.apply(.started(output: "/tmp/yue-run", title: "",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1)]))
        backend.apply(.stage(path: "/other", stage: "decode", detail: "", engine: nil, priority: nil))
        XCTAssertEqual(backend.songs[0].status, .queued)
    }

    func testBakeoffProgressAndDoneUpdateTheSameSheetState() {
        let backend = Backend()
        let path = "/tmp/run/song1/audio.flac"
        backend.apply(.bakeoff(WorkerEvent.BakeOff(path: path, stage: "started", detail: "starting", fraction: 0)))
        XCTAssertEqual(backend.bakeoff?.stage, "started")

        backend.apply(.bakeoff(WorkerEvent.BakeOff(path: path, stage: "progress", detail: "decoding with Stock", fraction: 0.5)))
        XCTAssertEqual(backend.bakeoff?.stage, "progress")
        XCTAssertEqual(backend.bakeoff?.detail, "decoding with Stock")
        XCTAssertEqual(backend.bakeoff?.fraction, 0.5)

        let take = WorkerEvent.BakeOffTake(id: "stock", label: "Stock", decoder: "YuE2-Vae", file: "stock.flac",
                                           seconds: 60, decodeSeconds: 16.9, sPerAudioMin: 16.9,
                                           peak: 0.857, rms: 0.12, gainDb: 0)
        backend.apply(.bakeoff(WorkerEvent.BakeOff(path: path, stage: "done", fraction: 1, takes: [take], message: "Saved 1 take")))
        XCTAssertEqual(backend.bakeoff?.stage, "done")
        XCTAssertEqual(backend.bakeoff?.takes, [take])
        XCTAssertEqual(backend.bakeoff?.message, "Saved 1 take")
        backend.dismissBakeoff()
        XCTAssertNil(backend.bakeoff)
        // Late progress after the sheet was closed must not reopen it.
        backend.apply(.bakeoff(WorkerEvent.BakeOff(path: path, stage: "progress", detail: "late", fraction: 0.9)))
        XCTAssertNil(backend.bakeoff)
    }

    func testOpeningTheGuideSetsTheStartPage() {
        let backend = Backend()
        XCTAssertFalse(backend.showHelp)
        backend.openHelp("speed")
        XCTAssertTrue(backend.showHelp)
        XCTAssertEqual(backend.helpTopic, "speed")
        backend.openHelp()
        XCTAssertTrue(backend.showHelp)
        XCTAssertEqual(backend.helpTopic, "writing")
    }

    func testRejectedRerenderRaisesANotice() {
        let backend = Backend()
        backend.apply(.rerender(path: "/tmp/song/audio.flac", stage: "failed", message: "Wait for the current songs"))
        XCTAssertEqual(backend.notice, "Wait for the current songs")
        backend.apply(.rerender(path: "/tmp/song/audio.flac", stage: "started", message: ""))
        XCTAssertEqual(backend.notice, "Wait for the current songs")
    }

    func testStartingThenReadyDoesNotDuplicateARow() {
        let backend = Backend()
        backend.apply(.started(output: "/tmp/yue-run", title: "",
                               songs: [WorkerEvent.QueuedSong(path: songPath, index: 1, seed: 1, priority: 1)]))
        backend.apply(.song(path: songPath, index: 1, score: "", seconds: 10, seed: 1,
                            truncated: false, quality: "full", engine: "mlx", title: ""))
        XCTAssertEqual(backend.songs.count, 1)
        XCTAssertEqual(backend.songs[0].status, .ready)
    }

    private func makeRun(_ root: URL, songs: [Int]) throws -> URL {
        let run = root.appendingPathComponent("20261214-120000")
        for index in songs {
            let dir = run.appendingPathComponent("song\(index)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data().write(to: dir.appendingPathComponent("audio.flac"))
            try Data("{}".utf8).write(to: dir.appendingPathComponent("result.json"))
        }
        return run
    }

    func testDeletingASettledSongMovesItsFolderToTheTrashAndRemovesTheRow() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DeleteSong-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let run = try makeRun(root, songs: [1])
        let dir = run.appendingPathComponent("song1")
        let path = dir.appendingPathComponent("audio.flac").path
        let backend = Backend()
        backend.apply(.song(path: path, index: 1, score: "", seconds: 10, seed: 1,
                            truncated: false, quality: "full", engine: "mlx", title: ""))

        var moved: [URL] = []
        let error = backend.delete(backend.songs[0], moveToTrash: { url in
            moved.append(url)
            try FileManager.default.removeItem(at: url)
        })
        XCTAssertNil(error)
        XCTAssertEqual(moved.map(\.standardizedFileURL), [dir.standardizedFileURL])
        XCTAssertTrue(backend.songs.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: run.path))   // empty run folder tidied up
    }

    func testDeletingAnInFlightSongIsRefused() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DeleteSong-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let run = try makeRun(root, songs: [1])
        let path = run.appendingPathComponent("song1/audio.flac").path
        let backend = Backend()
        backend.apply(.started(output: run.path, title: "",
                               songs: [WorkerEvent.QueuedSong(path: path, index: 1, seed: 1, priority: 1)]))
        var moved: [URL] = []
        let error = backend.delete(backend.songs[0], moveToTrash: { moved.append($0) })
        XCTAssertEqual(error, "Cancel this song before deleting it.")
        XCTAssertTrue(moved.isEmpty)
        XCTAssertEqual(backend.songs.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }

    func testDeletingASongKeepsTheOtherSongsInTheRun() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DeleteSong-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let run = try makeRun(root, songs: [1, 2])
        let path1 = run.appendingPathComponent("song1/audio.flac").path
        let path2 = run.appendingPathComponent("song2/audio.flac").path
        let backend = Backend()
        backend.apply(.song(path: path1, index: 1, score: "", seconds: 10, seed: 1,
                            truncated: false, quality: "full", engine: "mlx", title: ""))
        backend.apply(.song(path: path2, index: 2, score: "", seconds: 10, seed: 2,
                            truncated: false, quality: "full", engine: "mlx", title: ""))
        let error = backend.delete(backend.songs.first { $0.path == path1 }!,
                                   moveToTrash: { try FileManager.default.removeItem(at: $0) })
        XCTAssertNil(error)
        XCTAssertEqual(backend.songs.map(\.path), [path2])
        XCTAssertFalse(FileManager.default.fileExists(atPath: run.appendingPathComponent("song1").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: path2))
        XCTAssertTrue(FileManager.default.fileExists(atPath: run.path))
    }

    func testAFailedTrashMoveKeepsTheSongRow() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DeleteSong-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let run = try makeRun(root, songs: [1])
        let dir = run.appendingPathComponent("song1")
        let path = dir.appendingPathComponent("audio.flac").path
        let backend = Backend()
        backend.apply(.song(path: path, index: 1, score: "", seconds: 10, seed: 1,
                            truncated: false, quality: "full", engine: "mlx", title: ""))
        struct TrashError: LocalizedError {
            var errorDescription: String? { "Trash is read-only" }
        }
        let error = backend.delete(backend.songs[0], moveToTrash: { _ in throw TrashError() })
        XCTAssertEqual(error, "Could not move the song to the Trash: Trash is read-only")
        XCTAssertEqual(backend.songs.map(\.path), [path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }

    func testDeletingAFailedRowWhoseFolderNeverExistedStillRemovesIt() {
        let backend = Backend()
        let path = "/tmp/no-such-run-\(UUID().uuidString)/song1/audio.flac"
        backend.apply(.started(output: URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent().path,
                               title: "",
                               songs: [WorkerEvent.QueuedSong(path: path, index: 1, seed: 1, priority: 1)]))
        backend.apply(.failed(path: path, message: "model failed to load"))
        var moved: [URL] = []
        let error = backend.delete(backend.songs[0], moveToTrash: { moved.append($0) })
        XCTAssertNil(error)
        XCTAssertTrue(moved.isEmpty)
        XCTAssertTrue(backend.songs.isEmpty)
    }
}
