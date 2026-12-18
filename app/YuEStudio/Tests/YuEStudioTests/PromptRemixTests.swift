import XCTest
@testable import YuEStudio

final class PromptRemixTests: XCTestCase {
    private let warm = PromptSource.saved(SavedPrompt(
        name: "Warm piano", style: "warm piano, 88 BPM", lyrics: "old words",
        cot: "full", instrumental: false))
    private let neon = PromptSource.saved(SavedPrompt(
        name: "Neon bass", style: "synth bass, 110 BPM", lyrics: "[Chorus]\nnew words",
        cot: "melody", instrumental: true))

    func testCombineTakesDescriptionFromOneSourceAndLyricsFromAnother() {
        let draft = PromptRemixer.combine(style: warm, lyrics: neon)
        XCTAssertEqual(draft.name, "Warm piano + Neon bass")
        XCTAssertEqual(draft.style, "warm piano, 88 BPM")
        XCTAssertEqual(draft.lyrics, "[Chorus]\nnew words")
        XCTAssertEqual(draft.cot, "full")
        XCTAssertFalse(draft.instrumental)
    }

    func testCombineUsesOverridesAndFallsBackOnUnknownPlanning() {
        let chosen = PromptRemixer.combine(style: warm, lyrics: neon, name: "  Night Mix  ",
                                           cot: "off", instrumental: true)
        XCTAssertEqual(chosen.name, "Night Mix")
        XCTAssertEqual(chosen.cot, "off")
        XCTAssertTrue(chosen.instrumental)

        let fallback = PromptRemixer.combine(style: warm, lyrics: neon, name: "   ", cot: "bogus")
        XCTAssertEqual(fallback.name, "Warm piano + Neon bass")
        XCTAssertEqual(fallback.cot, "full")
    }

    func testSameSourceKeepsItsNameAndEmptyNameFallsBackToRemix() {
        let same = PromptSource(id: "saved", name: "Same", style: "s", lyrics: "l", cot: "melody", instrumental: false)
        let draft = PromptRemixer.combine(style: same, lyrics: same)
        XCTAssertEqual(draft.name, "Same")
        XCTAssertEqual(draft.cot, "melody")

        let blank = PromptSource(id: "blank", name: "   ", style: "", lyrics: "", cot: "full", instrumental: false)
        XCTAssertEqual(PromptRemixer.combine(style: blank, lyrics: blank).name, "Remix")
    }

    func testSourceListPutsTheCurrentFormFirstAndKeepsSavedOrder() {
        let current = PromptDraft(name: "Draft", style: "jazz", lyrics: "la", cot: "melody", instrumental: false)
        let first = SavedPrompt(name: "First", style: "s1", lyrics: "l1", cot: "full", instrumental: false)
        let second = SavedPrompt(name: "Second", style: "s2", lyrics: "l2", cot: "off", instrumental: true)
        let sources = PromptSource.list(current: current, saved: [first, second])
        XCTAssertEqual(sources.map(\.name), ["Current form", "First", "Second"])
        XCTAssertTrue(sources[0].isCurrent)
        XCTAssertFalse(sources[1].isCurrent)
        XCTAssertEqual(sources[2].id, second.id.uuidString)
        XCTAssertEqual(sources[2].style, "s2")
        XCTAssertTrue(sources[2].instrumental)
    }
}
