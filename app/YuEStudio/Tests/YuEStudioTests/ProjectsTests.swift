import XCTest
@testable import YuEStudio

final class ProjectsTests: XCTestCase {
    private var url: URL!

    override func setUpWithError() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ProjectsTests-\(UUID().uuidString)/projects.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func testMissingFileIsEmpty() {
        XCTAssertTrue(ProjectStore.all(at: url).isEmpty)
        XCTAssertEqual(ProjectStore.names(at: url), [])
        XCTAssertTrue(ProjectStore.assignments(at: url).isEmpty)
    }

    func testCreateSortsNamesAndRejectsDuplicates() throws {
        try ProjectStore.create("  Solo  ", at: url)
        try ProjectStore.create("Album", at: url)
        XCTAssertEqual(ProjectStore.names(at: url), ["Album", "Solo"])
        XCTAssertThrowsError(try ProjectStore.create("solo", at: url)) { error in
            XCTAssertEqual(error as? ProjectStore.Failure, .alreadyExists("Solo"))
        }
        XCTAssertThrowsError(try ProjectStore.create("   ", at: url)) { error in
            XCTAssertEqual(error as? ProjectStore.Failure, .emptyName)
        }
    }

    func testAssignMovesSongBetweenProjectsAndRemovesIt() throws {
        try ProjectStore.create("One", at: url)
        try ProjectStore.create("Two", at: url)
        let song = "/outputs/run/song1/audio.flac"

        try ProjectStore.assign(song, to: "One", at: url)
        XCTAssertEqual(ProjectStore.assignments(at: url), [song: "One"])
        XCTAssertEqual(ProjectStore.paths(in: "One", at: url), [song])
        XCTAssertEqual(ProjectStore.project(for: song, at: url), "One")

        try ProjectStore.assign(song, to: "Two", at: url)
        XCTAssertEqual(ProjectStore.paths(in: "One", at: url), [])
        XCTAssertEqual(ProjectStore.paths(in: "Two", at: url), [song])
        XCTAssertEqual(ProjectStore.project(for: song, at: url), "Two")

        try ProjectStore.assign(song, to: nil, at: url)
        XCTAssertTrue(ProjectStore.assignments(at: url).isEmpty)
        XCTAssertNil(ProjectStore.project(for: song, at: url))
    }

    func testAssignToUnknownProjectThrows() {
        let song = "/outputs/run/song1/audio.flac"
        XCTAssertThrowsError(try ProjectStore.assign(song, to: "Missing", at: url)) { error in
            XCTAssertEqual(error as? ProjectStore.Failure, .notFound("Missing"))
        }
    }

    func testRenameKeepsSongsAndDeleteOnlyRemovesGrouping() throws {
        try ProjectStore.create("Old", at: url)
        let song = "/outputs/run/song1/audio.flac"
        try ProjectStore.assign(song, to: "Old", at: url)
        try ProjectStore.rename("Old", to: "New", at: url)
        XCTAssertEqual(ProjectStore.names(at: url), ["New"])
        XCTAssertEqual(ProjectStore.paths(in: "New", at: url), [song])

        try ProjectStore.delete("New", at: url)
        XCTAssertTrue(ProjectStore.names(at: url).isEmpty)
        XCTAssertTrue(ProjectStore.assignments(at: url).isEmpty)
    }

    func testCaseOnlyRenameUpdatesProjectCase() throws {
        try ProjectStore.create("demo", at: url)
        try ProjectStore.assign("/songs/one.flac", to: "demo", at: url)
        try ProjectStore.rename("demo", to: "Demo", at: url)
        XCTAssertEqual(ProjectStore.names(at: url), ["Demo"])
        XCTAssertEqual(ProjectStore.paths(in: "Demo", at: url), ["/songs/one.flac"])
    }

    func testRenameRejectsClashAndMissingProject() throws {
        try ProjectStore.create("One", at: url)
        try ProjectStore.create("Two", at: url)
        XCTAssertThrowsError(try ProjectStore.rename("One", to: "two", at: url)) { error in
            XCTAssertEqual(error as? ProjectStore.Failure, .alreadyExists("Two"))
        }
        XCTAssertThrowsError(try ProjectStore.rename("Missing", to: "Three", at: url)) { error in
            XCTAssertEqual(error as? ProjectStore.Failure, .notFound("Missing"))
        }
        XCTAssertThrowsError(try ProjectStore.rename("One", to: "  ", at: url)) { error in
            XCTAssertEqual(error as? ProjectStore.Failure, .emptyName)
        }
    }

    func testRemoveSongKeepsProjectAndPersists() throws {
        try ProjectStore.create("Album", at: url)
        try ProjectStore.assign("/songs/one.flac", to: "Album", at: url)
        try ProjectStore.assign("/songs/two.flac", to: "Album", at: url)
        ProjectStore.removeSong("/songs/one.flac", at: url)
        XCTAssertEqual(ProjectStore.names(at: url), ["Album"])
        XCTAssertEqual(ProjectStore.paths(in: "Album", at: url), ["/songs/two.flac"])
    }

    func testUnreadableFileIsTreatedAsEmpty() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(ProjectStore.all(at: url).isEmpty)
    }
}

private extension ProjectStore {
    static func project(for song: String, at url: URL) -> String? {
        assignments(at: url)[song]
    }
}
