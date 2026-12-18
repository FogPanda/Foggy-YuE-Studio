import Foundation

/// One source for a prompt remix: either the writing form as it is now, or a saved prompt.
struct PromptSource: Identifiable, Equatable {
    static let currentID = "__current_form__"

    let id: String
    let name: String
    let style: String
    let lyrics: String
    let cot: String
    let instrumental: Bool

    var isCurrent: Bool { id == Self.currentID }

    static func current(_ draft: PromptDraft) -> PromptSource {
        PromptSource(id: currentID, name: "Current form", style: draft.style, lyrics: draft.lyrics,
                     cot: draft.cot, instrumental: draft.instrumental)
    }

    static func saved(_ prompt: SavedPrompt) -> PromptSource {
        PromptSource(id: prompt.id.uuidString, name: prompt.name, style: prompt.style, lyrics: prompt.lyrics,
                     cot: prompt.cot, instrumental: prompt.instrumental)
    }

    /// The current form first, then saved prompts in the order supplied (newest first).
    static func list(current: PromptDraft, saved: [SavedPrompt]) -> [PromptSource] {
        [PromptSource.current(current)] + saved.map(PromptSource.saved)
    }
}

/// Pure helpers for mixing the description from one prompt with the lyrics from another.
enum PromptRemixer {
    static let planningOptions = ["full", "melody", "off"]

    static func suggestedName(style: PromptSource, lyrics: PromptSource) -> String {
        let base: String
        if style.id == lyrics.id {
            base = style.name
        } else {
            base = "\(style.name) + \(lyrics.name)"
        }
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Remix" : trimmed
    }

    /// Build a draft using the description from `style` and the lyrics from `lyrics`.
    /// Planning and instrumental choices can be overridden; otherwise they follow the style source.
    static func combine(style styleSource: PromptSource, lyrics lyricsSource: PromptSource,
                        name: String? = nil, cot: String? = nil,
                        instrumental: Bool? = nil) -> PromptDraft {
        let trimmedName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let requestedCot = cot ?? styleSource.cot
        let planning = planningOptions.contains(requestedCot) ? requestedCot : "full"
        return PromptDraft(
            name: trimmedName.isEmpty ? suggestedName(style: styleSource, lyrics: lyricsSource) : trimmedName,
            style: styleSource.style,
            lyrics: lyricsSource.lyrics,
            cot: planning,
            instrumental: instrumental ?? styleSource.instrumental
        )
    }
}
