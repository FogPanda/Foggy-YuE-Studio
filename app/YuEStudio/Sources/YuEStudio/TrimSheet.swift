import SwiftUI
import AppKit
import AVFoundation

/// Coordinates the single trimmer window. The trimmer opens as a normal resizable macOS
/// window, so it can be enlarged or taken full-screen while working on slices.
@MainActor
final class TrimmerCoordinator: ObservableObject {
    @Published var song: Song?
    @Published private(set) var generation = 0

    func begin(_ song: Song) {
        self.song = song
        generation += 1
    }
}

/// Hosts the trimmer in its own expandable window and applies saved trims to the library.
struct TrimmerWindow: View {
    static let sceneID = "songTrimmer"

    @EnvironmentObject private var trimmer: TrimmerCoordinator
    @EnvironmentObject private var players: Players
    @EnvironmentObject private var backend: Backend
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if let song = trimmer.song {
                TrimSheet(song: song,
                          onClose: { dismissWindow(id: Self.sceneID) }) { updated in
                    players.applyTrim(updated)
                    backend.rescan()
                }
                .id(trimmer.generation)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "scissors")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Trim a song").font(.title3).bold()
                    Text("Choose Trim song… from a finished song's ⋯ menu or from the Workbench tab.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 860, maxWidth: .infinity, minHeight: 620, maxHeight: .infinity)
    }
}

/// Non-destructive trimmer with an FL Studio–style slicer: the whole song is shown with a time
/// ruler, draggable IN and OUT slice markers, a playhead, and a separate strip showing the
/// trimmed result before saving. Clicking anywhere inside the selected range previews from that
/// point and stops at the trim end. The original audio is never modified; only trim.json is saved.
struct TrimSheet: View {
    let song: Song
    let onClose: () -> Void
    let onSaved: (Song) -> Void

    @StateObject private var preview = TrimPreview()
    @State private var start: Double
    @State private var end: Double
    @State private var duration: Double
    @State private var peaks: [CGFloat] = []
    @State private var waveformLoading = true
    @State private var errorMessage: String?
    @State private var hasEdited = false
    private let savedTrim: SongTrim?

    init(song: Song, onClose: @escaping () -> Void, onSaved: @escaping (Song) -> Void) {
        self.song = song
        self.onClose = onClose
        self.onSaved = onSaved
        let length = max(0, song.seconds.isFinite ? song.seconds : 0)
        self.savedTrim = song.trim
        _duration = State(initialValue: length)
        let initial = SongTrim.normalized(start: song.trim?.start ?? 0,
                                          end: song.trim?.end ?? length,
                                          duration: length)
        _start = State(initialValue: initial?.start ?? 0)
        _end = State(initialValue: initial?.end ?? length)
    }

    private var audioURL: URL { URL(fileURLWithPath: song.path) }
    private var canTrim: Bool { duration >= SongTrim.minimumLength }
    private var trimLength: Double { max(0, end - start) }
    private var keptFraction: Double {
        guard duration > 0 else { return 0 }
        return min(max(trimLength / duration, 0), 1)
    }
    private var isFullSong: Bool {
        start <= 0.01 && end >= duration - 0.01
    }
    private var playhead: Double {
        TrimPreviewRules.clamp(preview.time, start: start, end: end)
    }

