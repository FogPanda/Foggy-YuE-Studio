import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The two main workspaces in the window: writing songs, and working on songs you already have.
enum WorkspaceTab: String, CaseIterable, Identifiable {
    case studio
    case workbench

    var id: String { rawValue }

    var title: String {
        switch self {
        case .studio: return "Studio"
        case .workbench: return "Workbench"
        }
    }

    var icon: String {
        switch self {
        case .studio: return "music.note"
        case .workbench: return "square.and.pencil"
        }
    }
}

/// Filtering and selection rules for the Workbench song list, kept pure so they are easy to test.
enum WorkbenchFilter {
    static func matches(_ song: Song, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return song.rowName.localizedCaseInsensitiveContains(q)
            || song.runHeader.localizedCaseInsensitiveContains(q)
            || song.run.localizedCaseInsensitiveContains(q)
            || String(song.seed).contains(q)
    }

    static func filtered(_ songs: [Song], query: String) -> [Song] {
        songs.filter { matches($0, query: query) }
    }

    /// Keep the selected song if it is still visible, otherwise pick the first visible song.
    static func resolvedSelection(current: String?, filtered: [Song]) -> String? {
        if let current, filtered.contains(where: { $0.path == current }) { return current }
        return filtered.first?.path
    }
}

/// Which Workbench actions are available for a song, matching the rules used by the song row's
/// ⋯ menu and its inline buttons.
struct WorkbenchAvailability: Equatable {
    let isReady: Bool
    let isInFlight: Bool
    let isSynthesizable: Bool
    let isDraftReady: Bool
    let canCancel: Bool
    let canSynthesize: Bool
    let canRenderFull: Bool
    let canReuse: Bool
    let canSavePrompt: Bool
    let canShowScore: Bool
    let canCompareDecoders: Bool
    let canRerender: Bool
    let canTrim: Bool
    let canExportAudio: Bool
    let canCopyLyrics: Bool
    let canExportLyrics: Bool
    let canExportPackage: Bool
    let canReveal: Bool
    let canChooseSetlist: Bool
    let canMoveProject: Bool
    let canDelete: Bool

    init(song: Song, connected: Bool,
         fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) {
        let ready = song.status == .ready
        let inFlight = song.inFlight
        let hasSavedTokens = fileExists(song.directory.appendingPathComponent("semantic.npy"))
        let synthesizable = song.status == .stalled || (song.status == .failed && hasSavedTokens)
        let draftReady = ready && song.quality == "draft"

        isReady = ready
        isInFlight = inFlight
        isSynthesizable = synthesizable
        isDraftReady = draftReady
        canCancel = inFlight && connected
        canSynthesize = synthesizable && connected
        canRenderFull = draftReady && connected
        canReuse = song.hasRequest
        canSavePrompt = song.hasRequest
        canShowScore = !song.score.isEmpty
        canCompareDecoders = song.hasLatent && ready && connected
        canRerender = song.hasRequest && !inFlight && connected
        canTrim = ready
        canExportAudio = ready
        canCopyLyrics = song.hasRequest
        canExportLyrics = song.hasRequest
        canExportPackage = ready
        canReveal = ready
        canChooseSetlist = ready
        canMoveProject = !inFlight
        canDelete = !inFlight
    }
}

/// A dedicated view for editing, trimming, exporting and organizing songs, with every action from
/// the song list's ⋯ menu available as a labelled control. The ⋯ menu itself stays unchanged.
struct WorkbenchView: View {
    @ObservedObject var backend: Backend
    let quality: String
    let engines: String
    let odeSteps: Double
    @Binding var showScore: Song?
    let onReuse: (Song) -> Void
    let onRerender: (Song) -> Void
    let onOpenStudio: () -> Void

    @EnvironmentObject private var players: Players

    @State private var selection: String?
    @State private var query = ""
    @State private var favorites = Set<String>()
    @State private var projects: [String] = []
    @State private var songProjects: [String: String] = [:]
    @State private var setlists: [String] = []
    @State private var setlistPaths: [String: [String]] = [:]
    @State private var sheet: WorkbenchSheet?
    @State private var alert: WorkbenchAlert?
    @State private var managingProjects = false
    @State private var managingSetlists = false

    private enum WorkbenchSheet: Identifiable {
        case trim(Song)
        case prompt(PromptDraft)

