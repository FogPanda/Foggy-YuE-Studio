import Foundation
import Combine

@MainActor
final class LogStore: ObservableObject {
    @Published var lines: [LogLine] = []
}

@MainActor
final class Backend: ObservableObject {
    /// Its own observable object so a log flush does not invalidate the whole window.
    let log = LogStore()
    @Published var songs: [Song] = []
    @Published var busy = false                  // anything queued or in a stage
    @Published var queuePaused = false           // worker is holding running songs / new stages
    @Published var connected = false
    @Published var runtime: WorkerRuntime?       // nil until the worker reports ready
    @Published var remoteStatus = ""             // what the worker says about the iPhone
    private var remoteSent: (String, Int)?       // host/port last handed to the worker
    @Published var bakeoff: WorkerEvent.BakeOff? // decoder comparison shown in its sheet
    @Published var notice: String?               // one-off alert for an action that could not start
    @Published var showHelp = false              // the settings guide sheet
    @Published var helpTopic = "writing"         // page the guide opens on
    /// Called when the queue's active count changes, and once more with `finished == true` when
    /// the last in-flight song settles. The view uses this for the Dock badge and alerts.
    var onQueueStateChanged: ((_ active: Int, _ finished: Bool, _ title: String?) -> Void)?
    private var queueWasActive = false
    private var lastActiveCount = 0
    private var lastActivePaths: Set<String> = []
    private var cancelledPaths: Set<String> = []
    private var suppressFinishUntilIdle = false

    enum TranscribeState: Equatable { case idle, transcribing, review, failed(String, code: String) }
    @Published var transcribe: TranscribeState = .idle
    @Published var transcribeDetail = ""
    @Published var transcribeFraction: Double?   // nil = indeterminate
    @Published var transcribeABC = ""
    @Published var transcribeWarnings: [String] = []
    @Published var transcribeOutput = ""
    private var transcribeID = ""

    var process: Process?
    private var stdin: FileHandle?
    private var buffer = Data()
    private var pendingLog: [LogLine] = []
    private var logFlushTask: Task<Void, Never>?

