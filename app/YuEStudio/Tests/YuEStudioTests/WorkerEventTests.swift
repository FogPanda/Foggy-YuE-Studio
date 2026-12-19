import XCTest
@testable import YuEStudio

final class WorkerEventTests: XCTestCase {
    private func decode(_ json: String) -> WorkerEvent? {
        WorkerEventDecoder.decode(Data(json.utf8))
    }

    func testReadyCarriesTheResolvedRuntime() {
        let event = decode(#"{"event":"ready","protocol":1,"model":"m-a-p/YuE2-3B","vae":"","device":"auto","engine":"mlx","vae_core_frames":1024,"idle_unload_s":600,"max_batch":4,"concurrent":true}"#)
        XCTAssertEqual(event, .ready(WorkerRuntime(
            protocolVersion: 1, model: "m-a-p/YuE2-3B", vae: "", device: "auto", engine: "mlx",
            vaeTileFrames: 1024, idleUnloadSeconds: 600, maxBatch: 4, concurrent: true)))
    }

    func testReadyFromAnOlderWorkerHasNoVersionAndEmptyFields() {
        let event = decode(#"{"event":"ready"}"#)
        XCTAssertEqual(event, .ready(WorkerRuntime()))
    }

    func testLogUsesAnEmptyMessageWhenAbsent() {
        XCTAssertEqual(decode(#"{"event":"log"}"#), .log(""))
        XCTAssertEqual(decode(#"{"event":"log","message":"hi"}"#), .log("hi"))
    }

    func testStartedCarriesQueuedSongsAndDefaults() {
        let event = decode(#"{"event":"started","output":"/tmp/out/20261214-120000","title":"Neon","songs":[{"path":"/tmp/out/20261214-120000/song1/audio.flac","index":1,"seed":42,"priority":3},{"path":"/x"}]}"#)
        XCTAssertEqual(event, .started(output: "/tmp/out/20261214-120000", title: "Neon", songs: [
            WorkerEvent.QueuedSong(path: "/tmp/out/20261214-120000/song1/audio.flac", index: 1, seed: 42, priority: 3),
            WorkerEvent.QueuedSong(path: "/x", index: 0, seed: 0, priority: 0),
        ]))
    }

    func testStageKeepsOptionalFieldsNilWhenAbsent() {
        let event = decode(#"{"event":"stage","path":"/a","stage":"decode","detail":"tile 2/3"}"#)
        XCTAssertEqual(event, .stage(path: "/a", stage: "decode", detail: "tile 2/3", engine: nil, priority: nil))

        let withOptions = decode(#"{"event":"stage","path":"/a","stage":"synth","detail":"","engine":"mlx","priority":2}"#)
        XCTAssertEqual(withOptions, .stage(path: "/a", stage: "synth", detail: "", engine: "mlx", priority: 2))
    }

    func testProgressDistinguishesAbsentFromZero() {
        let event = decode(#"{"event":"progress","path":"/a"}"#)
        XCTAssertEqual(event, .progress(path: "/a", fraction: nil, detail: nil, gflops: nil))

        let zero = decode(#"{"event":"progress","path":"/a","fraction":0,"detail":"","gflops":0}"#)
        XCTAssertEqual(zero, .progress(path: "/a", fraction: 0, detail: "", gflops: 0))
    }

    func testSongAppliesTheOldDefaults() {
        let event = decode(#"{"event":"song","path":"/run/song1/audio.flac","index":1,"seconds":61.5}"#)
        XCTAssertEqual(event, .song(path: "/run/song1/audio.flac", index: 1, score: "", seconds: 61.5,
                                    seed: 0, truncated: false, quality: "full", engine: "", title: ""))
    }

    func testFailedAndErrorHaveReadableFallbacks() {
        XCTAssertEqual(decode(#"{"event":"failed","path":"/a"}"#), .failed(path: "/a", message: "failed"))
        XCTAssertEqual(decode(#"{"event":"error"}"#), .error("error"))
    }

    func testRemoteDefaultsToIPhone() {
        XCTAssertEqual(decode(#"{"event":"remote","state":"gone"}"#),
                       .remote(WorkerEvent.Remote(state: "gone", name: "iPhone", detail: "")))
    }

    func testTranscribeDoneAndFailed() {
        let done = decode(#"{"event":"transcribe","id":"t1","stage":"done","abc":"X:1","warnings":["w"],"output":"/a.mid"}"#)
        XCTAssertEqual(done, .transcribe(WorkerEvent.Transcribe(
            id: "t1", stage: "done", detail: nil, fraction: nil, abc: "X:1",
            warnings: ["w"], output: "/a.mid", message: "transcription failed", code: "")))

        let failed = decode(#"{"event":"transcribe","id":"t1","stage":"failed","message":"no audio","code":"input"}"#)
        XCTAssertEqual(failed, .transcribe(WorkerEvent.Transcribe(
            id: "t1", stage: "failed", detail: nil, fraction: nil, abc: "", warnings: [],
            output: "", message: "no audio", code: "input")))
    }

    func testBakeoffProgressAndDoneCarryTakes() {
        let progress = decode(#"{"event":"bakeoff","path":"/run/song1/audio.flac","stage":"progress","detail":"decoding with Chain","fraction":0.5}"#)
        XCTAssertEqual(progress, .bakeoff(WorkerEvent.BakeOff(
            path: "/run/song1/audio.flac", stage: "progress", detail: "decoding with Chain",
            fraction: 0.5, takes: [], message: "")))

        let done = decode(#"{"event":"bakeoff","path":"/run/song1/audio.flac","stage":"done","fraction":1,"takes":[{"id":"stock","label":"Stock","decoder":"YuE2-Vae","file":"stock.flac","seconds":60.0,"decode_seconds":16.9,"s_per_audio_min":16.9,"peak":0.857,"rms":0.12,"gain_db":-1.5}],"message":"Saved 1 loudness-matched takes"}"#)
        guard case .bakeoff(let info)? = done else { return XCTFail("not decoded") }
        XCTAssertEqual(info.stage, "done")
        XCTAssertEqual(info.takes.count, 1)
        XCTAssertEqual(info.takes[0].id, "stock")
        XCTAssertEqual(info.takes[0].file, "stock.flac")
        XCTAssertEqual(info.takes[0].decodeSeconds, 16.9, accuracy: 0.001)
        XCTAssertEqual(info.takes[0].gainDb, -1.5, accuracy: 0.001)
    }

    func testRerenderFailureDecodes() {
        let event = decode(#"{"event":"rerender","path":"/run/song1/audio.flac","stage":"failed","message":"Wait for the current songs"}"#)
        XCTAssertEqual(event, .rerender(path: "/run/song1/audio.flac", stage: "failed", message: "Wait for the current songs"))
    }

    func testIdleAndPong() {
        XCTAssertEqual(decode(#"{"event":"idle"}"#), .idle)
        XCTAssertEqual(decode(#"{"event":"pong"}"#), .pong)
    }

    func testMalformedAndUnknownLinesAreIgnored() {
        XCTAssertNil(decode("not json"))
        XCTAssertNil(decode(#"{"no_event":true}"#))
        XCTAssertNil(decode(#"{"event":"future-thing"}"#))
    }

    func testTheWorkerReadyLineShapeIsUnderstood() {
        // The exact shape the Python worker emits (root and timestamp are ignored by the app).
        let line = #"{"event": "ready", "protocol": 1, "root": "/Users/dev/YuE-Studio", "concurrent": true, "max_batch": 4, "model": "m-a-p/YuE2-3B", "vae": "", "device": "auto", "engine": "mlx", "vae_core_frames": 1024, "idle_unload_s": 600, "t": 1797191157.89}"#
        guard case .ready(let runtime)? = decode(line) else { return XCTFail("not decoded") }
        XCTAssertEqual(runtime.protocolVersion, 1)
        XCTAssertEqual(runtime.engine, "mlx")
        XCTAssertEqual(runtime.vaeTileFrames, 1024)
        XCTAssertEqual(runtime.idleUnloadSeconds, 600)
        XCTAssertTrue(runtime.concurrent)
    }

    func testStartedCarriesStepsAndQualityWhenPresent() {
        let event = decode(#"{"event":"started","output":"/tmp/out/run","title":"","songs":[{"path":"/a","index":1,"seed":7,"priority":2,"steps":32,"quality":"full"}]}"#)
        XCTAssertEqual(event, .started(output: "/tmp/out/run", title: "", songs: [
            WorkerEvent.QueuedSong(path: "/a", index: 1, seed: 7, priority: 2, steps: 32, quality: "full"),
        ]))
    }

    func testWaitingReorderedAndPausedDecode() {
        XCTAssertEqual(decode(#"{"event":"waiting","path":"/a","waiting":true}"#),
                       .waiting(path: "/a", waiting: true))
        XCTAssertEqual(decode(#"{"event":"waiting","path":"/a"}"#),
                       .waiting(path: "/a", waiting: false))
        XCTAssertEqual(decode(#"{"event":"reordered","songs":[{"path":"/a","priority":3},{"path":"/b","priority":1}]}"#),
                       .reordered(songs: [WorkerEvent.ReorderedSong(path: "/a", priority: 3),
                                          WorkerEvent.ReorderedSong(path: "/b", priority: 1)]))
        XCTAssertEqual(decode(#"{"event":"paused","paused":true}"#), .paused(true))
        XCTAssertEqual(decode(#"{"event":"paused"}"#), .paused(false))
    }
}
