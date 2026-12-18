import XCTest
import SwiftUI
@testable import YuEStudio

final class ThemeTests: XCTestCase {
    func testPresetsHaveUniqueIDsAndValidColours() {
        let ids = ThemeStore.presets.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for preset in ThemeStore.presets {
            XCTAssertEqual(ThemeStore.normalizeHex(preset.accentHex), preset.accentHex)
            XCTAssertFalse(preset.name.isEmpty)
        }
    }

    func testNormalizeHexAcceptsAndRejectsInputs() {
        XCTAssertEqual(ThemeStore.normalizeHex("#0a84ff"), "#0A84FF")
        XCTAssertEqual(ThemeStore.normalizeHex("0A84ff"), "#0A84FF")
        XCTAssertNil(ThemeStore.normalizeHex("#12345"))
        XCTAssertNil(ThemeStore.normalizeHex("#GGGGGG"))
        XCTAssertNil(ThemeStore.normalizeHex(""))
    }

    func testResolveFallsBackToPresetValues() {
        let theme = ThemeStore.resolve(presetID: "midnight", accentHex: "not-a-colour", appearance: "sideways")
        let preset = ThemeStore.preset(id: "midnight")
        XCTAssertEqual(theme.name, preset.name)
        XCTAssertEqual(theme.accentHex, preset.accentHex)
        XCTAssertEqual(theme.appearance, preset.appearance)
    }

    func testResolveUsesCustomAccentAndAppearance() {
        let theme = ThemeStore.resolve(presetID: "studio", accentHex: "ff0066", appearance: "light")
        XCTAssertEqual(theme.accentHex, "#FF0066")
        XCTAssertEqual(theme.appearance, .light)
        XCTAssertEqual(theme.id, "studio")
    }

    func testUnknownPresetUsesDefault() {
        let theme = ThemeStore.resolve(presetID: "missing")
        XCTAssertEqual(theme.id, ThemeStore.defaultPresetID)
    }

    func testColourLooksUpThemePreset() {
        XCTAssertEqual(Color(hex: "#FF0066")?.hexString, "#FF0066")
        XCTAssertNil(Color(hex: "nope"))
    }
}
