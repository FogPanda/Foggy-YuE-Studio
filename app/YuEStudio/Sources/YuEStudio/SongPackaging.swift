import Foundation

extension SongExport {
    /// The saved lyrics for a song, read from the request beside it. Empty when none were saved.
    static func lyrics(for song: Song) -> String {
        (song.request()?["lyrics"] as? String) ?? ""
    }

    /// A short plain-text summary of the song's saved settings.
    static func details(for song: Song) -> String {
        let request = song.request() ?? [:]
        let style = (request["style"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cot = request["cot"] as? String ?? "full"
        let instrumental = savedInstrumental(for: song, request: request)
        let title = song.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = [
            "Title: \(title.isEmpty ? song.rowName : title)",
            "Seed: \(song.seed)",
            "Length: \(String(format: "%.1f", song.seconds)) seconds",
            "Quality: \(song.quality)",
            "Planning: \(cot)",
            "Instrumental: \(instrumental ? "yes" : "no")",
        ]
        if song.truncated { lines.append("Truncated: yes") }
        if let trim = song.effectiveTrim {
            lines.append("Trim: \(String(format: "%.2f", trim.start))–\(String(format: "%.2f", trim.end)) seconds (\(String(format: "%.2f", trim.length)) seconds selected)")
        }
        lines.append("Style: \(style)")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Write a folder with the song's audio, saved lyrics when present, ABC score when present,
    /// and a small details file. Returns the folder that was created; an existing folder is
    /// never overwritten.
    @discardableResult
    static func exportPackage(_ song: Song, to folder: URL) throws -> URL {
        let fm = FileManager.default
        let base = baseName(song)
        var destination = folder.appendingPathComponent(base, isDirectory: true)
        var suffix = 2
        while fm.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("\(base) \(suffix)", isDirectory: true)
            suffix += 1
        }
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        do {
            let audioDestination = destination.appendingPathComponent("audio.flac")
            if let trim = song.effectiveTrim {
                try exportTrimmedAudio(song, trim: trim, to: audioDestination)
            } else {
                try copyAudio(song, to: audioDestination)
            }
            let savedLyrics = lyrics(for: song)
            if !savedLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try write(savedLyrics, to: destination.appendingPathComponent("lyrics.txt"))
            }
            if !song.score.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try write(song.score, to: destination.appendingPathComponent("score.abc"))
            }
            try write(details(for: song), to: destination.appendingPathComponent("details.txt"))
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
        return destination
    }

    private static func savedInstrumental(for song: Song, request: [String: Any]) -> Bool {
        let tags = "Instrumental, no vocals, no singing, "
        for name in ["result.json", "tokens.json"] {
            if let data = try? Data(contentsOf: song.directory.appendingPathComponent(name)),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let saved = object["instrumental"] as? Bool {
                return saved
            }
        }
        return (request["style"] as? String ?? "").hasPrefix(tags)
    }
}
