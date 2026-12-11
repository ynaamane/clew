import XCTest
@testable import OwnscribeMenuBar

final class UndiarizedVoiceCountTests: XCTestCase {
    private func document(_ speakers: [String]) throws -> TranscriptDocument {
        var markdown = "# Transcript\n\n**Language:** fr\n\n**Duration:** 01:00\n\n"
        for (index, speaker) in speakers.enumerated() {
            let stamp = String(format: "00:%02d", index * 5)
            markdown += "**\(speaker)** [\(stamp)]\n[\(stamp)] Une phrase assez longue pour compter comme du texte.\n\n"
        }
        return try TranscriptDocument(markdown: markdown)
    }

    func testAMicAndAnUndistinguishedSystemTrackIsNotCountedAtAll() throws {
        XCTAssertNil(
            try document(["Owner", "Unknown"]).voiceCount,
            "the system track was never split, so 1 would claim the call had one voice and 2 would claim it had two")
    }

    func testAnUndistinguishedTrackAloneIsNotCounted() throws {
        XCTAssertNil(try document(["Unknown"]).voiceCount)
    }

    func testAnUndistinguishedLineBesideDistinguishedVoicesMakesTheCountOnlyAFloor() throws {
        XCTAssertNil(try document(["Owner", "Voix 1", "Unknown"]).voiceCount)
    }

    func testAMicOnlyMeetingIsOneVoice() throws {
        XCTAssertEqual(try document(["Owner"]).voiceCount, 1)
    }

    func testDistinguishedVoicesAreCountedEvenWhenTheyAreNotNamedYet() throws {
        XCTAssertEqual(try document(["Owner", "Voix 1", "Voix 2"]).voiceCount, 3)
        XCTAssertEqual(try document(["Owner", "Lucie Durand"]).voiceCount, 2)
    }

    func testNoSpeakersAtAllIsNotZeroVoices() throws {
        let empty = try TranscriptDocument(markdown: "# Transcript\n\n**Language:** fr\n\n**Duration:** 00:00\n")

        XCTAssertNil(empty.voiceCount)
    }

    func testTheRowAndTheHeaderOmitTheVoiceCountOfAnUndiarizedMeeting() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voices-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("transcript.md")
        try "# Transcript\n\n**Language:** fr\n\n**Duration:** 20:00\n\n**Owner** [00:03]\n[00:03] Bonjour à tous, on commence.\n\n**Unknown** [00:27]\n[00:27] Oui, une seconde, je partage l’écran.\n"
            .write(to: url, atomically: true, encoding: .utf8)

        let facts = try XCTUnwrap(MeetingTranscriptFacts.load(from: url))

        XCTAssertNil(facts.speakerCount)
        let rowMeta = MeetingRowMeta.text(time: "11:30", duration: facts.duration, speakerCount: facts.speakerCount)
        XCTAssertFalse(rowMeta.contains("voix"), rowMeta)
        XCTAssertEqual(rowMeta, "11:30 · 20 min")
    }

    func testAMeetingWithDistinguishedVoicesStillShowsItsCount() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voices-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("transcript.md")
        try "# Transcript\n\n**Language:** fr\n\n**Duration:** 20:00\n\n**Owner** [00:03]\n[00:03] Bonjour à tous, on commence.\n\n**Voix 1** [00:27]\n[00:27] Oui, une seconde, je partage l’écran.\n\n**Voix 2** [00:40]\n[00:40] Je suis là aussi, bonjour.\n"
            .write(to: url, atomically: true, encoding: .utf8)

        let facts = try XCTUnwrap(MeetingTranscriptFacts.load(from: url))

        XCTAssertEqual(facts.speakerCount, 3)
        XCTAssertEqual(MeetingRowMeta.text(time: "11:30", duration: facts.duration, speakerCount: facts.speakerCount), "11:30 · 20 min · 3 voix")
    }
}
