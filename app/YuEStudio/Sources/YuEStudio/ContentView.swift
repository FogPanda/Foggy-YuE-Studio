import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var backend: Backend
    @StateObject private var remote = RemoteBrowser()
    @StateObject private var sheetsage = SheetSageInstaller()

    // Form state lives in one observable model; layout state stays local.
    @State private var settings = SongSettings()
    @AppStorage("styleHeight") private var styleHeight = 104.0
    @AppStorage("logPanelHeight") private var logPanelHeight = 190.0
    @AppStorage("workspaceTab") private var workspaceTabRaw = WorkspaceTab.studio.rawValue

    @State private var humming = false
    @State private var showScore: Song?
    @State private var rerenderSong: Song?
    @State private var transcribeSource: PickedAudio?
    @State private var naming = false
    @State private var writingLyrics = false
    @State private var lyricsAlert: String?
    @State private var askAbout = false
    @State private var lyricsVersion = 0
    @State private var styleDragStart: Double? = nil
    @State private var logDragStart: Double? = nil

    private var quality: String { settings.qualityMode.hasPrefix("draft") ? "draft" : "full" }
    private var engines: String { settings.qualityMode.hasSuffix("-ane") ? "gpu+ane" : "gpu" }
    private var abcSamplingDict: [String: Any] {
        ["temperature": settings.abcTemp, "top_p": settings.abcTopP, "top_k": Int(settings.abcTopK), "repetition_penalty": settings.abcRep,
         "penalty_window": Int(settings.abcWindow), "min_tokens": Int(settings.abcMin), "max_tokens": Int(settings.abcMax)]
    }
    private var semanticSamplingDict: [String: Any] {
        ["temperature": settings.semTemp, "top_p": settings.semTopP, "top_k": Int(settings.semTopK), "repetition_penalty": settings.semRep,
         "penalty_window": Int(settings.semWindow), "min_tokens": Int(settings.semMin), "max_tokens": Int(settings.semMax)]
    }

    private var workspaceTab: WorkspaceTab {
        WorkspaceTab(rawValue: workspaceTabRaw) ?? .studio
    }

    var body: some View {
        VStack(spacing: 0) {
            workspaceSwitcher
            Divider()
            if workspaceTab == .workbench {
                WorkbenchView(
                    backend: backend,
                    quality: quality, engines: engines, odeSteps: settings.odeSteps,
                    showScore: $showScore,
                    onReuse: { song in
                        reuse(song)
                        workspaceTabRaw = WorkspaceTab.studio.rawValue
                    },
                    onRerender: { rerenderSong = $0 },
                    onOpenStudio: { workspaceTabRaw = WorkspaceTab.studio.rawValue }
                )
            } else {
                studioView
            }
        }
        // System text sizes: the app should honour the user's accessibility setting.
        .frame(minWidth: 1000, minHeight: 700)
        .overlay(alignment: .topLeading) {
            MovableFoggyOverlay()
        }
        .onAppear {
            backend.rescan()
            if backend.process == nil { backend.start() }
            remote.start()
            backend.remoteRetry = { [settings] in
                if settings.useRemote, let phone = remote.phone { backend.useRemote(phone) }
            }
        }
        .onChange(of: remote.phone) { _, phone in backend.useRemote(settings.useRemote ? phone : nil) }
        .onChange(of: settings.useRemote) { _, on in backend.useRemote(on ? remote.phone : nil) }
        .onChange(of: backend.connected) { _, up in if up { backend.useRemote(settings.useRemote ? remote.phone : nil) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in backend.rescan() }
        .sheet(item: $transcribeSource) { picked in
            TranscribeSheetView(source: picked.url, hum: picked.hum, abc: $settings.abc, abcOpen: $settings.abcOpen, cot: $settings.cot, sheetsage: sheetsage).environmentObject(backend)
        }
        .sheet(isPresented: $humming) {
            HumSheetView { url in
                backend.transcribe = .idle
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { transcribeSource = PickedAudio(url: url, hum: true) }
            }
        }
        .sheet(isPresented: Binding(get: { backend.bakeoff != nil }, set: { if !$0 { backend.dismissBakeoff() } })) {
            if let state = backend.bakeoff {
                BakeOffSheet(backend: backend, path: state.path,
                             title: backend.songs.first(where: { $0.path == state.path })?.rowName ?? "This song")
            }
        }
        .sheet(item: $rerenderSong) { song in
            RerenderSheet(song: song, engines: engines, backend: backend)
        }
        .sheet(item: $showScore) { song in
            VStack(alignment: .leading) {
                Text("Score for song \(song.index)").font(.headline)
                ScrollView { Text(song.score).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                HStack { Spacer(); Button("Close") { showScore = nil }.keyboardShortcut(.cancelAction) }
            }.padding().frame(width: 640, height: 480)
        }
        .alert("Couldn't start re-render", isPresented: Binding(get: { backend.notice != nil }, set: { if !$0 { backend.notice = nil } })) {
            Button("OK", role: .cancel) { backend.notice = nil }
        } message: {
            Text(backend.notice ?? "")
        }
    }

    private var workspaceSwitcher: some View {
        HStack {
            Spacer()
            Picker("Workspace", selection: $workspaceTabRaw) {
                ForEach(WorkspaceTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.icon).tag(tab.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
            .help("Switch between writing songs in Studio and editing them in the Workbench.")
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var studioView: some View {
        HSplitView {
            SongFormView(
                backend: backend, remote: remote, sheetsage: sheetsage,
                settings: settings,
                styleHeight: $styleHeight, styleDragStart: $styleDragStart,
                humming: $humming, transcribeSource: $transcribeSource, naming: $naming, writingLyrics: $writingLyrics,
                lyricsAlert: $lyricsAlert, askAbout: $askAbout, lyricsVersion: $lyricsVersion,
                onGenerate: { Task { await generateTapped() } },
                onWriteLyrics: writeLyricsTapped,
                onWriteLyricsConfirm: { Task { await writeLyrics() } },
                onPickRecording: pickRecording
            )
            .frame(minWidth: 420, idealWidth: 500)

            RightPaneView(
                backend: backend,
                logPanelHeight: $logPanelHeight, logDragStart: $logDragStart,
                showScore: $showScore,
                quality: quality, engines: engines, odeSteps: settings.odeSteps,
                onReuse: reuse,
                onRerender: { rerenderSong = $0 }
            )
            .frame(minWidth: 560)
        }
    }

    private func pickRecording() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a recording to transcribe into a melody score"
        if panel.runModal() == .OK, let url = panel.url {
            backend.transcribe = .idle
            transcribeSource = PickedAudio(url: url)
        }
    }

    private func writeLyricsTapped() {
        if backend.busy {
            lyricsAlert = "Songs are generating. The on-device language model would take power from the GPU and Neural Engine, so wait until the queue is empty."
            return
        }
        askAbout = true
    }

    private func writeLyrics() async {
        writingLyrics = true
        defer { writingLyrics = false }
        let typed = settings.title.trimmingCharacters(in: .whitespaces)
        let userTitle = (typed.isEmpty || typed == settings.titleAuto) ? "" : typed
        if userTitle.isEmpty { settings.title = ""; settings.titleAuto = "" }
        switch await TitleSuggester.writeLyrics(style: settings.style, title: userTitle,
                                                about: settings.lyricsAbout.trimmingCharacters(in: .whitespacesAndNewlines)) {
        case .success(let text)?: settings.lyrics = text; lyricsVersion += 1
        case .failure(let error)?: lyricsAlert = "The on-device model declined: \(error.localizedDescription)"
        case nil: lyricsAlert = "The on-device language model is not available on this Mac."
        }
    }

    private func generateTapped() async {
        let typed = settings.title.trimmingCharacters(in: .whitespaces)
        if typed.isEmpty || typed == settings.titleAuto {
            naming = true
            let suggested = await TitleSuggester.suggest(lyrics: settings.lyrics, style: settings.style, instrumental: settings.instrumental)
            naming = false
            settings.title = suggested; settings.titleAuto = suggested
        }
        backend.generate(title: settings.title.trimmingCharacters(in: .whitespaces), style: settings.style, lyrics: settings.lyrics,
                         cot: settings.cot, seed: settings.seed, randomSeed: settings.randomSeed, batch: settings.batch,
                         maxTokens: Int(settings.maxSeconds * 25), engine: "auto", abc: settings.abc, abcOpen: settings.abcOpen,
                         quality: quality, engines: engines, instrumental: settings.instrumental,
                         cfgScale: settings.cfgScaleEnabled ? settings.cfgScale : nil,
                         odeSteps: quality == "full" ? Int(settings.odeSteps) : nil, draftSteps: Int(settings.draftSteps),
                         abcSampling: abcSamplingDict, semanticSampling: semanticSamplingDict)
    }

    private func reuse(_ song: Song) {
        guard let request = song.request() else { return }
        if var s = request["style"] as? String {
            let tags = "Instrumental, no vocals, no singing, "
            if s.hasPrefix(tags) { s = String(s.dropFirst(tags.count)); settings.instrumental = true }
            settings.style = s
        }
        if let l = request["lyrics"] as? String { settings.lyrics = l; lyricsVersion += 1 }
        if let c = request["cot"] as? String { settings.cot = c }
        if let n = request["seed"] as? Int { settings.seed = n; settings.randomSeed = false }
        settings.abc = request["abc"] as? String ?? ""
        settings.abcOpen = !settings.abc.isEmpty && (request["abc_open"] as? Bool ?? false)
        settings.title = song.title; settings.titleAuto = ""
    }
}

private struct SongFormView: View {
    @ObservedObject var backend: Backend
    @ObservedObject var remote: RemoteBrowser
    @ObservedObject var sheetsage: SheetSageInstaller

    @Bindable var settings: SongSettings

    @Binding var styleHeight: Double
    @Binding var styleDragStart: Double?
    @Binding var humming: Bool
    @Binding var transcribeSource: PickedAudio?
    @Binding var naming: Bool
    @Binding var writingLyrics: Bool
    @Binding var lyricsAlert: String?
    @Binding var askAbout: Bool
    @Binding var lyricsVersion: Int

    let onGenerate: () -> Void
    let onWriteLyrics: () -> Void
    let onWriteLyricsConfirm: () -> Void
    let onPickRecording: () -> Void

    private var quality: String { settings.qualityMode.hasPrefix("draft") ? "draft" : "full" }

    /// The write-lyrics sheet's explanation, kept out of the view body so type-checking stays quick.
    private var aboutHint: String {
        let typed = settings.title.trimmingCharacters(in: .whitespaces)
        let hasTitle = !typed.isEmpty && typed != settings.titleAuto
        let hasLyrics = !settings.lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return "A theme, a story, a feeling, a place. The style" + (hasTitle ? " and the title are" : " is")
            + " used too." + (hasLyrics ? " The current lyrics will be replaced." : "")
    }

    var body: some View {
        Form {
            Section("Song — YuE Studio") {
                TextField("Title (chosen from the lyrics if left empty)", text: $settings.title)
                    .help("Name for the run and the song list. Leave it empty and the app asks the Mac's on-device language model for a title from your lyrics.")
                Text("Style").font(.caption).foregroundStyle(.secondary)
                    .help("Describe genre, mood, instruments, production and vocal style in plain words. This is the main guide for how the song sounds.")
                TextEditor(text: $settings.style).font(.body).frame(height: max(44, min(styleHeight, 400)))
                    .help("Describe genre, mood, instruments, production and vocal style in plain words. Commas or separate lines both work.")
                ResizeHandle(height: $styleHeight, dragStart: $styleDragStart, range: 44...400)
                    .help("Drag to make the style box taller or shorter.")
                HStack {
                    Text("Lyrics").font(.caption).foregroundStyle(.secondary)
                        .help("Type or paste lyrics with [Verse], [Chorus], [Bridge] markers. The model follows the sections and words.")
                    Spacer()
                    if TitleSuggester.modelAvailable {
                        Button(writingLyrics ? "Writing…" : "Write lyrics") { onWriteLyrics() }
                            .font(.caption).disabled(writingLyrics || naming)
                            .help("Write lyrics for the style and title with the Mac's on-device language model. It waits until no songs are generating.")
                    }
                }
                .alert("Can't write lyrics now", isPresented: Binding(get: { lyricsAlert != nil }, set: { if !$0 { lyricsAlert = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(lyricsAlert ?? "") }
                .sheet(isPresented: $askAbout) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What should the song be about?").font(.headline)
                        TextEditor(text: $settings.lyricsAbout).font(.body).frame(height: 90)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                            .help("A theme, story, feeling or place for the lyrics. The style and title are used too.")
                        Text(aboutHint)
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Spacer()
                            Button("Cancel") { askAbout = false }.keyboardShortcut(.cancelAction)
                                .help("Close without writing lyrics.")
                            Button("OK") { askAbout = false; onWriteLyricsConfirm() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                                .help("Ask the on-device language model to write lyrics with this theme, style and title.")
                        }
                    }.padding(20).frame(width: 460)
                }
                TextEditor(text: $settings.lyrics).font(.system(.body, design: .monospaced)).frame(minHeight: 220)
                    .id(lyricsVersion)
                    .disabled(writingLyrics)
                    .help("Type or paste lyrics with section markers such as [Verse], [Chorus] and [Bridge]. Short or empty lyrics give the model less to work with.")
                    .overlay {
                        if writingLyrics {
                            VStack(spacing: 8) { ProgressView(); Text("Writing lyrics…").font(.caption).foregroundStyle(.secondary) }
                                .padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                HStack(spacing: 8) {
                    Text(LyricsHelper.stats(settings.lyrics).summary)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help("A quick count of lines, sections, words and estimated syllables. Section markers such as [Verse] and [Chorus] are not counted as lines.")
                    Spacer(minLength: 4)
                    Menu("Insert section") {
                        ForEach(LyricsHelper.commonSections, id: \.self) { section in
                            Button("[\(section)]") {
                                settings.lyrics = LyricsHelper.inserting(section: section, into: settings.lyrics)
                                lyricsVersion += 1
                            }
                            .help("Append a [\(section)] marker to the end of the lyrics.")
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(writingLyrics)
                    .help("Append a section marker such as [Chorus] to the lyrics.")
                }
            }
            ModelSettingsSection(backend: backend, title: "Model & decoder", showsSettingsLink: true)
            RunSection(
                backend: backend, remote: remote, settings: settings,
                humming: $humming,
                onPickRecording: onPickRecording
            )
            PromptLibrarySection(settings: settings, lyricsVersion: $lyricsVersion)
            PresetsSection(settings: settings)
        }
        .formStyle(.grouped)
        .disclosureGroupStyle(LargeDisclosureGroupStyle())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ActionBar(backend: backend, naming: naming, onGenerate: onGenerate)
        }
    }
}

private struct RunSection: View {
    @ObservedObject var backend: Backend
    @ObservedObject var remote: RemoteBrowser
    @Bindable var settings: SongSettings
    @Binding var humming: Bool
    let onPickRecording: () -> Void

    // Optional sections start collapsed so the form opens on the writing controls.
    @State private var abcExpanded = false
    @State private var abcSamplingExpanded = false
    @State private var semSamplingExpanded = false

    private var quality: String { settings.qualityMode.hasPrefix("draft") ? "draft" : "full" }

    var body: some View {
        Section("Run") {
            Stepper("Songs per run: \(settings.batch)", value: $settings.batch, in: 1...8)
                .help("How many songs to generate in one run. Each song gets its own seed.")
            Picker("Planning", selection: $settings.cot) { Text("full").tag("full"); Text("melody").tag("melody"); Text("off").tag("off") }.pickerStyle(.segmented)
                .help("How much planning happens before the song tokens. full writes chords and melody; melody writes only melody; off skips planning for speed but cannot be combined with an ABC score.")
            Picker("Quality", selection: $settings.qualityMode) {
                Text("Draft (GPU)").tag("draft-gpu")
                Text("Draft (GPU + Neural Engine)").tag("draft-gpu-ane")
                Text("Full (GPU)").tag("full-gpu")
                Text("Full (GPU + Neural Engine)").tag("full-gpu-ane")
            }
            .help("Draft is a fast 8-step preview you can render at full quality later. Full uses the ODE steps (32 by default) for the final sound. GPU + Neural Engine can be faster across several songs.")
            Text(qualityCaption).font(.caption).foregroundStyle(.secondary)
                .help(qualityCaption)
            HStack {
                Text("ODE steps")
                Slider(value: stepped($settings.odeSteps, 1), in: 4...64)
                TextField("", value: $settings.odeSteps, format: .number.precision(.fractionLength(0)))
                    .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 60).textFieldStyle(.roundedBorder)
            }.disabled(quality != "full")
                .help("Solver steps for a full render. More steps take longer and can add detail; 32 is the default. 12–16 steps are nearly indistinguishable in a blind comparison and take about half the time.")
            HStack(spacing: 6) {
                Text("Quick steps").font(.caption).foregroundStyle(.secondary)
                    .help("Presets for the ODE steps slider.")
                Button("12 · fast") { settings.odeSteps = 12 }.controlSize(.small).help("12 steps: about 0.9998 latent correlation with 32 and roughly half the synthesis time")
                Button("16") { settings.odeSteps = 16 }.controlSize(.small)
                    .help("16 steps: between the 12-step fast setting and the 32-step default.")
                Button("32 · default") { settings.odeSteps = 32 }.controlSize(.small)
                    .help("32 steps: the model's default full-quality setting.")
                Spacer()
            }.disabled(quality != "full")
            HStack {
                Text("Draft steps")
                Slider(value: stepped($settings.draftSteps, 1), in: 1...32)
                TextField("", value: $settings.draftSteps, format: .number.precision(.fractionLength(0)))
                    .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 60).textFieldStyle(.roundedBorder)
            }.disabled(quality != "draft")
                .help("Solver steps for a draft preview. Fewer steps are faster and rougher; 8 is the default.")
            Toggle("Use an iPhone's Neural Engine (YuE Remote app)", isOn: $settings.useRemote)
                .help("Use a paired iPhone running the YuE Remote app to help synthesize songs when one is available.")
            Text(settings.useRemote ? (backend.remoteStatus.isEmpty ? remote.detail : backend.remoteStatus) : "off").font(.caption).foregroundStyle(.secondary)
                .help("Status of the connection between this Mac and the iPhone remote app.")
            Toggle("Instrumental (no vocals)", isOn: $settings.instrumental)
                .help("Generate without singing. Adds no-vocal tags, keeps only section markers from the lyrics and silences the vocal voice in the planned score.")
            if settings.instrumental {
                Text("Adds no-vocal tags, keeps only the section markers of the lyrics, and silences the vocal voice in the planned score before the song is tokenized. Planning is used even if set to off. A supplied ABC score has its vocal voice silenced too.").font(.caption).foregroundStyle(.secondary)
                    .help("Instrumental mode adds no-vocal tags, keeps only section markers, and silences the vocal voice. Planning is used even if set to off.")
            }
            HStack {
                Text("Max length")
                Slider(value: stepped($settings.maxSeconds, 10), in: 30...360)
                TextField("", value: $settings.maxSeconds, format: .number.precision(.fractionLength(0)))
                    .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 60).textFieldStyle(.roundedBorder)
                Text("s").foregroundStyle(.secondary)
            }.help("Upper bound on song length in seconds. The model may finish earlier; it is not a target.")
            HStack {
                TextField("Base seed", value: $settings.seed, format: .number).disabled(settings.randomSeed)
                    .help("Starting number for the song. The same seed and settings give the same result.")
                Toggle("Random", isOn: $settings.randomSeed)
                    .help("Pick a fresh random seed for every run instead of using the base seed.")
            }.help("Seed for reproducible songs. The same seed and settings give the same result; Random picks a new seed each run.")
            Toggle("Override CFG scale", isOn: $settings.cfgScaleEnabled)
                .help("Use a custom classifier-free guidance strength instead of the model default. Higher follows the style and lyrics more strictly, but can sound strained.")
            if settings.cfgScaleEnabled {
                HStack {
                    Text("CFG scale")
                    Slider(value: stepped($settings.cfgScale, 0.05), in: 0...5)
                    TextField("", value: $settings.cfgScale, format: .number)
                        .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 74).textFieldStyle(.roundedBorder)
                }.help("Classifier-free guidance strength. Higher values follow the prompt more strictly; lower values are looser. 1.0 is neutral.")
            }
            DisclosureGroup("ABC score (optional)", isExpanded: $abcExpanded) {
                TextEditor(text: $settings.abc).font(.system(.body, design: .monospaced)).frame(minHeight: 140)
                    .help("Optional ABC music notation for melody, chords and structure. Paste a score, load a file, or create one from a recording or hum.")
                HStack {
                    Text("\(settings.abc.count) chars").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Load ABC…") { loadABCFile() }.buttonStyle(.bordered)
                        .help("Open an ABC score file from disk into the editor.")
                    Button("Save ABC…") { saveABCFile() }.buttonStyle(.bordered)
                        .help("Save the ABC score in the editor to a file.")
                    Button("Insert template") { insertABCTemplate() }.buttonStyle(.bordered)
                        .help("Insert a small empty ABC score template you can edit by hand.")
                    Button("Clear") { settings.abc = ""; settings.abcOpen = false }.buttonStyle(.bordered)
                        .help("Clear the ABC score and turn off 'opening' mode.")
                }
                if !settings.abc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Picker("The score is", selection: $settings.abcOpen) {
                        Text("the whole song").tag(false)
                        Text("an opening the planner continues").tag(true)
                    }
                    .help("Choose whether this score is the complete song or only the opening melody that the planner continues.")
                }
                HStack {
                    Button("Transcribe recording…") { onPickRecording() }
                        .buttonStyle(.bordered)
                        .disabled(!backend.connected || backend.transcribe == .transcribing)
                        .help("Turn a recording into an ABC melody score. SheetSage2 is installed the first time you use it.")
                    Button { humming = true } label: { Label("Hum a melody…", systemImage: "mic") }
                        .buttonStyle(.bordered)
                        .disabled(!backend.connected || backend.transcribe == .transcribing)
                        .help("Record up to 30 seconds of humming or singing and turn it into a melody score.")
                }
                Text("Score tools: load/save/edit ABC, use transcribed or hummed melody as a seed, or paste a full score for conditioning/covers. YuE2 uses ABC scores (melody/chords/structure), not waveform repaint.").font(.caption).foregroundStyle(.secondary)
                    .help("ABC scores fix melody, chords and structure. YuE2 conditions on scores and covers; it does not repaint audio waveforms.")
            }
            .help("Optional ABC score for melody, chords and structure. Load, paste, type, or create one from a recording or hum.")
            DisclosureGroup("Advanced sampling (ABC / planning)", isExpanded: $abcSamplingExpanded) {
                SamplingRow(label: "Temperature", tip: SamplingTips.temperature, value: $settings.abcTemp, range: 0...2, step: 0.01)
                SamplingRow(label: "Top-p", tip: SamplingTips.topP, value: $settings.abcTopP, range: 0.01...1, step: 0.01)
                SamplingRow(label: "Top-k", tip: SamplingTips.topK, value: $settings.abcTopK, range: 1...200, step: 1)
                SamplingRow(label: "Repetition penalty", tip: SamplingTips.repetitionPenalty, value: $settings.abcRep, range: 0.8...2.0, step: 0.005)
                SamplingRow(label: "Penalty window", tip: SamplingTips.penaltyWindow, value: $settings.abcWindow, range: 1...100, step: 1)
                SamplingRow(label: "Min tokens", tip: SamplingTips.minTokens, value: $settings.abcMin, range: 0...4096, step: 1)
                SamplingRow(label: "Max tokens", tip: SamplingTips.maxTokens, value: $settings.abcMax, range: 32...4096, step: 1)
            }
            .help("Controls how the model writes the ABC score during planning. The defaults are tuned for planning; changing these changes structure and melody.")
            DisclosureGroup("Advanced sampling (semantic / song tokens)", isExpanded: $semSamplingExpanded) {
                SamplingRow(label: "Temperature", tip: SamplingTips.temperature, value: $settings.semTemp, range: 0...2, step: 0.01)
                SamplingRow(label: "Top-p", tip: SamplingTips.topP, value: $settings.semTopP, range: 0.01...1, step: 0.01)
                SamplingRow(label: "Top-k", tip: SamplingTips.topK, value: $settings.semTopK, range: 1...300, step: 1)
                SamplingRow(label: "Repetition penalty", tip: SamplingTips.repetitionPenalty, value: $settings.semRep, range: 0.8...2.0, step: 0.005)
                SamplingRow(label: "Penalty window", tip: SamplingTips.penaltyWindow, value: $settings.semWindow, range: 1...100, step: 1)
                SamplingRow(label: "Min tokens", tip: SamplingTips.minTokens, value: $settings.semMin, range: 0...9000, step: 1)
                SamplingRow(label: "Max tokens", tip: SamplingTips.maxTokens, value: $settings.semMax, range: 200...9000, step: 1)
            }
            .help("Controls how the model writes the song tokens, which become the actual music. The defaults are tuned for songs.")
        }
    }

    private func loadABCFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an ABC score file"
        if panel.runModal() == .OK, let url = panel.url, let text = try? String(contentsOf: url, encoding: .utf8) {
            settings.abc = text
        }
    }

    private func saveABCFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "score.abc"
        panel.message = "Save ABC score"
        if panel.runModal() == .OK, let url = panel.url {
            try? settings.abc.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func insertABCTemplate() {
        if settings.abc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            settings.abc = """
X:1
T:New Song
M:4/4
L:1/8
Q:1/4=100
K:C
V:Vocal clef=treble
| z8 | z8 | z8 | z8 |
"""
        } else {
            settings.abc += "\n| z8 | z8 |\n"
        }
    }

    private var qualityCaption: String {
        switch settings.qualityMode {
        case "draft-gpu": return "8 solver steps on the GPU: a quick preview of the same song. Render any draft at full quality from its row."
        case "draft-gpu-ane": return "8 solver steps; the Neural Engine takes songs it can compile (a few seconds the first time a length is seen; cached after that), the GPU the rest."
        case "full-gpu": return "\(Int(settings.odeSteps)) solver steps on the GPU only. Lowest memory: the Neural Engine's weights are never mapped. Best choice on 16 GB Macs."
        default: return "\(Int(settings.odeSteps)) solver steps; the Neural Engine and the GPU work on queued songs together. Long songs can take an hour or more."
        }
    }
}

private struct RightPaneView: View {
    @ObservedObject var backend: Backend
    // Owned at app level so playback controls also work from the menu-bar player.
    @EnvironmentObject private var players: Players
    @Binding var logPanelHeight: Double
    @Binding var logDragStart: Double?
    @Binding var showScore: Song?
    let quality: String
    let engines: String
    let odeSteps: Double
    let onReuse: (Song) -> Void
    let onRerender: (Song) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ResultsPanel(
                backend: backend, players: players,
                showScore: $showScore, quality: quality, engines: engines, odeSteps: odeSteps,
                onReuse: onReuse, onRerender: onRerender
            )
            .frame(minHeight: 200)
            TransportBar(players: players)
            LogSplitter(height: $logPanelHeight, dragStart: $logDragStart)
            LogPanel(log: backend.log)
                .frame(height: max(64, min(logPanelHeight, 600)))
        }
    }
}

