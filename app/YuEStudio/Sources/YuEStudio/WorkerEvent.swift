import Foundation

/// What the running worker resolved for this launch, reported in its ready event.
/// The Settings pane compares live values against this to show "Restart required".
struct WorkerRuntime: Equatable {
    var protocolVersion = 0
    var model = ""
    var vae = ""
    var device = ""
    var engine = ""            // mlx or torch (what Auto resolved to)
    var vaeTileFrames = 0
    var idleUnloadSeconds = 0
    var maxBatch = 0
    var concurrent = false
}

/// A decoded line from the worker's stdout protocol.
///
/// The wire format is unchanged (one JSON object per line); this enum is the app-side
/// contract. Defaults are applied while decoding, matching what the old dictionary reads
/// used, so a missing optional field behaves exactly as before.
enum WorkerEvent: Equatable {
    struct QueuedSong: Equatable {
        var path: String
        var index: Int
        var seed: Int
        var priority: Int
        var steps: Int = 0
        var quality: String = ""
    }

    struct ReorderedSong: Equatable {
        var path: String
        var priority: Int
    }

    struct Remote: Equatable {
        var state: String
        var name: String
        var detail: String
    }

    struct Transcribe: Equatable {
        var id: String
        var stage: String
        var detail: String?
        var fraction: Double?
        var abc: String
        var warnings: [String]
        var output: String
        var message: String
        var code: String
    }

    struct BakeOffTake: Equatable, Identifiable {
        var id: String
        var label: String
        var decoder: String
        var file: String
        var seconds: Double
        var decodeSeconds: Double
        var sPerAudioMin: Double
        var peak: Double
        var rms: Double
        var gainDb: Double
    }

    struct BakeOff: Equatable, Identifiable {
        var path: String
        var stage: String
        var detail: String = ""
        var fraction: Double? = nil
        var takes: [BakeOffTake] = []
        var message: String = ""
        var id: String { path }
    }

    case ready(WorkerRuntime)
    case log(String)
    case started(output: String, title: String, songs: [QueuedSong])
    case stage(path: String, stage: String, detail: String, engine: String?, priority: Int?)
    case waiting(path: String, waiting: Bool)
    case reordered(songs: [ReorderedSong])
    case paused(Bool)
    case progress(path: String, fraction: Double?, detail: String?, gflops: Double?)
    case song(path: String, index: Int, score: String, seconds: Double, seed: Int,
              truncated: Bool, quality: String, engine: String, title: String)
    case failed(path: String, message: String)
    case idle
    case remote(Remote)
    case error(String)
    case transcribe(Transcribe)
    case bakeoff(BakeOff)
    case rerender(path: String, stage: String, message: String)
    case pong
}

enum WorkerEventDecoder {
    /// Decode one newline-delimited JSON line. Returns nil for a malformed line or an
    /// event this build does not know, which the app has always ignored.
    static func decode(_ line: Data) -> WorkerEvent? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let event = object["event"] as? String else { return nil }
        return decode(event: event, object: object)
    }

    static func decode(event: String, object: [String: Any]) -> WorkerEvent? {
        switch event {
        case "ready":
            return .ready(WorkerRuntime(
                protocolVersion: int(object, "protocol"),
                model: string(object, "model"),
                vae: string(object, "vae"),
                device: string(object, "device"),
                engine: string(object, "engine"),
                vaeTileFrames: int(object, "vae_core_frames"),
                idleUnloadSeconds: int(object, "idle_unload_s"),
                maxBatch: int(object, "max_batch"),
                concurrent: object["concurrent"] as? Bool ?? false
            ))
        case "log":
            return .log(string(object, "message"))
        case "started":
            let songs = (object["songs"] as? [[String: Any]] ?? []).map {
                WorkerEvent.QueuedSong(path: string($0, "path"), index: int($0, "index"),
                           seed: int($0, "seed"), priority: int($0, "priority"),
                           steps: int($0, "steps"), quality: string($0, "quality"))
            }
            return .started(output: string(object, "output"), title: string(object, "title"), songs: songs)
        case "stage":
            return .stage(path: string(object, "path"), stage: string(object, "stage"),
                          detail: string(object, "detail"),
                          engine: object["engine"] as? String,
                          priority: object["priority"] as? Int)
        case "waiting":
            return .waiting(path: string(object, "path"), waiting: object["waiting"] as? Bool ?? false)
        case "reordered":
            let songs = (object["songs"] as? [[String: Any]] ?? []).map {
                WorkerEvent.ReorderedSong(path: string($0, "path"), priority: int($0, "priority"))
            }
            return .reordered(songs: songs)
        case "paused":
            return .paused(object["paused"] as? Bool ?? false)
        case "progress":
            return .progress(path: string(object, "path"),
                             fraction: object["fraction"] as? Double,
                             detail: object["detail"] as? String,
                             gflops: object["gflops"] as? Double)
        case "song":
            return .song(path: string(object, "path"), index: int(object, "index"),
                         score: string(object, "score"),
                         seconds: object["seconds"] as? Double ?? 0,
                         seed: int(object, "seed"),
                         truncated: object["truncated"] as? Bool ?? false,
                         quality: object["quality"] as? String ?? "full",
                         engine: string(object, "engine"),
                         title: string(object, "title"))
        case "failed":
            return .failed(path: string(object, "path"), message: string(object, "message", fallback: "failed"))
        case "idle":
            return .idle
        case "remote":
            return .remote(WorkerEvent.Remote(state: string(object, "state"),
                                  name: string(object, "name", fallback: "iPhone"),
                                  detail: string(object, "detail")))
        case "error":
            return .error(string(object, "message", fallback: "error"))
        case "transcribe":
            return .transcribe(WorkerEvent.Transcribe(
                id: string(object, "id"),
                stage: string(object, "stage"),
                detail: object["detail"] as? String,
                fraction: object["fraction"] as? Double,
                abc: string(object, "abc"),
                warnings: object["warnings"] as? [String] ?? [],
                output: string(object, "output"),
                message: string(object, "message", fallback: "transcription failed"),
                code: string(object, "code")
            ))
        case "bakeoff":
            let takes = (object["takes"] as? [[String: Any]] ?? []).map {
                WorkerEvent.BakeOffTake(
                    id: string($0, "id"),
                    label: string($0, "label"),
                    decoder: string($0, "decoder"),
                    file: string($0, "file"),
                    seconds: $0["seconds"] as? Double ?? 0,
                    decodeSeconds: $0["decode_seconds"] as? Double ?? 0,
                    sPerAudioMin: $0["s_per_audio_min"] as? Double ?? 0,
                    peak: $0["peak"] as? Double ?? 0,
                    rms: $0["rms"] as? Double ?? 0,
                    gainDb: $0["gain_db"] as? Double ?? 0
                )
            }
            return .bakeoff(WorkerEvent.BakeOff(
                path: string(object, "path"),
                stage: string(object, "stage"),
                detail: string(object, "detail"),
                fraction: object["fraction"] as? Double,
                takes: takes,
                message: string(object, "message")
            ))
        case "rerender":
            return .rerender(path: string(object, "path"), stage: string(object, "stage"),
                             message: string(object, "message"))
        case "pong":
            return .pong
        default:
            return nil
        }
    }

    private static func string(_ object: [String: Any], _ key: String, fallback: String = "") -> String {
        object[key] as? String ?? fallback
    }

    private static func int(_ object: [String: Any], _ key: String, fallback: Int = 0) -> Int {
        object[key] as? Int ?? fallback
    }
}
