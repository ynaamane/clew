import XCTest
@testable import OwnscribeMenuBar

private final class RecoveryTrashSpy {
    var trashed: [String] = []

    func trash(_ url: URL) throws -> URL? {
        trashed.append(url.standardizedFileURL.path)
        return nil
    }
}

private final class UnreadableAgeFileManager: FileManager {
    struct Unreadable: Error {}

    override func attributesOfItem(atPath path: String) throws -> [FileAttributeKey: Any] {
        if path.hasSuffix(".tmp.wav") { throw Unreadable() }
        return try super.attributesOfItem(atPath: path)
    }
}

final class MeetingTrashRecoveryTests: XCTestCase {
    private var root: URL!
    private var library: URL!
    private var audio: URL!
    private let spy = RecoveryTrashSpy()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("trash-recovery-\(UUID().uuidString)")
        library = root.appendingPathComponent("clew")
        audio = root.appendingPathComponent("audio")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func makeMeeting(
        _ name: String, in base: URL, files: [String], modifiedSecondsAgo: TimeInterval
    ) throws -> URL {
        let dir = base.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for file in files {
            let url = dir.appendingPathComponent(file)
            try Data("x".utf8).write(to: url)
            try FileManager.default.setAttributes(
                [.modificationDate: now.addingTimeInterval(-modifiedSecondsAgo)], ofItemAtPath: url.path)
        }
        return dir
    }

    private func trash(_ dir: URL, audioDir: URL? = nil, busy: [URL] = []) -> MeetingTrash.Outcome {
        MeetingTrash.trash(
            directory: dir, outputDir: library, audioDir: audioDir ?? library, busyDirectories: busy,
            now: now, trashItem: spy.trash)
    }

