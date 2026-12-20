import SwiftUI

/// Transport bar for the loaded song: back to start, skip, play/pause, scrub with times.
struct TransportBar: View {
    @ObservedObject var players: Players
    @ObservedObject private var waveforms = WaveformStore.shared
    @AppStorage(SeekBarHeight.key) private var seekbarHeight = SeekBarHeight.defaultHeight
    @State private var showLyrics = false
    @State private var seekbarDragStart: Double?

    private var hasLyrics: Bool {
        guard let song = players.current, song.status == .ready else { return false }
        return !SongExport.lyrics(for: song).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var loadedPeaks: [CGFloat] {
        guard let path = players.current?.path else { return [] }
        return waveforms.peaks(for: path)
    }

    var body: some View {
        let song = players.current
        let loaded = song != nil
        let bounds = PlaybackClock.bounds(rangeStart: players.rangeStart,
                                          rangeEnd: players.rangeEnd,
                                          duration: players.duration)
        let totalEnd = max(bounds.end, bounds.start)
        let shownTime = PlaybackClock.clamp(players.currentTime,
                                            rangeStart: bounds.start,
                                            rangeEnd: totalEnd,
                                            duration: players.duration)
            HStack(spacing: 14) {
                if players.setlistName != nil {
                    Button(action: { players.previous() }) {
                        Image(systemName: "backward.fill").font(.title3).frame(width: 24, height: 24)
                    }
                    .disabled(!players.hasPrevious)
                    .help(players.hasPrevious ? "Previous song in setlist" : "Start of setlist")
                }
                Button(action: { players.rewind() }) { Image(systemName: "backward.end.fill").font(.title3).frame(width: 24, height: 24) }
                    .help(players.isTrimmed ? "Back to the start of the trimmed range" : "Back to start")
                Button(action: { players.skip(-10) }) { Image(systemName: "gobackward.10").font(.title3).frame(width: 24, height: 24) }
                    .help("Back 10 seconds")
                Button(action: { players.playing != nil ? players.pause() : players.resume() }) {
                    Image(systemName: players.playing != nil ? "pause.fill" : "play.fill").font(.title3).frame(width: 24, height: 24)
                }.keyboardShortcut(.space, modifiers: []).help("Play or pause")
                Button(action: { players.skip(10) }) { Image(systemName: "goforward.10").font(.title3).frame(width: 24, height: 24) }.help("Forward 10 seconds")
                if players.setlistName != nil {
                    Button(action: { players.next() }) {
                        Image(systemName: "forward.fill").font(.title3).frame(width: 24, height: 24)
                    }
                    .disabled(players.upNext == nil)
                    .help(players.upNext.map { "Play next in setlist: \($0.rowName)" } ?? "End of setlist")
                }
                Text(PlaybackClock.clock(shownTime)).monospacedDigit().font(.caption)
                VStack(spacing: 2) {
                    SeekBarHeightHandle(height: $seekbarHeight, dragStart: $seekbarDragStart)
                    WaveformSeekBar(peaks: loadedPeaks,
                                    duration: players.duration,
                                    rangeStart: bounds.start,
                                    rangeEnd: totalEnd,
                                    time: shownTime,
                                    isEnabled: loaded && totalEnd > bounds.start,
                                    onScrub: { players.isScrubbing = $0 },
                                    onSeek: { players.currentTime = $0 },
                                    onCommit: { players.seek(to: $0) })
                        .frame(height: CGFloat(SeekBarHeight.clamp(seekbarHeight)))
                        .help(players.isTrimmed
                              ? "Drag across the waveform to move through the trimmed range. The time on the left is where you are; the time on the right is the trim end."
                              : "Drag across the waveform to move through the song. The time on the left is where you are; the time on the right is the total length.")
                }
                .frame(minWidth: 140, maxWidth: .infinity)
                Text(PlaybackClock.clock(bounds.end)).monospacedDigit().font(.caption)
                Button {
                    showLyrics = true
                } label: {
                    Label("Follow lyrics", systemImage: "text.quote")
                        .labelStyle(.iconOnly)
                }
                .disabled(!hasLyrics)
                .help(hasLyrics
                      ? "Open the lyrics follow view: large lines that follow playback by the clock, with a manual offset."
                      : "Load a finished song with saved lyrics to follow them here.")
                .accessibilityLabel("Follow lyrics")
                Text(song.map { $0.rowName + ($0.quality == "draft" ? " · draft" : "") + (players.isTrimmed ? " · trimmed" : "") + (players.setlistName.map { " · \($0)" } ?? "") } ?? "Press a song's play button to load it")
                    .font(.caption).foregroundStyle(loaded ? .primary : .secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 260, alignment: .trailing)
                    .help("The song loaded in the player. Press a song's play button in the list to load it.")
            }
            .buttonStyle(.borderless)
            .controlSize(.large)
            .disabled(!loaded)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.bar)
            .task(id: song?.path) {
                guard let path = song?.path else { return }
                waveforms.load(path)
            }
            .sheet(isPresented: $showLyrics) {
                if let song {
                    LyricsFollowView(song: song, players: players)
                }
            }
    }
}

/// Slim handle above the transport waveform. Dragging up makes the waveform taller, dragging
/// down makes it shorter; the chosen height is remembered between launches.
private struct SeekBarHeightHandle: View {
    @Binding var height: Double
    @Binding var dragStart: Double?
    @State private var hovering = false

    var body: some View {
        ZStack {
            Capsule()
                .fill(Color.secondary.opacity(hovering ? 0.65 : 0.30))
                .frame(width: 36, height: 4)
        }
        .frame(height: 9)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let start = dragStart ?? SeekBarHeight.clamp(height)
                    dragStart = start
                    height = SeekBarHeight.clamp(start - value.translation.height)
                }
                .onEnded { _ in dragStart = nil }
        )
        .accessibilityElement()
        .accessibilityLabel("Waveform height")
        .accessibilityValue("\(Int(SeekBarHeight.clamp(height).rounded())) points")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                height = SeekBarHeight.clamp(SeekBarHeight.clamp(height) + 8)
            case .decrement:
                height = SeekBarHeight.clamp(SeekBarHeight.clamp(height) - 8)
            @unknown default:
                break
            }
        }
        .help("Drag up or down to make the waveform taller or shorter.")
    }
}
