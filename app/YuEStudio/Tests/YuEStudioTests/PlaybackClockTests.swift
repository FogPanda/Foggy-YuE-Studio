import XCTest
@testable import YuEStudio

final class PlaybackClockTests: XCTestCase {
    func testUntrimmedSongRunsFromZeroToItsLength() {
        let bounds = PlaybackClock.bounds(rangeStart: 0, rangeEnd: 0, duration: 194.87)
        XCTAssertEqual(bounds.start, 0)
        XCTAssertEqual(bounds.end, 194.87, accuracy: 0.001)
    }

    func testTrimmedSongRunsFromTrimStartToTrimEnd() {
        let bounds = PlaybackClock.bounds(rangeStart: 12, rangeEnd: 90, duration: 231)
        XCTAssertEqual(bounds.start, 12)
        XCTAssertEqual(bounds.end, 90)
    }

    func testBoundsFallBackToDurationWhenTheRangeIsUnusable() {
        XCTAssertEqual(PlaybackClock.bounds(rangeStart: 90, rangeEnd: 90, duration: 120).start, 0)
        XCTAssertEqual(PlaybackClock.bounds(rangeStart: 90, rangeEnd: 90, duration: 120).end, 120)
        XCTAssertEqual(PlaybackClock.bounds(rangeStart: .nan, rangeEnd: .nan, duration: 60).end, 60)
        XCTAssertEqual(PlaybackClock.bounds(rangeStart: -5, rangeEnd: 30, duration: 60).start, 0)
        XCTAssertEqual(PlaybackClock.bounds(rangeStart: 0, rangeEnd: 0, duration: 0).end, 0)
    }

    func testClampKeepsTheReadoutInsideTheShownRange() {
        XCTAssertEqual(PlaybackClock.clamp(231, rangeStart: 0, rangeEnd: 194.87, duration: 194.87),
                       194.87, accuracy: 0.001)
        XCTAssertEqual(PlaybackClock.clamp(-3, rangeStart: 0, rangeEnd: 100, duration: 100), 0)
        XCTAssertEqual(PlaybackClock.clamp(40, rangeStart: 0, rangeEnd: 100, duration: 100), 40)
        XCTAssertEqual(PlaybackClock.clamp(50, rangeStart: 20, rangeEnd: 40, duration: 100), 40)
        XCTAssertEqual(PlaybackClock.clamp(10, rangeStart: 20, rangeEnd: 40, duration: 100), 20)
    }

    func testClampUsesDurationWhenThereIsNoUsableRange() {
        XCTAssertEqual(PlaybackClock.clamp(70, rangeStart: 0, rangeEnd: 0, duration: 90), 70)
        XCTAssertEqual(PlaybackClock.clamp(120, rangeStart: 0, rangeEnd: 0, duration: 90), 90)
    }

    func testClockFormatsWholeSecondsWithoutRoundingUp() {
        XCTAssertEqual(PlaybackClock.clock(0), "0:00")
        XCTAssertEqual(PlaybackClock.clock(59.99), "0:59")
        XCTAssertEqual(PlaybackClock.clock(194.87), "3:14")
        XCTAssertEqual(PlaybackClock.clock(231), "3:51")
        XCTAssertEqual(PlaybackClock.clock(-4), "0:00")
        XCTAssertEqual(PlaybackClock.clock(.infinity), "0:00")
    }

    /// The reported bug: a saved length of 3:14 while the player had reached 3:51.
    /// Clamping the readout makes the transport show 3:14/3:14 instead of 3:51/3:14.
    func testReadoutCannotExceedTheTotalLength() {
        let bounds = PlaybackClock.bounds(rangeStart: 0, rangeEnd: 194.87, duration: 194.87)
        let shown = PlaybackClock.clamp(231, rangeStart: bounds.start, rangeEnd: bounds.end, duration: 194.87)
        XCTAssertEqual(PlaybackClock.clock(shown), PlaybackClock.clock(bounds.end))
        XCTAssertEqual(PlaybackClock.clock(shown), "3:14")
    }

    func testEndDetectedForFullAndTrimmedSongs() {
        // Full song: detected at and near the real length, not while still earlier.
        XCTAssertTrue(PlaybackClock.hasReachedEnd(194.87, rangeStart: 0, rangeEnd: 194.87, duration: 194.87))
        XCTAssertTrue(PlaybackClock.hasReachedEnd(194.83, rangeStart: 0, rangeEnd: 194.87, duration: 194.87))
        XCTAssertFalse(PlaybackClock.hasReachedEnd(194.70, rangeStart: 0, rangeEnd: 194.87, duration: 194.87))
        // Trimmed song: ends at the trim end, not the full length.
        XCTAssertTrue(PlaybackClock.hasReachedEnd(90, rangeStart: 12, rangeEnd: 90, duration: 231))
        XCTAssertFalse(PlaybackClock.hasReachedEnd(89.5, rangeStart: 12, rangeEnd: 90, duration: 231))
        // Falls back to duration when the saved range is unusable.
        XCTAssertTrue(PlaybackClock.hasReachedEnd(120, rangeStart: 0, rangeEnd: 0, duration: 120))
        XCTAssertFalse(PlaybackClock.hasReachedEnd(60, rangeStart: 90, rangeEnd: 90, duration: 0))
        XCTAssertFalse(PlaybackClock.hasReachedEnd(.nan, rangeStart: 0, rangeEnd: 60, duration: 60))
    }

    func testUntrimmedSavedLengthIsClampedToRealLength() {
        // A stale saved length of 3:30 must not let the transport show more than the 3:14 audio.
        let bounds = PlaybackClock.bounds(rangeStart: 0, rangeEnd: 0, duration: 194.87)
        XCTAssertEqual(PlaybackClock.clamp(210, rangeStart: bounds.start, rangeEnd: bounds.end, duration: 194.87),
                       bounds.end, accuracy: 0.001)
        XCTAssertTrue(PlaybackClock.hasReachedEnd(195, rangeStart: bounds.start, rangeEnd: bounds.end, duration: 194.87))
    }
}
