import Foundation

/// Project folders are lightweight groups of songs stored by audio path. They are metadata only:
/// moving a song into a project never moves or copies its folder on disk, and deleting a project
/// never deletes any songs.
enum ProjectStore {
    enum Failure: Error, Equatable {
        case emptyName
        case alreadyExists(String)
        case notFound(String)
    }

    static var defaultURL: URL { Paths.support.appendingPathComponent("projects.json") }

    /// Every project and its assigned audio paths, sorted. A missing or unreadable file is empty.
    static func all(at url: URL = defaultURL) -> [String: [String]] {
        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [String]] else { return [:] }
        var clean: [String: [String]] = [:]
        for (name, paths) in raw {
            let trimmed = normalizeName(name)
            guard !trimmed.isEmpty else { continue }
            clean[trimmed] = Array(Set(paths)).sorted()
        }
        return clean
    }

    /// Project names in alphabetical order.
    static func names(at url: URL = defaultURL) -> [String] {
        all(at: url).keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// One lookup table from song audio path to project name.
    static func assignments(at url: URL = defaultURL) -> [String: String] {
        var result: [String: String] = [:]
        for (name, paths) in all(at: url) {
            for path in paths { result[path] = name }
        }
        return result
    }

    static func paths(in project: String, at url: URL = defaultURL) -> [String] {
        all(at: url)[project] ?? []
    }

    /// Create an empty project. Names are unique without regard to case.
    @discardableResult
    static func create(_ rawName: String, at url: URL = defaultURL) throws -> String {
        let name = normalizeName(rawName)
        guard !name.isEmpty else { throw Failure.emptyName }
        var projects = all(at: url)
        if let existing = projects.keys.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            throw Failure.alreadyExists(existing)
        }
        projects[name] = []
        try write(projects, to: url)
        return name
    }

    /// Rename a project while keeping its song assignments. Only a case change is allowed to
    /// reuse the same name.
    static func rename(_ rawOld: String, to rawNew: String, at url: URL = defaultURL) throws {
        let oldName = normalizeName(rawOld)
        let newName = normalizeName(rawNew)
        guard !newName.isEmpty else { throw Failure.emptyName }
        var projects = all(at: url)
        guard let key = projects.keys.first(where: { $0.caseInsensitiveCompare(oldName) == .orderedSame }) else {
            throw Failure.notFound(oldName)
        }
        if key.caseInsensitiveCompare(newName) != .orderedSame,
           let existing = projects.keys.first(where: { $0.caseInsensitiveCompare(newName) == .orderedSame }) {
            throw Failure.alreadyExists(existing)
        }
        let paths = projects.removeValue(forKey: key) ?? []
        projects[newName] = paths
        try write(projects, to: url)
    }

    /// Remove a project grouping. Songs and their files are untouched.
    static func delete(_ rawName: String, at url: URL = defaultURL) throws {
        let name = normalizeName(rawName)
        var projects = all(at: url)
        guard let key = projects.keys.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw Failure.notFound(name)
        }
        projects.removeValue(forKey: key)
        try write(projects, to: url)
    }

    /// Put a song in exactly one project, or remove it from every project when `project` is nil.
    static func assign(_ songPath: String, to project: String?, at url: URL = defaultURL) throws {
        var projects = all(at: url)
        for key in Array(projects.keys) {
            projects[key] = (projects[key] ?? []).filter { $0 != songPath }
        }
        if let project {
            let name = normalizeName(project)
            if !name.isEmpty {
                guard let key = projects.keys.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
                    throw Failure.notFound(name)
                }
                projects[key, default: []].append(songPath)
            }
        }
        for key in Array(projects.keys) {
            projects[key] = Array(Set(projects[key] ?? [])).sorted()
        }
        try write(projects, to: url)
    }

    /// Remove a deleted song from any project without disturbing the project itself.
    static func removeSong(_ songPath: String, at url: URL = defaultURL) {
        var projects = all(at: url)
        var changed = false
        for key in Array(projects.keys) {
            let old = projects[key] ?? []
            let filtered = old.filter { $0 != songPath }
            if filtered.count != old.count {
                projects[key] = filtered
                changed = true
            }
        }
        if changed { try? write(projects, to: url) }
    }

    private static func normalizeName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func write(_ projects: [String: [String]], to url: URL) throws {
        let sorted = projects.mapValues { Array(Set($0)).sorted() }
        let data = try JSONSerialization.data(withJSONObject: sorted, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
