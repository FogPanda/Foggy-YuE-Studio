import Foundation

/// Quick writing feedback and section insertion for the lyrics editor.
struct LyricStats: Equatable {
    let sections: [String]
    let lineCount: Int
    let wordCount: Int
    let syllableCount: Int

    var summary: String {
        let sectionPart = sections.isEmpty ? "no sections yet" : "\(sections.count) section\(sections.count == 1 ? "" : "s")"
        return "\(lineCount) line\(lineCount == 1 ? "" : "s") · \(sectionPart) · \(wordCount) word\(wordCount == 1 ? "" : "s") · about \(syllableCount) syllables"
    }
}

enum LyricsHelper {
    static let commonSections = ["Intro", "Verse", "Pre-Chorus", "Chorus", "Bridge", "Outro"]

    static func stats(_ lyrics: String) -> LyricStats {
        var sections: [String] = []
        var lines = 0
        var words = 0
        var syllables = 0

        for rawLine in lyrics.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                let name = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { sections.append(name) }
                continue
            }
            lines += 1
            let tokens = line.split { $0.isWhitespace || $0.isPunctuation }.map(String.init)
            words += tokens.count
            for token in tokens { syllables += syllableEstimate(token) }
        }
        return LyricStats(sections: sections, lineCount: lines, wordCount: words, syllableCount: syllables)
    }

    /// A small, fast English-oriented vowel-group estimate. It is meant as a writing hint, not a
    /// dictionary-perfect lyric counter.
    static func syllableEstimate(_ word: String) -> Int {
        let lower = word.lowercased()
        guard !lower.isEmpty else { return 0 }
        let vowels = Set("aeiouy")
        var groups = 0
        var previousWasVowel = false
        for character in lower {
            let isVowel = vowels.contains(character)
            if isVowel && !previousWasVowel { groups += 1 }
            previousWasVowel = isVowel
        }
        if groups > 1 && lower.hasSuffix("e") && !lower.hasSuffix("le") { groups -= 1 }
        return max(1, groups)
    }

    /// Append a section marker with a blank line separating it from existing lyrics.
    static func inserting(section: String, into lyrics: String) -> String {
        let marker = "[\(section)]"
        let trimmed = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "\(marker)\n" }
        return "\(trimmed)\n\n\(marker)\n"
    }
}
