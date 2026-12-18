import Foundation
import Observation

/// The persisted song-writing settings.
///
/// One property per `UserDefaults` key, with the same key names and defaults the views
/// used to declare with `@AppStorage`. Every set writes through immediately, so presets,
/// `Paths.workerEnvironment` and existing installs keep working unchanged.
///
/// Views bind through `@Bindable` (or a `Binding` derived from `@State`), which replaces
/// the forty-odd `@Binding` parameters the form used to thread through its children.
@Observable
final class SongSettings {
    /// The keys this model owns. `PresetStore` snapshots these plus the runtime keys.
    static let persistedKeys = [
        "style", "lyrics", "cot", "seed", "randomSeed", "batch", "maxSeconds", "qualityMode",
        "useRemote", "odeSteps", "draftSteps", "cfgScaleEnabled", "cfgScale",
        "abcTemp", "abcTopP", "abcTopK", "abcRep", "abcWindow", "abcMin", "abcMax",
        "semTemp", "semTopP", "semTopK", "semRep", "semWindow", "semMin", "semMax",
        "instrumental", "abc", "abcOpen", "title", "titleAuto", "lyricsAbout",
    ]

    static let defaultStyle = "English, warm piano pop, expressive female voice, acoustic piano, rounded bass and light drums, lyrical memorable melody, unhurried phrasing, 88 BPM"
    static let defaultLyrics = "[Verse]\nNeon fades along the lane\nFootsteps keep the time of rain\nFold the night and leave it here\nMorning has a sky to clear\n\n[Chorus]\nLet the day come into view\nEvery road begins with you\nHold a little room for light\nWe will sing beyond the night"

    private let defaults: UserDefaults

