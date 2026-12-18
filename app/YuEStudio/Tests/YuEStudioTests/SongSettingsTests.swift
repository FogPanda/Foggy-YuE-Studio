import XCTest
@testable import YuEStudio

final class SongSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUpWithError() throws {
        suite = "SongSettingsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testDefaultsMatchTheOldAppStorageDeclarations() {
        let settings = SongSettings(defaults: defaults)
        XCTAssertEqual(settings.style, SongSettings.defaultStyle)
        XCTAssertEqual(settings.lyrics, SongSettings.defaultLyrics)
        XCTAssertEqual(settings.cot, "full")
        XCTAssertEqual(settings.seed, 831001)
        XCTAssertFalse(settings.randomSeed)
        XCTAssertEqual(settings.batch, 2)
        XCTAssertEqual(settings.maxSeconds, 120)
        XCTAssertEqual(settings.qualityMode, "draft-gpu")
        XCTAssertTrue(settings.useRemote)
        XCTAssertEqual(settings.odeSteps, 32)
        XCTAssertEqual(settings.draftSteps, 8)
        XCTAssertFalse(settings.cfgScaleEnabled)
        XCTAssertEqual(settings.cfgScale, 1)
        XCTAssertEqual(settings.abcTemp, 0.7)
        XCTAssertEqual(settings.abcTopP, 0.9)
        XCTAssertEqual(settings.abcTopK, 30)
        XCTAssertEqual(settings.abcRep, 1.005)
        XCTAssertEqual(settings.abcWindow, 100)
        XCTAssertEqual(settings.abcMin, 32)
        XCTAssertEqual(settings.abcMax, 4096)
        XCTAssertEqual(settings.semTemp, 1)
        XCTAssertEqual(settings.semTopP, 0.95)
        XCTAssertEqual(settings.semTopK, 100)
        XCTAssertEqual(settings.semRep, 1.2)
        XCTAssertEqual(settings.semWindow, 50)
        XCTAssertEqual(settings.semMin, 200)
        XCTAssertEqual(settings.semMax, 9000)
        XCTAssertFalse(settings.instrumental)
        XCTAssertEqual(settings.abc, "")
        XCTAssertFalse(settings.abcOpen)
        XCTAssertEqual(settings.title, "")
        XCTAssertEqual(settings.titleAuto, "")
        XCTAssertEqual(settings.lyricsAbout, "")
    }

    func testInitReadsStoredValues() {
        defaults.set("stored style", forKey: "style")
        defaults.set(1234, forKey: "seed")
        defaults.set(0.42, forKey: "abcTemp")
        defaults.set(true, forKey: "instrumental")
        let settings = SongSettings(defaults: defaults)
        XCTAssertEqual(settings.style, "stored style")
        XCTAssertEqual(settings.seed, 1234)
        XCTAssertEqual(settings.abcTemp, 0.42)
        XCTAssertTrue(settings.instrumental)
    }

    func testWritesGoToDefaultsImmediately() {
        let settings = SongSettings(defaults: defaults)
        settings.style = "new style"
        settings.seed = 99
        settings.instrumental = true
        settings.odeSteps = 16
        XCTAssertEqual(defaults.string(forKey: "style"), "new style")
        XCTAssertEqual(defaults.integer(forKey: "seed"), 99)
        XCTAssertTrue(defaults.bool(forKey: "instrumental"))
        XCTAssertEqual(defaults.double(forKey: "odeSteps"), 16, accuracy: 1e-9)
    }

    func testReloadPicksUpExternalChanges() {
        let settings = SongSettings(defaults: defaults)
        defaults.set("from a preset", forKey: "style")
        defaults.set(77, forKey: "seed")
        settings.reload()
        XCTAssertEqual(settings.style, "from a preset")
        XCTAssertEqual(settings.seed, 77)
    }

    func testEveryPersistedKeyIsCapturedByPresets() {
        for key in SongSettings.persistedKeys {
            XCTAssertTrue(PresetStore.keys.contains(key), "preset is missing \(key)")
        }
        XCTAssertEqual(Set(SongSettings.persistedKeys).count, SongSettings.persistedKeys.count)
    }
}
