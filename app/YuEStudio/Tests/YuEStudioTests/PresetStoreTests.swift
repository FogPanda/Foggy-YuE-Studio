import XCTest
@testable import YuEStudio

final class PresetStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    private var url: URL!

    override func setUpWithError() throws {
        suite = "PresetStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("presets-\(UUID().uuidString).json")
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: url)
    }

    func testSaveAndLoadRoundTrip() throws {
        defaults.set("warm piano", forKey: "style")
        defaults.set(7, forKey: "seed")
        defaults.set(1.2, forKey: "semTemp")
        defaults.set(true, forKey: "instrumental")

        try PresetStore.save("Warm", defaults: defaults, to: url)
        XCTAssertEqual(PresetStore.names(at: url), ["Warm"])

        defaults.set("changed", forKey: "style")
        defaults.set(99, forKey: "seed")
        defaults.set(false, forKey: "instrumental")
        try PresetStore.load("Warm", defaults: defaults, from: url)

        XCTAssertEqual(defaults.string(forKey: "style"), "warm piano")
        XCTAssertEqual(defaults.integer(forKey: "seed"), 7)
        XCTAssertEqual(defaults.double(forKey: "semTemp"), 1.2, accuracy: 1e-9)
        XCTAssertTrue(defaults.bool(forKey: "instrumental"))
    }

    func testSaveMergesWithExistingPresets() throws {
        defaults.set("a", forKey: "style")
        try PresetStore.save("One", defaults: defaults, to: url)
        defaults.set("b", forKey: "style")
        try PresetStore.save("Two", defaults: defaults, to: url)
        XCTAssertEqual(PresetStore.names(at: url), ["One", "Two"])

        try PresetStore.load("One", defaults: defaults, from: url)
        XCTAssertEqual(defaults.string(forKey: "style"), "a")
    }

    func testEmptyNameIsRejected() {
        XCTAssertThrowsError(try PresetStore.save("   ", defaults: defaults, to: url)) { error in
            XCTAssertEqual(error as? PresetStore.Failure, .emptyName)
        }
    }

    func testMissingPresetThrows() throws {
        defaults.set("a", forKey: "style")
        try PresetStore.save("One", defaults: defaults, to: url)
        XCTAssertThrowsError(try PresetStore.load("Nope", defaults: defaults, from: url)) { error in
            XCTAssertEqual(error as? PresetStore.Failure, .notFound("Nope"))
        }
    }

    func testUnreadableFileHasNoNamesAndCannotLoad() throws {
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(PresetStore.names(at: url), [])
        XCTAssertThrowsError(try PresetStore.load("One", defaults: defaults, from: url)) { error in
            XCTAssertEqual(error as? PresetStore.Failure, .unreadable)
        }
    }

    func testPresetKeysCoverEveryFormField() {
        // A migration guard: presets must keep capturing the fields users expect.
        for key in ["style", "lyrics", "cot", "seed", "randomSeed", "batch", "maxSeconds",
                    "qualityMode", "useRemote", "odeSteps", "draftSteps", "cfgScaleEnabled",
                    "cfgScale", "abcTemp", "abcTopP", "abcTopK", "abcRep", "abcWindow",
                    "abcMin", "abcMax", "semTemp", "semTopP", "semTopK", "semRep",
                    "semWindow", "semMin", "semMax", "instrumental", "abc", "abcOpen", "title"] {
            XCTAssertTrue(PresetStore.keys.contains(key), "missing preset key \(key)")
        }
    }
}
