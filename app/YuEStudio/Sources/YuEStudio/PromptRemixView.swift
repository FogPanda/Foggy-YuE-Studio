import SwiftUI

/// Mix the description from one prompt with the lyrics from another before applying it to the form.
struct PromptRemixSheet: View {
    @Environment(\.dismiss) private var dismiss
    let sources: [PromptSource]
    let onApply: (PromptDraft) -> Void

    @State private var styleID: String
    @State private var lyricsID: String
    @State private var name: String
    @State private var nameEdited = false
    @State private var cot: String
    @State private var instrumental: Bool

    init(sources: [PromptSource], onApply: @escaping (PromptDraft) -> Void) {
        self.sources = sources
        self.onApply = onApply
        let saved = sources.filter { !$0.isCurrent }
        let fallback = PromptSource(id: "empty", name: "Empty", style: "", lyrics: "", cot: "full", instrumental: false)
        let defaultStyle: PromptSource
        let defaultLyrics: PromptSource
        if let first = saved.first {
            defaultStyle = first
            defaultLyrics = saved.count > 1 ? saved[1] : first
        } else if let current = sources.first {
            defaultStyle = current
            defaultLyrics = current
        } else {
            defaultStyle = fallback
            defaultLyrics = fallback
        }
        _styleID = State(initialValue: defaultStyle.id)
        _lyricsID = State(initialValue: defaultLyrics.id)
        _name = State(initialValue: PromptRemixer.suggestedName(style: defaultStyle, lyrics: defaultLyrics))
        _cot = State(initialValue: defaultStyle.cot)
        _instrumental = State(initialValue: defaultStyle.instrumental)
    }

    private var styleSource: PromptSource {
        sources.first { $0.id == styleID } ?? sources.first
            ?? PromptSource(id: "empty", name: "Empty", style: "", lyrics: "", cot: "full", instrumental: false)
    }

    private var lyricsSource: PromptSource {
        sources.first { $0.id == lyricsID } ?? sources.first
            ?? PromptSource(id: "empty", name: "Empty", style: "", lyrics: "", cot: "full", instrumental: false)
    }

    private var remix: PromptDraft {
        PromptRemixer.combine(style: styleSource, lyrics: lyricsSource,
                              name: nameEdited ? name : PromptRemixer.suggestedName(style: styleSource, lyrics: lyricsSource),
                              cot: cot, instrumental: instrumental)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remix prompt").font(.title3).bold()
            Text("Take the description from one source and the lyrics from another, then adjust the planning and instrumental choices. Nothing changes until you apply the remix to the form.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Description from").font(.caption).foregroundStyle(.secondary)
                    Picker("Description from", selection: $styleID) {
                        ForEach(sources) { source in
                            Text(source.name).tag(source.id)
                        }
                    }
                    .labelsHidden()
                    .help("Choose which prompt supplies the style description.")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Lyrics from").font(.caption).foregroundStyle(.secondary)
                    Picker("Lyrics from", selection: $lyricsID) {
                        ForEach(sources) { source in
                            Text(source.name).tag(source.id)
                        }
                    }
                    .labelsHidden()
                    .help("Choose which prompt supplies the lyrics.")
                }
                Button("Swap") { swapSources() }
                    .padding(.top, 16)
                    .help("Swap the description and lyrics sources.")
            }
            TextField("Prompt name", text: Binding(get: { name }, set: { name = $0; nameEdited = true }))
                .textFieldStyle(.roundedBorder)
                .help("A name for this remix. Saving with an existing name replaces that prompt.")
            HStack(spacing: 16) {
                Picker("Planning", selection: $cot) {
                    Text("full").tag("full")
                    Text("melody").tag("melody")
                    Text("off").tag("off")
                }
                .pickerStyle(.segmented)
                .help("The planning choice to use with this remix.")
                Toggle("Instrumental", isOn: $instrumental)
                    .help("Generate this remix without vocals.")
            }
            Text("Preview").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(remix.style.isEmpty ? "No description" : remix.style)
                        .font(.callout)
                    Divider()
                    Text(remix.lyrics.isEmpty ? "No lyrics" : remix.lyrics)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .frame(minHeight: 180)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
            Spacer(minLength: 0)
            HStack {
                Text("\(remix.style.count) description chars · \(LyricsHelper.stats(remix.lyrics).summary)")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply remix") {
                    onApply(remix)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .help("Put this remix into the writing form. You can save it to the prompt library from there.")
            }
        }
        .padding(20)
        .frame(width: 620, height: 560)
        .onChange(of: styleID) { _, _ in refreshSuggestedName() }
        .onChange(of: lyricsID) { _, _ in refreshSuggestedName() }
    }

    private func swapSources() {
        let oldStyle = styleID
        styleID = lyricsID
        lyricsID = oldStyle
    }

    private func refreshSuggestedName() {
        guard !nameEdited else { return }
        name = PromptRemixer.suggestedName(style: styleSource, lyrics: lyricsSource)
    }
}
