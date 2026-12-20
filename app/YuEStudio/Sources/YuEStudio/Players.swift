import Foundation
import AVFoundation
import Combine

/// One playback engine for the transport, menu-bar player, lyrics follow and setlists.
///
/// `AVAudioPlayer` is used instead of `AVPlayer` because `AVPlayer` mis-seeks FLAC files on macOS:
/// seeking to a time can play audio from an earlier part of the file while still reporting the
/// requested time, so playback drifts away from the waveform and runs past the song's length.
/// `AVAudioPlayer` reads the same FLAC through the AudioToolbox stack used by `AVAudioFile`, which
/// seeks accurately, and it reports the audio file's real length as soon as it is opened.
@MainActor
final class Players: NSObject, ObservableObject, AVAudioPlayerDelegate {
    /// One player at a time, with transport state for the bar under the song list.
    private var player: AVAudioPlayer?
    private var timeTimer: Timer?
    /// The trim of the song that is currently loaded, kept separately from the song value so a
    /// refresh of the list cannot change the active playback range.
    private var loadedTrim: SongTrim?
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
        if player.play() {
            playing = current.id
        } else {
            playing = nil
        }
    }
    func seek(to seconds: Double) {
        guard let player else { return }
        let target = PlaybackClock.clamp(seconds, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
        currentTime = target
        player.currentTime = target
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
                let clamped = PlaybackClock.clamp(currentTime, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
                currentTime = clamped
                player?.currentTime = clamped
            }
            if wasPlaying {
                if rangeEnd > rangeStart, currentTime >= rangeEnd - 0.05 { seek(to: rangeStart) }
                if player?.play() == true { playing = song.id } else { playing = nil }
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
        let audioPlayer = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: song.path))
        audioPlayer?.delegate = self
        audioPlayer?.prepareToPlay()
        player = audioPlayer
        current = song
        loadedTrim = song.trim
        let length = audioPlayer?.duration ?? 0
        duration = length.isFinite && length > 0 ? length : song.seconds
        let range = SongTrim.range(for: song.trim, duration: duration)
        rangeStart = range.start
        rangeEnd = duration > 0 ? range.end : 0
        currentTime = rangeStart
        audioPlayer?.currentTime = rangeStart
        startTimeUpdates()
    }

    private func startTimeUpdates() {
        timeTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            // The timer runs on the main run loop, but its block is not actor-isolated.
            MainActor.assumeIsolated {
                self?.refreshPlaybackTime()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        timeTimer = timer
    }

    private func refreshPlaybackTime() {
        guard !isScrubbing, playing != nil, let player else { return }
        let seconds = player.currentTime
        guard seconds.isFinite else { return }
        let clamped = PlaybackClock.clamp(seconds, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration)
        if abs(clamped - currentTime) >= 0.02 { currentTime = clamped }
        if PlaybackClock.hasReachedEnd(seconds, rangeStart: rangeStart, rangeEnd: rangeEnd, duration: duration) {
            reachedEnd()
        }
    }

    private func reachedEnd() {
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
        timeTimer?.invalidate()
        timeTimer = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        current = nil; playing = nil; currentTime = 0; duration = 0
        rangeStart = 0; rangeEnd = 0; loadedTrim = nil
    }

    // MARK: AVAudioPlayerDelegate

    /// The file's natural end. Check that the callback is for the loaded player, since replacing
    /// a song unloads the old one.
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.reachedEnd()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.reachedEnd()
        }
    }
}
