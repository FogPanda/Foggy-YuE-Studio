import Foundation

/// One line of saved lyrics with its estimated time span in the song.
struct LyricTimedLine: Identifiable, Equatable {
    let id: Int
    let text: String
    let isSection: Bool       // a [Verse] / [Chorus] style marker
    let isPause: Bool         // an instrumental/intro/outro marker that occupies time
    let start: Double
    let end: Double
    var timed: Bool { end > start }
}

/// Turns saved lyrics into line times using line length only.
///
/// This is deliberately a clock-based estimate: nothing listens to or analyses the audio, so
/// glitches, vocal chops and repeated sections cannot derail the highlight. It is not
/// word-perfect timing; the view offers a manual offset and click-to-seek.
enum LyricsTimeline {
    private static let pauseWords = ["intro", "instrumental", "interlude", "outro", "solo", "break", "riff"]

    static func build(_ lyrics: String, duration: Double) -> [LyricTimedLine] {
        let raw = lyrics.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !raw.isEmpty else { return [] }

        struct Draft {
            var text: String
            var isSection: Bool
            var isPause: Bool
            var weight: Double
        }

        var drafts: [Draft] = raw.map { line in
            if line.hasPrefix("[") && line.hasSuffix("]") {
                let name = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let pause = pauseWords.contains { name.contains($0) }
                return Draft(text: line, isSection: true, isPause: pause, weight: 0)
            }
            return Draft(text: line, isSection: false, isPause: false, weight: weight(of: line))
        }

        let sung = drafts.filter { !$0.isSection }.map(\.weight)
        let average = sung.isEmpty ? 4.0 : sung.reduce(0, +) / Double(sung.count)
        for i in drafts.indices where drafts[i].isPause {
            // Leave room for an instrumental marker instead of squeezing sung lines through it.
            drafts[i].weight = average * 1.5
        }

        let totalWeight = drafts.reduce(0) { $0 + $1.weight }
        let length = max(0, duration)
        guard length > 0, totalWeight > 0 else {
            return drafts.enumerated().map { index, draft in
                LyricTimedLine(id: index, text: draft.text, isSection: draft.isSection,
                               isPause: draft.isPause, start: 0, end: 0)
            }
        }

        var lines: [LyricTimedLine] = []
        var cursor = 0.0
        for (index, draft) in drafts.enumerated() {
            if draft.weight > 0 {
                let span = length * draft.weight / totalWeight
                lines.append(LyricTimedLine(id: index, text: draft.text, isSection: draft.isSection,
                                           isPause: draft.isPause, start: cursor, end: cursor + span))
                cursor += span
            } else {
                lines.append(LyricTimedLine(id: index, text: draft.text, isSection: draft.isSection,
                                           isPause: draft.isPause, start: cursor, end: cursor))
            }
        }

        // Non-pause section labels mark where the following timed item begins.
        for index in lines.indices where lines[index].isSection && !lines[index].isPause && !lines[index].timed {
            if let next = lines[(index + 1)...].first(where: \.timed) {
                lines[index] = LyricTimedLine(id: lines[index].id, text: lines[index].text,
                                              isSection: true, isPause: false,
                                              start: next.start, end: next.start)
            }
        }
        return lines
    }

    /// Index into `lines` of the timed line for `time`, clamped to the song's span.
    static func activeIndex(at time: Double, in lines: [LyricTimedLine]) -> Int? {
        let timed = lines.indices.filter { lines[$0].timed }
        guard let first = timed.first, let last = timed.last else { return nil }
        if time <= lines[first].start { return first }
        if time >= lines[last].end { return last }
        var low = 0, high = timed.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lines[timed[mid]].start <= time { low = mid } else { high = mid - 1 }
        }
        return timed[low]
    }

    static func offsetLabel(_ offset: Double) -> String {
        if abs(offset) < 0.05 { return "0.0 s" }
        return String(format: "%+.1f s", offset)
    }

    private static func weight(of line: String) -> Double {
        let syllables = line.split { $0.isWhitespace || $0.isPunctuation }
            .reduce(0) { $0 + LyricsHelper.syllableEstimate(String($1)) }
        return Double(max(1, syllables))
    }
}
