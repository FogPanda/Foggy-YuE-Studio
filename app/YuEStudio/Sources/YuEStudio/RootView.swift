import SwiftUI
import AppKit

struct RootView: View {
    @EnvironmentObject var installer: Installer
    @EnvironmentObject var backend: Backend
    @AppStorage("notifyWhenDone") private var notifyWhenDone = true

    var body: some View {
        Group {
            switch installer.state {
            case .ready: ContentView()
            case .checking: ProgressView("Checking installation").frame(minWidth: 400, minHeight: 200)
            default: SetupView()
            }
        }
        .sheet(isPresented: $backend.showHelp) {
            HelpView(topic: backend.helpTopic)
        }
        .onAppear {
            backend.onQueueStateChanged = { active, finished, title in
                QueueNotifier.updateBadge(active: active)
                let notify = UserDefaults.standard.object(forKey: "notifyWhenDone") as? Bool ?? true
                if finished && notify { QueueNotifier.notifyFinished(title: title) }
            }
            if notifyWhenDone { QueueNotifier.requestAuthorizationIfNeeded() }
            installer.check(); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        }
        .onChange(of: notifyWhenDone) { _, on in
            if on { QueueNotifier.requestAuthorizationIfNeeded() }
        }
        .onChange(of: installer.state) { _, new in if new == .ready { backend.start() } }
    }
}
