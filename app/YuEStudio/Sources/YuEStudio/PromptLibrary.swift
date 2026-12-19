import Foundation
import AVFoundation

/// A reusable description and lyric pair, saved by the user.
///
/// The prompt library is deliberately text-only: it stores the words that steer the song,
/// not model or decoder choices. Presets already capture the technical settings, and keeping
/// the two apart means a prompt can be tried with another model or decoder unchanged.
struct SavedPrompt: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var style: String
    var lyrics: String
    var cot: String
    var instrumental: Bool
    var createdAt: Date

    init(id: UUID = UUID(), name: String, style: String, lyrics: String,
         cot: String, instrumental: Bool, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.style = style
        self.lyrics = lyrics
        self.cot = cot
        self.instrumental = instrumental
        self.createdAt = createdAt
    }
}

/// What the save sheet starts with, before the user names the prompt.
struct PromptDraft: Identifiable {
    let id = UUID()
    var name: String
    var style: String
    var lyrics: String
    var cot: String
    var instrumental: Bool
}

/// Named prompts stored as one JSON array in Application Support.
///
/// Saving a prompt with a name that already exists replaces that prompt, which makes
/// "save the current form again" predictable. Names are compared without case.
enum PromptStore {
    enum Failure: Error, Equatable {
        case emptyName
        case notFound(UUID)
    }

    static var defaultURL: URL { Paths.support.appendingPathComponent("song-prompts.json") }

    /// Every saved prompt, newest first. A missing or unreadable file is an empty library.
    static func all(at url: URL = defaultURL) -> [SavedPrompt] {
        guard let data = try? Data(contentsOf: url),
              let prompts = try? decoder.decode([SavedPrompt].self, from: data) else { return [] }
        return prompts.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Save the prompt under `name`, replacing an existing prompt with the same name.
    @discardableResult
    static func save(name: String, style: String, lyrics: String, cot: String,
                     instrumental: Bool, at url: URL = defaultURL) throws -> SavedPrompt {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure.emptyName }
        var prompts = all(at: url)
        let now = Date()
        if let index = prompts.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            prompts[index].name = name
            prompts[index].style = style
            prompts[index].lyrics = lyrics
            prompts[index].cot = cot
            prompts[index].instrumental = instrumental
            prompts[index].createdAt = now
            try write(prompts, to: url)
            return prompts[index]
        }
        let prompt = SavedPrompt(name: name, style: style, lyrics: lyrics, cot: cot,
                                 instrumental: instrumental, createdAt: now)
        prompts.append(prompt)
        try write(prompts, to: url)
        return prompt
    }

    static func delete(id: UUID, at url: URL = defaultURL) throws {
        var prompts = all(at: url)
        guard prompts.contains(where: { $0.id == id }) else { throw Failure.notFound(id) }
        prompts.removeAll { $0.id == id }
        try write(prompts, to: url)
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private static func write(_ prompts: [SavedPrompt], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(prompts)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

/// Favorite songs are remembered by their audio path, so they survive rescans and restarts.
enum SongFavorites {
    static let defaultsKey = "favoriteSongPaths"

    static func paths(defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: defaultsKey) ?? [])
    }

    static func contains(_ path: String, defaults: UserDefaults = .standard) -> Bool {
        paths(defaults: defaults).contains(path)
    }

    /// Flip one song's favorite state and return the new state.
    @discardableResult
    static func toggle(_ path: String, defaults: UserDefaults = .standard) -> Bool {
        var all = paths(defaults: defaults)
        let nowFavorite: Bool
        if all.contains(path) {
            all.remove(path)
            nowFavorite = false
        } else {
            all.insert(path)
            nowFavorite = true
        }
        defaults.set(all.sorted(), forKey: defaultsKey)
        return nowFavorite
    }

    static func remove(_ path: String, defaults: UserDefaults = .standard) {
        var all = paths(defaults: defaults)
        guard all.remove(path) != nil else { return }
        defaults.set(all.sorted(), forKey: defaultsKey)
    }
}

/// Small file helpers for the song row's export commands, kept separate so they can be tested.
enum SongExport {
    static func copyAudio(_ song: Song, to url: URL) throws {
        let source = URL(fileURLWithPath: song.path)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.copyItem(at: source, to: url)
    }

    /// Save the song's audio outside the songs folder. FLAC is copied losslessly; WAV is
    /// converted with macOS's built-in `afconvert` so no extra download is needed. A trimmed
    /// song exports only its saved range, decoded and re-encoded without touching the original.
    static func exportAudio(_ song: Song, to url: URL) throws {
        if let trim = song.effectiveTrim {
            try exportTrimmedAudio(song, trim: trim, to: url)
            return
        }
        if url.pathExtension.lowercased() != "wav" {
            try copyAudio(song, to: url)
            return
        }
        let source = URL(fileURLWithPath: song.path)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
        process.arguments = ["-f", "WAVE", "-d", "LEI16", source.path, url.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Decode the saved trim range and write it as a 16-bit WAV (`.wav`) or lossless FLAC.
    static func exportTrimmedAudio(_ song: Song, trim: SongTrim, to url: URL) throws {
        let source = URL(fileURLWithPath: song.path)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let sampleRate = format.sampleRate
        let total = input.length
        guard sampleRate > 0, total > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let startFrame = max(0, min(total, AVAudioFramePosition((trim.start * sampleRate).rounded())))
        let endFrame = max(startFrame, min(total, AVAudioFramePosition((trim.end * sampleRate).rounded())))
        let frames = AVAudioFrameCount(endFrame - startFrame)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw CocoaError(.fileWriteUnknown)
        }
        input.framePosition = startFrame
        try input.read(into: buffer, frameCount: frames)
        guard buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }

        let channels = Int(format.channelCount)
        let isWAV = url.pathExtension.lowercased() == "wav"
        let settings: [String: Any] = isWAV ? [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ] : [
            AVFormatIDKey: kAudioFormatFLAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16,
        ]
        let output = try AVAudioFile(forWriting: url, settings: settings)
        try output.write(from: buffer)
    }

    static func write(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// A filename-safe version of a song's title, without an extension.
    static func baseName(_ song: Song) -> String {
        let base = song.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? song.rowName : song.title
        let safe = base
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (safe.isEmpty || safe == "." || safe == "..") ? "song" : safe
    }

    /// A filename-safe version of a song's title for Save panels.
    static func fileName(_ song: Song, suffix: String, extension ext: String) -> String {
        "\(baseName(song))\(suffix).\(ext)"
    }
}

extension Song {
    /// A prompt-library draft built from the inputs saved beside a song.
    func promptDraft() -> PromptDraft? {
        guard let request = request() else { return nil }
        var style = request["style"] as? String ?? ""
        let tags = "Instrumental, no vocals, no singing, "
        var instrumental = false
        for name in ["result.json", "tokens.json"] {
            if let data = try? Data(contentsOf: directory.appendingPathComponent(name)),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let saved = object["instrumental"] as? Bool {
                instrumental = saved
                break
            }
        }
        if !instrumental, style.hasPrefix(tags) { instrumental = true }
        if instrumental, style.hasPrefix(tags) { style = String(style.dropFirst(tags.count)) }
        return PromptDraft(name: title, style: style, lyrics: request["lyrics"] as? String ?? "",
                           cot: request["cot"] as? String ?? "full", instrumental: instrumental)
    }
}
