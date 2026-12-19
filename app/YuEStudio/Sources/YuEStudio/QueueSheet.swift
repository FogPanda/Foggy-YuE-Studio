import SwiftUI

/// The render queue: order, per-song estimate, cancel one song, pause/resume the whole queue.
struct QueueSheet: View {
    @ObservedObject var backend: Backend
    @Environment(\.dismiss) private var dismiss

    private var active: [Song] {
        backend.songs.filter(\.inFlight).sorted {
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if $0.run != $1.run { return $0.run < $1.run }
            return $0.index < $1.index
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let estimate = RenderETA.estimate(songs: backend.songs, now: context.date)
            let waiting = QueueOrder.waiting(backend.songs)
            let waitingPaths = waiting.map(\.path)
            VStack(alignment: .leading, spacing: 12) {
                header(estimate)
                Divider()
                if active.isEmpty {
                    ContentUnavailableView {
                        Label("Queue is empty", systemImage: "checklist")
                    } description: {
                        Text("Songs you add with Generate appear here while they are planned, synthesized and rendered.")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(Array(active.enumerated()), id: \.element.id) { index, song in
                                row(song, position: index + 1, estimate: estimate,
                                    waitingPaths: waitingPaths)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                Divider()
                Text("Estimates come from the median timings of songs this Mac has already rendered, plus the current stage's progress. Songs can overlap on the GPU and Neural Engine, so the real finish can be earlier. Reordering moves waiting songs only; the song already running keeps going.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(width: 620, height: 480)
        }
    }

    private func header(_ estimate: RenderETA.Estimate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Label("Render Queue", systemImage: "list.number").font(.title3).bold()
                if !active.isEmpty {
                    Text("\(active.count) song\(active.count == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(backend.queuePaused ? "Resume queue" : "Pause queue") { backend.toggleQueuePause() }
                    .disabled(!backend.connected || (active.isEmpty && !backend.queuePaused))
                    .help(backend.queuePaused ? "Continue the held songs and start waiting ones." : "Hold running songs at the next token, solver step or decoder tile and pause new stages.")
                Button("Stop all") { backend.stop() }
                    .disabled(!backend.busy && !backend.queuePaused)
                    .help("Cancel the current song and clear the queue.")
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 6) {
                if backend.queuePaused {
                    Label("Paused — songs hold at the next safe step", systemImage: "pause.circle.fill")
                        .font(.callout).foregroundStyle(.orange)
                } else if active.isEmpty {
                    Text("Nothing is rendering right now.").font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("\(RenderETA.label(estimate.totalSeconds)) left for the queue")
                        .font(.callout).foregroundStyle(.secondary)
                        .help("A one-song-at-a-time estimate: each in-flight song's remaining time added up.")
                }
            }
        }
    }

    private func row(_ song: Song, position: Int, estimate: RenderETA.Estimate,
                     waitingPaths: [String]) -> some View {
        let remaining = estimate.perSong[song.path] ?? 0
        let waitingIndex = waitingPaths.firstIndex(of: song.path)
        return HStack(alignment: .top, spacing: 10) {
            Text("\(position)")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 20, alignment: .trailing)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(song.rowName).font(.callout).fontWeight(.semibold).lineLimit(1)
                    if song.waiting {
                        Tag("waiting", color: .secondary)
                    } else {
                        Tag("running", color: .accentColor)
                    }
                }
                Text(song.statusLine)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help(song.statusLine)
                if !song.waiting, let fraction = song.fraction {
                    ProgressView(value: fraction).frame(maxWidth: 260)
                        .help("Progress of the current stage for this song.")
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(RenderETA.label(remaining))
                    .font(.caption).monospacedDigit()
                Text(song.waiting ? "when started" : "left")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 110, alignment: .trailing)
            .help(song.waiting
                  ? "Rough time this song needs once a resource is free for it."
                  : "Rough time left for this song, including its synthesis and decoder stages.")
            if song.waiting {
                VStack(spacing: 2) {
                    Button { backend.moveWaitingSong(song.path, up: true) } label: {
                        Image(systemName: "arrow.up")
                    }
                    .disabled(!backend.connected || waitingIndex == nil || waitingIndex == 0)
                    .help("Move this waiting song earlier in the queue.")
                    .accessibilityLabel("Move \(song.rowName) earlier")
                    Button { backend.moveWaitingSong(song.path, up: false) } label: {
                        Image(systemName: "arrow.down")
                    }
                    .disabled(!backend.connected || waitingIndex == nil || waitingIndex == waitingPaths.count - 1)
                    .help("Move this waiting song later in the queue.")
                    .accessibilityLabel("Move \(song.rowName) later")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }
            Button("Cancel") { backend.cancel(song) }
                .buttonStyle(.bordered).controlSize(.small)
                .disabled(!backend.connected)
                .help("Stop this song and remove it from the queue.")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}
