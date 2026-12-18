import SwiftUI
import AppKit

@main
struct YuEStudioApp: App {
    @StateObject private var backend = Backend()
    @StateObject private var installer = Installer()
    var body: some Scene {
        WindowGroup("YuE Studio") { RootView().environmentObject(backend).environmentObject(installer) }
            .commands {
                CommandGroup(replacing: .appTermination) { Button("Quit YuE Studio") { installer.cancel(); backend.quit(); NSApp.terminate(nil) }.keyboardShortcut("q") }
                CommandGroup(after: .appSettings) {
                    Button("Open Songs Folder") { NSWorkspace.shared.open(Paths.output) }
                    Button("Repair Installation…") { backend.quit(); installer.repair() }.disabled(!Paths.packaged)
                }
                CommandGroup(replacing: .help) {
                    Button("Settings & Knobs Guide…") { backend.openHelp("writing") }
                        .keyboardShortcut("?", modifiers: .command)
                    Button("Why Is My Song Taking So Long?") { backend.openHelp("speed") }
                }
            }
        // Settings… (Cmd-,): runtime/model choices and where weights and songs live.
        Settings {
            TabView {
                RuntimeSettingsView(backend: backend)
                    .tabItem { Label("Runtime", systemImage: "cpu") }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Storage").font(.headline)
                    ModelsFolderView(relaunchNote: true)   // re-checked on the next launch: a missing download starts the installer
                    Divider()
                    SongsFolderView(backend: backend)
                }
                .padding(20)
                .frame(width: 600, alignment: .leading)
                .tabItem { Label("Storage", systemImage: "externaldrive") }
            }
            .frame(width: 660, height: 600)
        }
    }
}
