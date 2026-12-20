import XCTest
@testable import YuEStudio

final class WorkbenchTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkbenchTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: directory.appendingPathComponent("request.json"))
        try Data("latent".utf8).write(to: directory.appendingPathComponent("latent.npy"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeSong(status: Song.Status = .ready, quality: String = "full",
                          score: String = "X:1\nT:Test\nK:C\n", seed: Int = 42,
                          title: String = "Neon Night", index: Int = 1) -> Song {
        Song(run: "20261219-120000", index: index,
             path: directory.appendingPathComponent("audio.flac").path,
             score: score, seconds: 90, seed: seed, truncated: false, status: status,
             quality: quality, title: title)
    }

    func testFilterMatchesTitleRunAndSeed() {
        let song = makeSong()
        XCTAssertTrue(WorkbenchFilter.matches(song, query: "neon"))
        XCTAssertTrue(WorkbenchFilter.matches(song, query: "20261219"))
        XCTAssertTrue(WorkbenchFilter.matches(song, query: "42"))
        XCTAssertTrue(WorkbenchFilter.matches(song, query: "   "))
        XCTAssertFalse(WorkbenchFilter.matches(song, query: "piano"))

        let other = makeSong(seed: 7, title: "Quiet Road", index: 2)
        XCTAssertEqual(WorkbenchFilter.filtered([song, other], query: "quiet").map(\.rowName), ["Quiet Road · song 2"])
        XCTAssertEqual(WorkbenchFilter.filtered([song, other], query: "").count, 2)
    }

    func testSelectionKeepsVisibleSongAndFallsBackToFirstMatch() {
        let first = makeSong(seed: 1, title: "First", index: 1)
        let second = makeSong(seed: 2, title: "Second", index: 2)

        XCTAssertEqual(WorkbenchFilter.resolvedSelection(current: second.path, filtered: [first, second]), second.path)
        XCTAssertEqual(WorkbenchFilter.resolvedSelection(current: second.path, filtered: [first]), first.path)
        XCTAssertNil(WorkbenchFilter.resolvedSelection(current: first.path, filtered: []))
        XCTAssertEqual(WorkbenchFilter.resolvedSelection(current: nil, filtered: [first, second]), first.path)
    }

    func testReadySongEnablesEveryMenuAction() {
        let song = makeSong()
        let on = WorkbenchAvailability(song: song, connected: true)

        XCTAssertTrue(on.isReady)
        XCTAssertFalse(on.isDraftReady)
        XCTAssertFalse(on.isSynthesizable)
        XCTAssertFalse(on.isInFlight)
        XCTAssertFalse(on.canCancel)
        XCTAssertFalse(on.canSynthesize)
        XCTAssertFalse(on.canRenderFull)
        XCTAssertTrue(on.canReuse)
        XCTAssertTrue(on.canSavePrompt)
        XCTAssertTrue(on.canShowScore)
        XCTAssertTrue(on.canCompareDecoders)
        XCTAssertTrue(on.canRerender)
        XCTAssertTrue(on.canTrim)
        XCTAssertTrue(on.canExportAudio)
        XCTAssertTrue(on.canCopyLyrics)
        XCTAssertTrue(on.canExportLyrics)
        XCTAssertTrue(on.canExportPackage)
        XCTAssertTrue(on.canReveal)
        XCTAssertTrue(on.canChooseSetlist)
        XCTAssertTrue(on.canMoveProject)
        XCTAssertTrue(on.canDelete)
    }

    func testDraftRenderAndConnectedOnlyActions() {
        let draft = makeSong(quality: "draft")
        let online = WorkbenchAvailability(song: draft, connected: true)
        XCTAssertTrue(online.isReady)
        XCTAssertTrue(online.isDraftReady)
        XCTAssertTrue(online.canRenderFull)

        let offline = WorkbenchAvailability(song: draft, connected: false)
        XCTAssertTrue(offline.isReady)
        XCTAssertTrue(offline.canTrim)
        XCTAssertFalse(offline.canRenderFull)
        XCTAssertFalse(offline.canCompareDecoders)
        XCTAssertFalse(offline.canRerender)

        let noScore = makeSong(score: "")
        XCTAssertFalse(WorkbenchAvailability(song: noScore, connected: true).canShowScore)
    }

    func testInFlightSongCanOnlyBeCancelledAndNotDeleted() {
        let song = makeSong(status: .synth)
        let online = WorkbenchAvailability(song: song, connected: true)
        XCTAssertTrue(online.isInFlight)
        XCTAssertTrue(online.canCancel)
        XCTAssertFalse(online.isReady)
        XCTAssertFalse(online.canRerender)
        XCTAssertFalse(online.canTrim)
        XCTAssertFalse(online.canExportAudio)
        XCTAssertFalse(online.canChooseSetlist)
        XCTAssertFalse(online.canMoveProject)
        XCTAssertFalse(online.canDelete)

        XCTAssertFalse(WorkbenchAvailability(song: song, connected: false).canCancel)
    }

    func testStalledAndFailedSongsWithTokensCanBeSynthesized() throws {
        try Data("tokens".utf8).write(to: directory.appendingPathComponent("semantic.npy"))
        let stalled = makeSong(status: .stalled)
        let online = WorkbenchAvailability(song: stalled, connected: true)
        XCTAssertTrue(online.isSynthesizable)
        XCTAssertTrue(online.canSynthesize)
        XCTAssertTrue(online.canDelete)
        XCTAssertFalse(online.canTrim)
        XCTAssertFalse(WorkbenchAvailability(song: stalled, connected: false).canSynthesize)

        let failed = makeSong(status: .failed)
        XCTAssertTrue(WorkbenchAvailability(song: failed, connected: true).isSynthesizable)

        let failedWithoutTokens = WorkbenchAvailability(song: failed, connected: true) { _ in false }
        XCTAssertFalse(failedWithoutTokens.isSynthesizable)
        XCTAssertFalse(failedWithoutTokens.canSynthesize)
    }
}
