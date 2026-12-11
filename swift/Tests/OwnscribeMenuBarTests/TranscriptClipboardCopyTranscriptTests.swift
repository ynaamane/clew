import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class TranscriptClipboardCopyTranscriptTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("copy-transcript-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        pasteboard.setString("previous clipboard", forType: .string)
    }

    override func tearDownWithError() throws {
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeTranscript(_ markdown: String) throws {
        try markdown.write(to: directory.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
    }

    private let diarized = """
        # Transcript

        **Duration:** 01:12

        **Owner** [00:03]
        [00:03] On regarde le plan de bascule.
        [00:19] Lucie, tu peux partager l'écran ?

        **Lucie** [00:27]
        [00:27] Oui, une seconde.
        """

    func testItLoadsTheTranscriptFromTheFolderAtClickTimeAndWritesItWithTimecodesAndSpeakers() throws {
        try writeTranscript(diarized)

        let copied = TranscriptClipboard.copyTranscript(of: directory, to: pasteboard)

        XCTAssertTrue(copied)
        XCTAssertEqual(
            pasteboard.string(forType: .string),
            """
            [00:03] Owner: On regarde le plan de bascule.
            [00:19] Owner: Lucie, tu peux partager l'écran ?
            [00:27] Lucie: Oui, une seconde.
            """,
            "the clipboard text is for agents and keeps the transcript's own speaker names; the on-screen 'Moi' must never leak into it")
    }

    func testAnAbsentTranscriptReturnsFalseAndLeavesTheClipboardAlone() {
        let copied = TranscriptClipboard.copyTranscript(of: directory, to: pasteboard)

        XCTAssertFalse(copied)
        XCTAssertEqual(
            pasteboard.string(forType: .string), "previous clipboard",
            "a failed copy must not have emptied what the user had on the clipboard")
    }

    func testATranscriptWithoutAnyLineReturnsFalseAndLeavesTheClipboardAlone() throws {
        try writeTranscript("# Transcript\n\n**Duration:** 00:00\n")

        let copied = TranscriptClipboard.copyTranscript(of: directory, to: pasteboard)

        XCTAssertFalse(copied, "nothing to copy is not a successful copy; the confirmation would lie")
        XCTAssertEqual(pasteboard.string(forType: .string), "previous clipboard")
    }

    func testAnUnreadableTranscriptReturnsFalseAndLeavesTheClipboardAlone() throws {
        try Data([0xFF, 0xFE, 0x00, 0xC3, 0x28]).write(to: directory.appendingPathComponent("transcript.md"))

        let copied = TranscriptClipboard.copyTranscript(of: directory, to: pasteboard)

        XCTAssertFalse(copied)
        XCTAssertEqual(pasteboard.string(forType: .string), "previous clipboard")
    }

    func testTheModelGuessedNamesWarningStillLeadsTheClipboardBecauseTheFolderIsPassedThrough() throws {
        try writeTranscript(diarized)
        try #"{"version": 1, "source": "llm", "model": "legacy-model-2026-01-01", "participants": ["Alice"]}"#
            .write(to: directory.appendingPathComponent("speaker_labels.json"), atomically: true, encoding: .utf8)

        XCTAssertTrue(TranscriptClipboard.copyTranscript(of: directory, to: pasteboard))

        XCTAssertEqual(
            pasteboard.string(forType: .string)?.components(separatedBy: "\n").first,
            "(Noms des intervenants attribués automatiquement par IA (legacy-model-2026-01-01) : à vérifier.)")
    }
}
