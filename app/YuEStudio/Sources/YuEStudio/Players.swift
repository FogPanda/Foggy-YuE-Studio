import Foundation
import AVFoundation
import Combine

@MainActor
final class Players: ObservableObject {
    /// One player at a time, with transport state for the bar under the song list.
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var trimEndObserver: Any?
    private var endObserver: NSObjectProtocol?
    /// The trim of the song that is currently loaded, kept separately from the song value so a
    /// refresh of the list cannot change the active playback range.
    private var loadedTrim: SongTrim?
    /// Reads the real audio length in the background; the saved length can be stale.
    private var durationTask: Task<Void, Never>?
    /// Bumped whenever the player is unloaded, so a late duration read cannot land on a new song.
    private var loadGeneration = 0
    @Published var playing: String?              // song id when playing
    @Published var current: Song?                // the song loaded in the player (playing or paused)
    @Published var currentTime = 0.0
    @Published var duration = 0.0
    /// Playback is limited to `rangeStart...rangeEnd`, which follows the song's saved trim.
    @Published private(set) var rangeStart = 0.0
    @Published private(set) var rangeEnd = 0.0
    @Published var isScrubbing = false
    /// Set while playing a named setlist; cleared when an unrelated song is loaded.
    @Published private(set) var setlistName: String?
    /// Next song in the active setlist, if any.
    @Published private(set) var upNext: Song?
    @Published private(set) var hasPrevious = false
    private var queue: [Song] = []
    private var queueIndex = 0
    var isPaused: Bool { current != nil && playing == nil }
    /// True when the loaded song has an active trim range shorter than its full length.
    var isTrimmed: Bool {
        guard rangeEnd > rangeStart else { return false }
        return rangeStart > 0.05 || (duration > 0 && rangeEnd < duration - 0.05)
    }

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
        let bounds = PlaybackClock.bounds(rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
        if bounds.end > bounds.start && (currentTime < bounds.start - 0.05 || currentTime >= bounds.end - 0.05) {
            seek(to: bounds.start)
        }
        player.play(); playing = current.id
    }
    func seek(to seconds: Double) {
        guard let player else { return }
        currentTime = PlaybackClock.clamp(seconds, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
        player.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func skip(_ delta: Double) { seek(to: currentTime + delta) }
    func rewind() { seek(to: rangeStart) }

    /// Refresh a song after its saved trim changed: updates the queued copy and, when that song is
    /// loaded, narrows or widens the active playback range without restarting an unaffected play.
    func applyTrim(_ song: Song) {
        if let index = queue.firstIndex(where: { $0.path == song.path }) { queue[index] = song }
        if current?.id == song.id {
            let wasPlaying = playing != nil
            current = song
            loadedTrim = song.trim
            if duration > 0 {
                let range = SongTrim.range(for: song.trim, duration: duration)
                rangeStart = range.start
                rangeEnd = range.end
                installTrimEndObserver(on: player)
                currentTime = PlaybackClock.clamp(currentTime, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
                if currentTime < rangeStart || currentTime > rangeEnd {
                    seek(to: rangeStart)
                }
            }
            if wasPlaying {
                if rangeEnd > rangeStart, currentTime >= rangeEnd - 0.05 { seek(to: rangeStart) }
                player?.play(); playing = song.id
            }
        }
        updateQueueState()
    }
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
        player = p; current = song
        loadedTrim = song.trim
        duration = song.seconds
        let range = SongTrim.range(for: song.trim, duration: duration)
        rangeStart = range.start
        rangeEnd = duration > 0 ? range.end : 0
        currentTime = rangeStart
        installTrimEndObserver(on: p)
        if rangeStart > 0 {
            p.seek(to: CMTime(seconds: rangeStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        loadRealDuration(from: item, generation: loadGeneration)
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            // The callback is delivered on the main queue, but AVFoundation types it as @Sendable.
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                self.updateDurationIfNeeded(item.duration.seconds)
                self.updateCurrentTime(t.seconds)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finishedPlaying() }
        }
    }

    /// Ask the asset for its real length. The saved length can be stale after a re-render, and
    /// `AVPlayerItem.duration` is not always known when the item is created.
    private func loadRealDuration(from item: AVPlayerItem, generation: Int) {
        durationTask?.cancel()
        let asset = item.asset
        durationTask = Task { [weak self] in
            guard let loaded = try? await asset.load(.duration),
                  loaded.isNumeric else { return }
            await MainActor.run {
                guard let self, generation == self.loadGeneration, self.current != nil else { return }
                self.updateDurationIfNeeded(loaded.seconds)
            }
        }
    }

    /// Keep the transport's total in step with the real audio. A trimmed song keeps its trim;
    /// an untrimmed song runs to its full length.
    private func updateDurationIfNeeded(_ seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        guard abs(seconds - duration) >= 0.05 else { return }
        duration = seconds
        let range = SongTrim.range(for: loadedTrim, duration: seconds)
        let rangeChanged = abs(range.start - rangeStart) >= 0.01 || abs(range.end - rangeEnd) >= 0.01
        rangeStart = range.start
        rangeEnd = range.end
        if rangeChanged { installTrimEndObserver(on: player) }
        currentTime = PlaybackClock.clamp(currentTime, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
    }

    /// Advance the readout, keeping it inside the range the transport shows. If the saved length
    /// was too short for an untrimmed song, let the range grow with the real playback time rather
    /// than freezing the clock before the audio ends.
    private func updateCurrentTime(_ seconds: Double) {
        guard seconds.isFinite else { return }
        if loadedTrim == nil, seconds > duration {
            duration = seconds
            rangeEnd = max(rangeEnd, seconds)
        }
        let clamped = PlaybackClock.clamp(seconds, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
        if abs(clamped - currentTime) >= 0.25 { currentTime = clamped }
        if playing != nil,
           rangeEnd > rangeStart,
           rangeEnd < duration - 0.02,
           seconds >= rangeEnd - 0.02 {
            reachedTrimEnd()
        }
    }

    /// Stop or move to the next queued song at the saved trim's end, before the full file ends.
    private func installTrimEndObserver(on player: AVPlayer?) {
        if let trimEndObserver, let old = self.player { old.removeTimeObserver(trimEndObserver) }
        trimEndObserver = nil
        guard let player, rangeEnd > rangeStart, duration > 0, rangeEnd < duration - 0.02 else { return }
        let boundary = NSValue(time: CMTime(seconds: rangeEnd, preferredTimescale: 600))
        trimEndObserver = player.addBoundaryTimeObserver(forTimes: [boundary], queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.playing != nil else { return }
                self.reachedTrimEnd()
            }
        }
    }

    private func reachedTrimEnd() {
        guard playing != nil else { return }
        finishedPlaying()
    }

    private func finishedPlaying() {
        if queueIndex + 1 < queue.count {
            next()
        } else {
            player?.pause()
            playing = nil
            let bounds = PlaybackClock.bounds(rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
            currentTime = bounds.end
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
        loadGeneration &+= 1
        durationTask?.cancel()
        durationTask = nil
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        if let trimEndObserver, let player { player.removeTimeObserver(trimEndObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil; trimEndObserver = nil; endObserver = nil
        player?.pause(); player = nil; current = nil; playing = nil; currentTime = 0; duration = 0
        rangeStart = 0; rangeEnd = 0; loadedTrim = nil
    }
}
