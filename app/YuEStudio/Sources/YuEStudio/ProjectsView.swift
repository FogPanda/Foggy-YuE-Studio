import SwiftUI

/// Manage project folders. Deleting a project only removes the grouping, never its songs.
struct ProjectsManagerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onChange: () -> Void

    @State private var projects: [String] = []
    @State private var assignments: [String: String] = [:]
    @State private var newName = ""
    @State private var renameTarget: String?
    @State private var renameText = ""
    @State private var deleteTarget: String?
    @State private var errorMessage: String?

    private var counts: [String: Int] {
        Dictionary(grouping: assignments.values, by: { $0 }).mapValues(\.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Project folders").font(.title3).bold()
            Text("Projects group songs in the list. They are labels on this Mac — songs stay in their existing folders, and deleting a project never deletes music.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField("New project name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .help("Name a new project folder, such as an album, a mood or a client.")
                Button("Add") { addProject() }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Create this project folder.")
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }
            if projects.isEmpty {
                ContentUnavailableView {
                    Label("No projects yet", systemImage: "folder.badge.plus")
                } description: {
                    Text("Create one above, then put songs in it from a song's ⋯ menu.")
                }
                .frame(maxHeight: .infinity)
            } else {
                List(projects, id: \.self) { project in
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill").foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project).font(.body).fontWeight(.semibold)
                            Text("\(counts[project, default: 0]) song\(counts[project, default: 0] == 1 ? "" : "s")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Rename") {
                            renameTarget = project
                            renameText = project
                        }
                        .help("Rename this project without removing its songs.")
                        Button(role: .destructive) { deleteTarget = project } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Delete this project grouping. Its songs stay in the library.")
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset)
                .frame(minHeight: 200)
            }
            HStack {
                Text("\(projects.count) project\(projects.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 460)
        .onAppear { reload() }
        .alert("Rename project", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Project name", text: $renameText)
            Button("Rename") { commitRename() }.keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) { renameTarget = nil }
        }
        .alert("Delete “\(deleteTarget ?? "")”?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button("Delete Project", role: .destructive) { commitDelete() }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("The project grouping is removed. Songs in it stay in your library and on disk.")
        }
    }

    private func reload() {
        projects = ProjectStore.names()
        assignments = ProjectStore.assignments()
        onChange()
    }

    private func addProject() {
        do {
            _ = try ProjectStore.create(newName)
            newName = ""
            errorMessage = nil
            reload()
        } catch ProjectStore.Failure.emptyName {
            errorMessage = "Enter a project name."
        } catch ProjectStore.Failure.alreadyExists(let name) {
            errorMessage = "A project called ‘\(name)’ already exists."
        } catch {
            errorMessage = "Could not create the project: \(error.localizedDescription)"
        }
    }

    private func commitRename() {
        guard let old = renameTarget else { return }
        do {
            try ProjectStore.rename(old, to: renameText)
            errorMessage = nil
            renameTarget = nil
            reload()
        } catch ProjectStore.Failure.emptyName {
            errorMessage = "Enter a project name."
        } catch ProjectStore.Failure.alreadyExists(let name) {
            errorMessage = "A project called ‘\(name)’ already exists."
        } catch {
            errorMessage = "Could not rename the project: \(error.localizedDescription)"
        }
    }

    private func commitDelete() {
        guard let target = deleteTarget else { return }
        do {
            try ProjectStore.delete(target)
            errorMessage = nil
            deleteTarget = nil
            reload()
        } catch {
            errorMessage = "Could not delete the project: \(error.localizedDescription)"
        }
    }
}
