import Foundation
import AVFoundation
import Combine

@MainActor
final class Players: ObservableObject {
    /// One player at a time, with transport state for the bar under the song list.
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    @Published var playing: String?              // song id when playing
    @Published var current: Song?                // the song loaded in the player (playing or paused)
    @Published var currentTime = 0.0
    @Published var duration = 0.0
    @Published var isScrubbing = false
    /// Set while playing a named setlist; cleared when an unrelated song is loaded.
    @Published private(set) var setlistName: String?
    /// Next song in the active setlist, if any.
    @Published private(set) var upNext: Song?
    @Published private(set) var hasPrevious = false
    private var queue: [Song] = []
    private var queueIndex = 0
    var isPaused: Bool { current != nil && playing == nil }

    func toggle(_ song: Song) {
        guard song.status == .ready else { return }
        if current?.id == song.id {
            if playing != nil { pause() } else { resume() }
            return
        }
        if let index = queue.firstIndex(where: { $0.path == song.path }) {
            queueIndex = index
        } else {
            queue = []
            queueIndex = 0
            setlistName = nil
        }
        load(song)
        updateQueueState()
        resume()
    }

    /// Play a named setlist in order. Callers pass finished songs; any others are ignored.
    func playSetlist(named name: String, songs: [Song]) {
        let playable = songs.filter { $0.status == .ready }
        guard !playable.isEmpty else { return }
        queue = playable
        queueIndex = 0
        setlistName = name
        load(playable[0])
        updateQueueState()
        resume()
    }

    func next() {
        guard queueIndex + 1 < queue.count else { return }
        queueIndex += 1
        load(queue[queueIndex])
        updateQueueState()
        resume()
    }

    func previous() {
        guard queueIndex > 0 else { return }
        queueIndex -= 1
        load(queue[queueIndex])
        updateQueueState()
        resume()
    }

    func pause() { player?.pause(); playing = nil }
    func resume() {
        guard let player, let current else { return }
        if duration > 0 && currentTime >= duration - 0.05 { player.seek(to: .zero) }
        player.play(); playing = current.id
    }
    func seek(to seconds: Double) {
        guard let player else { return }
        currentTime = max(0, min(seconds, duration))
        player.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func skip(_ delta: Double) { seek(to: currentTime + delta) }
    func rewind() { seek(to: 0) }
    /// A re-rendered or deleted song must not be served from the old player.
    func forget(_ song: Song) {
        if current?.id == song.id {
            unload()
            return
        }
        guard let index = queue.firstIndex(where: { $0.path == song.path }) else { return }
        queue.remove(at: index)
        if index < queueIndex {
            queueIndex -= 1
        } else if queueIndex >= queue.count {
            queueIndex = max(0, queue.count - 1)
        }
        updateQueueState()
    }

    private func updateQueueState() {
        upNext = queueIndex + 1 < queue.count ? queue[queueIndex + 1] : nil
        hasPrevious = queueIndex > 0
        if queue.isEmpty { setlistName = nil }
    }

    private func load(_ song: Song) {
        unloadPlayer()
        let item = AVPlayerItem(url: URL(fileURLWithPath: song.path))
        let p = AVPlayer(playerItem: item)
        player = p; current = song; currentTime = 0
        duration = song.seconds
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            // The callback is delivered on the main queue, but AVFoundation types it as @Sendable.
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                let newTime = t.seconds
                if abs(newTime - self.currentTime) >= 0.25 { self.currentTime = newTime }
                let d = item.duration.seconds
                if d.isFinite && d > 0, abs(d - self.duration) >= 0.25 { self.duration = d }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finishedPlaying() }
        }
    }

    private func finishedPlaying() {
        if queueIndex + 1 < queue.count {
            next()
        } else {
            playing = nil
            currentTime = duration
        }
    }

    private func unload() {
        unloadPlayer()
        queue = []
        queueIndex = 0
        setlistName = nil
        upNext = nil
        hasPrevious = false
    }

    private func unloadPlayer() {
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil; endObserver = nil
        player?.pause(); player = nil; current = nil; playing = nil; currentTime = 0; duration = 0
    }
}