private struct ResultsPanel: View {
    @ObservedObject var backend: Backend
    @ObservedObject var players: Players
    @Binding var showScore: Song?
    let quality: String
    let engines: String
    let odeSteps: Double
    let onReuse: (Song) -> Void
    let onRerender: (Song) -> Void

    @State private var query = ""
    @State private var favoritesOnly = false
    @State private var favorites = Set<String>()
    @State private var projects: [String] = []
    @State private var songProjects: [String: String] = [:]
    @State private var selectedProject: String?
    @State private var managingProjects = false
    @State private var setlists: [String] = []
    @State private var setlistPaths: [String: [String]] = [:]
    @State private var managingSetlists = false

    private static let stages: [(Song.Status, String)] = [(.queued, "Queued"), (.planning, "Planning · GPU"), (.tokens, "Tokenizing · GPU"), (.synth, "Synthing"), (.decode, "Rendering · GPU")]

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }
    private func matchesText(_ song: Song) -> Bool {
        guard !trimmedQuery.isEmpty else { return true }
        return song.rowName.localizedCaseInsensitiveContains(trimmedQuery)
            || song.runHeader.localizedCaseInsensitiveContains(trimmedQuery)
            || String(song.seed).contains(trimmedQuery)
    }
    private func matchesProject(_ song: Song) -> Bool {
        guard let selectedProject else { return true }
        return songProjects[song.path] == selectedProject
    }
    private func matches(_ song: Song) -> Bool {
        if favoritesOnly && !favorites.contains(song.path) { return false }
        return matchesProject(song) && matchesText(song)
    }
    private func setlistsContaining(_ path: String) -> Set<String> {
        Set(setlists.filter { setlistPaths[$0]?.contains(path) == true })
    }
    private func playableSongs(in name: String) -> [Song] {
        (setlistPaths[name] ?? []).compactMap { path in
            backend.songs.first { $0.path == path && $0.status == .ready }
        }
    }

    private var runs: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for s in backend.songs where !s.inFlight && matches(s) {
            if !seen.contains(s.run) { seen.insert(s.run); ordered.append(s.run) }
        }
        return ordered
    }

    var body: some View {
        List {
            ForEach(Self.stages, id: \.1) { status, title in
                let inStage = backend.songs.filter { $0.status == status && $0.inFlight && matchesProject($0) && matchesText($0) }
                if !inStage.isEmpty {
                    Section(status == .synth ? "Synthing · " + (inStage.first { !$0.engineLabel.isEmpty }?.engineLabel ?? "Neural Engine / GPU") : title) {
                        ForEach(inStage) { song in
                            SongRow(song: song, backend: backend, players: players, quality: quality, engines: engines, odeSteps: odeSteps, showScore: $showScore, onReuse: onReuse, onRerender: onRerender,
                                   isFavorite: favorites.contains(song.path), onToggleFavorite: toggleFavorite,
                                   projects: projects, project: songProjects[song.path],
                                   onAssignProject: { assign(song, to: $0) },
                                   onManageProjects: { managingProjects = true },
                                   onProjectsChanged: reloadLibraryMetadata,
                                   setlists: setlists, songSetlists: setlistsContaining(song.path),
                                   onToggleSetlist: { toggleSetlist($0, for: song) },
                                   onManageSetlists: { managingSetlists = true })
                        }
                    }
                }
            }
            ForEach(runs, id: \.self) { run in
                Section(backend.songs.first { $0.run == run }?.runHeader ?? run) {
                    ForEach(backend.songs.filter { $0.run == run && !$0.inFlight && matches($0) }) { song in
                        SongRow(song: song, backend: backend, players: players, quality: quality, engines: engines, odeSteps: odeSteps, showScore: $showScore, onReuse: onReuse, onRerender: onRerender,
                               isFavorite: favorites.contains(song.path), onToggleFavorite: toggleFavorite,
                               projects: projects, project: songProjects[song.path],
                               onAssignProject: { assign(song, to: $0) },
                               onManageProjects: { managingProjects = true },
                               onProjectsChanged: reloadLibraryMetadata,
                               setlists: setlists, songSetlists: setlistsContaining(song.path),
                               onToggleSetlist: { toggleSetlist($0, for: song) },
                               onManageSetlists: { managingSetlists = true })
                    }
                }
            }
        }
        .onAppear { reloadLibraryMetadata() }
        .overlay {
            if backend.songs.isEmpty {
                VStack(spacing: 10) {
                    Text("No songs yet").font(.title3).bold()
                    Text("Write a style and some lyrics in the left pane, then press Generate. Finished songs appear here.")
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                    Button("Open songs folder") { NSWorkspace.shared.open(Paths.output) }
                        .padding(.top, 4)
                }
                .padding(24)
            } else if let selectedProject, runs.isEmpty && !backend.songs.contains(where: { $0.inFlight && matchesProject($0) && matchesText($0) }) {
                ContentUnavailableView {
                    Label("No songs in “\(selectedProject)”", systemImage: "folder")
                } description: {
                    Text("Put songs in this project from their ⋯ menu, or create another project folder.")
                } actions: {
                    Button("Show All Songs") { self.selectedProject = nil }
                    Button("Manage Projects…") { managingProjects = true }
                }
            } else if runs.isEmpty && !backend.songs.contains(where: { $0.inFlight && matchesText($0) }) {
                if favoritesOnly && trimmedQuery.isEmpty {
                    ContentUnavailableView {
                        Label("No favorite songs", systemImage: "star")
                    } description: {
                        Text("Add songs to your favorites from their ⋯ menu to find them here.")
                    }
                } else {
                    ContentUnavailableView.search(text: trimmedQuery)
                }
            }
        }
        .safeAreaInset(edge: .top) {
            HStack(spacing: 8) {
                Text("Songs").font(.callout).bold()
                if !backend.songs.isEmpty {
                    Menu {
                        Button("All Songs") { selectedProject = nil }
                        if !projects.isEmpty {
                            Divider()
                            ForEach(projects, id: \.self) { name in
                                let count = backend.songs.filter { songProjects[$0.path] == name }.count
                                Button {
                                    selectedProject = name
                                } label: {
                                    Label("\(name) (\(count))", systemImage: selectedProject == name ? "checkmark" : "folder")
                                }
                            }
                        }
                        Divider()
                        Button("Manage Projects…") { managingProjects = true }
                    } label: {
                        Label(selectedProject ?? "All Songs", systemImage: selectedProject == nil ? "music.note.list" : "folder")
                            .labelStyle(.titleAndIcon)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .controlSize(.small)
                    .help("Filter the song list by project folder, or manage project folders.")
                    TextField("Search songs", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 150)
                        .help("Filter by title, run or seed")
                    Button { favoritesOnly.toggle() } label: {
                        Label("Favorites", systemImage: favoritesOnly ? "star.fill" : "star")
                            .labelStyle(.iconOnly)
                            .font(.callout)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(favoritesOnly ? Color.yellow : Color.secondary)
                    .help(favoritesOnly ? "Showing only favorite songs. Click to show all songs." : "Show only favorite songs.")
                    .accessibilityLabel("Favorites filter")
                    Menu {
                        if setlists.isEmpty {
                            Button("No setlists yet") {}.disabled(true)
                        } else {
                            ForEach(setlists, id: \.self) { name in
                                let songs = playableSongs(in: name)
                                Button("Play “\(name)” (\(songs.count))") {
                                    players.playSetlist(named: name, songs: songs)
                                }
                                .disabled(songs.isEmpty)
                                .help("Play the finished songs in this setlist in order.")
                            }
                            Divider()
                        }
                        Button("Manage Setlists…") { managingSetlists = true }
                            .help("Create, rename or delete setlists, reorder them and choose what plays.")
                    } label: {
                        Label("Setlists", systemImage: "list.number")
                            .labelStyle(.iconOnly)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .controlSize(.small)
                    .help("Play a setlist or manage setlists.")
                    .accessibilityLabel("Setlists")
                }
                Spacer()
                Button("Open songs folder") { NSWorkspace.shared.open(Paths.output) }.font(.callout)
                    .help("Open the folder where finished songs are saved in Finder.")
            }.padding(.horizontal, 8).padding(.vertical, 4).background(.bar)
        }
        .sheet(isPresented: $managingProjects) {
            ProjectsManagerSheet(onChange: reloadProjects)
        }
        .sheet(isPresented: $managingSetlists, onDismiss: reloadSetlists) {
            SetlistsManagerSheet(backend: backend, players: players, onChange: reloadSetlists)
        }
    }

    private func toggleFavorite(_ path: String) {
        if SongFavorites.toggle(path) { favorites.insert(path) } else { favorites.remove(path) }
    }

    private func reloadLibraryMetadata() {
        reloadProjects()
        reloadSetlists()
    }

    private func reloadProjects() {
        favorites = SongFavorites.paths()
        let names = ProjectStore.names()
        projects = names
        songProjects = ProjectStore.assignments()
        if let selectedProject, !names.contains(selectedProject) { self.selectedProject = nil }
    }

    private func reloadSetlists() {
        let names = SetlistStore.names()
        setlists = names
        var map: [String: [String]] = [:]
        for name in names { map[name] = SetlistStore.paths(in: name) }
        setlistPaths = map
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
}

private struct SongRow: View {
    let song: Song
    @ObservedObject var backend: Backend
    @ObservedObject var players: Players
    let quality: String
    let engines: String
    let odeSteps: Double
    @Binding var showScore: Song?
    let onReuse: (Song) -> Void
    let onRerender: (Song) -> Void
    let isFavorite: Bool
    let onToggleFavorite: (String) -> Void
    let projects: [String]
    let project: String?
    let onAssignProject: (String?) -> Void
    let onManageProjects: () -> Void
    let onProjectsChanged: () -> Void
    let setlists: [String]
    let songSetlists: Set<String>
    let onToggleSetlist: (String) -> Void
    let onManageSetlists: () -> Void

    private enum DeleteAlert: Identifiable {
        case confirm
        case failed(String)
        case exportFailed(String)
        var id: String {
            switch self {
            case .confirm: return "confirm"
            case .failed(let message): return "failed-\(message)"
            case .exportFailed(let message): return "export-\(message)"
            }
        }
    }
    private enum RowSheet: Identifiable {
        case prompt(PromptDraft)
        case trim
        var id: String {
            switch self {
            case .prompt(let draft): return "prompt-\(draft.id)"
            case .trim: return "trim"
            }
        }
    }
    @State private var deleteAlert: DeleteAlert?
    @State private var rowSheet: RowSheet?

    /// The one action that matters for this row's state, kept visible next to the overflow menu.
    private var isSynthesizable: Bool {
        song.status == .stalled || (song.status == .failed && FileManager.default.fileExists(atPath: song.directory.appendingPathComponent("semantic.npy").path))
    }
    private var isDraftReady: Bool { song.status == .ready && song.quality == "draft" }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: { players.toggle(song) }) {
                switch song.status {
                case .ready:
                    Image(systemName: players.playing == song.id ? "pause.circle.fill" : "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(players.current?.id == song.id ? Color.accentColor : Color.primary)
                        .frame(width: 26)
                case .stalled:
                    Image(systemName: "doc.text").font(.title3).foregroundStyle(.secondary).frame(width: 26)
                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(.red).frame(width: 26)
                case .queued:
                    Image(systemName: "clock").font(.title3).foregroundStyle(.secondary).frame(width: 26)
                default:
                    ProgressView().controlSize(.small).frame(width: 26)
                }
            }
            .buttonStyle(.plain)
            .disabled(song.status != .ready)
            .help(song.status == .ready ? (players.playing == song.id ? "Pause" : "Play") : song.statusLine)
            .accessibilityLabel(song.status == .ready ? (players.playing == song.id ? "Pause \(song.rowName)" : "Play \(song.rowName)") : song.statusLine)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(song.rowName).font(.body).fontWeight(.semibold).lineLimit(1)
                    if isFavorite {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                            .help("Favorite song")
                    }
                    if let project {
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
                    Spacer(minLength: 0)
                }
                if song.inFlight {
                    StageTrack(progress: song.trackProgress).frame(maxWidth: 360)
                        .help(song.statusLine)
                    Text(song.statusLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help(song.statusLine)
                } else if song.status == .failed {
                    Text(song.statusLine).font(.caption).foregroundStyle(.red).lineLimit(2)
                        .help(song.statusLine)
                } else if song.status == .stalled {
                    Text("Seed \(song.seed) · about \(Int(song.seconds)) s · tokens only").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help("The song tokens are saved but the audio was never synthesized. Press Synthesize to finish it without regenerating the song.")
                } else {
                    Text("Seed \(song.seed) · \(String(format: "%.1f", song.seconds)) s · \(song.runLabel)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help("Seed \(song.seed) · \(String(format: "%.1f", song.seconds)) s long")
                }
            }

            Spacer(minLength: 8)

            if song.inFlight {
                Button("Cancel") { backend.cancel(song) }
                    .buttonStyle(.bordered)
                    .disabled(!backend.connected)
                    .help("Stop this song and remove it from the queue.")
            } else if isSynthesizable {
                Button(quality == "draft" ? "Synthesize draft" : "Synthesize full") {
                    backend.render(song, engine: "auto", quality: quality, engines: engines, odeSteps: quality == "full" ? Int(odeSteps) : nil)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!backend.connected)
                .help("Finish this song from its saved tokens using the current quality and decoder settings.")
            } else if isDraftReady {
                Button("Render full") {
                    players.forget(song)
                    backend.render(song, engine: "auto", quality: "full", engines: engines, odeSteps: Int(odeSteps))
                }
                .buttonStyle(.borderedProminent)
                .disabled(!backend.connected)
                .help("Render this draft at full quality using the same saved song tokens and the current ODE steps and decoder.")
            }

            Menu {
                Button("Reuse settings") { onReuse(song) }
                    .disabled(!song.hasRequest)
                    .help("Copy this song's style, lyrics, seed and score back into the form.")
                Button("Save to prompt library…") { if let draft = song.promptDraft() { rowSheet = .prompt(draft) } }
                    .disabled(!song.hasRequest)
                    .help("Save this song's description, lyrics, planning and instrumental choice as a reusable prompt.")
                if !song.score.isEmpty {
                    Button("Show score") { showScore = song }
                        .help("Open the ABC score this song was built from.")
                }
                Divider()
                Button(isFavorite ? "Remove from favorites" : "Add to favorites") { onToggleFavorite(song.path) }
                    .help(isFavorite ? "Remove this song from your favorites." : "Mark this song as a favorite so you can filter the list to favorites.")
                Menu("Setlists") {
                    if setlists.isEmpty {
                        Button("No setlists yet") {}.disabled(true)
                    } else {
                        ForEach(setlists, id: \.self) { name in
                            Button {
                                onToggleSetlist(name)
                            } label: {
                                Label(name, systemImage: songSetlists.contains(name) ? "checkmark" : "list.number")
                            }
                            .help(songSetlists.contains(name) ? "Remove this song from the setlist." : "Add this song to the setlist.")
                        }
                        Divider()
                    }
                    Button("Manage setlists…") { onManageSetlists() }
                }
                .disabled(song.status != .ready)
                .help("Add this finished song to a listening setlist, or manage setlists.")
                Menu("Move to project") {
                    Button {
                        onAssignProject(nil)
                    } label: {
                        Label("No project", systemImage: project == nil ? "checkmark" : "tray")
                    }
                    if !projects.isEmpty {
                        Divider()
                        ForEach(projects, id: \.self) { name in
                            Button {
                                onAssignProject(name)
                            } label: {
                                Label(name, systemImage: project == name ? "checkmark" : "folder")
                            }
                        }
                    }
                    Divider()
                    Button("Manage projects…") { onManageProjects() }
                }
                .disabled(song.inFlight)
                .help("Group this song in a project folder. Projects are labels and never move or delete audio files.")
                Divider()
                Button("Compare decoders…") { backend.startBakeoff(song) }
                    .disabled(!song.hasLatent || song.status != .ready || !backend.connected)
                    .help("Play this song's saved musical sketch through each available decoder and listen to the difference. Nothing is regenerated.")
                Button("Re-render with another model…") { onRerender(song) }
                    .disabled(!song.hasRequest || song.inFlight || !backend.connected)
                    .help("Generate this song again with the same seed and settings using a different model.")
                Divider()
                Button("Trim song…") { rowSheet = .trim }
                    .disabled(song.status != .ready)
                    .help("Choose where playback and exports start and end without changing the original audio.")
                Divider()
                Button("Export audio (FLAC)…") { exportAudio(song, extension: "flac") }
                    .disabled(song.status != .ready)
                    .help(song.isTrimmed ? "Save the trimmed song's audio as a lossless FLAC file." : "Save a copy of this song's lossless FLAC audio to another folder.")
                Button("Export audio (WAV)…") { exportAudio(song, extension: "wav") }
                    .disabled(song.status != .ready)
                    .help(song.isTrimmed ? "Save the trimmed song's audio as a 16-bit WAV file." : "Save a copy of this song's audio as a 16-bit WAV file.")
                Button("Export score (ABC)…") { exportScore(song) }
                    .disabled(song.score.isEmpty)
                    .help("Save this song's ABC score to a file.")
                Button("Copy lyrics") { copyLyrics(song) }
                    .disabled(!song.hasRequest)
                    .help("Copy this song's saved lyrics to the clipboard.")
                Button("Export lyrics (TXT)…") { exportLyrics(song) }
                    .disabled(!song.hasRequest)
                    .help("Save this song's saved lyrics as a plain text file.")
                Button("Export song package…") { exportPackage(song) }
                    .disabled(song.status != .ready)
                    .help(song.isTrimmed ? "Save a folder with the trimmed audio, saved lyrics when present, ABC score when present, and a small details file." : "Save a folder with the audio, saved lyrics when present, ABC score when present, and a small details file.")
                Divider()
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: song.path)]) }
                    .disabled(song.status != .ready)
                    .help("Show this song's audio file in Finder.")
                Button("Copy path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(song.path, forType: .string)
                }
                .help("Copy this song's full file path to the clipboard.")
                Divider()
                Button("Delete song…", role: .destructive) { deleteAlert = .confirm }
                    .disabled(song.inFlight)
                    .help(song.inFlight ? "Cancel this song before deleting it." : "Move this song's folder (audio, lyrics, score, saved tokens and sketch) to the Trash.")
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More actions: reuse settings, save prompt, score, favorites, setlists, projects, compare decoders, re-render, trim, export, reveal, copy path, delete")
            .accessibilityLabel("More actions for \(song.rowName)")
        }
        .padding(.vertical, 6)
        .alert(item: $deleteAlert) { alert in
            switch alert {
            case .confirm:
                return Alert(
                    title: Text("Move “\(song.rowName)” to the Trash?"),
                    message: Text("Its folder will be moved to the Trash, including the audio, lyrics, score, saved tokens and sketch. You can restore it from the Trash in Finder."),
                    primaryButton: .destructive(Text("Move to Trash")) { delete() },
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
        .sheet(item: $rowSheet) { sheet in
            switch sheet {
            case .prompt(let draft):
                SavePromptSheet(draft: draft) { message in backend.append(message) }
            case .trim:
                TrimSheet(song: song, players: players) { updated in
                    players.applyTrim(updated)
                    backend.rescan()
                }
            }
        }
    }

    private func delete() {
        players.forget(song)
        if let error = backend.delete(song) {
            DispatchQueue.main.async { deleteAlert = .failed(error) }
        } else {
            onProjectsChanged()
        }
    }

    private func exportAudio(_ song: Song, extension ext: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [ext == "wav" ? .wav : (UTType(filenameExtension: "flac") ?? .audio)]
        panel.nameFieldStringValue = SongExport.fileName(song, suffix: "", extension: ext)
        panel.message = ext == "wav" ? "Export audio as 16-bit WAV" : "Export audio as lossless FLAC"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SongExport.exportAudio(song, to: url)
        } catch {
            deleteAlert = .exportFailed("Could not export the audio: \(error.localizedDescription)")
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
            deleteAlert = .exportFailed("Could not export the score: \(error.localizedDescription)")
        }
    }

    private func copyLyrics(_ song: Song) {
        let text = SongExport.lyrics(for: song)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            deleteAlert = .exportFailed("This song has no saved lyrics to copy.")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func exportLyrics(_ song: Song) {
        let text = SongExport.lyrics(for: song)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            deleteAlert = .exportFailed("This song has no saved lyrics to export.")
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
            deleteAlert = .exportFailed("Could not export the lyrics: \(error.localizedDescription)")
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
            deleteAlert = .exportFailed("Could not export the song package: \(error.localizedDescription)")
        }
    }
}

/// Small capsule label used for draft / truncated markers.
struct Tag: View {
    let text: String
    let color: Color
    init(_ text: String, color: Color) { self.text = text; self.color = color }
    var body: some View {
        Text(text)
            .font(.caption2).fontWeight(.medium)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

private struct LogPanel: View {
    @ObservedObject var log: LogStore
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Log").font(.callout).bold(); Spacer()
                Button("Copy all") {
                    let text = log.lines.map { "\($0.time)  \($0.message)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                }.font(.callout)
                    .help("Copy the whole log to the clipboard, for example to paste into a bug report.")
                Button("Clear") { log.lines.removeAll() }.font(.callout)
                    .help("Empty the log panel. This does not stop any song.")
            }.padding(.horizontal, 8).padding(.vertical, 4)
            LogTextView(lines: log.lines)
        }
    }
}

private struct LogSplitter: View {
    @Binding var height: Double
    @Binding var dragStart: Double?
    var body: some View {
        ZStack { Divider() }
            .frame(height: 9)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    let start = dragStart ?? height
                    dragStart = start
                    height = min(600, max(64, start - v.translation.height))
                }
                .onEnded { _ in dragStart = nil })
    }
}

