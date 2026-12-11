import XCTest
@testable import OwnscribeMenuBar

final class LibraryCommandsContentTests: XCTestCase {
    private func meeting(transcript: Bool) -> MeetingSummary {
        MeetingSummary(directory: URL(fileURLWithPath: "/tmp/clew-fixture/2026-11-26_1130_a"), hasTranscript: transcript, hasSummary: true)
    }

    func testTheRecordCommandNamesTheActionItWillDo() {
        XCTAssertEqual(LibraryCommandsContent.recordTitle(isRecording: false), "Démarrer l’enregistrement")
        XCTAssertEqual(LibraryCommandsContent.recordTitle(isRecording: true), "Arrêter l’enregistrement")
    }

    func testNoMeetingSelectedDisablesBothCopyCommands() {
        XCTAssertFalse(LibraryCommandsContent.canCopyIdentifier(of: nil))
        XCTAssertFalse(LibraryCommandsContent.canCopyTranscript(of: nil))
    }

    func testAMeetingWithoutATranscriptStillHasAnIdentifierToCopy() {
        XCTAssertTrue(LibraryCommandsContent.canCopyIdentifier(of: meeting(transcript: false)))
        XCTAssertFalse(LibraryCommandsContent.canCopyTranscript(of: meeting(transcript: false)))
    }

    func testAMeetingWithATranscriptEnablesBothCopyCommands() {
        XCTAssertTrue(LibraryCommandsContent.canCopyIdentifier(of: meeting(transcript: true)))
        XCTAssertTrue(LibraryCommandsContent.canCopyTranscript(of: meeting(transcript: true)))
    }

    func testTheCopyTitlesMatchTheContextMenuOfTheList() {
        XCTAssertEqual(LibraryCommandsContent.copyIdentifierTitle, "Copier l’identifiant")
        XCTAssertEqual(LibraryCommandsContent.copyTranscriptTitle, "Copier la transcription")
    }
}

final class LibraryCommandsWiringTests: XCTestCase {
    func testTheAppInstallsTheCommandsNextToTheInspectorAndLibraryOnes() throws {
        let app = try SourceGuard.text("OwnscribeMenuBarApp.swift")
        let commands = try SourceGuard.block(after: ".commands", in: app)

        XCTAssertTrue(commands.contains("LibraryCommands(appState: appState)"), commands)
        XCTAssertTrue(commands.contains("Afficher l’inspecteur"), "the inspector command stays")
        XCTAssertTrue(commands.contains("Ouvrir Clew"), "the open command stays")
    }

    func testTheLibraryWindowPublishesItsSelectedMeetingToTheMenuBar() throws {
        let lines = try SourceGuard.lines("LibraryWindow.swift")
        let chain = SourceGuard.modifierChain(attachedTo: "NavigationSplitView {", in: lines)

        XCTAssertTrue(chain.contains(".focusedSceneValue(\\.selectedMeeting, selectedMeeting)"), "without the focused value the copy commands act on nothing: \(chain)")
    }

    func testTheCommandsRunTheSameCopiesAsTheContextMenuAndTheStateMachine() throws {
        let text = try SourceGuard.text("LibraryCommands.swift")

        XCTAssertTrue(text.contains("@FocusedValue(\\.selectedMeeting)"))
        XCTAssertTrue(text.contains("MeetingReference.copyIdentifier(of: meeting.directory)"))
        XCTAssertTrue(text.contains("TranscriptClipboard.copyTranscript(of: meeting.directory)"))
        XCTAssertTrue(text.contains("Task { await appState.toggleRecording() }"))
        XCTAssertTrue(text.contains(".disabled(!LibraryCommandsContent.canCopyIdentifier(of: meeting))"))
        XCTAssertTrue(text.contains(".disabled(!LibraryCommandsContent.canCopyTranscript(of: meeting))"))
    }

    func testTheRecordCommandHasNoKeyboardShortcutSoACallIsNeverRecordedByAStrayKeystroke() throws {
        XCTAssertFalse(try SourceGuard.text("LibraryCommands.swift").contains("keyboardShortcut"))
    }
}
