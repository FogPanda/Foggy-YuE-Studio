import SwiftUI

/// Transport bar for the loaded song: back to start, skip, play/pause, scrub with times.
struct TransportBar: View {
    @ObservedObject var players: Players
    var body: some View {
        let song = players.current
        let loaded = song != nil
            HStack(spacing: 14) {
                if players.setlistName != nil {
                    Button(action: { players.previous() }) {
                        Image(systemName: "backward.fill").font(.title3).frame(width: 24, height: 24)
                    }
                    .disabled(!players.hasPrevious)
                    .help(players.hasPrevious ? "Previous song in setlist" : "Start of setlist")
                }
                Button(action: { players.rewind() }) { Image(systemName: "backward.end.fill").font(.title3).frame(width: 24, height: 24) }.help("Back to start")
                Button(action: { players.skip(-10) }) { Image(systemName: "gobackward.10").font(.title3).frame(width: 24, height: 24) }.help("Back 10 seconds")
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
                Text(clock(players.currentTime)).monospacedDigit().font(.caption)
                Slider(value: Binding(get: { players.currentTime }, set: { players.currentTime = $0 }),
                       in: 0...max(players.duration, 0.1),
                       onEditingChanged: { editing in
                           players.isScrubbing = editing
                           if !editing { players.seek(to: players.currentTime) }
                       })
                    .help("Drag to move through the song. The time on the left is where you are; the time on the right is the total length.")
                Text(clock(players.duration)).monospacedDigit().font(.caption)
                Text(song.map { $0.rowName + ($0.quality == "draft" ? " · draft" : "") + (players.setlistName.map { " · \($0)" } ?? "") } ?? "Press a song's play button to load it")
                    .font(.caption).foregroundStyle(loaded ? .primary : .secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 260, alignment: .trailing)
                    .help("The song loaded in the player. Press a song's play button in the list to load it.")
            }
            .buttonStyle(.borderless)
            .controlSize(.large)
            .disabled(!loaded)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.bar)
    }
    private func clock(_ t: Double) -> String {
        let s = Int(t.rounded(.down)); return String(format: "%d:%02d", s / 60, s % 60)
    }
}