    var style: String { didSet { write(style, "style") } }
    var lyrics: String { didSet { write(lyrics, "lyrics") } }
    var cot: String { didSet { write(cot, "cot") } }
    var seed: Int { didSet { write(seed, "seed") } }
    var randomSeed: Bool { didSet { write(randomSeed, "randomSeed") } }
    var batch: Int { didSet { write(batch, "batch") } }
    var maxSeconds: Double { didSet { write(maxSeconds, "maxSeconds") } }
    var qualityMode: String { didSet { write(qualityMode, "qualityMode") } }
    var useRemote: Bool { didSet { write(useRemote, "useRemote") } }
    var odeSteps: Double { didSet { write(odeSteps, "odeSteps") } }
    var draftSteps: Double { didSet { write(draftSteps, "draftSteps") } }
    var cfgScaleEnabled: Bool { didSet { write(cfgScaleEnabled, "cfgScaleEnabled") } }
    var cfgScale: Double { didSet { write(cfgScale, "cfgScale") } }
    var abcTemp: Double { didSet { write(abcTemp, "abcTemp") } }
    var abcTopP: Double { didSet { write(abcTopP, "abcTopP") } }
    var abcTopK: Double { didSet { write(abcTopK, "abcTopK") } }
    var abcRep: Double { didSet { write(abcRep, "abcRep") } }
    var abcWindow: Double { didSet { write(abcWindow, "abcWindow") } }
    var abcMin: Double { didSet { write(abcMin, "abcMin") } }
    var abcMax: Double { didSet { write(abcMax, "abcMax") } }
    var semTemp: Double { didSet { write(semTemp, "semTemp") } }
    var semTopP: Double { didSet { write(semTopP, "semTopP") } }
    var semTopK: Double { didSet { write(semTopK, "semTopK") } }
    var semRep: Double { didSet { write(semRep, "semRep") } }
    var semWindow: Double { didSet { write(semWindow, "semWindow") } }
    var semMin: Double { didSet { write(semMin, "semMin") } }
    var semMax: Double { didSet { write(semMax, "semMax") } }
    var instrumental: Bool { didSet { write(instrumental, "instrumental") } }
    var abc: String { didSet { write(abc, "abc") } }
    var abcOpen: Bool { didSet { write(abcOpen, "abcOpen") } }
    var title: String { didSet { write(title, "title") } }
    var titleAuto: String { didSet { write(titleAuto, "titleAuto") } }
    var lyricsAbout: String { didSet { write(lyricsAbout, "lyricsAbout") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = defaults.string(forKey: "style") ?? Self.defaultStyle
        lyrics = defaults.string(forKey: "lyrics") ?? Self.defaultLyrics
        cot = defaults.string(forKey: "cot") ?? "full"
        seed = defaults.object(forKey: "seed") as? Int ?? 831001
        randomSeed = defaults.object(forKey: "randomSeed") as? Bool ?? false
        batch = defaults.object(forKey: "batch") as? Int ?? 2
        maxSeconds = defaults.object(forKey: "maxSeconds") as? Double ?? 120
        qualityMode = defaults.string(forKey: "qualityMode") ?? "draft-gpu"
        useRemote = defaults.object(forKey: "useRemote") as? Bool ?? true
        odeSteps = defaults.object(forKey: "odeSteps") as? Double ?? 32
        draftSteps = defaults.object(forKey: "draftSteps") as? Double ?? 8
        cfgScaleEnabled = defaults.object(forKey: "cfgScaleEnabled") as? Bool ?? false
        cfgScale = defaults.object(forKey: "cfgScale") as? Double ?? 1
        abcTemp = defaults.object(forKey: "abcTemp") as? Double ?? 0.7
        abcTopP = defaults.object(forKey: "abcTopP") as? Double ?? 0.9
        abcTopK = defaults.object(forKey: "abcTopK") as? Double ?? 30
        abcRep = defaults.object(forKey: "abcRep") as? Double ?? 1.005
        abcWindow = defaults.object(forKey: "abcWindow") as? Double ?? 100
        abcMin = defaults.object(forKey: "abcMin") as? Double ?? 32
        abcMax = defaults.object(forKey: "abcMax") as? Double ?? 4096
        semTemp = defaults.object(forKey: "semTemp") as? Double ?? 1
        semTopP = defaults.object(forKey: "semTopP") as? Double ?? 0.95
        semTopK = defaults.object(forKey: "semTopK") as? Double ?? 100
        semRep = defaults.object(forKey: "semRep") as? Double ?? 1.2
        semWindow = defaults.object(forKey: "semWindow") as? Double ?? 50
        semMin = defaults.object(forKey: "semMin") as? Double ?? 200
        semMax = defaults.object(forKey: "semMax") as? Double ?? 9000
        instrumental = defaults.object(forKey: "instrumental") as? Bool ?? false
        abc = defaults.string(forKey: "abc") ?? ""
        abcOpen = defaults.object(forKey: "abcOpen") as? Bool ?? false
        title = defaults.string(forKey: "title") ?? ""
        titleAuto = defaults.string(forKey: "titleAuto") ?? ""
        lyricsAbout = defaults.string(forKey: "lyricsAbout") ?? ""
    }

    /// Re-read every key, e.g. after a preset copied new values into `UserDefaults`.
    func reload() {
        style = defaults.string(forKey: "style") ?? Self.defaultStyle
        lyrics = defaults.string(forKey: "lyrics") ?? Self.defaultLyrics
        cot = defaults.string(forKey: "cot") ?? "full"
        seed = defaults.object(forKey: "seed") as? Int ?? 831001
        randomSeed = defaults.object(forKey: "randomSeed") as? Bool ?? false
        batch = defaults.object(forKey: "batch") as? Int ?? 2
        maxSeconds = defaults.object(forKey: "maxSeconds") as? Double ?? 120
        qualityMode = defaults.string(forKey: "qualityMode") ?? "draft-gpu"
        useRemote = defaults.object(forKey: "useRemote") as? Bool ?? true
        odeSteps = defaults.object(forKey: "odeSteps") as? Double ?? 32
        draftSteps = defaults.object(forKey: "draftSteps") as? Double ?? 8
        cfgScaleEnabled = defaults.object(forKey: "cfgScaleEnabled") as? Bool ?? false
        cfgScale = defaults.object(forKey: "cfgScale") as? Double ?? 1
        abcTemp = defaults.object(forKey: "abcTemp") as? Double ?? 0.7
        abcTopP = defaults.object(forKey: "abcTopP") as? Double ?? 0.9
        abcTopK = defaults.object(forKey: "abcTopK") as? Double ?? 30
        abcRep = defaults.object(forKey: "abcRep") as? Double ?? 1.005
        abcWindow = defaults.object(forKey: "abcWindow") as? Double ?? 100
        abcMin = defaults.object(forKey: "abcMin") as? Double ?? 32
        abcMax = defaults.object(forKey: "abcMax") as? Double ?? 4096
        semTemp = defaults.object(forKey: "semTemp") as? Double ?? 1
        semTopP = defaults.object(forKey: "semTopP") as? Double ?? 0.95
        semTopK = defaults.object(forKey: "semTopK") as? Double ?? 100
        semRep = defaults.object(forKey: "semRep") as? Double ?? 1.2
        semWindow = defaults.object(forKey: "semWindow") as? Double ?? 50
        semMin = defaults.object(forKey: "semMin") as? Double ?? 200
        semMax = defaults.object(forKey: "semMax") as? Double ?? 9000
        instrumental = defaults.object(forKey: "instrumental") as? Bool ?? false
        abc = defaults.string(forKey: "abc") ?? ""
        abcOpen = defaults.object(forKey: "abcOpen") as? Bool ?? false
        title = defaults.string(forKey: "title") ?? ""
        titleAuto = defaults.string(forKey: "titleAuto") ?? ""
        lyricsAbout = defaults.string(forKey: "lyricsAbout") ?? ""
    }

    private func write(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }
}