private struct ResizeHandle: View {
    @Binding var height: Double
    @Binding var dragStart: Double?
    let range: ClosedRange<Double>
    var body: some View {
        HStack { Spacer(); Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 44, height: 4); Spacer() }
            .frame(height: 10).contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    let start = dragStart ?? height
                    dragStart = start
                    height = min(range.upperBound, max(range.lowerBound, start + v.translation.height))
                }
                .onEnded { _ in dragStart = nil })
    }
}


private struct PresetsSection: View {
    /// Re-read after loading so the form shows the preset's values immediately.
    let settings: SongSettings
    @AppStorage("presetName") private var presetName = ""
    @State private var presetStatus = ""
    @State private var presets: [String] = []
    @State private var expanded = false

    var body: some View {
        Section {
            DisclosureGroup("Presets", isExpanded: $expanded) {
                HStack {
                    TextField("Preset name", text: $presetName)
                        .textFieldStyle(.roundedBorder)
                        .help("Name to save the current writing and runtime settings under.")
                    Button("Save") { savePreset() }.buttonStyle(.borderedProminent)
                        .help("Save the current style, lyrics, sampling, quality and runtime choices as a preset.")
                }
                HStack {
                    Menu("Load preset") {
                        ForEach(presets, id: \.self) { name in
                            Button(name) { loadPreset(named: name) }
                                .help("Load ‘\(name)’ and replace the current writing settings.")
                        }
                    }
                    .disabled(presets.isEmpty)
                    .help(presets.isEmpty ? "No saved presets yet" : "Load a saved preset")
                    if presets.isEmpty {
                        Text("No saved presets").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                if !presetStatus.isEmpty {
                    Text(presetStatus).font(.caption).foregroundStyle(.secondary)
                }
                Text("Presets save the writing settings (style, lyrics, sampling, quality) and the runtime choices. Stored locally in Application Support.")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Presets are stored on this Mac under Application Support and can be loaded again from the Load preset menu.")
            }
        }
        .onAppear { loadPresetList() }
    }

    private func loadPresetList() {
        presets = PresetStore.names()
    }

    private func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try PresetStore.save(name)
            presetStatus = "Saved preset ‘\(name)’"
            loadPresetList()
        } catch PresetStore.Failure.emptyName {
            presetStatus = "Enter a preset name."
        } catch {
            presetStatus = "Could not save the preset: \(error.localizedDescription)"
        }
    }

