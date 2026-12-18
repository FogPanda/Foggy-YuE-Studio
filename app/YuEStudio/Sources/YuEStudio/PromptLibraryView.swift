import SwiftUI

/// Browse, search and reuse saved prompts.
struct PromptLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    let onUse: (SavedPrompt) -> Void
    let current: PromptDraft?
    let onRemix: ((PromptDraft) -> Void)?

    @State private var prompts: [SavedPrompt] = []
    @State private var query = ""
    @State private var pendingDelete: SavedPrompt?
    @State private var showingRemix = false

    init(onUse: @escaping (SavedPrompt) -> Void,
         current: PromptDraft? = nil,
         onRemix: ((PromptDraft) -> Void)? = nil) {
        self.onUse = onUse
        self.current = current
        self.onRemix = onRemix
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [SavedPrompt] {
        guard !trimmedQuery.isEmpty else { return prompts }
        return prompts.filter {
            $0.name.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.style.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.lyrics.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Prompt library").font(.title3).bold()
                Spacer()
                if current != nil, onRemix != nil {
                    Button("Remix…") { showingRemix = true }
                        .disabled(prompts.isEmpty)
                        .help("Mix the description from one prompt with the lyrics from another, including the current form.")
                }
                Button("Random") { useRandom() }
                    .disabled(filtered.isEmpty)
                    .help("Fill the form with a random saved prompt.")
            }
            Text("A prompt is just a description and lyrics, so you can try the same words with another model, decoder or quality setting.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Search prompts", text: $query)
                .textFieldStyle(.roundedBorder)
                .help("Search by prompt name, description or lyrics.")
            if prompts.isEmpty {
                ContentUnavailableView {
                    Label("No saved prompts", systemImage: "text.badge.plus")
                } description: {
                    Text("Save the current description and lyrics from the form, or from a finished song's menu.")
                } actions: {
                    Button("Close") { dismiss() }
                }
                .frame(maxHeight: .infinity)
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
                    .frame(maxHeight: .infinity)
            } else {
                List(filtered) { prompt in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(prompt.name).font(.body).fontWeight(.semibold)
                            Text(prompt.style.isEmpty ? "No description" : prompt.style)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            Text(prompt.lyrics.isEmpty ? "Instrumental or no lyrics" : prompt.lyrics)
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            Text(prompt.instrumental ? "Instrumental · \(prompt.cot) planning" : "\(prompt.cot) planning")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 8)
                        Button("Use") {
                            onUse(prompt)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .help("Put this description and lyrics into the writing form.")
                        Button(role: .destructive) { pendingDelete = prompt } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Delete this saved prompt.")
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }
            HStack {
                Text("\(prompts.count) saved prompt\(prompts.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                    .help("Close the prompt library without changing the form.")
            }
        }
        .padding(20)
        .frame(width: 660, height: 500)
        .onAppear { reload() }
        .sheet(isPresented: $showingRemix) {
            if let current, let onRemix {
                PromptRemixSheet(sources: PromptSource.list(current: current, saved: PromptStore.all())) { draft in
                    showingRemix = false
                    onRemix(draft)
                }
            }
        }
        .alert("Delete “\(pendingDelete?.name ?? "prompt")”?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                guard let prompt = pendingDelete else { return }
                try? PromptStore.delete(id: prompt.id)
                pendingDelete = nil
                reload()
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("The saved prompt is removed. Songs already made from it are not changed.")
        }
    }

    private func reload() { prompts = PromptStore.all() }

    private func useRandom() {
        guard let prompt = filtered.randomElement() else { return }
        onUse(prompt)
        dismiss()
    }
}

/// Name and review a prompt before saving it. Style and lyrics are editable so a song can
/// become a starting point without going back to the form first.
struct SavePromptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSaved: (String) -> Void

    @State private var name: String
    @State private var style: String
    @State private var lyrics: String
    @State private var cot: String
    @State private var instrumental: Bool
    @State private var failure: String?

    init(draft: PromptDraft, onSaved: @escaping (String) -> Void) {
        _name = State(initialValue: draft.name)
        _style = State(initialValue: draft.style)
        _lyrics = State(initialValue: draft.lyrics)
        _cot = State(initialValue: draft.cot)
        _instrumental = State(initialValue: draft.instrumental)
        self.onSaved = onSaved
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save prompt").font(.title3).bold()
            Text("Saved prompts hold the description, lyrics, planning choice and instrumental setting. Model, decoder and sampling settings stay with Presets.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Prompt name", text: $name)
                .textFieldStyle(.roundedBorder)
                .help("A short name you will recognise in the prompt library. Saving with an existing name replaces that prompt.")
            Text("Description").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $style)
                .font(.body).frame(minHeight: 70)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                .help("The style description. You can adjust the wording before saving.")
            Text("Lyrics").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $lyrics)
                .font(.system(.body, design: .monospaced)).frame(minHeight: 120)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                .help("The lyrics. Empty lyrics are saved as an instrumental-style prompt.")
            HStack(spacing: 16) {
                Picker("Planning", selection: $cot) {
                    Text("full").tag("full"); Text("melody").tag("melody"); Text("off").tag("off")
                }
                .pickerStyle(.segmented)
                .help("The planning choice to restore with this prompt.")
                Toggle("Instrumental", isOn: $instrumental)
                    .help("Restore the instrumental setting with this prompt.")
                Spacer()
            }
            if let failure {
                Text(failure).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .help("Save this prompt in the local prompt library.")
            }
        }
        .padding(20)
        .frame(width: 560, height: 500)
    }

    private func save() {
        do {
            let prompt = try PromptStore.save(name: name, style: style, lyrics: lyrics,
                                              cot: cot, instrumental: instrumental)
            onSaved("Saved prompt ‘\(prompt.name)’")
            dismiss()
        } catch PromptStore.Failure.emptyName {
            failure = "Give the prompt a name."
        } catch {
            failure = "Could not save the prompt: \(error.localizedDescription)"
        }
    }
}

