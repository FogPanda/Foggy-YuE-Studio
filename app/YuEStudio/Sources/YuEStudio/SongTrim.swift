import Foundation
import AVFoundation
import CoreGraphics

/// A non-destructive start/end range for a finished song, saved beside its audio as `trim.json`.
///
/// The generated audio file is never changed. Playback, exports and song packages use the
/// trimmed range instead, and deleting the sidecar (or resetting to the full song) restores it.
struct SongTrim: Codable, Equatable {
    var start: Double
    var end: Double

    static let fileName = "trim.json"
    static let minimumLength = 0.5

    var length: Double { max(0, end - start) }

    /// Clamp a requested range to the song's duration while keeping at least `minimumLength`
    /// seconds. Returns nil when the duration is unusable (shorter than the minimum, or not finite).
    static func normalized(start: Double, end: Double, duration: Double) -> SongTrim? {
        guard start.isFinite, end.isFinite, duration.isFinite, duration >= minimumLength else { return nil }
        let s = min(max(0, start), duration - minimumLength)
        let e = min(max(s + minimumLength, end), duration)
        guard e - s >= minimumLength - 0.000_001 else { return nil }
        return SongTrim(start: s, end: e)
    }

    /// True when the range actually omits part of the song (ignoring sub-10 ms rounding noise).
    func isEffective(duration: Double) -> Bool {
        guard duration.isFinite, duration >= Self.minimumLength else { return false }
        return start > 0.01 || end < duration - 0.01
    }

    /// Clamp an arbitrary playback time into the trimmed range.
    func clamped(_ time: Double) -> Double { min(max(time, start), end) }

    /// The range playback should use for a song of `duration`. A missing, malformed or
    /// full-length trim means the whole song.
    static func range(for trim: SongTrim?, duration: Double) -> (start: Double, end: Double) {
        guard duration.isFinite, duration > 0 else { return (0, max(0, duration)) }
        guard let trim,
              let valid = normalized(start: trim.start, end: trim.end, duration: duration),
              valid.isEffective(duration: duration) else {
            return (0, duration)
        }
        return (valid.start, valid.end)
    }

    // MARK: Sidecar file

    static func fileURL(in directory: URL) -> URL {
        directory.appendingPathComponent(fileName)
    }

    /// Read and validate a song's trim. Returns nil when there is no trim, it is malformed, or it
    /// covers the whole song.
    static func load(in directory: URL, duration: Double) -> SongTrim? {
        guard let data = try? Data(contentsOf: fileURL(in: directory)),
              let saved = try? JSONDecoder().decode(SongTrim.self, from: data),
              let trim = normalized(start: saved.start, end: saved.end, duration: duration),
              trim.isEffective(duration: duration) else { return nil }
        return trim
    }

    static func save(_ trim: SongTrim, in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(trim).write(to: fileURL(in: directory), options: .atomic)
    }

    static func remove(in directory: URL) throws {
        let url = fileURL(in: directory)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Waveform preview

    /// Peak amplitudes (0...1) for a compact waveform drawing, read from the audio file without
    /// modifying it. Empty when the audio cannot be decoded (for example a missing file).
    static func waveform(for url: URL, buckets: Int = 240) -> [CGFloat] {
        guard buckets > 0,
              let file = try? AVAudioFile(forReading: url),
              file.length > 0 else { return [] }
        let format = file.processingFormat
        let total = Int(file.length)
        let count = min(buckets, max(1, total))
        let framesPerBucket = max(1, total / count)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_384) else { return [] }
        var peaks = [Float](repeating: 0, count: count)
        var frameIndex = 0
        do {
            while frameIndex < total {
                try file.read(into: buffer, frameCount: 16_384)
                let frames = Int(buffer.frameLength)
                if frames == 0 { break }
                guard let data = buffer.floatChannelData else { break }
                let channels = Int(format.channelCount)
                for i in 0..<frames {
                    var peak: Float = 0
                    for channel in 0..<channels {
                        peak = max(peak, abs(data[channel][i]))
                    }
                    let bucket = min(count - 1, frameIndex / framesPerBucket)
                    if peak > peaks[bucket] { peaks[bucket] = peak }
                    frameIndex += 1
                }
            }
        } catch {
            return []
        }
        guard let maxPeak = peaks.max(), maxPeak > 0 else { return [] }
        return peaks.map { CGFloat($0 / maxPeak) }
    }
}