    private var startBinding: Binding<Double> {
        Binding(get: { start }, set: { setStart($0) })
    }
    private var endBinding: Binding<Double> {
        Binding(get: { end }, set: { setEnd($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            previewBar
            fullSongSection
                .frame(minHeight: 220, maxHeight: .infinity)
            trimmedSection
            precisionSection
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            footer
        }
        .padding(20)
        .frame(minWidth: 820, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity)
        .onAppear {
            preview.move(to: TrimPreviewRules.clamp(preview.time, start: start, end: end))
        }
        .onDisappear { preview.stop() }
        .task(id: song.path) {
            waveformLoading = true
            let url = audioURL
            let loaded = await Task.detached(priority: .userInitiated) { () -> (peaks: [CGFloat], duration: Double?) in
                var realDuration: Double?
                if let file = try? AVAudioFile(forReading: url),
                   file.length > 0, file.processingFormat.sampleRate > 0 {
                    realDuration = Double(file.length) / file.processingFormat.sampleRate
                }
                return (SongTrim.waveform(for: url, buckets: 420), realDuration)
            }.value
            peaks = loaded.peaks
            waveformLoading = false
            if let real = loaded.duration { adoptDuration(real) }
            preview.move(to: TrimPreviewRules.clamp(preview.time, start: start, end: end))
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Trim “\(song.rowName)”").font(.title2).bold()
                Text("Slice where playback and exports start and end. The original audio is never changed.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HStack(spacing: 8) {
                TrimStatChip(title: "Song", value: timeLabel(duration))
                TrimStatChip(title: "Trimmed", value: timeLabel(trimLength), highlighted: !isFullSong)
                TrimStatChip(title: "Kept", value: "\(Int((keptFraction * 100).rounded()))%")
            }
        }
    }

    private var previewBar: some View {
        HStack(spacing: 10) {
            Button(action: togglePreview) {
                Label(preview.isPlaying ? "Pause preview" : "Preview",
                      systemImage: preview.isPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canTrim)
            .help(preview.isPlaying
                  ? "Pause the preview. Press again to continue from the playhead."
                  : "Listen from the playhead to the end of the trimmed section.")
            Button(action: { previewFrom(start) }) {
                Label("From start", systemImage: "backward.end.fill")
            }
            .disabled(!canTrim)
            .help("Preview the trimmed section from its start.")
            Text("\(timeLabel(playhead)) / \(timeLabel(end))")
                .font(.callout)
                .monospacedDigit()
                .help("Preview position inside the song, and the trim end.")
            Spacer()
            Text("Click anywhere inside the selection to preview from that point.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private var fullSongSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Full song").font(.headline)
                Text("Drag the IN and OUT slice markers").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Selection \(timeLabel(start)) – \(timeLabel(end))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ZStack {
                FullSongSlicer(peaks: peaks,
                               duration: duration,
                               start: start,
                               end: end,
                               playhead: playhead,
                               canEdit: canTrim,
                               onSetStart: setStart,
                               onSetEnd: setEnd,
                               onPreview: previewFrom)
                if waveformLoading {
                    ProgressView().controlSize(.small)
                } else if peaks.isEmpty {
                    Text("Waveform unavailable for this audio file")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var trimmedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Trimmed result").font(.headline)
                Text(resultSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text("Playback and exports use this section")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TrimmedResultLane(peaks: peaks,
                              duration: duration,
                              start: start,
                              end: end,
                              playhead: playhead,
                              onPreview: previewFrom)
                .frame(height: 92)
        }
    }

    private var resultSummary: String {
        if isFullSong {
            return "Whole song kept — nothing will be cut"
        }
        return "\(timeLabel(start)) – \(timeLabel(end)) · \(timeLabel(trimLength)) kept (\(Int((keptFraction * 100).rounded()))% of the song)"
    }

    private var precisionSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text("Start").frame(width: 40, alignment: .leading)
                Slider(value: startBinding, in: 0...max(0.01, duration - SongTrim.minimumLength))
                    .help("Where the trimmed song begins. Drag the IN marker on the slicer for coarse moves.")
                Text(timeLabel(start)).monospacedDigit().frame(width: 62, alignment: .trailing)
            }
            HStack(spacing: 10) {
                Text("End").frame(width: 40, alignment: .leading)
                Slider(value: endBinding, in: min(SongTrim.minimumLength, duration)...max(SongTrim.minimumLength, duration))
                    .help("Where the trimmed song ends. Drag the OUT marker on the slicer for coarse moves.")
                Text(timeLabel(end)).monospacedDigit().frame(width: 62, alignment: .trailing)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .disabled(!canTrim)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Reset to full song", action: resetToFullSong)
                .disabled(!canTrim || isFullSong)
                .help("Remove the trim so the whole song plays and exports.")
            Spacer()
            Button("Cancel") {
                preview.stop()
                onClose()
            }
            .keyboardShortcut(.cancelAction)
            Button("Save trim", action: save)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canTrim)
                .help("Save these start and end points for playback and exports.")
        }
    }

    // MARK: Actions

    private func setStart(_ value: Double) {
        hasEdited = true
        preview.stop()
        let requested = value.isFinite ? value : start
        let upper = max(0, end - SongTrim.minimumLength)
        start = min(max(0, requested), upper)
        preview.move(to: TrimPreviewRules.clamp(preview.time, start: start, end: end))
    }

    private func setEnd(_ value: Double) {
        hasEdited = true
        preview.stop()
        let requested = value.isFinite ? value : end
        let floor = min(duration, start + SongTrim.minimumLength)
        end = min(max(floor, requested), max(floor, duration))
        preview.move(to: TrimPreviewRules.clamp(preview.time, start: start, end: end))
    }

    private func adoptDuration(_ real: Double) {
        guard real.isFinite, real > 0, abs(real - duration) > 0.005 else { return }
        duration = real
        if !hasEdited {
            if let savedTrim,
               let normalized = SongTrim.normalized(start: savedTrim.start, end: savedTrim.end, duration: real) {
                start = normalized.start
                end = normalized.end
            } else {
                start = 0
                end = real
            }
        } else {
            start = min(max(0, start), max(0, real - SongTrim.minimumLength))
            let floor = min(real, start + SongTrim.minimumLength)
            end = min(max(floor, end), max(floor, real))
        }
        preview.move(to: TrimPreviewRules.clamp(preview.time, start: start, end: end))
    }

    private func togglePreview() {
        guard canTrim else { return }
        if preview.isPlaying {
            preview.pause()
            return
        }
        errorMessage = nil
        let current = TrimPreviewRules.clamp(preview.time, start: start, end: end)
        let origin = current < end - 0.03 ? current : start
        preview.play(url: audioURL, start: start, end: end, from: origin) { message in
            errorMessage = message
        }
    }

    private func previewFrom(_ time: Double) {
        guard canTrim else { return }
        errorMessage = nil
        preview.play(url: audioURL, start: start, end: end, from: time) { message in
            errorMessage = message
        }
    }

    private func resetToFullSong() {
        preview.stop()
        hasEdited = true
        start = 0
        end = duration
        preview.move(to: 0)
    }

    private func save() {
        preview.stop()
        guard canTrim, let normalized = SongTrim.normalized(start: start, end: end, duration: duration) else {
            errorMessage = "Choose a start and end at least \(String(format: "%.1f", SongTrim.minimumLength)) seconds apart."
            return
        }
        var updated = song
        do {
            if normalized.isEffective(duration: duration) {
                try SongTrim.save(normalized, in: song.directory)
                updated.trim = normalized
            } else {
                try SongTrim.remove(in: song.directory)
                updated.trim = nil
            }
            onSaved(updated)
            onClose()
        } catch {
            errorMessage = "Could not save the trim: \(error.localizedDescription)"
        }
    }

    private func timeLabel(_ time: Double) -> String {
        let clamped = max(0, time.isFinite ? time : 0)
        let minutes = Int(clamped) / 60
        let seconds = clamped - Double(minutes * 60)
        return String(format: "%d:%04.1f", minutes, seconds)
    }
}

// MARK: - Slicer views

private struct TrimStatChip: View {
    let title: String
    let value: String
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(highlighted ? Color.accentColor : Color.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background((highlighted ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.10)),
                    in: RoundedRectangle(cornerRadius: 7))
    }
}

/// The full-song slicer lane: dark DAW-style panel with a time ruler, grid, waveform, dimmed
/// areas outside the selection, IN/OUT slice markers and a playhead. Clicking inside the selected
/// area triggers preview from that point.
private struct FullSongSlicer: View {
    let peaks: [CGFloat]
    let duration: Double
    let start: Double
    let end: Double
    let playhead: Double
    let canEdit: Bool
    let onSetStart: (Double) -> Void
    let onSetEnd: (Double) -> Void
    let onPreview: (Double) -> Void

    @State private var startOrigin: Double?
    @State private var endOrigin: Double?

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            let laneTop = TrimSlicerGeometry.rulerHeight
            let laneHeight = max(1, height - laneTop)
            let plotWidth = TrimSlicerGeometry.plotWidth(for: width)
            let startX = TrimSlicerGeometry.x(for: start, duration: duration, width: width)
            let endX = TrimSlicerGeometry.x(for: end, duration: duration, width: width)
            let playX = TrimSlicerGeometry.x(for: playhead, duration: duration, width: width)
            let ticks = TrimRuler.ticks(duration: duration, width: width)
            let interval = TrimRuler.step(duration: duration, width: width)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(red: 0.085, green: 0.095, blue: 0.115))
                Rectangle()
                    .fill(Color.white.opacity(0.04))
                    .frame(height: laneTop)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10))

                Canvas { context, size in
                    drawSlicer(context: &context, size: size)
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(coordinateSpace: .local).onEnded { value in
                        guard canEdit, duration > 0 else { return }
                        let time = TrimSlicerGeometry.time(atX: value.location.x, duration: duration, width: width)
                        if time >= start - 0.002 && time <= end + 0.002 {
                            onPreview(min(max(time, start), end))
                        }
                    }
                )

                ForEach(ticks, id: \.self) { tick in
                    let tickX = TrimSlicerGeometry.x(for: tick, duration: duration, width: width)
                    let labelX = min(max(tickX, TrimSlicerGeometry.inset + 18), width - TrimSlicerGeometry.inset - 18)
                    Text(TrimRuler.label(tick, interval: interval))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                        .fixedSize()
                        .position(x: labelX, y: laneTop / 2)
                }
                .allowsHitTesting(false)

                // Dim the parts outside the selected slice.
                Rectangle()
                    .fill(Color.black.opacity(0.42))
                    .frame(width: max(0, startX), height: laneHeight)
                    .offset(y: laneTop)
                    .allowsHitTesting(false)
                Rectangle()
                    .fill(Color.black.opacity(0.42))
                    .frame(width: max(0, width - endX), height: laneHeight)
                    .offset(x: endX, y: laneTop)
                    .allowsHitTesting(false)
                Rectangle()
                    .fill(Color.accentColor.opacity(0.08))
                    .frame(width: max(0, endX - startX), height: laneHeight)
                    .offset(x: startX, y: laneTop)
                    .allowsHitTesting(false)

                playheadView(x: playX, height: height, laneTop: laneTop)

                SliceHandleLine(height: height)
                    .position(x: startX, y: height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in
                                guard canEdit, duration > 0, plotWidth > 0 else { return }
                                let origin = startOrigin ?? start
                                startOrigin = origin
                                let delta = Double(value.translation.width / plotWidth) * duration
                                onSetStart(origin + delta)
                            }
                            .onEnded { _ in startOrigin = nil }
                    )
                    .allowsHitTesting(canEdit)
                    .accessibilityElement()
                    .accessibilityLabel("Trim start marker")
                    .accessibilityValue(timeLabel(start))
                    .accessibilityAdjustableAction { direction in
                        guard canEdit else { return }
                        switch direction {
                        case .increment: onSetStart(start + 0.5)
                        case .decrement: onSetStart(start - 0.5)
                        @unknown default: break
                        }
                    }
                    .help("Drag left or right to move where the trimmed section starts.")

                SliceHandleLine(height: height)
                    .position(x: endX, y: height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in
                                guard canEdit, duration > 0, plotWidth > 0 else { return }
                                let origin = endOrigin ?? end
                                endOrigin = origin
                                let delta = Double(value.translation.width / plotWidth) * duration
                                onSetEnd(origin + delta)
                            }
                            .onEnded { _ in endOrigin = nil }
                    )
                    .allowsHitTesting(canEdit)
                    .accessibilityElement()
                    .accessibilityLabel("Trim end marker")
                    .accessibilityValue(timeLabel(end))
                    .accessibilityAdjustableAction { direction in
                        guard canEdit else { return }
                        switch direction {
                        case .increment: onSetEnd(end + 0.5)
                        case .decrement: onSetEnd(end - 0.5)
                        @unknown default: break
                        }
                    }
                    .help("Drag left or right to move where the trimmed section ends.")

                SliceTag(text: "IN \(timeLabel(start))")
                    .position(x: startTagX(startX: startX, width: width), y: laneTop / 2)
                    .allowsHitTesting(false)
                SliceTag(text: "OUT \(timeLabel(end))")
                    .position(x: endTagX(endX: endX, width: width), y: laneTop / 2)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private func drawSlicer(context: inout GraphicsContext, size: CGSize) {
        let width = size.width
        let height = size.height
        let laneTop = TrimSlicerGeometry.rulerHeight
        let plotLeft = TrimSlicerGeometry.inset
        let plotWidth = TrimSlicerGeometry.plotWidth(for: width)
        guard plotWidth > 0 else { return }

        if duration > 0 {
            for tick in TrimRuler.ticks(duration: duration, width: width) {
                let x = TrimSlicerGeometry.x(for: tick, duration: duration, width: width)
                var path = Path()
                path.move(to: CGPoint(x: x, y: laneTop))
                path.addLine(to: CGPoint(x: x, y: height))
                context.stroke(path, with: .color(.white.opacity(0.07)), lineWidth: 1)
            }
        }

        let midY = laneTop + (height - laneTop) / 2
        var centreLine = Path()
        centreLine.move(to: CGPoint(x: plotLeft, y: midY))
        centreLine.addLine(to: CGPoint(x: plotLeft + plotWidth, y: midY))
        context.stroke(centreLine, with: .color(.white.opacity(0.08)), lineWidth: 1)

        guard !peaks.isEmpty, duration > 0 else { return }
        let count = max(1, Int(plotWidth / 3))
        let samples = WaveformSamples.resample(peaks: peaks, duration: duration,
                                               rangeStart: 0, rangeEnd: duration, count: count)
        guard !samples.isEmpty else { return }
        let slot = plotWidth / CGFloat(count)
        let barWidth = max(1, slot - 1)
        let maxHeight = max(2, height - laneTop - 16)
        let startX = TrimSlicerGeometry.x(for: start, duration: duration, width: width)
        let endX = TrimSlicerGeometry.x(for: end, duration: duration, width: width)
        for (index, peak) in samples.enumerated() {
            let x = plotLeft + CGFloat(index) * slot
            let centreX = x + barWidth / 2
            let inside = centreX >= startX && centreX <= endX
            let barHeight = max(2, peak * maxHeight)
            let rect = CGRect(x: x, y: midY - barHeight / 2, width: barWidth, height: barHeight)
            context.fill(Path(roundedRect: rect, cornerRadius: min(barWidth / 2, 1)),
                         with: .color(inside ? Color.accentColor.opacity(0.95) : Color.white.opacity(0.26)))
        }
    }

    private func playheadView(x: CGFloat, height: CGFloat, laneTop: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.95))
                .frame(width: 1.5, height: max(0, height - laneTop))
                .offset(y: laneTop)
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 8))
                .foregroundStyle(.white)
                .offset(y: laneTop - 10)
        }
        .frame(width: 16, height: height, alignment: .top)
        .position(x: x, y: height / 2)
        .allowsHitTesting(false)
    }

    private func startTagX(startX: CGFloat, width: CGFloat) -> CGFloat {
        min(max(startX + 54, 50), max(50, width - 50))
    }

    private func endTagX(endX: CGFloat, width: CGFloat) -> CGFloat {
        min(max(endX - 54, 50), max(50, width - 50))
    }

    private func timeLabel(_ time: Double) -> String {
        let clamped = max(0, time.isFinite ? time : 0)
        let minutes = Int(clamped) / 60
        let seconds = clamped - Double(minutes * 60)
        return String(format: "%d:%04.1f", minutes, seconds)
    }
}