    func start() {
        guard process == nil else { return }
        let p = Process()
        p.executableURL = Paths.python
        p.arguments = ["-u", Paths.worker.path]
        p.currentDirectoryURL = Paths.packaged ? Paths.src : Paths.repoRoot
        p.environment = Paths.workerEnvironment
        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        p.standardInput = inPipe; p.standardOutput = outPipe; p.standardError = errPipe
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor in self?.consume(data) }
        }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return }
            Task { @MainActor in
                for line in text.split(separator: "\n") where !line.contains("Warning") && !line.contains("warn") && !line.contains("Running MIL") && !line.contains("passes/s") && !line.contains("torch_dtype") && !line.contains("Fetching") && !line.contains("coremltools") && !line.contains("has not been tested") && !line.isEmpty {
                    self?.append("stderr: \(line)")
                }
            }
        }
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.connected = false; self.queuePaused = false; self.process = nil; self.runtime = nil; self.flushPendingLog(); self.append("Worker exited"); self.flushPendingLog(); self.rescan()
                if self.transcribe == .transcribing { self.transcribe = .failed("the worker exited", code: "worker") }
            }
        }
        do {
            try p.run()
            process = p; stdin = inPipe.fileHandleForWriting
            runtime = nil; queuePaused = false
            append("Worker started: \(p.executableURL!.path)")
        } catch {
            append("Could not start worker: \(error.localizedDescription)")
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let range = buffer.range(of: Data([0x0A])) {
            let line = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer.removeSubrange(buffer.startIndex...range.lowerBound)
            guard let event = WorkerEventDecoder.decode(line) else { continue }
            apply(event)
        }
    }

    /// Applies a decoded worker event to the in-memory song list. Internal so tests can
    /// drive it without a process; the only caller in the app is `consume`.
    func apply(_ event: WorkerEvent) {
        switch event {
        case .ready(let runtime):
            connected = true
            self.runtime = runtime
            append("Worker ready")

        case .log(let message):
            append(message)

        case .started(let output, let title, let entries):
            // Placeholders for the queued songs appear at once; a song already listed (a render of a
            // draft, or a stalled song) goes back into the pipeline.
            suppressFinishUntilIdle = false
            for entry in entries { cancelledPaths.remove(entry.path) }
            songs.removeAll { $0.status == .failed }
            let run = URL(fileURLWithPath: output).lastPathComponent
            for entry in entries {
                if let i = songs.firstIndex(where: { $0.path == entry.path }) {
                    songs[i].status = .queued; songs[i].detail = "queued"; songs[i].fraction = nil; songs[i].gflops = nil
                    songs[i].priority = entry.priority; songs[i].waiting = true; songs[i].stageStartedAt = Date()
                    if entry.steps > 0 { songs[i].steps = entry.steps }
                    if !entry.quality.isEmpty { songs[i].quality = entry.quality }
                    if !title.isEmpty { songs[i].title = title }
                } else {
                    songs.append(Song(run: run, index: entry.index, path: entry.path, score: "", seconds: 0,
                                      seed: entry.seed, truncated: false, status: .queued,
                                      quality: entry.quality.isEmpty ? "full" : entry.quality,
                                      steps: entry.steps, detail: "queued",
                                      priority: entry.priority, title: title,
                                      waiting: true, stageStartedAt: Date()))
                }
            }
            sortSongs(); updateBusy()

        case .stage(let path, let stage, let detail, let engine, let priority):
            guard let i = songs.firstIndex(where: { $0.path == path }) else { break }
            if let engine { songs[i].engine = engine }
            if let priority { songs[i].priority = priority }
            let stages: [String: Song.Status] = ["queued": .queued, "planning": .planning, "tokens": .tokens, "synth": .synth,
                                                 "decode": .decode, "ready": .ready, "failed": .failed]
            if stage == "cancelled" {
                let wasCancelled = cancelledPaths.contains(path)
                songs.remove(at: i)
                rescan()
                updateBusy(suppressFinish: wasCancelled)
                break
            }
            guard let status = stages[stage] else { break }
            if status != songs[i].status {
                songs[i].fraction = nil; songs[i].gflops = nil    // a new stage starts from zero
                songs[i].stageStartedAt = status == .ready || status == .failed ? nil : Date()
            }
            songs[i].status = status
            songs[i].detail = status == .ready ? "" : detail
            if status == .ready || status == .failed { songs[i].waiting = false }
            updateBusy()

        case .waiting(let path, let waiting):
            guard let i = songs.firstIndex(where: { $0.path == path }) else { break }
            if songs[i].waiting != waiting {
                songs[i].waiting = waiting
                songs[i].stageStartedAt = waiting ? nil : Date()
            }

        case .reordered(let entries):
            for entry in entries {
                if let i = songs.firstIndex(where: { $0.path == entry.path }) { songs[i].priority = entry.priority }
            }

        case .paused(let paused):
            queuePaused = paused

        case .progress(let path, let fraction, let detail, let gflops):
            guard let i = songs.firstIndex(where: { $0.path == path }) else { break }
            songs[i].fraction = fraction
            if let detail { songs[i].detail = detail }
            songs[i].gflops = gflops              // absent = no rate to show (e.g. a finished row)

        case .song(let path, let index, let score, let seconds, let seed, let truncated, let quality, let engine, let title):
            var song = Song(run: URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent().lastPathComponent,
                            index: index, path: path, score: score, seconds: seconds, seed: seed,
                            truncated: truncated, status: .ready, quality: quality,
                            engine: engine, title: title)
            let saved = Song.timing(in: song.directory, quality: quality)
            song.steps = saved.steps
            song.tokenSeconds = saved.tokenSeconds
            song.synthSeconds = saved.synthSeconds
            song.decodeSeconds = saved.decodeSeconds
            song.model = saved.model
            song.trim = SongTrim.load(in: song.directory, duration: seconds)
            if let i = songs.firstIndex(where: { $0.path == path }) { songs[i] = song } else { songs.append(song) }
            sortSongs(); updateBusy()

        case .failed(let path, let message):
            if let i = songs.firstIndex(where: { $0.path == path }) {
                songs[i].status = .failed
                songs[i].detail = message
                songs[i].waiting = false
                songs[i].stageStartedAt = nil
            }
            updateBusy()

        case .idle:
            updateBusy(); rescan()

        case .remote(let info):
            switch info.state {
            case "connected": remoteStatus = "\(info.name) ready" + (info.detail.isEmpty ? "" : " · \(info.detail)")
            case "gone": remoteStatus = "\(info.name) disconnected"; remoteSent = nil; scheduleRemoteRetry()
            default: remoteStatus = "\(info.name): \(info.detail)"; remoteSent = nil; scheduleRemoteRetry()
            }

        case .error(let message):
            append("Worker: \(message)")

        case .transcribe(let info):
            guard info.id == transcribeID else { break }   // stale run
            switch info.stage {
            case "starting", "progress":
                if let detail = info.detail { transcribeDetail = detail }
                if let fraction = info.fraction { transcribeFraction = fraction }
            case "done":
                transcribeABC = info.abc
                transcribeWarnings = info.warnings
                transcribeOutput = info.output
                transcribe = .review
            case "failed":
                transcribe = .failed(info.message, code: info.code)
            case "cancelled":
                transcribe = .idle
            default:
                break
            }

        case .bakeoff(let info):
            // Closing the sheet clears `bakeoff`; late progress from that run must not reopen it.
            var state: WorkerEvent.BakeOff
            if let current = bakeoff {
                state = current.path == info.path ? current : info
            } else if info.stage == "started" {
                state = info
            } else {
                break
            }
            state.path = info.path
            state.stage = info.stage
            if !info.detail.isEmpty { state.detail = info.detail }
            if let fraction = info.fraction { state.fraction = fraction }
            if !info.takes.isEmpty { state.takes = info.takes }
            if !info.message.isEmpty { state.message = info.message }
            bakeoff = state

        case .rerender(_, let stage, let message):
            if stage == "failed" {
                notice = message.isEmpty ? "The re-render could not start." : message
            }

        case .pong:
            break
        }
    }

    func append(_ message: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        pendingLog.append(LogLine(time: f.string(from: Date()), message: message))
        scheduleLogFlush()
    }

    private func scheduleLogFlush() {
        guard logFlushTask == nil else { return }
        logFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self else { return }
            self.logFlushTask = nil
            self.flushPendingLog()
        }
    }

    private func flushPendingLog() {
        guard !pendingLog.isEmpty else { return }
        log.lines.append(contentsOf: pendingLog)
        pendingLog.removeAll(keepingCapacity: true)
        if log.lines.count > 2000 { log.lines.removeFirst(log.lines.count - 2000) }
    }

    private func updateBusy(suppressFinish: Bool = false) {
        let activeSongs = songs.filter { $0.inFlight }
        let activeCount = activeSongs.count
        let active = activeCount > 0
        let finished = queueWasActive && !active
        busy = active
        queueWasActive = active
        if active {
            lastActivePaths = Set(activeSongs.map(\.path))
            if activeCount != lastActiveCount {
                lastActiveCount = activeCount
                onQueueStateChanged?(activeCount, false, nil)
            }
        } else {
            let completedPaths = lastActivePaths
            lastActivePaths = []
            lastActiveCount = 0
            if finished {
                let wasCancelled = suppressFinish || suppressFinishUntilIdle || !completedPaths.isDisjoint(with: cancelledPaths)
                suppressFinishUntilIdle = false
                cancelledPaths.removeAll()
                // A failed last song has no rendering to announce; the generic finished message is used.
                let readyTitle = songs.last { completedPaths.contains($0.path) && $0.status == .ready }?.rowName
                let shouldNotify = !wasCancelled
                onQueueStateChanged?(0, shouldNotify, shouldNotify ? readyTitle : nil)
            }
        }
    }

    /// Newest run first, songs in order within a run.
    private func sortSongs() {
        songs.sort { $0.run != $1.run ? $0.run > $1.run : $0.index < $1.index }
    }

    /// Reconcile with the songs folder: everything on disk is listed (finished songs, and songs whose
    /// tokens were saved but never synthesized), and entries whose files are gone disappear. Songs
    /// the worker is still working on, and failures of this session, are kept as they are.
    func rescan() {
        Task.detached(priority: .utility) {
            let onDisk = Song.scan(Paths.output)
            await MainActor.run { [weak self] in
                self?.applyRescan(onDisk: onDisk)
            }
        }
    }

    private func applyRescan(onDisk: [Song]) {
        let kept = songs.filter { $0.inFlight || $0.status == .failed }
        let known = Dictionary(songs.map { ($0.path, $0) }, uniquingKeysWith: { (a: Song, _: Song) in a })
        let keptPaths = Set(kept.map(\.path))
        songs = onDisk.filter {
            !keptPaths.contains($0.path)
                && FileManager.default.fileExists(atPath: URL(fileURLWithPath: $0.path).deletingLastPathComponent().path)
        }.map { (disk: Song) -> Song in
            // A ready song we already know keeps its in-memory copy (score text etc.); stalled ones come from disk.
            if let k = known[disk.path], k.status == .ready, disk.status == .ready {
                var merged = k
                if merged.seconds <= 0 { merged.seconds = disk.seconds }
                if disk.steps > 0 { merged.steps = disk.steps }
                if disk.tokenSeconds > 0 { merged.tokenSeconds = disk.tokenSeconds }
                if disk.synthSeconds > 0 { merged.synthSeconds = disk.synthSeconds }
                if disk.decodeSeconds > 0 { merged.decodeSeconds = disk.decodeSeconds }
                if !disk.model.isEmpty { merged.model = disk.model }
                merged.trim = disk.trim
                merged.waiting = false; merged.stageStartedAt = nil
                return merged
            }
            return disk
        } + kept
        sortSongs(); updateBusy()
    }

    func send(_ obj: [String: Any]) {
        guard let stdin, let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        stdin.write(data); stdin.write(Data([0x0A]))
    }

    /// Queue a run; the worker announces its songs with a "started" event.
    func generate(title: String, style: String, lyrics: String, cot: String, seed: Int, randomSeed: Bool, batch: Int, maxTokens: Int, engine: String, abc: String, abcOpen: Bool, quality: String, engines: String, instrumental: Bool,
                  cfgScale: Double? = nil, odeSteps: Int? = nil, draftSteps: Int? = nil, abcSampling: [String: Any]? = nil, semanticSampling: [String: Any]? = nil) {
        var payload: [String: Any] = ["cmd": "generate", "title": title, "style": style, "lyrics": lyrics, "cot": cot, "seed": seed, "random_seed": randomSeed,
              "batch": batch, "max_tokens": maxTokens, "engine": engine, "abc": abc, "abc_open": abcOpen, "quality": quality, "engines": engines, "instrumental": instrumental]
        if let cfgScale { payload["cfg_scale"] = cfgScale }
        if let odeSteps { payload["ode_steps"] = odeSteps }
        if let draftSteps { payload["draft_steps"] = draftSteps }
        if let abcSampling { payload["abc_sampling"] = abcSampling }
        if let semanticSampling { payload["semantic_sampling"] = semanticSampling }
        send(payload)
    }

    /// Synthesize a song from its saved tokens: a full-quality render of a draft, or a stalled song.
    func render(_ song: Song, engine: String, quality: String, engines: String, odeSteps: Int? = nil, draftSteps: Int? = nil) {
        guard let i = songs.firstIndex(where: { $0.id == song.id }), !songs[i].inFlight else { return }
        cancelledPaths.remove(song.path)
        suppressFinishUntilIdle = false
        songs[i].status = .queued; songs[i].detail = "queued"; songs[i].fraction = nil
        updateBusy()
        var payload: [String: Any] = ["cmd": "render", "path": song.path, "engine": engine, "quality": quality, "engines": engines]
        if let odeSteps { payload["ode_steps"] = odeSteps }
        if let draftSteps { payload["draft_steps"] = draftSteps }
        send(payload)
    }

    func cancel(_ song: Song) {
        cancelledPaths.insert(song.path)
        send(["cmd": "cancel", "path": song.path])
    }

    /// Hold running songs at the next token, solver step or decoder tile; new stages wait too.
    func pauseQueue() {
        guard connected else { return }
        send(["cmd": "pause"])
    }
    func resumeQueue() {
        guard connected else { return }
        send(["cmd": "resume"])
    }
    func toggleQueuePause() { queuePaused ? resumeQueue() : pauseQueue() }

    /// Change the order of the worker's waiting songs. Running work keeps its place.
    func reorderQueue(_ paths: [String]) {
        guard connected else { return }
        send(["cmd": "reorder", "paths": paths])
    }

    /// Move one waiting song up or down among the songs waiting for a resource.
    func moveWaitingSong(_ path: String, up: Bool) {
        guard connected else { return }
        let waiting = QueueOrder.waiting(songs)
        let paths = waiting.map(\.path)
        guard let next = QueueOrder.moving(path, up: up, in: paths) else { return }
        // Apply the new slots locally first so rapid clicks build on the latest order; the
        // worker's "reordered" event confirms the same priority numbers.
        let slots = waiting.map(\.priority).sorted()
        for (songPath, priority) in zip(next, slots) {
            if let i = songs.firstIndex(where: { $0.path == songPath }) { songs[i].priority = priority }
        }
        reorderQueue(next)
    }

    /// Move a settled song's whole folder to the Trash and remove its row. Returns an error
    /// message when it could not be deleted. In-flight songs are refused: cancel them first.
    @discardableResult
    func delete(_ song: Song,
                moveToTrash: (URL) throws -> Void = { _ = try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> String? {
        guard !song.inFlight else { return "Cancel this song before deleting it." }
        guard let i = songs.firstIndex(where: { $0.id == song.id }) else { return nil }
        let dir = URL(fileURLWithPath: song.path).deletingLastPathComponent()
        let name = dir.lastPathComponent
        guard URL(fileURLWithPath: song.path).lastPathComponent == "audio.flac",
              name.hasPrefix("song"), Int(name.dropFirst(4)) != nil else {
            return "This row does not point to a song folder in the output directory."
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.path) {
            do {
                try moveToTrash(dir)
            } catch {
                return "Could not move the song to the Trash: \(error.localizedDescription)"
            }
        }
        songs.remove(at: i)
        SongFavorites.remove(song.path)
        ProjectStore.removeSong(song.path)
        SetlistStore.removeSong(song.path)
        let runDir = dir.deletingLastPathComponent()
        if let rest = try? fm.contentsOfDirectory(atPath: runDir.path), rest.isEmpty {
            try? fm.removeItem(at: runDir)
        }
        sortSongs(); updateBusy()
        append("Moved \(song.rowName) to the Trash")
        return nil
    }

    /// Open the settings guide on a given page (used by the Help menu).
    func openHelp(_ topic: String = "writing") {
        helpTopic = topic
        showHelp = true
    }

    /// Decode the song's saved sketch through every available decoder (no regeneration).
    func startBakeoff(_ song: Song) {
        guard !song.inFlight else { return }
        bakeoff = WorkerEvent.BakeOff(path: song.path, stage: "started", detail: "starting", fraction: 0)
        send(["cmd": "bakeoff", "path": song.path])
    }
    func dismissBakeoff() { bakeoff = nil }

    /// Generate the song again at the same seed and settings with another model.
    func rerenderWithModel(_ song: Song, model: String, engines: String) {
        send(["cmd": "rerender_model", "path": song.path, "model": model,
              "engines": song.quality == "draft" ? "gpu" : engines])
    }
    var remoteRetry: (() -> Void)?             // set by the view: re-offers the phone after a refusal
    private func scheduleRemoteRetry() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.remoteRetry?() }
    }

    /// Hand the worker the phone to use (or nil to stop using one).
    func useRemote(_ phone: RemoteBrowser.Phone?) {
        if let phone {
            guard remoteSent?.0 != phone.host || remoteSent?.1 != phone.port else { return }
            remoteSent = (phone.host, phone.port)
            send(["cmd": "remote", "host": phone.host, "port": phone.port, "name": phone.name])
        } else if remoteSent != nil {
            remoteSent = nil
            send(["cmd": "remote", "host": NSNull()])
        }
    }

    func startTranscription(audio: URL, task: String) {
        transcribeID = UUID().uuidString
        transcribe = .transcribing; transcribeFraction = nil; transcribeDetail = "starting"
        // Offline in packaged mode: the installer already downloaded the snapshot into HF_HOME.
        send(["cmd": "transcribe", "id": transcribeID, "audio": audio.path, "task": task, "offline": Paths.packaged])
    }
    func cancelTranscription() { send(["cmd": "transcribe_cancel", "id": transcribeID]) }
    func stop() {
        if songs.contains(where: \.inFlight) { suppressFinishUntilIdle = true }
        queuePaused = false
        send(["cmd": "stop"]); append("Stop sent")
    }
    func restart() {
        append("Restarting worker…")
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        stdin = nil
        connected = false
        queuePaused = false
        runtime = nil
        busy = false
        start()
    }
    func quit() { send(["cmd": "quit"]); process?.terminate() }
}
