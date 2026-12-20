import Foundation

/// Shared timing rules for the player and the transport bar.
///
/// The song list's saved length can be stale after a re-render, and a trim can shorten the
/// playback range. Keeping the bounds in one place means the slider, the time readout and the
/// player all agree on where the loaded song starts and ends.
enum PlaybackClock {
    /// The range the transport and player should use. An untrimmed song runs from 0 to its
    /// duration; a trimmed song runs from the trim start to the trim end.
    static func bounds(rangeStart: Double, rangeEnd: Double, duration: Double) -> (start: Double, end: Double) {
        let savedStart = finite(rangeStart)
        let savedEnd = finite(rangeEnd)
        if savedEnd > savedStart {
            let start = max(0, savedStart)
            return (start, max(start, savedEnd))
        }
        return (0, max(0, finite(duration)))
    }

    /// Keep a playback time inside the current range, so the readout can never run past the
    /// length shown beside it.
    static func clamp(_ time: Double, rangeStart: Double, rangeEnd: Double, duration: Double) -> Double {
        let range = bounds(rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
        guard range.end > range.start else { return range.start }
        return min(max(finite(time), range.start), range.end)
    }

    /// `m:ss` for the transport bar. Negative and invalid times read as zero.
    static func clock(_ seconds: Double) -> String {
        let safe = max(0, finite(seconds))
        let total = Int(safe.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static func finite(_ value: Double) -> Double {
        value.isFinite ? value : 0
    }
}
