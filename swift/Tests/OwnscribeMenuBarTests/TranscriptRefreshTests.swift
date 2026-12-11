import XCTest
@testable import OwnscribeMenuBar

final class TranscriptRefreshTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("refresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("2026-10-21_1430"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func writeTranscript(modifiedAt date: Date) throws -> URL {
        let url = root.appendingPathComponent("2026-10-21_1430/transcript.md")
        try "# Transcript\n\n[00:00] a\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        return url
    }

    func testTheStoreRecordsWhenTheTranscriptWasLastWritten() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try writeTranscript(modifiedAt: date)

        let meeting = try XCTUnwrap(RecentTranscriptsStore.recentMeetings(in: root).first)

        XCTAssertEqual(meeting.transcriptModifiedAt, date)
    }

    func testARewrittenTranscriptMakesTheMeetingDifferentSoViewsReload() throws {
        _ = try writeTranscript(modifiedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let before = try XCTUnwrap(RecentTranscriptsStore.recentMeetings(in: root).first)
        _ = try writeTranscript(modifiedAt: Date(timeIntervalSince1970: 1_800_000_600))
        let after = try XCTUnwrap(RecentTranscriptsStore.recentMeetings(in: root).first)

        XCTAssertEqual(before.id, after.id)
        XCTAssertNotEqual(before, after)
    }

    func testTheSelectionFollowsTheSameMeetingAfterItsTranscriptChanges() throws {
        _ = try writeTranscript(modifiedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let before = try XCTUnwrap(RecentTranscriptsStore.recentMeetings(in: root).first)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("2026-10-22_0900"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("2026-10-22_0900/recording.wav"))
        _ = try writeTranscript(modifiedAt: Date(timeIntervalSince1970: 1_800_000_600))
        let shown = RecentTranscriptsStore.recentMeetings(in: root)
        XCTAssertEqual(shown.first?.directory.lastPathComponent, "2026-10-22_0900")

        let resolved = LibrarySelection.resolve(current: before, shown: shown)

        XCTAssertEqual(resolved?.id, before.id, "the selection must not jump to another meeting")
        XCTAssertEqual(resolved, shown.first { $0.id == before.id }, "and it must be the refreshed instance")
    }
}
