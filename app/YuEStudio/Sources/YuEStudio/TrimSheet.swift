import SwiftUI
import AppKit
import AVFoundation

/// Small audition player for the trim sheet, independent of the main transport so previewing
/// unsaved handles never disturbs a loaded song or setlist.
final class TrimPreview: ObservableObject {
    @Published private(set) var isPlaying = false
    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(url: URL, start: Double, end: Double, onError: @escaping (String) -> Void) {
        if isPlaying {
            stop()
            return
        }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            guard p.duration > 0 else {
                onError("The audio file is empty.")
                return
            }
            p.currentTime = max(0, min(start, p.duration))
            p.prepareToPlay()
            guard p.play() else {
                onError("macOS could not play this audio file.")
                return
            }
            player = p
            isPlaying = true
            let limit = max(start, min(end, p.duration))
            timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
                guard let self, let p = self.player else { return }
                if !p.isPlaying || p.currentTime >= limit {
                    self.stop()
                }
            }
        } catch {
            onError("Could not preview the audio: \(error.localizedDescription)")
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
    }

    deinit {
        timer?.invalidate()
        player?.stop()
    }
}

/// Non-destructive trim editor: drag the waveform handles or use the sliders, audition the
/// selection, and save. The generated audio is never modified; only `trim.json` is written.
struct TrimSheet: View {
    let song: Song
    @ObservedObject var players: Players
    let onSaved: (Song) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var preview = TrimPreview()
    @State private var start: Double
    @State private var end: Double
    @State private var peaks: [CGFloat] = []
    @State private var waveformLoading = true
    @State private var errorMessage: String?
    private let duration: Double

    init(song: Song, players: Players, onSaved: @escaping (Song) -> Void) {
        self.song = song
        self.players = players
        self.onSaved = onSaved
        let length = max(0, song.seconds)
        duration = length
        let initial = SongTrim.normalized(start: song.trim?.start ?? 0,
                                          end: song.trim?.end ?? length,
                                          duration: length)
        _start = State(initialValue: initial?.start ?? 0)
        _end = State(initialValue: initial?.end ?? length)
    }

    private var canTrim: Bool { duration >= SongTrim.minimumLength }

    private var startBinding: Binding<Double> {
        Binding(get: { start }, set: { value in
            preview.stop()
            start = min(max(0, value), max(0, end - SongTrim.minimumLength))
        })
    }

    private var endBinding: Binding<Double> {
        Binding(get: { end }, set: { value in
            preview.stop()
            end = min(max(start + SongTrim.minimumLength, value), max(duration, start + SongTrim.minimumLength))
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Trim “\(song.rowName)”").font(.title3).bold()
                Spacer()
                Text("\(timeLabel(duration)) total").font(.caption).foregroundStyle(.secondary)
            }

            Text("Set where playback, exports and song packages start and end. The original audio is never changed; reset to the full song or remove the trim to hear all of it again.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            waveform

            HStack(spacing: 4) {
                Text("0:00.0")
                Spacer()
                Text(timeLabel(duration / 2))
                Spacer()
                Text(timeLabel(duration))
            }
            .font(.caption2).foregroundStyle(.secondary).monospacedDigit()

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Text("Start").frame(width: 40, alignment: .leading)
                    Slider(value: startBinding, in: 0...max(0.01, duration - SongTrim.minimumLength))
                        .help("Where the trimmed song begins.")
                    Text(timeLabel(start)).monospacedDigit().frame(width: 58, alignment: .trailing)
                }
                HStack(spacing: 10) {
                    Text("End").frame(width: 40, alignment: .leading)
                    Slider(value: endBinding, in: min(SongTrim.minimumLength, duration)...max(SongTrim.minimumLength, duration))
                        .help("Where the trimmed song ends.")
                    Text(timeLabel(end)).monospacedDigit().frame(width: 58, alignment: .trailing)
                }
            }
            .disabled(!canTrim)

            HStack {
                Text(canTrim
                     ? "Plays \(timeLabel(end - start)) of \(timeLabel(duration))"
                     : "This song is too short to trim.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(preview.isPlaying ? "Stop preview" : "Preview trim") {
                    if preview.isPlaying {
                        preview.stop()
                    } else {
                        errorMessage = nil
                        preview.toggle(url: URL(fileURLWithPath: song.path), start: start, end: end) { message in
                            errorMessage = message
                        }
                    }
                }
                .disabled(!canTrim || end - start < 0.1)
                .help("Audition the selected range without changing the loaded song or setlist.")
            }

            if let errorMessage {
                Text(errorMessage).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack {
                Button("Reset to full song") {
                    preview.stop()
                    start = 0
                    end = duration
                }
                .disabled(!canTrim || (start <= 0.001 && end >= duration - 0.001))
                .help("Remove the trim so the whole song plays and exports.")
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save trim") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canTrim)
                    .help("Save these start and end points for playback and exports.")
            }
        }
        .padding(20)
        .frame(width: 580)
        .task(id: song.path) {
            let url = URL(fileURLWithPath: song.path)
            let loaded = await Task.detached(priority: .userInitiated) {
                SongTrim.waveform(for: url)
            }.value
            peaks = loaded
            waveformLoading = false
        }
        .onDisappear { preview.stop() }
    }

