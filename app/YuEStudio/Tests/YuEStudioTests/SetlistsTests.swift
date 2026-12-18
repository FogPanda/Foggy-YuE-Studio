import XCTest
@testable import YuEStudio

final class SetlistsTests: XCTestCase {
    private var url: URL!

    override func setUpWithError() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SetlistsTests-\(UUID().uuidString)/setlists.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func testMissingFileIsEmpty() {
        XCTAssertTrue(SetlistStore.all(at: url).isEmpty)
        XCTAssertEqual(SetlistStore.names(at: url), [])
        XCTAssertEqual(SetlistStore.paths(in: "Anything", at: url), [])
    }

    func testCreateSortsNamesAndRejectsDuplicates() throws {
        try SetlistStore.create("  Evening  ", at: url)
        try SetlistStore.create("Album", at: url)
        XCTAssertEqual(SetlistStore.names(at: url), ["Album", "Evening"])
        XCTAssertThrowsError(try SetlistStore.create("evening", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .alreadyExists("Evening"))
        }
        XCTAssertThrowsError(try SetlistStore.create("   ", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .emptyName)
        }
    }

    func testAddPreservesOrderIgnoresDuplicatesAndRemoveKeepsOthers() throws {
        try SetlistStore.create("Show", at: url)
        try SetlistStore.add("/songs/two.flac", to: "Show", at: url)
        try SetlistStore.add("/songs/one.flac", to: "Show", at: url)
        try SetlistStore.add("/songs/two.flac", to: "Show", at: url)
        XCTAssertEqual(SetlistStore.paths(in: "Show", at: url), ["/songs/two.flac", "/songs/one.flac"])

        try SetlistStore.remove("/songs/two.flac", from: "Show", at: url)
        XCTAssertEqual(SetlistStore.paths(in: "Show", at: url), ["/songs/one.flac"])
    }

    func testMissingSetlistThrowsWhenAddingRemovingOrReordering() {
        XCTAssertThrowsError(try SetlistStore.add("/songs/a.flac", to: "Missing", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .notFound("Missing"))
        }
        XCTAssertThrowsError(try SetlistStore.remove("/songs/a.flac", from: "Missing", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .notFound("Missing"))
        }
        XCTAssertThrowsError(try SetlistStore.setPaths(["/songs/a.flac"], in: "Missing", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .notFound("Missing"))
        }
    }

    func testSetPathsReordersAndDeduplicates() throws {
        try SetlistStore.create("Show", at: url)
        try SetlistStore.add("/songs/a.flac", to: "Show", at: url)
        try SetlistStore.add("/songs/b.flac", to: "Show", at: url)
        try SetlistStore.setPaths(["/songs/b.flac", "/songs/a.flac", "/songs/b.flac", ""], in: "Show", at: url)
        XCTAssertEqual(SetlistStore.paths(in: "Show", at: url), ["/songs/b.flac", "/songs/a.flac"])
    }

    func testRenameKeepsSongOrderAndDeletingKeepsNoSongs() throws {
        try SetlistStore.create("Old", at: url)
        try SetlistStore.add("/songs/a.flac", to: "Old", at: url)
        try SetlistStore.add("/songs/b.flac", to: "Old", at: url)
        try SetlistStore.rename("Old", to: "New", at: url)
        XCTAssertEqual(SetlistStore.names(at: url), ["New"])
        XCTAssertEqual(SetlistStore.paths(in: "New", at: url), ["/songs/a.flac", "/songs/b.flac"])

        try SetlistStore.delete("New", at: url)
        XCTAssertTrue(SetlistStore.names(at: url).isEmpty)
    }

    func testCaseOnlyRenameAndClashRules() throws {
        try SetlistStore.create("demo", at: url)
        try SetlistStore.create("Other", at: url)
        try SetlistStore.add("/songs/one.flac", to: "demo", at: url)
        try SetlistStore.rename("demo", to: "Demo", at: url)
        XCTAssertEqual(SetlistStore.paths(in: "Demo", at: url), ["/songs/one.flac"])
        XCTAssertThrowsError(try SetlistStore.rename("Demo", to: "other", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .alreadyExists("Other"))
        }
        XCTAssertThrowsError(try SetlistStore.rename("Missing", to: "Name", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .notFound("Missing"))
        }
        XCTAssertThrowsError(try SetlistStore.rename("Demo", to: "  ", at: url)) { error in
            XCTAssertEqual(error as? SetlistStore.Failure, .emptyName)
        }
    }

    func testRemoveSongCleansEverySetlistWithoutDeletingEmptyOnes() throws {
        try SetlistStore.create("One", at: url)
        try SetlistStore.create("Two", at: url)
        try SetlistStore.add("/songs/a.flac", to: "One", at: url)
        try SetlistStore.add("/songs/b.flac", to: "One", at: url)
        try SetlistStore.add("/songs/a.flac", to: "Two", at: url)
        SetlistStore.removeSong("/songs/a.flac", at: url)
        XCTAssertEqual(SetlistStore.names(at: url), ["One", "Two"])
        XCTAssertEqual(SetlistStore.paths(in: "One", at: url), ["/songs/b.flac"])
        XCTAssertEqual(SetlistStore.paths(in: "Two", at: url), [])
    }

    func testUnreadableFileIsTreatedAsEmpty() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(SetlistStore.all(at: url).isEmpty)
    }
}
