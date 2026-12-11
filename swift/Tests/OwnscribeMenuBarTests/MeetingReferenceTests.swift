import AppKit
import XCTest
@testable import OwnscribeMenuBar

private final class RefusingPasteboard: PasteboardWriting {
    private(set) var attempts: [String] = []

    func clearContents() -> Int { 0 }

    func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool {
        attempts.append(string)
        return false
    }
}

final class MeetingReferenceTests: XCTestCase {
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

    private func directory(_ name: String) -> URL {
        URL(fileURLWithPath: "/tmp/clew/\(name)", isDirectory: false)
    }

    private func utterances() throws -> [Utterance] {
        try TranscriptDocument(markdown: diarized).utterances
    }

    func testTheIdentifierIsTheFolderNameThatAgentsResolveNotTheAbsolutePath() {
        let summary = MeetingSummary(directory: directory("2026-11-25_1404"), hasTranscript: true, hasSummary: false)

        let identifier = MeetingReference.identifier(for: summary.directory)

        XCTAssertEqual(identifier, "2026-11-25_1404")
        XCTAssertNotEqual(
            identifier, summary.id,
            "MeetingSummary.id is the absolute path. clew show and the MCP server cannot resolve a path, so pasting it to an agent finds nothing.")
    }

    func testTheIdentifierKeepsTheSlugSuffix() {
        XCTAssertEqual(
            MeetingReference.identifier(for: directory("2026-11-24_1502_budget-review")),
            "2026-11-24_1502_budget-review",
            "a folder with a slug is addressed by its whole name; trimming it to the timestamp would make the id ambiguous")
    }

    func testATrailingSlashDoesNotEmptyTheIdentifier() {
        let withSlash = URL(fileURLWithPath: "/tmp/clew/2026-11-25_1404/", isDirectory: true)

        XCTAssertEqual(MeetingReference.identifier(for: withSlash), "2026-11-25_1404")
    }

    func testAReferenceIsTheIdentifierThenTheLinesTimecodeInBrackets() throws {
        let lines = try utterances()
        XCTAssertEqual(lines.count, 4)
        let folder = directory("2026-11-25_1404")

        XCTAssertEqual(MeetingReference.reference(for: lines[2], in: folder), "2026-11-25_1404 [00:12]")
        XCTAssertEqual(
            MeetingReference.reference(for: lines[3], in: folder),
            "2026-11-25_1404 [61:05]",
            "minutes are not wrapped into hours: parse_timestamp reads 61:05 as 3665 s, an h:mm:ss form would be a different contract")
    }

    func testAReferenceKeepsTheSlugToo() throws {
        let lines = try utterances()
        XCTAssertEqual(lines.count, 4)

        XCTAssertEqual(
            MeetingReference.reference(for: lines[0], in: directory("2026-11-24_1502_budget-review")),
            "2026-11-24_1502_budget-review [00:00]")
    }

    func testCopyingTheIdentifierWritesExactlyTheIdentifierAndNothingElse() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("stale", forType: .string)
        pasteboard.setString("<b>stale</b>", forType: .html)

        let written = MeetingReference.copyIdentifier(of: directory("2026-11-25_1404"), to: pasteboard)

        XCTAssertTrue(written)
        XCTAssertEqual(pasteboard.string(forType: .string), "2026-11-25_1404", "no newline, no prefix, no path")
        XCTAssertNil(
            pasteboard.data(forType: .html),
            "the previous clipboard must be cleared, otherwise rich text from an earlier copy rides along and the paste target may prefer it")
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    }

    func testAPasteboardThatRefusesTheWriteIsReportedAsNotCopiedSoNoCheckmarkConfirmsIt() throws {
        let lines = try utterances()
        XCTAssertEqual(lines.count, 4)
        let refusing = RefusingPasteboard()

        let identifierWritten = MeetingReference.copyIdentifier(of: directory("2026-11-25_1404"), to: refusing)
        let referenceWritten = MeetingReference.copyReference(of: lines[0], in: directory("2026-11-25_1404"), to: refusing)

        XCTAssertFalse(identifierWritten, "the views show a checkmark only when this is true; reporting success for a write that failed confirms a copy that never happened")
        XCTAssertFalse(referenceWritten)
        XCTAssertEqual(refusing.attempts, ["2026-11-25_1404", "2026-11-25_1404 [00:00]"])
    }

    func testCopyingAReferenceWritesExactlyTheReference() throws {
        let lines = try utterances()
        XCTAssertEqual(lines.count, 4)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("stale", forType: .string)
        pasteboard.setString("<b>stale</b>", forType: .html)

        let written = MeetingReference.copyReference(of: lines[3], in: directory("2026-11-25_1404"), to: pasteboard)

        XCTAssertTrue(written)
        XCTAssertEqual(pasteboard.string(forType: .string), "2026-11-25_1404 [61:05]")
        XCTAssertNil(pasteboard.data(forType: .html))
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    }
}

