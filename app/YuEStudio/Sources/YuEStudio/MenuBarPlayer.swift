import SwiftUI
import AppKit
import UserNotifications

/// Small always-available music controls in the macOS menu bar.
struct MenuBarPlayer: View {
    @ObservedObject var backend: Backend
    @ObservedObject var players: Players

    var body: some View {
        if let song = players.current {
            Text(song.rowName)
            if let setlist = players.setlistName {
                Text("Setlist: \(setlist)")
            }
            Text(players.playing == song.id ? "Playing" : "Paused")
            Divider()
            Button(players.playing != nil ? "Pause" : "Play") { players.toggle(song) }
            Button("Back 10 Seconds") { players.skip(-10) }
            Button("Forward 10 Seconds") { players.skip(10) }
            Button("Back to Start") { players.rewind() }
            if players.hasPrevious {
                Button("Previous in Setlist") { players.previous() }
            }
            if let next = players.upNext {
                Button("Next in Setlist: \(next.rowName)") { players.next() }
            }
            Divider()
        } else {
            Text("Nothing playing")
            Divider()
        }

        Text(backend.busy ? "Rendering songs…" : "Queue ready")
        Divider()
        Button("Show YuE Studio") {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { $0.canBecomeMain && !$0.isMiniaturized }?.makeKeyAndOrderFront(nil)
        }
        Button("Open Songs Folder") { NSWorkspace.shared.open(Paths.output) }
    }
}

/// Dock badge, bounce and packaged-app notification when the song queue finishes.
@MainActor
enum QueueNotifier {
    static func requestAuthorizationIfNeeded() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func updateBadge(active: Int) {
        NSApp.dockTile.badgeLabel = active > 0 ? "\(active)" : nil
    }

    static func notifyFinished(title: String?) {
        NSApp.requestUserAttention(.informationalRequest)
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        content.title = "YuE Studio"
        content.body = title.map { "Finished rendering “\($0)”" } ?? "The song queue has finished."
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
