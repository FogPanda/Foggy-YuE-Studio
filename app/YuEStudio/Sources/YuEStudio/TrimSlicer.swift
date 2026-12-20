import Foundation
import CoreGraphics
import AVFoundation

/// Rules for auditioning a selection in the trimmer, kept pure so clicks, playhead placement and
/// tests agree even when sliders or handles push the range around.
enum TrimPreviewRules {
    static func range(start: Double, end: Double) -> (start: Double, end: Double) {
        let lower = start.isFinite ? max(0, start) : 0
        let upper = end.isFinite ? max(lower, end) : lower
        return (lower, upper)
    }

    static func clamp(_ time: Double, start: Double, end: Double) -> Double {
        let (lower, upper) = range(start: start, end: end)
        guard upper > lower else { return lower }
        let safe = time.isFinite ? time : lower
        return min(max(safe, lower), upper)
    }

    /// Where a click starts playing. A click on the very end starts a moment before it so there
    /// is still audio to hear.
    static func startPoint(requested: Double, start: Double, end: Double) -> Double {
        let (lower, upper) = range(start: start, end: end)
        guard upper > lower else { return lower }
        let safe = requested.isFinite ? requested : lower
        let latest = max(lower, upper - min(0.01, (upper - lower) / 2))
        return min(max(safe, lower), latest)
    }

    static func fraction(_ time: Double, start: Double, end: Double) -> Double {
        let (lower, upper) = range(start: start, end: end)
        guard upper > lower else { return 0 }
        let safe = time.isFinite ? time : lower
        return min(max((safe - lower) / (upper - lower), 0), 1)
    }
}

/// Time-to-pixel mapping for the trimmer's slicer waveform.
enum TrimSlicerGeometry {
    static let inset: CGFloat = 14
    static let rulerHeight: CGFloat = 26

    static func plotWidth(for width: CGFloat) -> CGFloat {
        max(0, width - inset * 2)
    }

    static func x(for time: Double, duration: Double, width: CGFloat) -> CGFloat {
        let plot = plotWidth(for: width)
        guard duration.isFinite, duration > 0, plot > 0 else { return inset }
        let fraction = min(max((time.isFinite ? time : 0) / duration, 0), 1)
        return inset + CGFloat(fraction) * plot
    }

    static func time(atX x: CGFloat, duration: Double, width: CGFloat) -> Double {
        let plot = plotWidth(for: width)
        guard duration.isFinite, duration > 0, plot > 0 else { return 0 }
        let fraction = min(max((Double(x) - Double(inset)) / Double(plot), 0), 1)
        return fraction * duration
    }
}

/// Picks readable time-ruler ticks for the slicer at any window size.
enum TrimRuler {
    static let steps: [Double] = [0.1, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1200, 1800, 3600]

    static func step(duration: Double, width: CGFloat) -> Double {
        guard duration.isFinite, duration > 0 else { return 1 }
        let plot = Double(max(1, TrimSlicerGeometry.plotWidth(for: width)))
        let targetLabels = max(2, min(12, plot / 82))
        let raw = duration / targetLabels
        return steps.first { $0 >= raw } ?? steps[steps.count - 1]
    }

    static func ticks(duration: Double, width: CGFloat) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [] }
        let interval = step(duration: duration, width: width)
        guard interval > 0 else { return [] }
        var result: [Double] = []
        var time = 0.0
        while time <= duration + interval * 0.0001 && result.count < 240 {
            result.append(min(time, duration))
            time += interval
        }
        if let last = result.last, duration - last > interval * 0.35 {
            result.append(duration)
        }
        return result
    }

    static func label(_ seconds: Double, interval: Double) -> String {
        let safe = max(0, seconds.isFinite ? seconds : 0)
        if interval < 1 {
            let minutes = Int(safe) / 60
            let remainder = safe - Double(minutes * 60)
            return String(format: "%d:%04.1f", minutes, remainder)
        }
        let total = Int(safe.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Audition player for the trimmer. It can start from any chosen point inside the selection and
/// stops at the selection end, independently of the main transport and setlist.
final class TrimPreview: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var time: Double = 0
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var startLimit: Double = 0
    private var endLimit: Double = 0

    func play(url: URL, start: Double, end: Double, from: Double? = nil,
              onError: @escaping (String) -> Void) {
        stop()
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            guard p.duration.isFinite, p.duration > 0 else {
                onError("The audio file is empty.")
                return
            }
            let lower = min(max(0, start.isFinite ? start : 0), p.duration)
            let upper = min(max(lower, end.isFinite ? end : p.duration), p.duration)
            guard upper > lower else {
                onError("The trimmed range is empty.")
                return
            }
            let origin = TrimPreviewRules.startPoint(requested: from ?? lower, start: lower, end: upper)
            p.currentTime = origin
            p.prepareToPlay()
            guard p.play() else {
                onError("macOS could not play this audio file.")
                return
            }
            player = p
            startLimit = lower
            endLimit = upper
            time = origin
            isPlaying = true
            let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
                self?.tick()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } catch {
            onError("Could not preview the audio: \(error.localizedDescription)")
        }
    }

    func pause() {
        guard isPlaying, let player else { return }
        let now = player.currentTime
        if now.isFinite {
            time = TrimPreviewRules.clamp(now, start: startLimit, end: endLimit)
        }
        timer?.invalidate()
        timer = nil
        player.pause()
        self.player = nil
        isPlaying = false
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
    }

    /// Place the playhead while stopped, for example when the selection changes.
    func move(to seconds: Double) {
        time = seconds.isFinite ? seconds : 0
    }

    private func tick() {
        guard isPlaying, let player else { return }
        let now = player.currentTime
        if !player.isPlaying || !now.isFinite || now >= endLimit - 0.015 {
            finishAtEnd()
            return
        }
        time = TrimPreviewRules.clamp(now, start: startLimit, end: endLimit)
    }

    private func finishAtEnd() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
        time = endLimit
    }

    deinit {
        timer?.invalidate()
        player?.stop()
    }
}
