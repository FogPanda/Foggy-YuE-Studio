import XCTest
@testable import YuEStudio

final class HelpGuideTests: XCTestCase {
    func testEveryTopicHasContentAndUniqueIdentifier() {
        XCTAssertGreaterThanOrEqual(HelpGuide.topics.count, 7)
        let ids = HelpGuide.topics.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for topic in HelpGuide.topics {
            XCTAssertFalse(topic.title.isEmpty)
            XCTAssertFalse(topic.intro.isEmpty)
            XCTAssertFalse(topic.entries.isEmpty, "\(topic.id) has no entries")
            for entry in topic.entries {
                XCTAssertFalse(entry.name.isEmpty)
                XCTAssertFalse(entry.text.isEmpty, "\(entry.name) has no explanation")
            }
        }
    }

    func testEveryKnobAndSettingIsExplained() {
        let names = Set(HelpGuide.topics.flatMap { $0.entries.map(\.name) })
        let required = [
            "Title", "Style", "Lyrics", "Instrumental (no vocals)", "Songs per run",
            "ODE steps", "Draft steps", "Max length", "Base seed", "Random",
            "Override CFG scale", "CFG scale", "Temperature", "Top-p", "Top-k",
            "Repetition penalty", "Penalty window", "Min tokens", "Max tokens",
            "Model ID / path", "VAE ID / path (optional)", "Device override",
            "Token decoding · MLX 8-bit", "VAE tile", "Unload model when idle",
            "Models folder", "Songs folder", "Compare decoders…", "Re-render with another model…",
            "Delete song…", "Prompt library", "Save prompt…", "Browse library…", "Random prompt",
            "Add to favorites / Remove from favorites", "Favorites filter",
            "Export audio (FLAC)…", "Export audio (WAV)…", "Export score (ABC)…",
            "Remix prompts…", "Setlists", "Manage setlists…", "Copy lyrics",
            "Export lyrics (TXT)…", "Export song package…", "Trim song…", "Workbench",
            "Neural Engine", "Queue stacking", "Render size and memory",
            "Heat and power", "Audio artifacts",
            "Lyrics helper", "Insert section", "Appearance themes", "Accent colour",
            "Appearance", "Project folders", "Move to project", "Manage projects…",
            "Menu-bar player", "When the queue finishes",
            "Render queue", "Pause queue / Resume queue", "Time left estimate", "Follow lyrics",
            "Foggy the panda"
        ]
        for name in required {
            XCTAssertTrue(names.contains(name), "Missing guide entry for \(name)")
        }
    }

    func testSamplingGuideUsesThePlainLanguageTooltipWording() {
        let entries = Dictionary(uniqueKeysWithValues: HelpGuide.topic(id: "sampling")!.entries.map { ($0.name, $0.text) })
        XCTAssertEqual(entries["Temperature"], SamplingTips.temperature)
        XCTAssertEqual(entries["Top-p"], SamplingTips.topP)
        XCTAssertEqual(entries["Top-k"], SamplingTips.topK)
        XCTAssertEqual(entries["Repetition penalty"], SamplingTips.repetitionPenalty)
        XCTAssertEqual(entries["Penalty window"], SamplingTips.penaltyWindow)
        XCTAssertEqual(entries["Min tokens"], SamplingTips.minTokens)
        XCTAssertEqual(entries["Max tokens"], SamplingTips.maxTokens)
    }

    func testSpeedTopicAnswersTheSlowSongQuestion() {
        let topic = HelpGuide.topic(id: "speed")
        XCTAssertNotNil(topic)
        let names = Set(topic!.entries.map(\.name))
        XCTAssertTrue(names.contains("Draft vs Full"))
        XCTAssertTrue(names.contains("3B vs 4.6B"))
        XCTAssertTrue(names.contains("Queue stacking"))
        XCTAssertTrue(names.contains("Render size and memory"))
        XCTAssertTrue(names.contains("Heat and power"))
        XCTAssertTrue(names.contains("Audio artifacts"))
        XCTAssertTrue(names.contains("Where to look"))
    }

    func testNeuralEngineEntryExplainsTheHandoffAndTheGPUComparison() {
        let topic = HelpGuide.topic(id: "run")
        XCTAssertNotNil(topic)
        let entry = topic?.entries.first { $0.name == "Neural Engine" }
        XCTAssertNotNil(entry)
        let text = entry?.text ?? ""
        XCTAssertTrue(text.contains("synthesis"))
        XCTAssertTrue(text.contains("hand"))
        XCTAssertTrue(text.contains("Full (GPU)"))
    }
}