    private var waveform: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.10))
            if waveformLoading {
                ProgressView().controlSize(.small)
            } else if peaks.isEmpty {
                Text("Waveform unavailable for this audio file")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                WaveformBars(peaks: peaks,
                             startFraction: duration > 0 ? start / duration : 0,
                             endFraction: duration > 0 ? end / duration : 1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            if !waveformLoading {
                GeometryReader { geo in
                    let width = max(1, geo.size.width)
                    let sx = duration > 0 ? CGFloat(start / duration) * width : 0
                    let ex = duration > 0 ? CGFloat(end / duration) * width : width
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(Color.black.opacity(0.10))
                            .frame(width: sx, height: geo.size.height)
                        Rectangle().fill(Color.black.opacity(0.10))
                            .frame(width: max(0, width - ex), height: geo.size.height)
                            .offset(x: ex)
                        Rectangle().fill(Color.accentColor.opacity(0.08))
                            .frame(width: max(0, ex - sx), height: geo.size.height)
                            .offset(x: sx)
                        Rectangle().fill(Color.accentColor)
                            .frame(width: 2, height: geo.size.height)
                            .offset(x: max(0, min(width - 2, sx)))
                        Rectangle().fill(Color.accentColor)
                            .frame(width: 2, height: geo.size.height)
                            .offset(x: max(0, min(width - 2, ex)))
                        TrimHandle()
                            .position(x: sx, y: geo.size.height / 2)
                            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                                guard canTrim else { return }
                                preview.stop()
                                let t = Double(value.location.x / width) * duration
                                start = min(max(0, t), max(0, end - SongTrim.minimumLength))
                            })
                        TrimHandle()
                            .position(x: ex, y: geo.size.height / 2)
                            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                                guard canTrim else { return }
                                preview.stop()
                                let t = Double(value.location.x / width) * duration
                                end = min(max(start + SongTrim.minimumLength, t), max(duration, start + SongTrim.minimumLength))
                            })
                    }
                }
                .padding(.horizontal, 10)
                .disabled(!canTrim)
            }
        }
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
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
            dismiss()
        } catch {
            errorMessage = "Could not save the trim: \(error.localizedDescription)"
        }
    }

    private func timeLabel(_ time: Double) -> String {
        let clamped = max(0, time)
        let minutes = Int(clamped) / 60
        let seconds = clamped - Double(minutes * 60)
        return String(format: "%d:%04.1f", minutes, seconds)
    }
}

private struct WaveformBars: View {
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

private struct TrimHandle: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.accentColor)
            .frame(width: 11, height: 30)
            .overlay(RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.85)).frame(width: 2, height: 12))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.55), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .contentShape(Rectangle().inset(by: -8))
    }
}
