import SwiftUI

/// Create, rename, reorder and play setlists. Deleting a setlist never deletes songs.
struct SetlistsManagerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var backend: Backend
    @ObservedObject var players: Players
    let onChange: () -> Void

    @State private var setlists: [String] = []
    @State private var pathsBySetlist: [String: [String]] = [:]
    @State private var selected: String?
    @State private var newName = ""
    @State private var renameTarget: String?
    @State private var renameText = ""
    @State private var deleteTarget: String?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Setlists").font(.title3).bold()
            Text("Setlists are ordered lists of finished songs for listening. They are stored on this Mac as labels; songs stay in their folders, and deleting a setlist never deletes music.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField("New setlist name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .help("Name a new setlist, such as a mood, a show or a listening order.")
                Button("Add") { addSetlist() }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Create a new empty setlist.")
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }
            if setlists.isEmpty {
                ContentUnavailableView {
                    Label("No setlists yet", systemImage: "list.number")
                } description: {
                    Text("Create one above, then add finished songs from a song's ⋯ menu.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("All setlists").font(.caption).foregroundStyle(.secondary)
                        List(selection: $selected) {
                            ForEach(setlists, id: \.self) { name in
                                HStack(spacing: 8) {
                                    Image(systemName: "list.number").foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(name).fontWeight(.semibold).lineLimit(1)
                                        Text(countLabel(pathsBySetlist[name]?.count ?? 0))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .tag(name)
                                .help("Show this setlist's songs.")
                            }
                        }
                        .listStyle(.inset)
                        .frame(width: 190, height: 290)
                        HStack(spacing: 8) {
                            Button {
                                if let selected {
                                    renameTarget = selected
                                    renameText = selected
                                }
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            .disabled(selected == nil)
                            .help("Rename the selected setlist without removing its songs.")
                            Button(role: .destructive) { deleteTarget = selected } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(selected == nil)
                            .help("Delete the selected setlist grouping. Its songs stay in your library.")
                            Spacer()
                        }
                    }
                    Divider()
                    Group {
                        if let selected, setlists.contains(selected) {
                            setlistDetail(selected)
                        } else {
                            ContentUnavailableView {
                                Label("Choose a setlist", systemImage: "music.note.list")
                            } description: {
                                Text("Select a setlist on the left to see and reorder its songs.")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(height: 340)
            }
            HStack {
                Text("\(setlists.count) setlist\(setlists.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                    .help("Close the setlist manager.")
            }
        }
        .padding(20)
        .frame(width: 720, height: 540)
        .onAppear { reload() }
        .alert("Rename setlist", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Setlist name", text: $renameText)
            Button("Rename") { commitRename() }.keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) { renameTarget = nil }
        }
        .alert("Delete “\(deleteTarget ?? "")”?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button("Delete Setlist", role: .destructive) { commitDelete() }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("The setlist grouping is removed. Its songs stay in your library and on disk.")
        }
    }

    @ViewBuilder
    private func setlistDetail(_ name: String) -> some View {
        let paths = pathsBySetlist[name] ?? []
        let playable = playableSongs(in: paths)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(name).font(.headline).lineLimit(1)
                Text(countLabel(paths.count))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Play setlist") {
                    players.playSetlist(named: name, songs: playable)
                }
                .buttonStyle(.borderedProminent)
                .disabled(playable.isEmpty)
                .help(playable.isEmpty ? "Add finished songs to this setlist first." : "Play the finished songs in this setlist in order, then move on to the next automatically.")
            }
            if paths.isEmpty {
                ContentUnavailableView {
                    Label("No songs yet", systemImage: "music.note")
                } description: {
                    Text("Add finished songs from a song's ⋯ menu under Setlists.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(paths, id: \.self) { path in
                        let song = backend.songs.first { $0.path == path }
                        HStack(spacing: 8) {
                            Image(systemName: song?.status == .ready ? "music.note" : "questionmark.circle")
                                .foregroundStyle(song?.status == .ready ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song?.rowName ?? URL(fileURLWithPath: path).lastPathComponent)
                                    .font(.body).lineLimit(1)
                                if let song {
                                    Text("Seed \(song.seed) · \(String(format: "%.1f", song.seconds)) s\(song.status == .ready ? "" : " · not finished")")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                } else {
                                    Text("Not in the song library")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            Button { move(path, by: -1, in: name) } label: {
                                Image(systemName: "arrow.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(paths.first == path)
                            .help("Move this song earlier in the setlist.")
                            Button { move(path, by: 1, in: name) } label: {
                                Image(systemName: "arrow.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(paths.last == path)
                            .help("Move this song later in the setlist.")
                            Button(role: .destructive) { remove(path, from: name) } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove this song from the setlist. The song itself stays in your library.")
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset)
                Text("Play skips songs that are missing or not finished yet. Deleting a setlist never deletes songs.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func playableSongs(in paths: [String]) -> [Song] {
        paths.compactMap { path in
            backend.songs.first { $0.path == path && $0.status == .ready }
        }
    }

    private func countLabel(_ count: Int) -> String {
        "\(count) song\(count == 1 ? "" : "s")"
    }

    private func reload() {
        let names = SetlistStore.names()
        setlists = names
        var map: [String: [String]] = [:]
        for name in names { map[name] = SetlistStore.paths(in: name) }
        pathsBySetlist = map
        if let selected, !names.contains(selected) { self.selected = names.first }
        onChange()
    }

    private func addSetlist() {
        do {
            let created = try SetlistStore.create(newName)
            newName = ""
            errorMessage = nil
            reload()
            selected = created
        } catch SetlistStore.Failure.emptyName {
            errorMessage = "Enter a setlist name."
        } catch SetlistStore.Failure.alreadyExists(let name) {
            errorMessage = "A setlist called ‘\(name)’ already exists."
        } catch {
            errorMessage = "Could not create the setlist: \(error.localizedDescription)"
        }
    }

    private func commitRename() {
        guard let old = renameTarget else { return }
        do {
            try SetlistStore.rename(old, to: renameText)
            errorMessage = nil
            renameTarget = nil
            let renamed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
            reload()
            selected = renamed
        } catch SetlistStore.Failure.emptyName {
            errorMessage = "Enter a setlist name."
        } catch SetlistStore.Failure.alreadyExists(let name) {
            errorMessage = "A setlist called ‘\(name)’ already exists."
        } catch {
            errorMessage = "Could not rename the setlist: \(error.localizedDescription)"
        }
    }

    private func commitDelete() {
        guard let target = deleteTarget else { return }
        do {
            try SetlistStore.delete(target)
            errorMessage = nil
            deleteTarget = nil
            reload()
        } catch {
            errorMessage = "Could not delete the setlist: \(error.localizedDescription)"
        }
    }

    private func move(_ path: String, by delta: Int, in name: String) {
        var paths = pathsBySetlist[name] ?? []
        guard let index = paths.firstIndex(of: path) else { return }
        let target = index + delta
        guard paths.indices.contains(target) else { return }
        paths.swapAt(index, target)
        do {
            try SetlistStore.setPaths(paths, in: name)
            errorMessage = nil
            reload()
        } catch {
            errorMessage = "Could not reorder the setlist: \(error.localizedDescription)"
        }
    }

    private func remove(_ path: String, from name: String) {
        do {
            try SetlistStore.remove(path, from: name)
            errorMessage = nil
            reload()
        } catch {
            errorMessage = "Could not remove the song from the setlist: \(error.localizedDescription)"
        }
    }
}
