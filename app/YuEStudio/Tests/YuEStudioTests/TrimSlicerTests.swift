import XCTest
@testable import YuEStudio

final class TrimSlicerTests: XCTestCase {
    func testGeometryMapsTimesToThePaddedPlot() {
        let width: CGFloat = 414
        // Plot runs from x=14 to x=400 for a 100 second song.
        XCTAssertEqual(TrimSlicerGeometry.x(for: 0, duration: 100, width: width), 14, accuracy: 0.001)
        XCTAssertEqual(TrimSlicerGeometry.x(for: 100, duration: 100, width: width), 400, accuracy: 0.001)
        XCTAssertEqual(TrimSlicerGeometry.x(for: 50, duration: 100, width: width), 207, accuracy: 0.001)
        XCTAssertEqual(TrimSlicerGeometry.time(atX: 207, duration: 100, width: width), 50, accuracy: 0.001)
        // Points outside the plot clamp to the song bounds.
        XCTAssertEqual(TrimSlicerGeometry.time(atX: -40, duration: 100, width: width), 0)
        XCTAssertEqual(TrimSlicerGeometry.time(atX: 999, duration: 100, width: width), 100)
        XCTAssertEqual(TrimSlicerGeometry.time(atX: 100, duration: 0, width: width), 0)
    }

    func testRulerPicksReadableTicksAndLabels() {
        let ticks = TrimRuler.ticks(duration: 194.87, width: 900)
        XCTAssertEqual(ticks.first, 0)
        XCTAssertEqual(ticks.last ?? 0, 194.87, accuracy: 0.001)
        XCTAssertGreaterThan(ticks.count, 4)
        XCTAssertLessThanOrEqual(ticks.count, 16)
        for (previous, next) in zip(ticks, ticks.dropFirst()) {
            XCTAssertGreaterThan(next, previous)
            XCTAssertLessThanOrEqual(next, 194.87)
        }

        let short = TrimRuler.ticks(duration: 3, width: 900)
        XCTAssertEqual(short.first, 0)
        XCTAssertEqual(short.last ?? 0, 3, accuracy: 0.001)
        XCTAssertLessThan(TrimRuler.step(duration: 3, width: 900), 1)

        XCTAssertEqual(TrimRuler.label(194.87, interval: 30), "3:14")
        XCTAssertEqual(TrimRuler.label(1.5, interval: 0.5), "0:01.5")
        XCTAssertEqual(TrimRuler.label(-3, interval: 1), "0:00")
        XCTAssertTrue(TrimRuler.ticks(duration: 0, width: 900).isEmpty)
        XCTAssertTrue(TrimRuler.ticks(duration: .nan, width: 900).isEmpty)
    }

    func testPreviewRulesKeepPlayheadAndClicksInsideTheSelection() {
        XCTAssertEqual(TrimPreviewRules.clamp(4, start: 10, end: 20), 10)
        XCTAssertEqual(TrimPreviewRules.clamp(25, start: 10, end: 20), 20)
        XCTAssertEqual(TrimPreviewRules.clamp(15, start: 10, end: 20), 15)
        XCTAssertEqual(TrimPreviewRules.clamp(.nan, start: 10, end: 20), 10)

        // Clicking the middle of the trim starts exactly there.
        XCTAssertEqual(TrimPreviewRules.startPoint(requested: 14.2, start: 10, end: 20), 14.2)
        // Clicking before/after the trim stays inside the selection.
        XCTAssertEqual(TrimPreviewRules.startPoint(requested: 2, start: 10, end: 20), 10)
        XCTAssertEqual(TrimPreviewRules.startPoint(requested: 30, start: 10, end: 20), 19.99, accuracy: 0.0001)
        XCTAssertLessThan(TrimPreviewRules.startPoint(requested: 20, start: 10, end: 20), 20)
        XCTAssertEqual(TrimPreviewRules.startPoint(requested: .nan, start: 10, end: 20), 10)
        XCTAssertEqual(TrimPreviewRules.startPoint(requested: 5, start: 10, end: 10), 10)

        XCTAssertEqual(TrimPreviewRules.fraction(15, start: 10, end: 20), 0.5, accuracy: 0.001)
        XCTAssertEqual(TrimPreviewRules.fraction(5, start: 10, end: 20), 0, accuracy: 0.001)
        XCTAssertEqual(TrimPreviewRules.fraction(25, start: 10, end: 20), 1, accuracy: 0.001)
    }

    @MainActor
    func testCoordinatorStartsANewTrimmerSessionForEachSong() {
        let coordinator = TrimmerCoordinator()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrimSlicerTests-\(UUID().uuidString)")
        let first = Song(run: "run", index: 1, path: folder.appendingPathComponent("one.flac").path,
                         score: "", seconds: 30, seed: 1, truncated: false, status: .ready)
        let second = Song(run: "run", index: 2, path: folder.appendingPathComponent("two.flac").path,
                          score: "", seconds: 40, seed: 2, truncated: false, status: .ready)
        coordinator.begin(first)
        XCTAssertEqual(coordinator.song?.path, first.path)
        XCTAssertEqual(coordinator.generation, 1)
        coordinator.begin(second)
        XCTAssertEqual(coordinator.song?.path, second.path)
        XCTAssertEqual(coordinator.generation, 2)
    }
}
