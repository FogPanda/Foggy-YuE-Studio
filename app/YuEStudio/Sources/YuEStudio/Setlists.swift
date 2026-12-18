import Foundation

/// Named, ordered lists of song audio paths for listening.
///
/// Setlists are metadata only and live in Application Support as JSON. They never move or copy
/// audio files, and deleting a setlist or removing a song from one never deletes music.
enum SetlistStore {
    enum Failure: Error, Equatable {
        case emptyName
        case alreadyExists(String)
        case notFound(String)
    }

    static var defaultURL: URL { Paths.support.appendingPathComponent("setlists.json") }

    /// Every setlist and its ordered audio paths. A missing or unreadable file is empty.
    static func all(at url: URL = defaultURL) -> [String: [String]] {
        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [String]] else { return [:] }
        var clean: [String: [String]] = [:]
        for (name, paths) in raw {
            let trimmed = normalizeName(name)
            guard !trimmed.isEmpty else { continue }
            clean[trimmed] = dedupe(paths)
        }
        return clean
    }

    /// Setlist names in alphabetical order.
    static func names(at url: URL = defaultURL) -> [String] {
        all(at: url).keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// One setlist's songs, in playback order.
    static func paths(in rawName: String, at url: URL = defaultURL) -> [String] {
        let all = all(at: url)
        guard let key = findKey(in: all, name: rawName) else { return [] }
        return all[key] ?? []
    }

    /// Create an empty setlist. Names are unique without regard to case.
    @discardableResult
    static func create(_ rawName: String, at url: URL = defaultURL) throws -> String {
        let name = normalizeName(rawName)
        guard !name.isEmpty else { throw Failure.emptyName }
        var setlists = all(at: url)
        if let existing = setlists.keys.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            throw Failure.alreadyExists(existing)
        }
        setlists[name] = []
        try write(setlists, to: url)
        return name
    }

    /// Rename a setlist while keeping its songs and their order.
    static func rename(_ rawOld: String, to rawNew: String, at url: URL = defaultURL) throws {
        let oldName = normalizeName(rawOld)
        let newName = normalizeName(rawNew)
        guard !newName.isEmpty else { throw Failure.emptyName }
        var setlists = all(at: url)
        guard let key = findKey(in: setlists, name: oldName) else {
            throw Failure.notFound(oldName)
        }
        if key.caseInsensitiveCompare(newName) != .orderedSame,
           let existing = setlists.keys.first(where: { $0.caseInsensitiveCompare(newName) == .orderedSame }) {
            throw Failure.alreadyExists(existing)
        }
        let paths = setlists.removeValue(forKey: key) ?? []
        setlists[newName] = paths
        try write(setlists, to: url)
    }

    /// Remove a setlist grouping. Songs and their files are untouched.
    static func delete(_ rawName: String, at url: URL = defaultURL) throws {
        let name = normalizeName(rawName)
        var setlists = all(at: url)
        guard let key = findKey(in: setlists, name: name) else {
            throw Failure.notFound(name)
        }
        setlists.removeValue(forKey: key)
        try write(setlists, to: url)
    }

    /// Append a song to a setlist if it is not already there.
    static func add(_ songPath: String, to rawName: String, at url: URL = defaultURL) throws {
        var setlists = all(at: url)
        guard let key = findKey(in: setlists, name: rawName) else {
            throw Failure.notFound(normalizeName(rawName))
        }
        var paths = setlists[key] ?? []
        guard !paths.contains(songPath) else { return }
        paths.append(songPath)
        setlists[key] = paths
        try write(setlists, to: url)
    }

    /// Remove one song from a setlist, keeping the others in order.
    static func remove(_ songPath: String, from rawName: String, at url: URL = defaultURL) throws {
        var setlists = all(at: url)
        guard let key = findKey(in: setlists, name: rawName) else {
            throw Failure.notFound(normalizeName(rawName))
        }
        let old = setlists[key] ?? []
        let next = old.filter { $0 != songPath }
        guard next.count != old.count else { return }
        setlists[key] = next
        try write(setlists, to: url)
    }

    /// Replace a setlist's order (used when moving songs up or down in the manager).
    static func setPaths(_ paths: [String], in rawName: String, at url: URL = defaultURL) throws {
        var setlists = all(at: url)
        guard let key = findKey(in: setlists, name: rawName) else {
            throw Failure.notFound(normalizeName(rawName))
        }
        setlists[key] = dedupe(paths)
        try write(setlists, to: url)
    }

    /// Remove a deleted song from every setlist without disturbing empty setlists.
    static func removeSong(_ songPath: String, at url: URL = defaultURL) {
        var setlists = all(at: url)
        var changed = false
        for key in Array(setlists.keys) {
            let old = setlists[key] ?? []
            let filtered = old.filter { $0 != songPath }
            if filtered.count != old.count {
                setlists[key] = filtered
                changed = true
            }
        }
        if changed { try? write(setlists, to: url) }
    }

    private static func normalizeName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func findKey(in setlists: [String: [String]], name rawName: String) -> String? {
        let name = normalizeName(rawName)
        return setlists.keys.first { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    private static func dedupe(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func write(_ setlists: [String: [String]], to url: URL) throws {
        let clean = setlists.mapValues(dedupe)
        let data = try JSONSerialization.data(withJSONObject: clean, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
