import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class TranscriptCopyTests: XCTestCase {
    private let diarized = """
        # Transcript

        **Duration:** 40:40

        **Owner** [00:00]
        [00:00] Bonjour à tous.
        [00:04] Ok.

        **Nora** [00:12]
        [00:12] So Yann, just for you to know.
        [61:05] Thank you very much.
        """

    private let undiarized = """
        # Transcript

        **Duration:** 00:47

        [00:00] Bonjour à tous, merci d'être là.
        [00:22] On doit livrer le tableau de bord.
        """

    func testCopyTextKeepsEveryUtteranceWithTimecodeAndSpeakerIncludingBackchannels() throws {
        let doc = try TranscriptDocument(markdown: diarized)
        XCTAssertEqual(
            doc.copyText,
            """
            [00:00] Owner: Bonjour à tous.
            [00:04] Owner: Ok.
            [00:12] Nora: So Yann, just for you to know.
            [61:05] Nora: Thank you very much.
            """)
    }

    func testCopyTextOmitsTheSpeakerWhenTheTranscriptHasNoSpeakers() throws {
        let doc = try TranscriptDocument(markdown: undiarized)
        XCTAssertEqual(
            doc.copyText,
            """
            [00:00] Bonjour à tous, merci d'être là.
            [00:22] On doit livrer le tableau de bord.
            """)
    }

    func testCopyWritesThePlainTextToThePasteboard() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("stale", forType: .string)
        let doc = try TranscriptDocument(markdown: undiarized)

        XCTAssertTrue(TranscriptClipboard.copy(doc, meetingDirectory: nil, to: pasteboard))

        XCTAssertEqual(pasteboard.string(forType: .string), doc.copyText)
    }

    func testCopyStartsWithAShortWarningWhenTheNamesWereGuessedByAModel() throws {
        let dir = try makeMeetingDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try #"{"version": 1, "source": "llm", "model": "legacy-model-2026-01-01", "participants": ["Alice"]}"#
            .write(to: dir.appendingPathComponent("speaker_labels.json"), atomically: true, encoding: .utf8)
        let doc = try TranscriptDocument(markdown: diarized)

        let text = TranscriptClipboard.text(for: doc, meetingDirectory: dir)

        XCTAssertEqual(
            text.components(separatedBy: "\n").first,
            "(Noms des intervenants attribués automatiquement par IA (legacy-model-2026-01-01) : à vérifier.)")
        XCTAssertTrue(text.hasSuffix(doc.copyText))
    }

    func testTheWarningListsTheModelsConfidencePerName() throws {
        let dir = try makeMeetingDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try #"{"version": 1, "source": "llm", "model": "legacy-model-2026-01-01", "participants": [{"name": "Alice", "confidence": 90}, {"name": "Bruno", "confidence": 45}, {"name": "Intervenant A", "confidence": null}]}"#
            .write(to: dir.appendingPathComponent("speaker_labels.json"), atomically: true, encoding: .utf8)
        let doc = try TranscriptDocument(markdown: diarized)

        XCTAssertEqual(
            TranscriptClipboard.text(for: doc, meetingDirectory: dir).components(separatedBy: "\n").first,
            "(Noms des intervenants attribués automatiquement par IA (legacy-model-2026-01-01) : à vérifier. Confiance : Alice 90 %, Bruno 45 %.)")
    }

    func testCopyHasNoWarningWithoutTheLabelsFile() throws {
        let dir = try makeMeetingDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let doc = try TranscriptDocument(markdown: diarized)

        XCTAssertEqual(TranscriptClipboard.text(for: doc, meetingDirectory: dir), doc.copyText)
    }

    func testCopyToPasteboardUsesTheMeetingAwareText() throws {
        let dir = try makeMeetingDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try #"{"version": 1, "source": "llm", "model": "m"}"#
            .write(to: dir.appendingPathComponent("speaker_labels.json"), atomically: true, encoding: .utf8)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let doc = try TranscriptDocument(markdown: diarized)

        XCTAssertTrue(TranscriptClipboard.copy(doc, meetingDirectory: dir, to: pasteboard))

        XCTAssertEqual(pasteboard.string(forType: .string), TranscriptClipboard.text(for: doc, meetingDirectory: dir))
        XCTAssertTrue(pasteboard.string(forType: .string)?.hasPrefix("(Noms des intervenants") == true)
    }

    private func makeMeetingDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("copy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
