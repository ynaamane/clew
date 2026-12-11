import XCTest
@testable import OwnscribeMenuBar

final class MeetingVoiceIdentitiesTests: XCTestCase {
    private func folder(writing json: String?) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voices-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let json { try Data(json.utf8).write(to: folder.appendingPathComponent("speaker_embeddings.json")) }
        return folder
    }

    private let versionTwo = """
    {"version": 2, "clusters": {"SPEAKER_00": [0.1, 0.2], "SPEAKER_01": [0.3, 0.4]}, "assignments": {"SPEAKER_00": "Alice"},
     "identities": {
       "SPEAKER_00": {"label": "Alice", "status": "enrolled", "name": "Alice", "score": 0.91, "candidate": null},
       "SPEAKER_01": {"label": "Voix 1", "status": "borderline", "name": null, "score": 0.66, "candidate": "Bob"}}}
    """

    func testAVersionTwoFileIsReadByLabel() throws {
        let dir = try folder(writing: versionTwo)
        defer { try? FileManager.default.removeItem(at: dir) }

        let identities = MeetingVoiceIdentities.load(from: dir)

        XCTAssertEqual(identities.status(for: "Alice"), .enrolled)
        XCTAssertEqual(identities.status(for: "Voix 1"), .borderline(candidate: "Bob"))
        XCTAssertNil(identities.status(for: "Voix 7"))
    }

    func testAMissingOrOlderFileKnowsNothingRatherThanGuessing() throws {
        let absent = try folder(writing: nil)
        let versionOne = try folder(writing: #"{"version": 1, "clusters": {"SPEAKER_00": [0.1]}, "assignments": {}}"#)
        let corrupt = try folder(writing: "{nope")
        defer { for dir in [absent, versionOne, corrupt] { try? FileManager.default.removeItem(at: dir) } }

        for dir in [absent, versionOne, corrupt] {
            XCTAssertNil(MeetingVoiceIdentities.load(from: dir).status(for: "SPEAKER_00"))
        }
    }

    func testAnUnknownStatusWordIsNotTakenForARecognisedVoice() throws {
        let dir = try folder(writing: #"{"version": 2, "identities": {"S": {"label": "Voix 1", "status": "enroled", "candidate": "Bob"}}}"#)
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertEqual(MeetingVoiceIdentities.load(from: dir).status(for: "Voix 1"), .unknown)
    }
}

final class VoiceRowTests: XCTestCase {
    private let identities = MeetingVoiceIdentities(statuses: ["Alice": .enrolled, "Voix 1": .borderline(candidate: "Bob"), "Voix 2": .unknown])

    func testEachVoiceGetsItsDisplayNameCaptionAndWhetherItCanBeNamed() {
        let rows = VoiceRow.rows(speakers: ["Owner", "Alice", "Voix 1", "Voix 2"], identities: identities)

        XCTAssertEqual(rows.map(\.title), ["Moi", "Alice", "Voix 1", "Voix 2"])
        XCTAssertEqual(rows.map(\.canName), [false, false, true, true])
        XCTAssertEqual(rows.map(\.caption), [nil, "Reconnue", "Ressemble à Bob · à confirmer", "Pas encore nommée"])
        XCTAssertEqual(rows.map(\.candidate), [nil, nil, "Bob", nil])
    }

    func testTheBorderlineCandidateIsOnlyEverACaptionNeverTheName() {
        let rows = VoiceRow.rows(speakers: ["Voix 1"], identities: identities)

        XCTAssertEqual(rows[0].title, "Voix 1")
        XCTAssertNotEqual(rows[0].title, "Bob")
    }

    func testAnUndiarizedMeetingHasNoCaptionOnInconnu() {
        let rows = VoiceRow.rows(speakers: ["Owner", "Unknown"], identities: MeetingVoiceIdentities(statuses: [:]))

        XCTAssertEqual(rows.map(\.title), ["Moi", "Inconnu"])
        XCTAssertEqual(rows.map(\.caption), [nil, nil])
        XCTAssertEqual(rows.map(\.canName), [false, false])
    }

    func testAnOldFormatVoiceExplainsItselfInsteadOfOfferingAButtonThatCannotWork() {
        let rows = VoiceRow.rows(speakers: ["Unknown-1"], identities: MeetingVoiceIdentities(statuses: [:]))

        XCTAssertEqual(rows[0].title, "Voix 1")
        XCTAssertFalse(rows[0].canName)
        XCTAssertEqual(rows[0].caption, "Ancien format : retranscrire pour pouvoir la nommer")
    }

    func testANamedVoiceIsOnlyCalledRecognisedWhenTheMeetingRecordsItWasEnrolled() {
        let rows = VoiceRow.rows(
            speakers: ["Alice", "Bob"], identities: MeetingVoiceIdentities(statuses: ["Alice": .enrolled]))

        XCTAssertEqual(rows.map(\.caption), ["Reconnue", nil])
    }

    func testAVoiceWithoutAnyRecordedIdentityIsStillNameable() {
        let rows = VoiceRow.rows(speakers: ["Voix 3"], identities: MeetingVoiceIdentities(statuses: [:]))

        XCTAssertTrue(rows[0].canName)
        XCTAssertEqual(rows[0].caption, "Pas encore nommée")
    }
}

final class EngineVoiceNotesTests: XCTestCase {
    private func info(_ json: String) throws -> TranscriptionEngineInfo {
        try JSONDecoder().decode(TranscriptionEngineInfo.self, from: Data(json.utf8))
    }

    func testAnOldFileWithoutTheNewFieldsSaysNothing() throws {
        XCTAssertEqual(try info(#"{"engine": "E", "fallback_used": false}"#).voiceNotes, [])
    }

    func testEachWayVoicesCanBeMissingIsSaidOutLoud() throws {
        func note(_ status: String) throws -> [String] {
            try info(#"{"engine": "E", "fallback_used": false, "voices": {"status": "\#(status)"}}"#).voiceNotes
        }

        XCTAssertEqual(try note("off"), ["Voix non distinguées · reconnaissance désactivée"])
        XCTAssertEqual(try note("no_token"), ["Voix non distinguées · jeton Hugging Face absent"])
        XCTAssertEqual(try note("model_missing"), ["Voix non distinguées · modèle de voix absent"])
        XCTAssertEqual(try note("ok"), [])
        XCTAssertEqual(try note("brand_new"), ["Voix non distinguées · état inconnu (brand_new)"])
    }

    func testAMicOnlyMeetingSaysItsOtherVoicesWereNeverCaptured() throws {
        let notes = try info(#"{"engine": "E", "fallback_used": false, "voices": {"status": "ok", "speakers": 0}, "mic_only": true}"#).voiceNotes

        XCTAssertEqual(notes, ["Micro seul · la piste système est silencieuse, toutes les voix sont étiquetées « Moi »"])
    }

    func testAMeetingWithRealSystemAudioIsNotFlagged() throws {
        XCTAssertEqual(try info(#"{"engine": "E", "fallback_used": false, "mic_only": false}"#).voiceNotes, [])
    }

    func testBothNotesCanApplyAtOnce() throws {
        let notes = try info(#"{"engine": "E", "fallback_used": false, "voices": {"status": "off"}, "mic_only": true}"#).voiceNotes

        XCTAssertEqual(notes.count, 2)
    }

    func testTheFallbackWordingOfTheEngineLineIsUntouched() throws {
        XCTAssertEqual(try info(#"{"engine": "E", "fallback_used": false, "voices": {"status": "off"}}"#).displayText, "Moteur · E")
    }
}
