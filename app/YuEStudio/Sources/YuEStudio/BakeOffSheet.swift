import SwiftUI
import AppKit
import AVFoundation

/// Decoder comparison: the same saved musical sketch played through each available decoder,
/// loudness-matched, with nothing regenerated. Takes are saved beside the song.
struct BakeOffSheet: View {
    @ObservedObject var backend: Backend
    let path: String
    let title: String
    @Environment(\.dismiss) private var dismiss

    @State private var player: AVPlayer?
    @State private var playing: String?
    @State private var endObserver: NSObjectProtocol?

    private var takesFolder: URL {
        URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("takes")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Compare decoders").font(.headline)
            Text("“\(title)” is not generated again. The same saved musical sketch is played through each available decoder, so only the finish changes. Every take is brought to the same loudness, and each one is saved in the song's takes folder.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            if let state = backend.bakeoff {
                switch state.stage {
                case "done":
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(state.takes) { take in
                            HStack(spacing: 10) {
                                Button(action: { toggle(take) }) {
                                    Image(systemName: playing == take.id ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.title2)
                                }
                                .buttonStyle(.plain)
                                .help(playing == take.id ? "Pause" : "Play this take")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(take.label).font(.body).fontWeight(.medium)
                                    Text(subtitle(take)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(String(format: "%.1f s", take.seconds))
                                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                            .padding(10)
                            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            .help("Decoder: \(take.decoder). Saved as takes/\(take.file) beside the song.")
                        }
                    }
                    if !state.message.isEmpty {
                        Text(state.message).font(.caption).foregroundStyle(.secondary)
                    }
                case "failed":
                    Label(state.message.isEmpty ? "The comparison failed." : state.message,
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                default:
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: state.fraction ?? 0).frame(width: 360)
                        Text(state.detail.isEmpty ? "Preparing…" : state.detail)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                if backend.bakeoff?.stage == "done" {
                    Button("Reveal takes folder") { NSWorkspace.shared.open(takesFolder) }
                        .help("Show the saved takes in Finder.")
                }
                Spacer()
                Button("Close") { stopPlayer(); dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .help("Close this comparison. Playback stops; the saved takes stay in the takes folder.")
            }
        }
        .padding(20)
        .frame(width: 560)
        .onDisappear { stopPlayer() }
    }

    private func subtitle(_ take: WorkerEvent.BakeOffTake) -> String {
        var parts = ["Decoded in \(String(format: "%.1f", take.decodeSeconds)) s"]
        if take.gainDb < -0.05 {
            parts.append(String(format: "turned down %.1f dB to match loudness", -take.gainDb))
        } else if take.gainDb > 0.05 {
            parts.append(String(format: "raised %.1f dB to match loudness", take.gainDb))
        } else {
            parts.append("no level change")
        }
        return parts.joined(separator: " · ")
    }

    private func toggle(_ take: WorkerEvent.BakeOffTake) {
        if playing == take.id {
            player?.pause(); playing = nil
            return
        }
        let url = takesFolder.appendingPathComponent(take.file)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        stopPlayer()
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        player = p
        playing = take.id
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: item, queue: .main) { _ in
            Task { @MainActor in playing = nil }
        }
        p.play()
    }

    private func stopPlayer() {
        player?.pause()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player = nil
        playing = nil
    }
}

/// Pick another model to generate the same song (same seed, style, lyrics and settings).
struct RerenderSheet: View {
    let song: Song
    let engines: String
    @ObservedObject var backend: Backend
    @Environment(\.dismiss) private var dismiss
    @State private var model: String

    private struct Choice {
        let id: String
        let label: String
        let note: String
    }

    private static let choices: [Choice] = [
        Choice(id: "m-a-p/YuE2-3B", label: "YuE2-3B", note: "Fastest, and the one that fits a 16 GB Mac."),
        Choice(id: "goldhub/YuE2-RS-FTW-4.6B_v2", label: "YuE2-RS-FTW-4.6B v2", note: "Latest 4.6B fine-tune: deeper, slower, needs much more memory."),
        Choice(id: "goldhub/YuE2-RS-FTW-4.6B", label: "YuE2-RS-FTW-4.6B v1", note: "First 4.6B fine-tune, kept for comparisons."),
    ]

    init(song: Song, engines: String, backend: Backend) {
        self.song = song
        self.engines = engines
        self.backend = backend
        let current = backend.runtime?.model.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let preferred = Self.choices.first(where: { $0.id != current })?.id ?? Self.choices[0].id
        _model = State(initialValue: preferred)
    }

    private var chosen: Choice {
        Self.choices.first(where: { $0.id == model }) ?? Self.choices[0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Re-render with another model").font(.headline)
            Text("“\(song.rowName)” will be generated again with the same style, lyrics, seed, score and settings. Only the model changes. The new song is saved beside the original, and the original is kept.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Self.choices, id: \.id) { choice in
                    Button(action: { model = choice.id }) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: model == choice.id ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(model == choice.id ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(choice.label).fontWeight(.medium).foregroundStyle(.primary)
                                    if choice.id == backend.runtime?.model {
                                        Text("loaded now").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Text(choice.note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Render again with \(choice.label): \(choice.note)")
                }
            }
            Text(song.quality == "draft"
                 ? "Same quality as this song: draft preview (8 solver steps)."
                 : "Same quality as this song: full render.")
                .font(.caption).foregroundStyle(.secondary)
                .help("The new song keeps the same quality and step count as this one, so the model is the only thing that changes.")
            if backend.busy {
                Label("A song is rendering now. Wait until it finishes before starting a re-render.",
                      systemImage: "hourglass")
                    .font(.caption).foregroundStyle(.orange)
                    .help("Re-rendering waits until no songs are rendering so the current song is never disturbed.")
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .help("Close without starting a re-render.")
                Button("Render with \(chosen.label)") {
                    backend.rerenderWithModel(song, model: model, engines: engines)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(backend.busy || !backend.connected)
                .help("Start the re-render with \(chosen.label) using the same saved seed and settings. The new song is saved in a new folder.")
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}
