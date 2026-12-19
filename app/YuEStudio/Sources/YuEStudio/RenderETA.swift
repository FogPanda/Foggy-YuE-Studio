import Foundation

/// Moves one waiting song up or down in the worker's queue order.
enum QueueOrder {
    /// Waiting songs in the order the worker will start them.
    static func waiting(_ songs: [Song]) -> [Song] {
        songs.filter { $0.inFlight && $0.waiting }.sorted {
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if $0.run != $1.run { return $0.run < $1.run }
            return $0.index < $1.index
        }
    }

    /// The path order after moving one waiting song up (toward the front) or down.
    /// Returns nil when the song is not in the list or cannot move further.
    static func moving(_ path: String, up: Bool, in paths: [String]) -> [String]? {
        guard let index = paths.firstIndex(of: path) else { return nil }
        let neighbour = up ? index - 1 : index + 1
        guard paths.indices.contains(neighbour) else { return nil }
        var next = paths
        next.swapAt(index, neighbour)
        return next
    }
}

/// Rough remaining-time estimates for queued and running songs, learned from finished renders
/// in the library and refined by the current stage's progress.
enum RenderETA {
    struct Rates: Equatable {
        var tokenPerAudioSecond: Double
        var synthPerAudioSecondPerStep: Double
        var decodePerAudioSecond: Double
        var typicalAudioSeconds: Double
    }

    struct Estimate: Equatable {
        /// Seconds remaining for each in-flight song path.
        var perSong: [String: Double]
        /// Sum of the per-song values: a one-song-at-a-time estimate. Overlapping stages can
        /// finish sooner.
        var totalSeconds: Double
    }

    /// Used until the library has its own timings.
    static let fallback = Rates(tokenPerAudioSecond: 1.0,
                                synthPerAudioSecondPerStep: 0.07,
                                decodePerAudioSecond: 0.15,
                                typicalAudioSeconds: 240)

    struct Sample: Equatable {
        var audioSeconds: Double
        var steps: Int
        var tokenSeconds: Double
        var synthSeconds: Double
        var decodeSeconds: Double
        var quality: String
    }

    static func sample(from song: Song) -> Sample? {
        guard song.status == .ready, song.seconds > 0 else { return nil }
        guard song.tokenSeconds > 0 || song.synthSeconds > 0 || song.decodeSeconds > 0 else { return nil }
        let steps = song.steps > 0 ? song.steps : (song.quality == "draft" ? 8 : 32)
        return Sample(audioSeconds: song.seconds, steps: steps, tokenSeconds: song.tokenSeconds,
                      synthSeconds: song.synthSeconds, decodeSeconds: song.decodeSeconds, quality: song.quality)
    }

    /// Average rates from the history, preferring finished songs of the same quality when enough exist.
    static func rates(from songs: [Song], quality: String? = nil) -> Rates {
        let all = songs.compactMap(sample)
        let matching = quality.map { q in all.filter { $0.quality == q } } ?? all
        let samples = matching.isEmpty ? all : matching
        guard !samples.isEmpty else { return fallback }

        func median(_ values: [Double], fallback value: Double) -> Double {
            guard !values.isEmpty else { return value }
            let sorted = values.sorted()
            let mid = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
        }

        let tokenRates = samples.filter { $0.tokenSeconds > 0 && $0.audioSeconds > 0 }
            .map { $0.tokenSeconds / $0.audioSeconds }
        let synthRates = samples.filter { $0.synthSeconds > 0 && $0.audioSeconds > 0 && $0.steps > 0 }
            .map { $0.synthSeconds / ($0.audioSeconds * Double($0.steps)) }
        let decodeRates = samples.filter { $0.decodeSeconds > 0 && $0.audioSeconds > 0 }
            .map { $0.decodeSeconds / $0.audioSeconds }
        let audio = samples.map(\.audioSeconds).filter { $0 > 0 }

        return Rates(tokenPerAudioSecond: median(tokenRates, fallback: fallback.tokenPerAudioSecond),
                     synthPerAudioSecondPerStep: median(synthRates, fallback: fallback.synthPerAudioSecondPerStep),
                     decodePerAudioSecond: median(decodeRates, fallback: fallback.decodePerAudioSecond),
                     typicalAudioSeconds: median(audio, fallback: fallback.typicalAudioSeconds))
    }

    /// Seconds left for one in-flight song. Uses its own length once known (from saved tokens or
    /// a final render) and the proportion already reported for the stage it is in.
    static func remaining(for song: Song, rates: Rates, now: Date = Date()) -> Double {
        let length = song.seconds > 0 ? song.seconds : rates.typicalAudioSeconds
        let steps = max(1, song.steps > 0 ? song.steps : (song.quality == "draft" ? 8 : 32))
        let tokenTotal = length * rates.tokenPerAudioSecond
        let synthTotal = length * Double(steps) * rates.synthPerAudioSecondPerStep
        let decodeTotal = length * rates.decodePerAudioSecond
        let fraction = min(1, max(0, song.fraction ?? 0))

        switch song.status {
        case .queued:
            return tokenTotal + synthTotal + decodeTotal
        case .planning:
            // The planning phase reports its own score-token progress, which is only a small
            // part of the token stage; leave the full token estimate in place while planning.
            return tokenTotal + synthTotal + decodeTotal
        case .tokens:
            return stageRemaining(tokenTotal, fraction: fraction, started: song.stageStartedAt, now: now)
                + synthTotal + decodeTotal
        case .synth:
            if song.waiting { return synthTotal + decodeTotal }
            return stageRemaining(synthTotal, fraction: fraction, started: song.stageStartedAt, now: now) + decodeTotal
        case .decode:
            if song.waiting { return decodeTotal }
            return stageRemaining(decodeTotal, fraction: fraction, started: song.stageStartedAt, now: now)
        case .ready, .stalled, .failed:
            return 0
        }
    }

    static func estimate(songs: [Song], now: Date = Date()) -> Estimate {
        var cache: [String: Rates] = [:]
        var perSong: [String: Double] = [:]
        for song in songs where song.inFlight {
            let key = song.quality
            let songRates: Rates
            if let cached = cache[key] { songRates = cached } else {
                songRates = rates(from: songs, quality: key)
                cache[key] = songRates
            }
            perSong[song.path] = remaining(for: song, rates: songRates, now: now)
        }
        return Estimate(perSong: perSong, totalSeconds: perSong.values.reduce(0, +))
    }

    private static func stageRemaining(_ total: Double, fraction: Double, started: Date?, now: Date) -> Double {
        guard total > 0 else { return 0 }
        let base = total * (1 - fraction)
        guard fraction >= 0.05, let started else { return base }
        let elapsed = now.timeIntervalSince(started)
        guard elapsed > 10 else { return base }
        let observed = elapsed * (1 - fraction) / fraction
        let ceiling = max(base * 4, 1)
        let bounded = min(max(observed, base * 0.25), ceiling)
        return 0.5 * base + 0.5 * bounded
    }

    /// A short plain-language duration such as "about 12 min" or "about 1 h 5 min".
    static func label(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "under a minute" }
        if seconds < 45 { return "under a minute" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "under a minute" }
        if minutes == 1 { return "about 1 min" }
        if minutes < 60 { return "about \(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "about \(hours) h" : "about \(hours) h \(rest) min"
    }
}
