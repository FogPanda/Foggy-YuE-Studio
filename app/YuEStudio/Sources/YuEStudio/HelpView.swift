import SwiftUI

/// The guide opened from the Help menu: every knob and setting explained in plain language.
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection: String
    @State private var query = ""
    @AppStorage(FoggyPreferences.visibleKey) private var showFoggy = true

    init(topic: String = "writing") {
        _selection = State(initialValue: HelpGuide.topic(id: topic)?.id ?? "writing")
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Topics and entries matching the search, or empty when not searching.
    private var results: [(topic: HelpTopic, entries: [HelpEntry])] {
        let q = trimmedQuery
        guard !q.isEmpty else { return [] }
        return HelpGuide.topics.compactMap { topic in
            let entries = topic.entries.filter {
                $0.name.lowercased().contains(q) || $0.text.lowercased().contains(q)
            }
            if entries.isEmpty && !topic.title.lowercased().contains(q) { return nil }
            return (topic, entries)
        }
    }

    private var selectedTopic: HelpTopic? {
        HelpGuide.topic(id: selection) ?? HelpGuide.topics.first
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if trimmedQuery.isEmpty {
                    topicBody
                } else {
                    resultsBody
                }
                HStack {
                    Spacer()
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 840, height: 620)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Guide").font(.headline)
            TextField("Search settings", text: $query)
                .textFieldStyle(.roundedBorder)
                .help("Type a setting name or a few words to search every page of the guide.")
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(HelpGuide.topics) { topic in
                        Button {
                            selection = topic.id
                            query = ""
                        } label: {
                            Label(topic.title, systemImage: topic.icon)
                                .font(.callout)
                                .foregroundStyle(selection == topic.id && trimmedQuery.isEmpty ? Color.accentColor : Color.primary)
                                .padding(.horizontal, 8).padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(selection == topic.id && trimmedQuery.isEmpty ? Color.accentColor.opacity(0.12) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .help(topic.intro)
                    }
                }
            }
            Spacer(minLength: 0)
            if showFoggy {
                VStack(spacing: 2) {
                    MascotView(size: 96)
                    Text("Foggy").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Foggy the panda mascot")
                .contextMenu {
                    Button("Hide Foggy") { showFoggy = false }
                        .help("Hide the panda mascot. Bring him back in Settings ▸ Appearance.")
                }
            }
        }
        .padding(14)
        .frame(width: 210)
    }

    @ViewBuilder private var topicBody: some View {
        if let topic = selectedTopic {
            Text(topic.title).font(.title3).bold()
            Text(topic.intro)
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(topic.entries) { entry in
                        entryView(entry)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 6)
            }
        }
    }

    @ViewBuilder private var resultsBody: some View {
        if results.isEmpty {
            Text("No settings match “\(query)”.").font(.callout).foregroundStyle(.secondary)
            Spacer()
        } else {
            Text("Search results").font(.title3).bold()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(results.indices, id: \.self) { index in
                        let result = results[index]
                        VStack(alignment: .leading, spacing: 8) {
                            Label(result.topic.title, systemImage: result.topic.icon)
                                .font(.callout).bold()
                            ForEach(result.entries) { entry in
                                entryView(entry)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 6)
            }
        }
    }

    private func entryView(_ entry: HelpEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.name).font(.callout).fontWeight(.semibold)
            Text(entry.text)
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}
