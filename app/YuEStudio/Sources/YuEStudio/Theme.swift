import SwiftUI
import AppKit

/// Light/dark choice stored with a theme. `system` follows macOS.
enum StudioAppearance: String, CaseIterable, Identifiable, Codable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Follow System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// A complete look for the studio: accent colour plus light/dark choice.
struct StudioTheme: Identifiable, Equatable {
    let id: String
    let name: String
    let accentHex: String
    let appearance: StudioAppearance

    var accent: Color { Color(hex: accentHex) ?? .blue }
}

/// Built-in themes and the small amount of validation needed to resolve a custom accent.
enum ThemeStore {
    static let presetKey = "themePreset"
    static let accentKey = "themeAccentHex"
    static let appearanceKey = "themeAppearance"
    static let defaultPresetID = "studio"

    static let presets: [StudioTheme] = [
        StudioTheme(id: "studio", name: "Studio Blue", accentHex: "#0A84FF", appearance: .system),
        StudioTheme(id: "tape", name: "Warm Tape", accentHex: "#D97706", appearance: .system),
        StudioTheme(id: "midnight", name: "Midnight", accentHex: "#7C7CFF", appearance: .dark),
        StudioTheme(id: "paper", name: "Soft Paper", accentHex: "#2563EB", appearance: .light),
        StudioTheme(id: "stage", name: "Stage Lights", accentHex: "#FF4F9A", appearance: .dark),
        StudioTheme(id: "highcontrast", name: "Golden Hour", accentHex: "#FFD60A", appearance: .dark),
    ]

    static func preset(id: String) -> StudioTheme {
        presets.first { $0.id == id } ?? presets[0]
    }

    /// Resolve stored preferences into a usable theme, falling back to the preset when a custom
    /// value is absent or malformed.
    static func resolve(presetID: String, accentHex: String = "", appearance: String = "") -> StudioTheme {
        let base = preset(id: presetID)
        let hex = normalizeHex(accentHex) ?? base.accentHex
        let look = StudioAppearance(rawValue: appearance) ?? base.appearance
        return StudioTheme(id: base.id, name: base.name, accentHex: hex, appearance: look)
    }

    /// Return a canonical `#RRGGBB` value, or nil when the input is not a six-digit hex colour.
    static func normalizeHex(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6,
              cleaned.allSatisfy({ $0.isHexDigit }),
              let value = UInt32(cleaned, radix: 16) else { return nil }
        return String(format: "#%06X", value)
    }
}

extension Color {
    init?(hex: String) {
        guard let canonical = ThemeStore.normalizeHex(hex),
              let value = UInt32(canonical.dropFirst(), radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255,
                  opacity: 1)
    }

    /// Convert a SwiftUI colour to the hex form stored in preferences. Nil for non-sRGB colours.
    var hexString: String? {
        guard let color = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let r = Int((color.redComponent * 255).rounded())
        let g = Int((color.greenComponent * 255).rounded())
        let b = Int((color.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
