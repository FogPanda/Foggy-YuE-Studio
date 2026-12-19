import XCTest
@testable import YuEStudio

final class RenderETATests: XCTestCase {
    private func song(path: String = "/tmp/eta/song1/audio.flac",
                      run: String = "run", index: Int = 1,
                      status: Song.Status = .ready, quality: String = "full",
                      seconds: Double = 0, steps: Int = 0,
                      priority: Int = 0, waiting: Bool = false,
                      fraction: Double? = nil, started: Date? = nil,
                      token: Double = 0, synth: Double = 0, decode: Double = 0) -> Song {
        Song(run: run, index: index, path: path, score: "", seconds: seconds,
             seed: 1, truncated: false, status: status, quality: quality, steps: steps,
             fraction: fraction, priority: priority, waiting: waiting,
             stageStartedAt: started, tokenSeconds: token, synthSeconds: synth,
             decodeSeconds: decode)
    }

    func testRatesComeFromMedianFinishedTimings() {
        let history = [
            song(path: "/tmp/eta/song1/audio.flac", seconds: 200, steps: 32, token: 200, synth: 320, decode: 40),
            song(path: "/tmp/eta/song2/audio.flac", seconds: 300, steps: 32, token: 300, synth: 480, decode: 60),
            song(path: "/tmp/eta/song3/audio.flac", seconds: 100, steps: 32, token: 0, synth: 0, decode: 0),
            // A draft with very different rates must not disturb full-quality estimates.
            song(path: "/tmp/eta/song4/audio.flac", quality: "draft", seconds: 100, steps: 8,
                 token: 500, synth: 50, decode: 500),
        ]
        let rates = RenderETA.rates(from: history, quality: "full")
        XCTAssertEqual(rates.tokenPerAudioSecond, 1.0, accuracy: 0.0001)
        XCTAssertEqual(rates.synthPerAudioSecondPerStep, 0.05, accuracy: 0.0001)
        XCTAssertEqual(rates.decodePerAudioSecond, 0.2, accuracy: 0.0001)
        XCTAssertEqual(rates.typicalAudioSeconds, 250, accuracy: 0.0001)
    }

    func testFallbackRatesWhenThereIsNoHistory() {
        let rates = RenderETA.rates(from: [], quality: "full")
        XCTAssertEqual(rates, RenderETA.fallback)
    }

    func testQueuedSongNeedsAllThreeStages() {
        let rates = RenderETA.Rates(tokenPerAudioSecond: 1, synthPerAudioSecondPerStep: 0.05,
                                    decodePerAudioSecond: 0.1, typicalAudioSeconds: 200)
        let queued = song(status: .queued, seconds: 200, steps: 32, waiting: true)
        let left = RenderETA.remaining(for: queued, rates: rates)
        // 200 tokens + 200 * 32 * 0.05 synth + 200 * 0.1 decode
        XCTAssertEqual(left, 200 + 320 + 20, accuracy: 0.001)
    }

    func testWaitingSynthSkipsTheRunningStageAndRunningDecodeOnlyDecodes() {
        let rates = RenderETA.Rates(tokenPerAudioSecond: 1, synthPerAudioSecondPerStep: 0.05,
                                    decodePerAudioSecond: 0.1, typicalAudioSeconds: 200)
        let waiting = song(status: .synth, seconds: 200, steps: 32, waiting: true)
        XCTAssertEqual(RenderETA.remaining(for: waiting, rates: rates), 320 + 20, accuracy: 0.001)

        let decoding = song(status: .decode, seconds: 200, steps: 32, waiting: false, fraction: 0.25)
        XCTAssertEqual(RenderETA.remaining(for: decoding, rates: rates), 20 * 0.75, accuracy: 0.001)

        let waitingDecode = song(status: .decode, seconds: 200, steps: 32, waiting: true)
        XCTAssertEqual(RenderETA.remaining(for: waitingDecode, rates: rates), 20, accuracy: 0.001)
    }

    func testProgressRefinesTheRemainingTime() {
        let rates = RenderETA.Rates(tokenPerAudioSecond: 1, synthPerAudioSecondPerStep: 0.05,
                                    decodePerAudioSecond: 0.1, typicalAudioSeconds: 200)
        let now = Date(timeIntervalSince1970: 1_000_000)
        let running = song(status: .synth, seconds: 200, steps: 32, waiting: false,
                           fraction: 0.5, started: now.addingTimeInterval(-100))
        let left = RenderETA.remaining(for: running, rates: rates, now: now)
        // Stage total 320: half left is 160; elapsed 100 at 50% suggests 100 left; blended to 130,
        // plus the 20 s decoder still to come.
        XCTAssertEqual(left, 130 + 20, accuracy: 0.001)

        let early = song(status: .synth, seconds: 200, steps: 32, waiting: false,
                         fraction: 0.02, started: now.addingTimeInterval(-1))
        let base = 320 * 0.98
        XCTAssertEqual(RenderETA.remaining(for: early, rates: rates, now: now), base + 20, accuracy: 0.001)
    }