    func testAnOrphanTemporaryCaptureLeftByACrashDoesNotLockTheMeetingForever() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav.mic.tmp.wav", "recording.wav.sys.tmp.wav"],
            modifiedSecondsAgo: 3600)

        XCTAssertEqual(
            trash(dir), .trashed(count: 1),
            "temporary tracks untouched for an hour belong to a recording that died; nothing will ever clear them, so refusing leaves the meeting undeletable")
        XCTAssertEqual(spy.trashed, [dir.standardizedFileURL.path])
    }

    func testATemporaryCaptureStillBeingWrittenIsRefused() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: 5)

        XCTAssertEqual(trash(dir), .refused(.captureInProgress))
        XCTAssertEqual(spy.trashed, [])
    }

    func testTheEdgeOfTheFreshnessWindowIsPinnedOnBothSides() throws {
        let window = MeetingTrash.freshActivityWindow
        let justInside = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: window - 1)
        let justOutside = try makeMeeting(
            "2026-11-25_1405", in: library, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: window + 1)

        XCTAssertEqual(trash(justInside), .refused(.captureInProgress))
        XCTAssertEqual(trash(justOutside), .trashed(count: 1))
    }

    func testATemporaryCaptureWhoseAgeCannotBeReadIsTreatedAsStillLive() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: 3600)

        let outcome = MeetingTrash.trash(
            directory: dir, outputDir: library, audioDir: library, busyDirectories: [],
            fileManager: UnreadableAgeFileManager(), now: now, trashItem: spy.trash)

        XCTAssertEqual(outcome, .refused(.captureInProgress), "unknown age must fail toward keeping the recording")
        XCTAssertEqual(spy.trashed, [])
    }

    func testATemporaryCaptureDatedInTheFutureIsTreatedAsStillLive() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: -3600)

        XCTAssertEqual(trash(dir), .refused(.captureInProgress), "a clock that jumped back must not make a live capture look abandoned")
    }

    func testTheFreshnessWindowIsTheSameTwoMinutesTheCommandLineUses() {
        XCTAssertEqual(MeetingTrash.freshActivityWindow, 120)
    }

    func testAStaleTemporaryCaptureInTheSeparateAudioFolderIsTrashedWithTheMeeting() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library, files: ["transcript.md"], modifiedSecondsAgo: 3600)
        let recordings = try makeMeeting(
            "2026-11-25_1404", in: audio, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: 3600)

        XCTAssertEqual(trash(dir, audioDir: audio), .trashed(count: 2))
        XCTAssertEqual(spy.trashed, [recordings.standardizedFileURL.path, dir.standardizedFileURL.path])
    }

    func testAFreshTemporaryCaptureInTheSeparateAudioFolderIsRefused() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library, files: ["transcript.md"], modifiedSecondsAgo: 3600)
        try makeMeeting("2026-11-25_1404", in: audio, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: 3)

        XCTAssertEqual(trash(dir, audioDir: audio), .refused(.captureInProgress))
        XCTAssertEqual(spy.trashed, [])
    }

    func testTheRecordingTheAppIsMakingStaysBusyEvenWhenItsTemporaryTracksLookStale() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav.sys.tmp.wav"], modifiedSecondsAgo: 3600)

        XCTAssertEqual(
            trash(dir, busy: [dir]), .refused(.busy),
            "an old mtime must never override what the app itself knows about its own recording")
        XCTAssertEqual(spy.trashed, [])
    }

    func testARecordingThatJustStoppedAndHasNoTranscriptYetIsRefused() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library, files: ["recording.wav"], modifiedSecondsAgo: 20)

        XCTAssertEqual(
            trash(dir), .refused(.captureInProgress),
            "audio written seconds ago with no transcript is a recording the app may not be tracking (`clew delete` refuses it too)")
        XCTAssertEqual(spy.trashed, [])
    }

    func testAnUntranscribedRecordingThatSettledIsDeletable() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library, files: ["recording.wav"], modifiedSecondsAgo: 3600)

        XCTAssertEqual(trash(dir), .trashed(count: 1))
    }

    func testFreshAudioNextToATranscriptIsDeletable() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav", "transcript.md"], modifiedSecondsAgo: 10)

        XCTAssertEqual(trash(dir), .trashed(count: 1), "a transcript means the recording is over")
    }

    func testFreshAudioInTheSeparateAudioFolderWithoutATranscriptIsRefused() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library, files: ["notes.txt"], modifiedSecondsAgo: 3600)
        try makeMeeting("2026-11-25_1404", in: audio, files: ["recording.wav"], modifiedSecondsAgo: 10)

        XCTAssertEqual(trash(dir, audioDir: audio), .refused(.captureInProgress))
    }

    func testAJsonTranscriptAlsoMeansTheRecordingIsOver() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav", "transcript.json"], modifiedSecondsAgo: 10)

        XCTAssertEqual(trash(dir), .trashed(count: 1))
    }

    func testTheRefusalSaysWhatToDoNext() {
        let message = MeetingTrash.message(for: .captureInProgress)

        XCTAssertTrue(message.contains("Rien n’a été supprimé"), message)
        XCTAssertTrue(message.contains("Arrêtez"), "a refusal with no next step leaves the user stuck: \(message)")
        XCTAssertTrue(message.contains("minutes"), "and the leftover-crash case needs its own way out: \(message)")
    }

    func testEveryDeletionTextIsFrenchWithoutTutoiementOrStraightApostrophes() {
        let refusals: [MeetingTrash.Refusal] = [.busy, .captureInProgress, .outsideLibrary, .notAMeeting, .notFound]
        let texts =
            refusals.map { MeetingTrash.message(for: $0) } + [MeetingDeletionPrompt.message]
        let tutoiement = [#"\bAttends\b"#, #"\bRelance\b"#, #"\btu\b"#, #"\btes\b"#, #"\bta\b"#, #"\btranscript\b"#]
        for text in texts {
            XCTAssertFalse(text.contains("'"), "typographic apostrophes only: \(text)")
            for pattern in tutoiement {
                XCTAssertNil(text.range(of: pattern, options: .regularExpression), "\(text) matches \(pattern)")
            }
        }
    }

    func testTheFailureTextsAreAlsoFrenchWithoutTutoiement() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library, files: ["transcript.md"], modifiedSecondsAgo: 3600)
        let recordings = try makeMeeting("2026-11-25_1404", in: audio, files: ["recording.wav"], modifiedSecondsAgo: 3600)
        let failing: MeetingTrash.TrashItem = { url in
            if url.standardizedFileURL == dir.standardizedFileURL {
                throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "disk said no"])
            }
            return nil
        }

        let outcome = MeetingTrash.trash(
            directory: dir, outputDir: library, audioDir: audio, busyDirectories: [], now: now, trashItem: failing)

        guard case .incomplete(let text) = outcome else { return XCTFail("expected an incomplete delete, got \(outcome)") }
        XCTAssertFalse(text.contains("'"), text)
        XCTAssertNil(text.range(of: #"\bRelance\b"#, options: .regularExpression), text)
        XCTAssertTrue(text.contains("Relancez la suppression"), text)
        XCTAssertNotNil(recordings)
    }

    func testTheConfirmationSpeaksOfTheTranscriptionAndNotOfATranscript() {
        XCTAssertTrue(MeetingDeletionPrompt.message.contains("transcription"), MeetingDeletionPrompt.message)
        XCTAssertFalse(MeetingDeletionPrompt.message.contains("tu pourras"), MeetingDeletionPrompt.message)
        XCTAssertTrue(MeetingDeletionPrompt.message.contains("Corbeille"))
        XCTAssertTrue(MeetingDeletionPrompt.message.contains("enregistrements"))
        XCTAssertTrue(MeetingDeletionPrompt.message.contains("récupérer"))
    }
}
