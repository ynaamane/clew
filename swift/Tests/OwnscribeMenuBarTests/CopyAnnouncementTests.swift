import AppKit
import XCTest
@testable import OwnscribeMenuBar

private final class SpyPasteboard: PasteboardWriting {
    private(set) var written: [String] = []
    let accepts: Bool

    init(accepts: Bool = true) { self.accepts = accepts }

    func clearContents() -> Int { 0 }

    func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool {
        written.append(string)
        return accepts
    }
}

private final class SpyAnnouncer: AccessibilityAnnouncing {
    private(set) var messages: [String] = []

    func announce(_ message: String) { messages.append(message) }
}

final class CopyAnnouncementTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/tmp/clew/2026-11-26_1130_revue-plan-bascule")

    func testCopyingTheIdentifierAnnouncesItToVoiceOverOnce() {
        let pasteboard = SpyPasteboard()
        let announcer = SpyAnnouncer()

        let copied = MeetingReference.copyIdentifier(of: directory, to: pasteboard, announcer: announcer)

        XCTAssertTrue(copied)
        XCTAssertEqual(pasteboard.written, ["2026-11-26_1130_revue-plan-bascule"])
        XCTAssertEqual(announcer.messages, ["Identifiant copié"])
    }

    func testAFailedPasteboardWriteAnnouncesNothingSoNoOneIsToldACopyHappened() {
        let announcer = SpyAnnouncer()

        let copied = MeetingReference.copyIdentifier(of: directory, to: SpyPasteboard(accepts: false), announcer: announcer)

        XCTAssertFalse(copied)
        XCTAssertEqual(announcer.messages, [])
    }

    func testCopyingALineReferenceAnnouncesItAndWritesIdAndTimecode() {
        let pasteboard = SpyPasteboard()
        let announcer = SpyAnnouncer()
        let line = Utterance(speaker: "Hugo", start: 68, text: "Yes, because the batch jobs run until 2 am.")

        let copied = MeetingReference.copyReference(of: line, in: directory, to: pasteboard, announcer: announcer)

        XCTAssertTrue(copied)
        XCTAssertEqual(pasteboard.written, ["2026-11-26_1130_revue-plan-bascule [01:08]"])
        XCTAssertEqual(announcer.messages, ["Référence copiée"])
    }

    func testAFailedLineCopyAnnouncesNothing() {
        let announcer = SpyAnnouncer()
        let line = Utterance(speaker: "Hugo", start: 68, text: "Yes, because the batch jobs run until 2 am.")

        XCTAssertFalse(MeetingReference.copyReference(of: line, in: directory, to: SpyPasteboard(accepts: false), announcer: announcer))
        XCTAssertEqual(announcer.messages, [])
    }

    func testTheAnnouncementPostedToTheSystemIsAHighPriorityAnnouncementRequest() {
        let post = SystemAccessibilityAnnouncer.userInfo(for: "Identifiant copié")

        XCTAssertEqual(post[.announcement] as? String, "Identifiant copié")
        XCTAssertEqual(post[.priority] as? Int, NSAccessibilityPriorityLevel.high.rawValue)
    }
}

final class LineAccessibilityTests: XCTestCase {
    func testALineIsOneSpokenElementNamingTheTimeTheSpeakerAndTheWords() {
        XCTAssertEqual(
            LineAccessibility.label(speaker: "Owner", timecode: "00:03", text: "Alors pour la revue du plan de bascule."),
            "00:03, Moi : Alors pour la revue du plan de bascule.")
    }

    func testTheCopyActionIsNamedInFrench() {
        XCTAssertEqual(LineAccessibility.copyActionName, "Copier la référence")
    }
}