final class MeetingReferenceRealPasteboardTests: XCTestCase {
    private struct Snapshot: Equatable {
        let items: [[String: Data]]
    }

    private var initialChangeCount = 0
    private var initialSnapshot: Snapshot?
    private var changeCountAfterTestWrite: Int?

    private static func capture(_ pasteboard: NSPasteboard) -> Snapshot? {
        var items: [[String: Data]] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var entry: [String: Data] = [:]
            for type in item.types {
                guard let data = item.data(forType: type) else { return nil }
                entry[type.rawValue] = data
            }
            items.append(entry)
        }
        return Snapshot(items: items)
    }

    private static func write(_ snapshot: Snapshot, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let rebuilt = snapshot.items.map { entry -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: NSPasteboard.PasteboardType(type)) }
            return item
        }
        if !rebuilt.isEmpty { pasteboard.writeObjects(rebuilt) }
    }

    override func setUpWithError() throws {
        let general = NSPasteboard.general
        let found = try XCTUnwrap(
            Self.capture(general),
            "cannot read the current clipboard, so it cannot be restored: refusing to overwrite it")
        let scratch = NSPasteboard.withUniqueName()
        defer { scratch.releaseGlobally() }
        Self.write(found, to: scratch)
        guard Self.capture(scratch) == found else {
            throw XCTSkip("the current clipboard cannot be written back faithfully: refusing to overwrite it")
        }
        initialSnapshot = found
        initialChangeCount = general.changeCount
        changeCountAfterTestWrite = nil
    }

    override func tearDownWithError() throws {
        guard let initialSnapshot else { return }
        let general = NSPasteboard.general
        if general.changeCount == initialChangeCount { return }
        if let afterWrite = changeCountAfterTestWrite, general.changeCount != afterWrite { return }
        Self.write(initialSnapshot, to: general)
        XCTAssertTrue(
            Self.capture(general) == initialSnapshot,
            "the user's clipboard was not restored after the real-pasteboard test")
    }

    func testTheShippedDefaultReallyWritesToTheSystemClipboard() {
        let identifier = "2026-11-25_1404_clipboard-default-\(UUID().uuidString)"
        let folder = URL(fileURLWithPath: "/tmp/clew/\(identifier)", isDirectory: false)

        let written = MeetingReference.copyIdentifier(of: folder)
        changeCountAfterTestWrite = NSPasteboard.general.changeCount

        XCTAssertTrue(written)
        let onClipboard = NSPasteboard.general.string(forType: .string)
        XCTAssertTrue(
            onClipboard == identifier,
            "every other test injects a private pasteboard, so a default that writes to the wrong one passes them all while the copy button copies nothing. The clipboard content is deliberately not printed: it is the user's.")
    }

    func testTheShippedDefaultForAReferenceWritesToTheSystemClipboardToo() throws {
        let line = try XCTUnwrap(
            TranscriptDocument(markdown: "**Nora** [12:34]\n[12:34] Bonjour.").utterances.first)
        let name = "2026-11-25_1404_reference-default-\(UUID().uuidString)"
        let folder = URL(fileURLWithPath: "/tmp/clew/\(name)", isDirectory: false)

        let written = MeetingReference.copyReference(of: line, in: folder)
        changeCountAfterTestWrite = NSPasteboard.general.changeCount

        XCTAssertTrue(written)
        let onClipboard = NSPasteboard.general.string(forType: .string)
        XCTAssertTrue(onClipboard == "\(name) [12:34]", "the clipboard content is deliberately not printed: it is the user's")
    }
}
