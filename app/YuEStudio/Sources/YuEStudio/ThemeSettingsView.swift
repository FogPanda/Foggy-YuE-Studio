import SwiftUI

/// Settings ▸ Appearance: presets, custom accent and light/dark appearance.
struct AppearanceSettingsView: View {
    @AppStorage(ThemeStore.presetKey) private var presetID = ThemeStore.defaultPresetID
    @AppStorage(ThemeStore.accentKey) private var accentHex = ""
    @AppStorage(ThemeStore.appearanceKey) private var appearanceRaw = ""
    @AppStorage("notifyWhenDone") private var notifyWhenDone = true
    @AppStorage(FoggyPreferences.visibleKey) private var showFoggy = true

    private var theme: StudioTheme {
        ThemeStore.resolve(presetID: presetID, accentHex: accentHex, appearance: appearanceRaw)
    }

    private var basePreset: StudioTheme { ThemeStore.preset(id: presetID) }

    private var accentBinding: Binding<Color> {
        Binding(get: { theme.accent }, set: { newValue in
            if let hex = newValue.hexString { accentHex = hex }
        })
    }

    private var appearanceBinding: Binding<String> {
        Binding(get: { theme.appearance.rawValue }, set: { appearanceRaw = $0 })
    }

    var body: some View {
        Form {
            Section("Theme presets") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 10)], spacing: 10) {
                    ForEach(ThemeStore.presets) { preset in
                        Button { choose(preset) } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(preset.accent)
                                    .frame(width: 22, height: 22)
                                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(preset.name).font(.callout).fontWeight(.semibold)
                                    Text("\(preset.appearance.label) · \(preset.accentHex)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                if preset.id == presetID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(preset.accent)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(preset.id == presetID ? preset.accent.opacity(0.12) : Color.secondary.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9)
                                .stroke(preset.id == presetID ? preset.accent.opacity(0.55) : Color.clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .help("Use the \(preset.name) theme.")
                    }
                }
            }

            Section("Customize") {
                ColorPicker("Accent colour", selection: accentBinding, supportsOpacity: false)
                    .help("Pick any accent colour for buttons, sliders, links and highlights. It is saved with your theme.")
                Picker("Appearance", selection: appearanceBinding) {
                    ForEach(StudioAppearance.allCases) { look in
                        Text(look.label).tag(look.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .help("Follow the Mac's light/dark setting, or force this theme to stay light or dark.")
                HStack {
                    Text("Preview").font(.caption).foregroundStyle(.secondary)
                    Button("Generate") {}.buttonStyle(.borderedProminent).controlSize(.small).disabled(true)
                    Toggle("Enabled", isOn: .constant(true)).toggleStyle(.switch).controlSize(.small).disabled(true)
                    ProgressView(value: 0.62).frame(width: 110)
                    Spacer()
                }
                HStack {
                    Text("Current: \(theme.name) · \(theme.appearance.label) · \(theme.accentHex)")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset to preset") { choose(basePreset) }
                        .help("Restore this preset's accent colour and appearance.")
                }
            }

            Section("Mascot") {
                HStack(alignment: .center, spacing: 14) {
                    MascotView(size: 72, animated: false)
                        .opacity(showFoggy ? 1 : 0.3)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Show Foggy the panda", isOn: $showFoggy)
                            .help("Hide or show the little panda mascot around the studio.")
                        Text("Foggy always wears his blue hoodie. In the main window, drag him to move him. Point at him to reveal the corner resize handle, then drag it or pinch to resize. When hidden he leaves the main window and the Help guide; right-clicking him also offers Hide Foggy and Reset position and size.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Section("When the queue finishes") {
                Toggle("Notify me when the queue finishes", isOn: $notifyWhenDone)
                    .help("Bounce the Dock icon, show a notification when the app is bundled, and clear the Dock badge. The Dock icon shows how many songs are active.")
                Text("The Dock icon also shows a badge with the number of songs still generating.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(4)
    }

    private func choose(_ preset: StudioTheme) {
        presetID = preset.id
        accentHex = preset.accentHex
        appearanceRaw = preset.appearance.rawValue
    }
}
