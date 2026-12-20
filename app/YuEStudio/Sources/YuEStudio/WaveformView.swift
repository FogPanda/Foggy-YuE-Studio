import SwiftUI

/// Cached peak data for the transport's waveform. Reading a song's audio is done once per file
/// on a background task so switching songs does not re-decode it.
@MainActor
final class WaveformStore: ObservableObject {
    static let shared = WaveformStore()

    @Published private(set) var peaks: [String: [CGFloat]] = [:]
    private var loading: Set<String> = []

    func peaks(for path: String) -> [CGFloat] {
        peaks[path] ?? []
    }

    func load(_ path: String, buckets: Int = 480) {
        guard peaks[path] == nil, !loading.contains(path) else { return }
        loading.insert(path)
        Task {
            let values = await Task.detached(priority: .utility) {
                SongTrim.waveform(for: URL(fileURLWithPath: path), buckets: buckets)
            }.value
            peaks[path] = values
            loading.remove(path)
        }
    }
}

/// Bars for a waveform. Used by the trim editor and the transport.
struct WaveformBars: View {
    let peaks: [CGFloat]
    let startFraction: Double
    let endFraction: Double

    var body: some View {
        Canvas { context, size in
            guard !peaks.isEmpty else { return }
            let slot = size.width / CGFloat(peaks.count)
            for (index, peak) in peaks.enumerated() {
                let center = (Double(index) + 0.5) / Double(peaks.count)
                let selected = center >= startFraction && center <= endFraction
                let height = max(2, peak * (size.height - 4))
                let rect = CGRect(x: CGFloat(index) * slot,
                                  y: (size.height - height) / 2,
                                  width: max(1, slot - 1),
                                  height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: min(slot / 2, 1.5)),
                             with: .color(selected ? Color.accentColor : Color.secondary.opacity(0.40)))
            }
        }
    }
}

/// Maps whole-song peaks onto a sub-range, so the transport waveform fills its bar even when a
/// song is trimmed to a short section. Pure so the alignment can be tested.
enum WaveformSamples {
    static func resample(peaks: [CGFloat], duration: Double,
                         rangeStart: Double, rangeEnd: Double,
                         count: Int) -> [CGFloat] {
        guard !peaks.isEmpty, count > 0, duration.isFinite, duration > 0 else { return [] }
        let start = min(max(0, rangeStart.isFinite ? rangeStart : 0), duration)
        let end = min(max(start, rangeEnd.isFinite ? rangeEnd : duration), duration)
        let span = end - start
        guard span > 0 else { return [] }
        return (0..<count).map { index in
            let fraction = (Double(index) + 0.5) / Double(count)
            let sampleTime = start + fraction * span
            let peakIndex = min(peaks.count - 1,
                                max(0, Int(sampleTime / duration * Double(peaks.count))))
            return peaks[peakIndex]
        }
    }
}

/// Height rules for the transport waveform. Shared by the drag handle and the saved setting so a
/// stored value is always usable.
enum SeekBarHeight {
    static let key = "seekbarHeight"
    static let defaultHeight = 26.0
    static let minimum = 18.0
    static let maximum = 240.0

    static func clamp(_ height: Double) -> Double {
        guard height.isFinite else { return defaultHeight }
        return min(max(height, minimum), maximum)
    }
}

/// A waveform scrubber for the transport. The bar spans the playable range, so a trimmed song
/// shows just the trimmed part; the playhead and the time labels always agree.
struct WaveformSeekBar: View {
    let peaks: [CGFloat]
    /// Length of the whole audio file, which is what the peak data covers.
    let duration: Double
    let rangeStart: Double
    let rangeEnd: Double
    let time: Double
    let isEnabled: Bool
    let onScrub: (Bool) -> Void
    let onSeek: (Double) -> Void
    let onCommit: (Double) -> Void

    @State private var dragging = false

    private var span: Double { max(0.001, rangeEnd - rangeStart) }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.secondary.opacity(0.10))
                if peaks.isEmpty {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: width, height: 2)
                        .offset(y: (height - 2) / 2)
                } else {
                    Canvas { context, size in
                        draw(context: &context, size: size)
                    }
                    .padding(.horizontal, 1)
                }
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: 2, height: height)
                    .offset(x: playheadX(width: width))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isEnabled else { return }
                        if !dragging {
                            dragging = true
                            onScrub(true)
                        }
                        onSeek(time(at: value.location.x, width: width))
                    }
                    .onEnded { value in
                        guard isEnabled else { return }
                        dragging = false
                        let target = time(at: value.location.x, width: width)
                        onSeek(target)
                        onCommit(target)
                        onScrub(false)
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(PlaybackClock.clock(clampedTime)) of \(PlaybackClock.clock(rangeEnd))")
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment:
                onCommit(min(rangeEnd, clampedTime + 5))
            case .decrement:
                onCommit(max(rangeStart, clampedTime - 5))
            @unknown default:
                break
            }
        }
    }

    private var clampedTime: Double {
        min(max(time, rangeStart), rangeEnd)
    }

    private func playheadX(width: CGFloat) -> CGFloat {
        let fraction = span > 0 ? (clampedTime - rangeStart) / span : 0
        return CGFloat(min(max(fraction, 0), 1)) * max(0, width - 2)
    }

    private func time(at x: CGFloat, width: CGFloat) -> Double {
        let fraction = Double(min(max(x / max(1, width), 0), 1))
        return min(max(rangeStart + fraction * span, rangeStart), rangeEnd)
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        guard duration > 0, span > 0 else { return }
        let count = max(1, Int(size.width / 2))
        let samples = WaveformSamples.resample(peaks: peaks, duration: duration,
                                               rangeStart: rangeStart, rangeEnd: rangeEnd,
                                               count: count)
        guard !samples.isEmpty else { return }
        let slot = size.width / CGFloat(count)
        let barWidth = max(1, slot - 1)
        let mid = size.height / 2
        let maxHeight = max(2, size.height - 4)
        let playedFraction = span > 0 ? min(max((clampedTime - rangeStart) / span, 0), 1) : 0
        for (index, peak) in samples.enumerated() {
            let fraction = (Double(index) + 0.5) / Double(count)
            let height = max(2, peak * maxHeight)
            let rect = CGRect(x: CGFloat(index) * slot,
                              y: mid - height / 2,
                              width: barWidth,
                              height: height)
            let played = fraction <= playedFraction
            context.fill(Path(roundedRect: rect, cornerRadius: min(barWidth / 2, 1.5)),
                         with: .color(played ? Color.accentColor : Color.secondary.opacity(0.45)))
        }
    }
}