        var id: String {
            switch self {
            case .trim(let song): return "trim-\(song.path)"
            case .prompt(let draft): return "prompt-\(draft.id)"
            }
        }
    }

    private enum WorkbenchAlert: Identifiable {
        case delete(Song)
        case failed(String)
        case exportFailed(String)

        var id: String {
            switch self {
            case .delete(let song): return "delete-\(song.path)"
            case .failed(let message): return "failed-\(message)"
            case .exportFailed(let message): return "export-\(message)"
            }
        }
    }

    private var filteredSongs: [Song] {
        WorkbenchFilter.filtered(backend.songs, query: query)
    }

    private var selectedSong: Song? {
        guard let selection else { return nil }
        return backend.songs.first { $0.path == selection }
    }

    private func setlistNames(for path: String) -> Set<String> {
        Set(setlists.filter { setlistPaths[$0]?.contains(path) == true })
    }

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 250, idealWidth: 290, maxWidth: 380)
            detailPane
                .frame(minWidth: 540, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            reloadMetadata()
            syncSelection()
        }
        .onChange(of: backend.songs.map(\.path)) { _, _ in
            reloadMetadata()
            syncSelection()
        }
        .onChange(of: query) { _, _ in syncSelection() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .trim(let song):
                TrimSheet(song: song, players: players) { updated in
                    players.applyTrim(updated)
                    backend.rescan()
                }
            case .prompt(let draft):
                SavePromptSheet(draft: draft) { message in backend.append(message) }
            }
        }
        .sheet(isPresented: $managingProjects) {
            ProjectsManagerSheet(onChange: reloadProjects)
        }
        .sheet(isPresented: $managingSetlists, onDismiss: reloadSetlists) {
            SetlistsManagerSheet(backend: backend, players: players, onChange: reloadSetlists)
        }
        .alert(item: $alert) { alert in
            switch alert {
            case .delete(let song):
                return Alert(
                    title: Text("Move “\(song.rowName)” to the Trash?"),
                    message: Text("Its folder will be moved to the Trash, including the audio, lyrics, score, saved tokens and sketch. You can restore it from the Trash in Finder."),
                    primaryButton: .destructive(Text("Move to Trash")) { delete(song) },
                    secondaryButton: .cancel()
                )
            case .failed(let message):
                return Alert(title: Text("Couldn't delete the song"), message: Text(message),
                             dismissButton: .default(Text("OK")))
            case .exportFailed(let message):
                return Alert(title: Text("Couldn't export"), message: Text(message),
                             dismissButton: .default(Text("OK")))
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search songs", text: $query)
                    .textFieldStyle(.plain)
                    .help("Filter the Workbench song list by title, run or seed.")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Clear the song search.")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider()
            if backend.songs.isEmpty {
                ContentUnavailableView {
                    Label("No songs yet", systemImage: "music.note")
                } description: {
                    Text("Generate a song in Studio, then come back here to edit it.")
                } actions: {
                    Button("Go to Studio") { onOpenStudio() }
                        .help("Switch to the Studio tab to write and generate a song.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredSongs.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selection) {
                    ForEach(filteredSongs) { song in
                        WorkbenchSongListItem(
                            song: song,
                            favorite: favorites.contains(song.path),
                            project: songProjects[song.path]
                        )
                        .tag(song.path)
                    }
                }
                .listStyle(.sidebar)
            }
            Divider()
            HStack {
                Text("\(filteredSongs.count) of \(backend.songs.count) song\(backend.songs.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let selectedSong {
                    Button("Reveal") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: selectedSong.path)])
                    }
                    .font(.caption)
                    .disabled(selectedSong.status != .ready)
                    .help("Show this song's audio file in Finder.")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detailPane: some View {
        if let song = selectedSong {
            detail(for: song)
        } else {
            ContentUnavailableView {
                Label(backend.songs.isEmpty ? "Nothing to edit yet" : "Choose a song", systemImage: "square.and.pencil")
            } description: {
                if backend.songs.isEmpty {
                    Text("Write a song in Studio, then use the Workbench to trim it, export it, reuse its settings and organize it.")
                } else if filteredSongs.isEmpty {
                    Text("No songs match “\(query)”.")
                } else {
                    Text("Select a song on the left to edit it.")
                }
            } actions: {
                if backend.songs.isEmpty {
                    Button("Go to Studio") { onOpenStudio() }
                        .help("Switch to the Studio tab to write and generate a song.")
                } else if filteredSongs.isEmpty {
                    Button("Clear search") { query = "" }
                        .help("Show every song in the Workbench again.")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func detail(for song: Song) -> some View {
        let availability = WorkbenchAvailability(song: song, connected: backend.connected)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(for: song, availability: availability)
                    editSection(for: song, availability: availability)
                    renderSection(for: song, availability: availability)
                    organizeSection(for: song, availability: availability)
                    exportSection(for: song, availability: availability)
                    deleteSection(for: song, availability: availability)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            TransportBar(players: players)
        }
    }

    private func header(for song: Song, availability: WorkbenchAvailability) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(song.rowName)
                        .font(.title2).bold()
                        .lineLimit(2)
                        .textSelection(.enabled)
                    tags(for: song)
                    Text(metadataLine(for: song))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Run \(song.runHeader)")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2)
                    if let trim = song.effectiveTrim {
                        Text("Trimmed to \(formatTime(trim.start)) – \(formatTime(trim.end)) (plays \(formatTime(trim.length)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    if availability.isReady {
                        Button {
                            players.toggle(song)
                        } label: {
                            Label(players.playing == song.id ? "Pause" : "Play",
                                  systemImage: players.playing == song.id ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .help(players.playing == song.id ? "Pause this song." : "Play this song.")
                    }
                    if availability.isInFlight {
                        Button("Cancel") { backend.cancel(song) }
                            .buttonStyle(.bordered)
                            .disabled(!availability.canCancel)
                            .help("Stop this song and remove it from the queue.")
                    } else if availability.isSynthesizable {
                        Button(quality == "draft" ? "Synthesize draft" : "Synthesize full") {
                            backend.render(song, engine: "auto", quality: quality, engines: engines,
                                           odeSteps: quality == "full" ? Int(odeSteps) : nil)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!availability.canSynthesize)
                        .help("Finish this song from its saved tokens using the current quality and decoder settings.")
                    }
                    if availability.isDraftReady {
                        Button("Render full") {
                            players.forget(song)
                            backend.render(song, engine: "auto", quality: "full", engines: engines, odeSteps: Int(odeSteps))
                        }
                        .buttonStyle(.bordered)
                        .disabled(!availability.canRenderFull)
                        .help("Render this draft at full quality using the same saved song tokens and the current ODE steps and decoder.")
                    }
                }
            }
            if song.inFlight {
                StageTrack(progress: song.trackProgress)
                    .frame(maxWidth: 420)
                    .help(song.statusLine)
                Text(song.statusLine).font(.caption).foregroundStyle(.secondary)
            } else if song.status == .failed {
                Text(song.statusLine)
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if song.status == .stalled {
                Text(song.statusLine)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func tags(for song: Song) -> some View {
        HStack(spacing: 6) {
            if favorites.contains(song.path) {
                Image(systemName: "star.fill")
                    .font(.caption).foregroundStyle(.yellow)
                    .help("Favorite song")
            }
            if let project = songProjects[song.path] {
                Tag(project, color: .accentColor)
                    .help("In project “\(project)”")
            }
            if song.status == .ready {
                if song.quality == "draft" {
                    Tag("draft", color: .orange)
                        .help("Draft preview: rendered with fewer steps. Use Render full to make a full-quality version.")
                }
                if song.truncated {
                    Tag("truncated", color: .orange)
                        .help("The song reached its maximum length before the model finished.")
                }
                if song.isTrimmed, let trim = song.effectiveTrim {
                    Tag("trimmed", color: .accentColor)
                        .help("Plays and exports from \(String(format: "%.1f", trim.start)) s to \(String(format: "%.1f", trim.end)) s. Use Trim song… to change or remove it.")
                }
            }
        }
    }

    private func metadataLine(for song: Song) -> String {
        var parts = [
            "Seed \(song.seed)",
            formatTime(song.seconds),
            song.quality == "draft" ? "Draft" : "Full",
        ]
        if song.steps > 0 { parts.append("\(song.steps) steps") }
        if !song.model.isEmpty { parts.append(song.model) }
        return parts.joined(separator: " · ")
    }

    // MARK: Sections

    private func editSection(for song: Song, availability: WorkbenchAvailability) -> some View {
        WorkbenchSection("Edit song", systemImage: "square.and.pencil") {
            WorkbenchActionGrid {
                workbenchButton("Trim song…", systemImage: "scissors",
                                help: "Choose where playback and exports start and end without changing the original audio.",
                                disabled: !availability.canTrim) {
                    sheet = .trim(song)
                }
                workbenchButton("Reuse settings", systemImage: "arrow.uturn.backward",
                                help: "Copy this song's style, lyrics, seed and score back into the Studio form and open Studio.",
                                disabled: !availability.canReuse) {
                    onReuse(song)
                }
                workbenchButton("Save to prompt library…", systemImage: "bookmark",
                                help: "Save this song's description, lyrics, planning and instrumental choice as a reusable prompt.",
                                disabled: !availability.canSavePrompt) {
                    if let draft = song.promptDraft() { sheet = .prompt(draft) }
                }
                workbenchButton("Show score", systemImage: "doc.text",
                                help: "Open the ABC score this song was built from.",
                                disabled: !availability.canShowScore) {
                    showScore = song
                }
            }
        }
    }

    private func renderSection(for song: Song, availability: WorkbenchAvailability) -> some View {
        WorkbenchSection("Render again", systemImage: "arrow.triangle.2.circlepath") {
            WorkbenchActionGrid {
                workbenchButton("Re-render with another model…", systemImage: "arrow.triangle.2.circlepath",
                                help: "Generate this song again with the same seed and settings using a different model.",
                                disabled: !availability.canRerender) {
                    onRerender(song)
                }
                workbenchButton("Compare decoders…", systemImage: "speaker.wave.2",
                                help: "Play this song's saved musical sketch through each available decoder and listen to the difference. Nothing is regenerated.",
                                disabled: !availability.canCompareDecoders) {
                    backend.startBakeoff(song)
                }
            }
        }
    }

    private func organizeSection(for song: Song, availability: WorkbenchAvailability) -> some View {
        let songSetlists = setlistNames(for: song.path)
        let isFavorite = favorites.contains(song.path)
        return WorkbenchSection("Organize", systemImage: "folder") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        toggleFavorite(song.path)
                    } label: {
                        Label(isFavorite ? "Remove from favorites" : "Add to favorites",
                              systemImage: isFavorite ? "star.fill" : "star")
                    }
                    .buttonStyle(.bordered)
                    .help(isFavorite ? "Remove this song from your favorites." : "Mark this song as a favorite so you can filter the list to favorites.")

                    Picker("Project", selection: projectBinding(for: song)) {
                        Text("No project").tag("")
                        ForEach(projects, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 260)
                    .disabled(!availability.canMoveProject)
                    .help("Group this song in a project folder. Projects are labels and never move or delete audio files.")

                    Spacer(minLength: 4)

                    Button("Manage projects…") { managingProjects = true }
                        .help("Create, rename or delete project folders.")
                }

                Divider()

                HStack {
                    Text("Setlists").font(.callout).foregroundStyle(.secondary)
                    if !availability.canChooseSetlist {
                        Text("· available for finished songs")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Manage setlists…") { managingSetlists = true }
                        .help("Create, rename or delete setlists, reorder them and choose what plays.")
                }
                if setlists.isEmpty {
                    Text("No setlists yet. Create one to group finished songs for listening.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    WorkbenchActionGrid {
                        ForEach(setlists, id: \.self) { name in
                            let included = songSetlists.contains(name)
                            Button {
                                toggleSetlist(name, for: song)
                            } label: {
                                Label(name, systemImage: included ? "checkmark.circle.fill" : "circle")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.bordered)
                            .tint(included ? Color.accentColor : Color.secondary)
                            .disabled(!availability.canChooseSetlist)
                            .help(included ? "Remove this song from the setlist." : "Add this song to the setlist.")
                        }
                    }
                }
            }
        }
    }

    private func exportSection(for song: Song, availability: WorkbenchAvailability) -> some View {
        WorkbenchSection("Export & files", systemImage: "square.and.arrow.up") {
            VStack(alignment: .leading, spacing: 8) {
                WorkbenchActionGrid {
                    workbenchButton("Export audio (FLAC)…", systemImage: "waveform",
                                    help: song.isTrimmed
                                        ? "Save the trimmed song's audio as a lossless FLAC file."
                                        : "Save a copy of this song's lossless FLAC audio to another folder.",
                                    disabled: !availability.canExportAudio) {
                        exportAudio(song, fileExtension: "flac")
                    }
                    workbenchButton("Export audio (WAV)…", systemImage: "waveform",
                                    help: song.isTrimmed
                                        ? "Save the trimmed song's audio as a 16-bit WAV file."
                                        : "Save a copy of this song's audio as a 16-bit WAV file.",
                                    disabled: !availability.canExportAudio) {
                        exportAudio(song, fileExtension: "wav")
                    }
                    workbenchButton("Export score (ABC)…", systemImage: "doc.text",
                                    help: "Save this song's ABC score to a file.",
                                    disabled: !availability.canShowScore) {
                        exportScore(song)
                    }
                    workbenchButton("Copy lyrics", systemImage: "doc.on.doc",
                                    help: "Copy this song's saved lyrics to the clipboard.",
                                    disabled: !availability.canCopyLyrics) {
                        copyLyrics(song)
                    }
                    workbenchButton("Export lyrics (TXT)…", systemImage: "doc.text",
                                    help: "Save this song's saved lyrics as a plain text file.",
                                    disabled: !availability.canExportLyrics) {
                        exportLyrics(song)
                    }
                    workbenchButton("Export song package…", systemImage: "shippingbox",
                                    help: song.isTrimmed
                                        ? "Save a folder with the trimmed audio, saved lyrics when present, ABC score when present, and a small details file."
                                        : "Save a folder with the audio, saved lyrics when present, ABC score when present, and a small details file.",
                                    disabled: !availability.canExportPackage) {
                        exportPackage(song)
                    }
                    workbenchButton("Reveal in Finder", systemImage: "folder",
                                    help: "Show this song's audio file in Finder.",
                                    disabled: !availability.canReveal) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: song.path)])
                    }
                    workbenchButton("Copy path", systemImage: "link",
                                    help: "Copy this song's full file path to the clipboard.") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(song.path, forType: .string)
                    }
                }
                if song.isTrimmed {
                    Text("Exports use the trimmed range. The original audio file is never changed.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func deleteSection(for song: Song, availability: WorkbenchAvailability) -> some View {
        WorkbenchSection("Delete", systemImage: "trash") {
            HStack(alignment: .center, spacing: 12) {
                Button(role: .destructive) {
                    alert = .delete(song)
                } label: {
                    Label("Move song to Trash…", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(!availability.canDelete)
                .help(availability.canDelete
                      ? "Move this song's folder (audio, lyrics, score, saved tokens and sketch) to the Trash."
                      : "Cancel this song before deleting it.")
                Text(availability.canDelete
                     ? "Moves this song's folder to the Trash. You can restore it from the Trash in Finder."
                     : "Cancel this song before deleting it.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private func workbenchButton(_ title: String, systemImage: String, help: String,
                                 disabled: Bool = false,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .disabled(disabled)
        .help(help)
    }

    // MARK: Actions and metadata

    private func projectBinding(for song: Song) -> Binding<String> {
        Binding(get: { songProjects[song.path] ?? "" }, set: { value in
            assign(song, to: value.isEmpty ? nil : value)
        })
    }

    private func toggleFavorite(_ path: String) {
        if SongFavorites.toggle(path) { favorites.insert(path) } else { favorites.remove(path) }
    }

    private func reloadMetadata() {
        reloadProjects()
        reloadSetlists()
    }

    private func reloadProjects() {
        favorites = SongFavorites.paths()
        projects = ProjectStore.names()
        songProjects = ProjectStore.assignments()
    }

    private func reloadSetlists() {
        setlists = SetlistStore.names()
        var map: [String: [String]] = [:]
        for name in setlists { map[name] = SetlistStore.paths(in: name) }
        setlistPaths = map
    }

    private func syncSelection() {
        let updated = WorkbenchFilter.resolvedSelection(current: selection, filtered: filteredSongs)
        if updated != selection { selection = updated }
    }

    private func assign(_ song: Song, to project: String?) {
        do {
            try ProjectStore.assign(song.path, to: project)
            reloadProjects()
        } catch {
            backend.append("Could not move \(song.rowName) to a project: \(error.localizedDescription)")
        }
    }

    private func toggleSetlist(_ name: String, for song: Song) {
        do {
            if setlistPaths[name]?.contains(song.path) == true {
                try SetlistStore.remove(song.path, from: name)
            } else {
                try SetlistStore.add(song.path, to: name)
            }
            reloadSetlists()
        } catch {
            backend.append("Could not update the setlist: \(error.localizedDescription)")
        }
    }

    private func delete(_ song: Song) {
        players.forget(song)
        if let error = backend.delete(song) {
            DispatchQueue.main.async { alert = .failed(error) }
        } else {
            reloadMetadata()
            syncSelection()
        }
    }

    private func exportAudio(_ song: Song, fileExtension ext: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [ext == "wav" ? .wav : (UTType(filenameExtension: "flac") ?? .audio)]
        panel.nameFieldStringValue = SongExport.fileName(song, suffix: "", extension: ext)
        panel.message = ext == "wav" ? "Export audio as 16-bit WAV" : "Export audio as lossless FLAC"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SongExport.exportAudio(song, to: url)
        } catch {
            alert = .exportFailed("Could not export the audio: \(error.localizedDescription)")
        }
    }

    private func exportScore(_ song: Song) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "abc") ?? .plainText]
        panel.nameFieldStringValue = SongExport.fileName(song, suffix: "", extension: "abc")
        panel.message = "Export the ABC score"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SongExport.write(song.score, to: url)
        } catch {
            alert = .exportFailed("Could not export the score: \(error.localizedDescription)")
        }
    }

    private func copyLyrics(_ song: Song) {
        let text = SongExport.lyrics(for: song)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            alert = .exportFailed("This song has no saved lyrics to copy.")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func exportLyrics(_ song: Song) {
        let text = SongExport.lyrics(for: song)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            alert = .exportFailed("This song has no saved lyrics to export.")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = SongExport.fileName(song, suffix: "", extension: "txt")
        panel.message = "Export lyrics as plain text"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SongExport.write(text, to: url)
        } catch {
            alert = .exportFailed("Could not export the lyrics: \(error.localizedDescription)")
        }
    }

    private func exportPackage(_ song: Song) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Export"
        panel.message = "Choose a folder for the song package"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            let made = try SongExport.exportPackage(song, to: folder)
            backend.append("Exported \(song.rowName) to \(made.path)")
        } catch {
            alert = .exportFailed("Could not export the song package: \(error.localizedDescription)")
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let safe = max(0, seconds)
        let minutes = Int(safe) / 60
        let remainder = safe.truncatingRemainder(dividingBy: 60)
        return String(format: "%d:%04.1f", minutes, remainder)
    }
}

private struct WorkbenchSongListItem: View {
    let song: Song
    let favorite: Bool
    let project: String?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: iconName)
                .foregroundStyle(iconColor)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(song.rowName).fontWeight(.semibold).lineLimit(1)
                    if favorite {
                        Image(systemName: "star.fill")
                            .font(.caption2).foregroundStyle(.yellow)
                    }
                }
                Text(subtitle)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                if project != nil || hasTags {
                    HStack(spacing: 4) {
                        if let project {
                            Tag(project, color: .accentColor)
                        }
                        if song.status == .ready {
                            if song.quality == "draft" { Tag("draft", color: .orange) }
                            if song.truncated { Tag("truncated", color: .orange) }
                            if song.isTrimmed { Tag("trimmed", color: .accentColor) }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }

    private var hasTags: Bool {
        song.status == .ready && (song.quality == "draft" || song.truncated || song.isTrimmed)
    }

    private var iconName: String {
        switch song.status {
        case .ready: return "music.note"
        case .failed: return "exclamationmark.triangle.fill"
        case .stalled: return "doc.text"
        case .queued, .planning, .tokens, .synth, .decode: return "clock"
        }
    }

    private var iconColor: Color {
        switch song.status {
        case .ready: return .accentColor
        case .failed: return .red
        default: return .secondary
        }
    }

    private var subtitle: String {
        if song.status == .ready {
            let quality = song.quality == "draft" ? "Draft" : "Full"
            return "\(String(format: "%.1f", song.seconds)) s · \(quality) · seed \(song.seed)"
        }
        return song.statusLine
    }
}

private struct WorkbenchSection<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(_ title: String, systemImage icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.14), lineWidth: 1))
    }
}

private struct WorkbenchActionGrid<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8, alignment: .leading)],
                  alignment: .leading, spacing: 8) {
            content
        }
    }
}