/// Writing-form section for saving, browsing and randomising prompts.
struct PromptLibrarySection: View {
    @Bindable var settings: SongSettings
    @Binding var lyricsVersion: Int

    @State private var showingLibrary = false
    @State private var showingRemix = false
    @State private var draft: PromptDraft?
    @State private var status = ""
    @State private var savedCount = 0

    var body: some View {
        Section("Prompt library") {
            HStack(spacing: 8) {
                Button("Save prompt…") { draft = currentDraft() }
                    .help("Save the current description, lyrics, planning and instrumental choice as a reusable prompt.")
                Button("Browse library…") { showingLibrary = true }
                    .help("Browse, search and reuse saved prompts, or pick one at random.")
                Button("Random prompt") { applyRandom() }
                    .disabled(savedCount == 0)
                    .help("Load a random saved prompt into the writing form.")
                Button("Remix…") { showingRemix = true }
                    .disabled(savedCount == 0)
                    .help("Mix the description from one saved prompt with the lyrics from another, or with the current form.")
            }
            if !status.isEmpty {
                Text(status).font(.caption).foregroundStyle(.secondary)
                    .help(status)
            }
            Text("Saved prompts hold the style, lyrics, planning and instrumental choice so you can try the same words with another model, decoder or quality. They live locally in Application Support.")
                .font(.caption).foregroundStyle(.secondary)
                .help("Prompts are kept separately from Presets: Presets hold the technical settings too, while a prompt is only the words and plan.")
        }
        .onAppear { savedCount = PromptStore.all().count }
        .sheet(isPresented: $showingLibrary, onDismiss: { savedCount = PromptStore.all().count }) {
            PromptLibrarySheet(onUse: { prompt in apply(prompt) },
                               current: currentDraft(),
                               onRemix: { draft in
                                   showingLibrary = false
                                   applyDraft(draft)
                               })
        }
        .sheet(isPresented: $showingRemix) {
            PromptRemixSheet(sources: PromptSource.list(current: currentDraft(), saved: PromptStore.all())) { draft in
                applyDraft(draft)
            }
        }
        .sheet(item: $draft) { draft in
            SavePromptSheet(draft: draft) { message in
                status = message
                savedCount = PromptStore.all().count
            }
        }
    }

    private func currentDraft() -> PromptDraft {
        PromptDraft(name: settings.title, style: settings.style, lyrics: settings.lyrics,
                    cot: settings.cot, instrumental: settings.instrumental)
    }

    private func apply(_ prompt: SavedPrompt) {
        settings.style = prompt.style
        settings.lyrics = prompt.lyrics
        settings.cot = prompt.cot
        settings.instrumental = prompt.instrumental
        lyricsVersion += 1
        status = "Loaded prompt ‘\(prompt.name)’"
    }

    private func applyDraft(_ draft: PromptDraft) {
        settings.style = draft.style
        settings.lyrics = draft.lyrics
        settings.cot = draft.cot
        settings.instrumental = draft.instrumental
        lyricsVersion += 1
        status = "Loaded remix ‘\(draft.name)’"
    }

    private func applyRandom() {
        let prompts = PromptStore.all()
        savedCount = prompts.count
        guard let prompt = prompts.randomElement() else {
            status = "No saved prompts yet."
            return
        }
        apply(prompt)
    }
}
