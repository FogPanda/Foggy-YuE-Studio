import SwiftUI
import AppKit

/// Where songs are written (upstream issue #12): the default under Music, or a folder the user chose,
/// such as an external drive. The worker reads YUE2_OUTPUT_DIR at launch, so the view offers an
/// explicit restart and never interrupts a song that is still running.
struct SongsFolderView: View {
    @ObservedObject var backend: Backend
    @AppStorage(Paths.songsFolderKey) private var songsFolder = ""
    @State private var error: String?
    @State private var changed = false

    private var overridden: Bool { ProcessInfo.processInfo.environment["YUE2_OUTPUT_DIR"] != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Songs folder").bold()
                Text(Paths.output.path).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(Paths.output.path)
                Spacer()
                Button("Change…") { choose() }.disabled(overridden)
                    .help("Choose where new songs are saved, for example on an external drive.")
                if !songsFolder.isEmpty {
                    Button("Reset to default") { set(nil) }.disabled(overridden)
                        .help("Go back to the default songs folder in Music.")
                }
            }
            if overridden {
                Text("Set by the YUE2_OUTPUT_DIR environment variable.").font(.caption).foregroundStyle(.secondary)
                    .help("An environment variable is choosing the songs folder, so it cannot be changed here.")
            } else if changed && backend.busy {
                Text("The worker still writes to the previous folder. Restart it after the current songs finish.").font(.caption).foregroundStyle(.secondary)
                    .help("The worker keeps the folder it started with until it is restarted; current songs are not interrupted.")
            } else if changed {
                HStack {
                    Text("Takes effect after the worker restarts.").font(.caption).foregroundStyle(.secondary)
                    Button("Restart worker") { backend.restart(); changed = false }.controlSize(.small)
                        .help("Restart the worker so new songs are written to the chosen folder. Stops the current queue.")
                }
            } else {
                Text("New songs are written here. Existing songs stay where they are.").font(.caption).foregroundStyle(.secondary)
                    .help("The songs folder only controls where new songs go; existing songs stay in their current folder.")
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = Paths.output
        panel.message = "Choose the folder for finished songs, for example on an external drive"
        panel.prompt = "Use Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        set(url)
    }

    /// Switches to `folder` (nil: the default) and restarts the worker when it is idle.
    private func set(_ folder: URL?) {
        let target = folder ?? Paths.defaultOutput
        guard target.standardizedFileURL != Paths.output.standardizedFileURL else { return }
        error = nil
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        } catch {
            self.error = "Could not create the folder: \(error.localizedDescription)"
            return
        }
        songsFolder = folder?.path ?? ""
        changed = true
        backend.rescan()
    }
}
