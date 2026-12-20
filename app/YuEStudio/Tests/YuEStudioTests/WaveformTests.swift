import XCTest
@testable import YuEStudio

@MainActor
final class WaveformTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WaveformTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testResampleUsesAllPeaksAcrossTheWholeSong() {
        let peaks: [CGFloat] = [0.1, 0.2, 0.3, 0.4]
        XCTAssertEqual(WaveformSamples.resample(peaks: peaks, duration: 4,
                                                rangeStart: 0, rangeEnd: 4, count: 4),
                       peaks)
        XCTAssertEqual(WaveformSamples.resample(peaks: peaks, duration: 4,
                                                rangeStart: 0, rangeEnd: 4, count: 2),
                       [0.2, 0.4])
    }

    func testResampleFillsTheBarFromTheTrimmedRange() {
        let peaks: [CGFloat] = [0.1, 0.2, 0.3, 0.4]
        // Either side of 2s falls into the third and fourth peak.
        XCTAssertEqual(WaveformSamples.resample(peaks: peaks, duration: 4,
                                                rangeStart: 1, rangeEnd: 3, count: 4),
                       [0.2, 0.2, 0.3, 0.3])
        XCTAssertEqual(WaveformSamples.resample(peaks: peaks, duration: 4,
                                                rangeStart: 1, rangeEnd: 1, count: 4),
                       [])
    }

    func testResampleHandlesEmptyAndOutOfRangeInput() {
        XCTAssertEqual(WaveformSamples.resample(peaks: [], duration: 4,
                                                rangeStart: 0, rangeEnd: 4, count: 4), [])
        XCTAssertEqual(WaveformSamples.resample(peaks: [0.5], duration: 0,
                                                rangeStart: 0, rangeEnd: 0, count: 4), [])
        XCTAssertEqual(WaveformSamples.resample(peaks: [0.5], duration: 4,
                                                rangeStart: 10, rangeEnd: 20, count: 2), [])
        XCTAssertEqual(WaveformSamples.resample(peaks: [0.5], duration: 4,
                                                rangeStart: -10, rangeEnd: 2, count: 2),
                       [0.5, 0.5])
    }

    func testStoreLoadsAndCachesPeaksForARealFile() async throws {
        let audio = directory.appendingPathComponent("tone.flac")
        try AudioFixture.writeTone(to: audio, seconds: 1)
        let store = WaveformStore()
        store.load(audio.path, buckets: 32)
        for _ in 0..<150 where store.peaks(for: audio.path).isEmpty {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let peaks = store.peaks(for: audio.path)
        XCTAssertEqual(peaks.count, 32)
        XCTAssertEqual(peaks.max() ?? 0, 1, accuracy: 0.001)
    }

    func testSeekBarHeightClampsAndKeepsDefaultForInvalidValues() {
        XCTAssertEqual(SeekBarHeight.clamp(120), 120)
        XCTAssertEqual(SeekBarHeight.clamp(SeekBarHeight.defaultHeight), SeekBarHeight.defaultHeight)
        XCTAssertEqual(SeekBarHeight.clamp(2), SeekBarHeight.minimum)
        XCTAssertEqual(SeekBarHeight.clamp(10_000), SeekBarHeight.maximum)
        XCTAssertEqual(SeekBarHeight.clamp(.nan), SeekBarHeight.defaultHeight)
        XCTAssertEqual(SeekBarHeight.clamp(.infinity), SeekBarHeight.defaultHeight)
        XCTAssertEqual(SeekBarHeight.clamp(-.infinity), SeekBarHeight.defaultHeight)
    }
}