/// The slice marker itself: a full-height accent line with a grip at the top.
private struct SliceHandleLine: View {
    let height: CGFloat
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: hovering ? 3 : 2, height: max(1, height - 4))
                .offset(y: 2)
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.accentColor)
                .frame(width: 18, height: 22)
                .overlay(
                    VStack(spacing: 2) {
                        Capsule().fill(.white.opacity(0.9)).frame(width: 8, height: 1.5)
                        Capsule().fill(.white.opacity(0.9)).frame(width: 8, height: 1.5)
                    }
                )
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                .offset(y: 1)
        }
        .frame(width: 24, height: height, alignment: .top)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
    }
}

private struct SliceTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.accentColor))
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .fixedSize()
    }
}

/// A zoomed strip of just the selected range, so the trimmed result is visible before saving.
/// Clicking anywhere in the strip previews from the same point in the song.
private struct TrimmedResultLane: View {
    let peaks: [CGFloat]
    let duration: Double
    let start: Double
    let end: Double
    let playhead: Double
    let onPreview: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            let span = max(0, end - start)
            let playX = TrimSlicerGeometry.x(for: max(0, playhead - start), duration: span, width: width)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(red: 0.085, green: 0.095, blue: 0.115))
                Canvas { context, size in
                    drawResult(context: &context, size: size)
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(coordinateSpace: .local).onEnded { value in
                        guard span > 0.001 else { return }
                        let relative = TrimSlicerGeometry.time(atX: value.location.x, duration: span, width: width)
                        onPreview(start + relative)
                    }
                )
                if span > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.95))
                        .frame(width: 1.5, height: height)
                        .offset(x: playX - 0.75)
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.accentColor.opacity(0.35), lineWidth: 1)
        )
        .help("Click anywhere in the trimmed section to preview from that point.")
    }

    private func drawResult(context: inout GraphicsContext, size: CGSize) {
        let plotLeft = TrimSlicerGeometry.inset
        let plotWidth = TrimSlicerGeometry.plotWidth(for: size.width)
        let midY = size.height / 2
        guard plotWidth > 0, duration > 0, end > start else { return }

        var centreLine = Path()
        centreLine.move(to: CGPoint(x: plotLeft, y: midY))
        centreLine.addLine(to: CGPoint(x: plotLeft + plotWidth, y: midY))
        context.stroke(centreLine, with: .color(.white.opacity(0.08)), lineWidth: 1)

        guard !peaks.isEmpty else { return }
        let count = max(1, Int(plotWidth / 3))
        let samples = WaveformSamples.resample(peaks: peaks, duration: duration,
                                               rangeStart: start, rangeEnd: end, count: count)
        guard !samples.isEmpty else { return }
        let slot = plotWidth / CGFloat(count)
        let barWidth = max(1, slot - 1)
        let maxHeight = max(2, size.height - 16)
        let playedX = TrimSlicerGeometry.x(for: max(0, playhead - start), duration: max(0.001, end - start), width: size.width)
        for (index, peak) in samples.enumerated() {
            let x = plotLeft + CGFloat(index) * slot
            let centreX = x + barWidth / 2
            let barHeight = max(2, peak * maxHeight)
            let rect = CGRect(x: x, y: midY - barHeight / 2, width: barWidth, height: barHeight)
            let played = centreX <= playedX
            context.fill(Path(roundedRect: rect, cornerRadius: min(barWidth / 2, 1)),
                         with: .color(played ? Color.accentColor.opacity(0.95) : Color.accentColor.opacity(0.45)))
        }
    }
}