    private func loadPreset(named name: String) {
        do {
            try PresetStore.load(name)
            settings.reload()
            presetName = name
            presetStatus = "Loaded preset ‘\(name)’."
            loadPresetList()
        } catch PresetStore.Failure.notFound {
            presetStatus = "Preset not found."
        } catch {
            presetStatus = "Could not load the preset: \(error.localizedDescription)"
        }
    }
}

/// Always-visible Generate / Stop bar. It keeps the primary action reachable however far the
/// form is scrolled, and replaces the old per-stage status list with one concise summary.
private struct ActionBar: View {
    @ObservedObject var backend: Backend
    var naming: Bool
    let onGenerate: () -> Void
    @State private var showQueue = false

    private var active: [Song] { backend.songs.filter { $0.inFlight } }
    /// The song actually working, preferring a running stage over queued ones.
    private var current: Song? {
        backend.songs.first { $0.inFlight && $0.status != .queued } ?? backend.songs.first { $0.inFlight }
    }

    private func summary(_ estimate: RenderETA.Estimate) -> String {
        if !backend.connected { return "Worker not connected" }
        if backend.queuePaused && active.isEmpty { return "Queue paused" }
        if let song = current {
            let pending = active.count
            var text = song.statusLine + (pending > 1 ? " · \(pending) songs" : "")
            if backend.queuePaused { text += " · paused" }
            if estimate.totalSeconds > 30 { text += " · \(RenderETA.label(estimate.totalSeconds)) left" }
            return text
        }
        return "Ready"
    }