    func testPlanningKeepsTheFullTokenEstimateWhileScoreProgressMoves() {
        let rates = RenderETA.Rates(tokenPerAudioSecond: 1, synthPerAudioSecondPerStep: 0.05,
                                    decodePerAudioSecond: 0.1, typicalAudioSeconds: 200)
        let now = Date(timeIntervalSince1970: 1_000_000)
        let planning = song(status: .planning, seconds: 200, steps: 32, waiting: false,
                            fraction: 0.5, started: now.addingTimeInterval(-100))
        XCTAssertEqual(RenderETA.remaining(for: planning, rates: rates, now: now), 200 + 320 + 20, accuracy: 0.001)

        let tokens = song(status: .tokens, seconds: 200, steps: 32, waiting: false,
                          fraction: 0.5, started: now.addingTimeInterval(-100))
        // Half of the 200 s token stage remains, plus the 320 s synth and 20 s decoder.
        XCTAssertEqual(RenderETA.remaining(for: tokens, rates: rates, now: now), 100 + 320 + 20, accuracy: 0.001)
    }

    func testEstimateSumsOnlyInFlightSongsAndRefinesByQuality() {
        let songs = [
            song(path: "/tmp/eta/song1/audio.flac", status: .decode, quality: "draft",
                 seconds: 100, steps: 8, waiting: true),
            song(path: "/tmp/eta/song2/audio.flac", status: .queued, quality: "draft",
                 seconds: 100, steps: 8, priority: 2, waiting: true),
            song(path: "/tmp/eta/song3/audio.flac", status: .ready, quality: "draft",
                 seconds: 100, steps: 8),
        ]
        let estimate = RenderETA.estimate(songs: songs)
        XCTAssertEqual(estimate.perSong.count, 2)
        XCTAssertNil(estimate.perSong["/tmp/eta/song3/audio.flac"])
        XCTAssertEqual(estimate.totalSeconds,
                       estimate.perSong["/tmp/eta/song1/audio.flac"]! + estimate.perSong["/tmp/eta/song2/audio.flac"]!,
                       accuracy: 0.001)
    }

    func testEstimatesUseTypicalLengthWhenTheSongLengthIsUnknown() {
        let rates = RenderETA.Rates(tokenPerAudioSecond: 1, synthPerAudioSecondPerStep: 0.05,
                                    decodePerAudioSecond: 0.1, typicalAudioSeconds: 200)
        let unknown = song(status: .queued, seconds: 0, steps: 0, waiting: true)
        // steps defaults to 32 for full quality.
        XCTAssertEqual(RenderETA.remaining(for: unknown, rates: rates), 200 + 320 + 20, accuracy: 0.001)
    }

    func testLabelIsPlainLanguage() {
        XCTAssertEqual(RenderETA.label(0), "under a minute")
        XCTAssertEqual(RenderETA.label(44), "under a minute")
        XCTAssertEqual(RenderETA.label(.nan), "under a minute")
        XCTAssertEqual(RenderETA.label(50), "about 1 min")
        XCTAssertEqual(RenderETA.label(690), "about 12 min")
        XCTAssertEqual(RenderETA.label(3600), "about 1 h")
        XCTAssertEqual(RenderETA.label(3900), "about 1 h 5 min")
    }
}

final class QueueOrderTests: XCTestCase {
    private func song(path: String, run: String = "run", index: Int = 1,
                      status: Song.Status, waiting: Bool, priority: Int) -> Song {
        Song(run: run, index: index, path: path, score: "", seconds: 0, seed: 1,
             truncated: false, status: status, priority: priority, waiting: waiting)
    }

    func testWaitingSongsSortByPriorityAndExcludeRunningSongs() {
        let songs = [
            song(path: "c", run: "run2", index: 1, status: .queued, waiting: true, priority: 5),
            song(path: "a", run: "run1", index: 2, status: .queued, waiting: true, priority: 2),
            song(path: "b", run: "run1", index: 1, status: .queued, waiting: true, priority: 2),
            song(path: "running", status: .tokens, waiting: false, priority: 1),
            song(path: "done", status: .ready, waiting: true, priority: 0),
        ]
        XCTAssertEqual(QueueOrder.waiting(songs).map(\.path), ["b", "a", "c"])
    }

    func testMovingSwapsNeighboursAndStopsAtEnds() {
        XCTAssertEqual(QueueOrder.moving("b", up: true, in: ["a", "b", "c"]), ["b", "a", "c"])
        XCTAssertEqual(QueueOrder.moving("b", up: false, in: ["a", "b", "c"]), ["a", "c", "b"])
        XCTAssertNil(QueueOrder.moving("a", up: true, in: ["a", "b", "c"]))
        XCTAssertNil(QueueOrder.moving("c", up: false, in: ["a", "b", "c"]))
        XCTAssertNil(QueueOrder.moving("missing", up: true, in: ["a", "b", "c"]))
        XCTAssertNil(QueueOrder.moving("a", up: false, in: ["a"]))
    }
}
