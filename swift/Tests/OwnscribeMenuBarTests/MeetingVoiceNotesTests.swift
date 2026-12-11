import XCTest
@testable import OwnscribeMenuBar

final class MeetingVoiceNotesTests: XCTestCase {
    private func meetingFolder(engine: String? = nil, bleed: String? = nil) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voice-notes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let engine { try Data(engine.utf8).write(to: folder.appendingPathComponent("transcription_engine.json")) }
        if let bleed { try Data(bleed.utf8).write(to: folder.appendingPathComponent("mic_bleed.json")) }
        return folder
    }

    private func notes(engine: String? = nil, bleed: String? = nil) throws -> [String] {
        let folder = try meetingFolder(engine: engine, bleed: bleed)
        defer { try? FileManager.default.removeItem(at: folder) }
        return MeetingVoiceNotes.load(from: folder)
    }

    func testAMeetingWithNeitherFileHasNothingToSay() throws {
        XCTAssertEqual(try notes(), [])
    }

    func testSeveralDroppedLinesAreCountedInThePlural() throws {
        let bleed = #"{"version": 1, "count": 3, "lines": [{"text": "a"}, {"text": "b"}, {"text": "c"}]}"#

        XCTAssertEqual(
            try notes(bleed: bleed),
            ["3 lignes du micro écartées : l’écho des autres voix, gardé dans mic_bleed.json"])
    }

    func testASingleDroppedLineIsInTheSingular() throws {
        XCTAssertEqual(
            try notes(bleed: #"{"version": 1, "count": 1, "lines": [{"text": "a"}]}"#),
            ["1 ligne du micro écartée : l’écho des autres voix, gardé dans mic_bleed.json"])
    }

    func testAnEmptyOrUnreadableSidecarSaysNothingRatherThanZero() throws {
        XCTAssertEqual(try notes(bleed: #"{"version": 1, "count": 0, "lines": []}"#), [])
        XCTAssertEqual(try notes(bleed: "{nope"), [])
        XCTAssertEqual(try notes(bleed: #"{"version": 1}"#), [])
    }

    func testTheEngineNotesComeFirstThenTheBleedNote() throws {
        let result = try notes(
            engine: #"{"engine": "E", "fallback_used": false, "voices": {"status": "off"}}"#,
            bleed: #"{"version": 1, "count": 2, "lines": [{}, {}]}"#)

        XCTAssertEqual(
            result,
            [
                "Voix non distinguées · reconnaissance désactivée",
                "2 lignes du micro écartées : l’écho des autres voix, gardé dans mic_bleed.json",
            ])
    }
}