    var body: some View {
        let estimate = RenderETA.estimate(songs: backend.songs)
        let summary = summary(estimate)
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Circle()
                    .fill(!backend.connected ? Color.red : (active.isEmpty ? Color.green : Color.accentColor))
                    .frame(width: 8, height: 8)
                Text(summary)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(summary)
                if let fraction = current?.fraction {
                    ProgressView(value: fraction).frame(width: 80)
                        .help("Progress of the current stage for the song that is working now.")
                }
                Spacer(minLength: 8)
                if !active.isEmpty || backend.queuePaused {
                    Button { backend.toggleQueuePause() } label: {
                        Image(systemName: backend.queuePaused ? "play.circle" : "pause.circle")
                    }
                    .disabled(!backend.connected)
                    .help(backend.queuePaused ? "Resume the held queue." : "Pause the queue at the next safe step. Running songs hold between tokens, solver steps or decoder tiles.")
                    .accessibilityLabel(backend.queuePaused ? "Resume queue" : "Pause queue")
                }
                if !active.isEmpty {
                    Button { showQueue = true } label: {
                        Label("\(active.count)", systemImage: "list.bullet")
                    }
                    .help("Open the queue: reorder waiting songs, see estimates, cancel one song, pause or resume.")
                    .accessibilityLabel("Open queue, \(active.count) songs")
                }
                Button("Stop all") { backend.stop() }
                    .disabled(!backend.busy && !backend.queuePaused)
                    .help("Cancel the current song and clear the queue")
                Button(action: onGenerate) {
                    Label(naming ? "Choosing a title…" : backend.busy ? "Add to queue" : "Generate",
                          systemImage: backend.busy ? "plus" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!backend.connected || naming)
                .help("Add a new song with the current settings. If the worker is busy, it waits its turn in the queue.")
            }
            .controlSize(.large)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .sheet(isPresented: $showQueue) { QueueSheet(backend: backend) }
    }
}
private struct SamplingRow: View {
    let label: String
    let tip: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var body: some View {
        HStack {
            Text(label).frame(width: 152, alignment: .leading)
            Slider(value: stepped($value, step), in: range)
                .accessibilityLabel(label)
                .accessibilityValue(Text(value, format: .number))
            TextField("", value: $value, format: .number)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 84, alignment: .trailing)
                .textFieldStyle(.roundedBorder)
        }.padding(.vertical, 3).help(tip)
    }
}
