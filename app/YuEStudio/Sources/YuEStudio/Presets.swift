import Foundation

/// Named snapshots of the form settings, stored as one JSON object in Application Support.
///
/// The snapshot deliberately works on raw `UserDefaults` keys: presets written by older
/// builds keep loading, and `Paths.workerEnvironment` (which reads the same keys) needs no
/// knowledge of the settings model.
enum PresetStore {
    /// The keys a preset captures. Writing settings not in this list is fine; they simply
    /// are not part of a preset.
    static let keys = [
        "style", "lyrics", "cot", "seed", "randomSeed", "batch", "maxSeconds", "qualityMode",
        "useRemote", "odeSteps", "draftSteps", "cfgScaleEnabled", "cfgScale",
        "abcTemp", "abcTopP", "abcTopK", "abcRep", "abcWindow", "abcMin", "abcMax",
        "semTemp", "semTopP", "semTopK", "semRep", "semWindow", "semMin", "semMax",
        "instrumental", "abc", "abcOpen", "title", "titleAuto", "lyricsAbout",
        "modelID", "vaeID", "workerDevice", "tokenEngine", "vaeTileFrames", "idleUnloadMinutes",
    ]

    enum Failure: Error, Equatable {
        case emptyName
        case notFound(String)
        case unreadable
    }

    static var defaultURL: URL { Paths.support.appendingPathComponent("ui-presets.json") }

    /// Preset names, sorted; an absent or unreadable file is an empty list.
    static func names(at url: URL = defaultURL) -> [String] {
        guard let all = read(url) else { return [] }
        return all.keys.sorted()
    }

    /// Snapshot the current values of `keys` under `name`, merging with existing presets.
    static func save(_ name: String, defaults: UserDefaults = .standard, to url: URL = defaultURL) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure.emptyName }
        var all = read(url) ?? [:]
        var entry: [String: Any] = [:]
        for key in keys {
            if let value = defaults.object(forKey: key) { entry[key] = value }
        }
        all[name] = entry
        let data = try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Copy a preset's values into `defaults`. Unknown keys are applied as-is so a preset
    /// from a newer build does not lose fields it understands.
    static func load(_ name: String, defaults: UserDefaults = .standard, from url: URL = defaultURL) throws {
        guard let all = read(url) else { throw Failure.unreadable }
        guard let entry = all[name] as? [String: Any] else { throw Failure.notFound(name) }
        for (key, value) in entry { defaults.set(value, forKey: key) }
    }

    private static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }
}
