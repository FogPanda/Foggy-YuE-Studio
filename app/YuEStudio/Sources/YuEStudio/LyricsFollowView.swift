import SwiftUI

/// Shows a saved song's lyrics large and follows the playback clock line by line.
///
/// No audio analysis is used, so a glitch-heavy or chopped vocal track cannot confuse it. The
/// timing is an estimate from line length; Offset shifts it to match the singing and clicking a
/// line jumps there.
struct LyricsFollowView: View {
    let song: Song
    @ObservedObject var players: Players
    @Environment(\.dismiss) private var dismiss
    @State private var offset: Double

    private let lines: [LyricTimedLine]
    private let duration: Double

    init(song: Song, players: Players) {
        self.song = song
        self._players = ObservedObject(wrappedValue: players)
        self._offset = State(initialValue: LyricOffsetStore.offset(for: song.path))
        let length = max(song.seconds, 1)
        self.duration = length
        self.lines = LyricsTimeline.build(SongExport.lyrics(for: song), duration: length)
    }

    private var isCurrentSong: Bool { players.current?.id == song.id }
    private var playbackTime: Double { isCurrentSong ? players.currentTime : 0 }
    private var effectiveTime: Double { playbackTime + offset }
    private var activeIndex: Int? {
        isCurrentSong ? LyricsTimeline.activeIndex(at: effectiveTime, in: lines) : nil
    }
    private var hasTimedLines: Bool { lines.contains(where: \.timed) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !hasTimedLines {
                ContentUnavailableView {
                    Label("No lyric lines to follow", systemImage: "text.quote")
                } description: {
                    Text("This song has no saved lyrics, or only section markers (for example an instrumental). Generate a song with lyrics to follow them here.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                lyricScroll
            }
            Divider()
            controls
        }
        .frame(width: 680, height: 600)
        .onChange(of: offset) { _, value in
            LyricOffsetStore.setOffset(value, for: song.path)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.rowName).font(.headline).lineLimit(1)
                Text("Line timing is estimated from the saved lyrics and the playback clock — not word-synced. Glitches and vocal chops cannot throw it off.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(action: togglePlay) {
                Label(players.playing == song.id ? "Pause" : "Play",
                      systemImage: players.playing == song.id ? "pause.fill" : "play.fill")
            }
            .disabled(song.status != .ready)
            .help(players.playing == song.id ? "Pause playback" : "Play this song and follow the lyrics.")
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var lyricScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(lines) { line in
                        lyricLine(line, isActive: activeLineID == line.id)
                            .id(line.id)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear {
                if let line = activeLine { proxy.scrollTo(line.id, anchor: .center) }
            }
            .onChange(of: activeIndex) { _, _ in
                guard let line = activeLine else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(line.id, anchor: .center) }
            }
        }
    }

    private var activeLine: LyricTimedLine? {
        guard let activeIndex, lines.indices.contains(activeIndex) else { return nil }
        return lines[activeIndex]
    }
    private var activeLineID: Int? { activeLine?.id }

    @ViewBuilder
    private func lyricLine(_ line: LyricTimedLine, isActive: Bool) -> some View {
        if line.isSection && !line.isPause {
            Text(line.text)
                .font(.caption).fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
        } else if line.isPause {
            Text("♪ \(line.text)")
                .font(isActive ? .title3.weight(.semibold) : .body)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                .opacity(isActive ? 1 : 0.8)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                .onTapGesture { seek(to: line) }
                .help("Click to jump to this part of the song (estimated time).")
        } else {
            Text(line.text)
                .font(isActive ? .title2.weight(.semibold) : .body)
                .foregroundStyle(isActive ? Color.primary : Color.secondary)
                .padding(.vertical, 3)
                .padding(.horizontal, 8)
                .background(isActive ? Color.accentColor.opacity(0.10) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .onTapGesture { seek(to: line) }
                .help("Click to jump to this line (estimated time).")
                .accessibilityAddTraits(isActive ? [.isSelected] : [])
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Offset").font(.callout)
                Button("−1 s") { offset = max(-30, offset - 1) }
                    .help("Show lyrics one second earlier.")
                Slider(value: $offset, in: -30...30, step: 0.5) {
                    Text("Lyric offset")
                } minimumValueLabel: {
                    Text("−").font(.caption)
                } maximumValueLabel: {
                    Text("+").font(.caption)
                }
                .frame(width: 220)
                .help("Shift the lyric timing to line up with the singing. Positive values show the lyrics later; if the highlight runs ahead of the singer, lower the offset.")
                Button("+1 s") { offset = min(30, offset + 1) }
                    .help("Show lyrics one second later.")
                Text(LyricsTimeline.offsetLabel(offset))
                    .font(.callout).monospacedDigit().frame(width: 64, alignment: .trailing)
                Spacer(minLength: 8)
                Text("\(clock(playbackTime)) / \(clock(duration))")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button("Sync from here") { syncFromHere() }
                    .disabled(!isCurrentSong || activeLine == nil)
                    .help("Make the highlighted line begin at the current playback time. Pause near the start of a line for the best result; the correction is remembered for this song.")
                Button("Reset") { offset = 0 }
                    .disabled(abs(offset) < 0.05)
                    .help("Set the offset back to zero.")
                if abs(offset) >= 0.05 {
                    Text("Remembered for this song")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
            Text("Positive offset means the highlight moves later. If the highlight is ahead of the singing, make the offset negative; if it lags behind, make it positive. Sync from here anchors the highlighted line to the current playback time. Click any line to jump there.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    /// Anchor the line highlighted right now to the current playback position.
    private func syncFromHere() {
        guard isCurrentSong, let line = activeLine else { return }
        offset = LyricsTimeline.syncedOffset(lineStart: line.start, playbackTime: playbackTime)
    }

    private func togglePlay() {
        if isCurrentSong {
            if players.playing != nil { players.pause() } else { players.resume() }
        } else {
            players.toggle(song)
        }
    }

    private func seek(to line: LyricTimedLine) {
        guard line.timed else { return }
        if !isCurrentSong {
            players.toggle(song)
        }
        let target = max(0, min(duration, line.start - offset))
        players.seek(to: target)
    }

    private func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
