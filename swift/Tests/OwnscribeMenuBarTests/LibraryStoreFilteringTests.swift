import XCTest
@testable import OwnscribeMenuBar

final class LibraryStoreFilteringTests: XCTestCase {
    private var library: URL!

    override func setUpWithError() throws {
        library = FileManager.default.temporaryDirectory.appendingPathComponent("library-filter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: library)
    }

    @discardableResult
    private func folder(_ name: String, files: [String] = []) throws -> URL {
        let dir = library.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for file in files {
            try Data("x".utf8).write(to: dir.appendingPathComponent(file))
        }
        return dir
    }

    private var listed: [String] {
        RecentTranscriptsStore.recentMeetings(in: library).map { $0.directory.lastPathComponent }
    }

    func testAFolderThatIsNotNamedLikeAMeetingIsNotListed() throws {
        try folder("2026-11-25_1404", files: ["transcript.md"])
        try folder("INDEX-notes", files: ["notes.txt"])
        try folder("scribe_selftest_abc", files: ["recording.wav"])

        XCTAssertEqual(
            listed, ["2026-11-25_1404"],
            "a row for a folder the delete refuses as not-a-meeting is a row the user can open and never remove")
    }

    func testEveryNameThePipelineGivesAMeetingFolderIsListed() throws {
        for name in ["2026-11-25_1404", "2026-11-25_1404_2", "2026-11-25_1404_budget-review", "2026-11-25_1404_budget-review-2"] {
            try folder(name, files: ["transcript.md"])
        }

        XCTAssertEqual(Set(listed).count, 4, "the stamp, its same-minute counter and the slugged names all stay visible: \(listed)")
    }

    func testAnEmptyFolderLeftByARecordingThatNeverStartedIsNotListed() throws {
        try folder("2026-10-22_0930")
        try folder("2026-10-22_0931", files: [".DS_Store"])
        try folder("2026-10-22_0933", files: ["recording.wav"])

        XCTAssertEqual(
            listed, ["2026-10-22_0933"],
            "an empty folder, or one holding only Finder's hidden files, has nothing to open, play or transcribe")
    }

    func testAFolderHoldingAnythingVisibleIsKeptSoItCanStillBeDeleted() throws {
        try folder("2026-10-22_0930", files: ["notes.txt"])
        try folder("2026-10-22_0931", files: ["recording.wav.sys.tmp.wav"])
        try folder("2026-10-22_0932", files: ["transcription_engine.json"])

        XCTAssertEqual(listed.count, 3, listed.joined(separator: ", "))
    }
}
