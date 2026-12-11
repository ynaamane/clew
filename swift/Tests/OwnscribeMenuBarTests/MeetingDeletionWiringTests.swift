import XCTest
@testable import OwnscribeMenuBar
@testable import OwnscribeCapture

private struct SilentMuteDevice: AudioMuteDevice {
    func readInputMute() -> Bool? { nil }
    func setInputMute(_ muted: Bool) -> Bool { false }
    func isBluetooth() -> Bool { false }
    func nominalSampleRate() -> Double? { nil }
}

@MainActor
private final class UnusedTerminationSource: TerminationSignalSource {
    func setHandler(_ handler: @escaping () -> Void) {}
    func begin() {}
}

private final class FakeSystemCapture: SystemAudioCapturing {
    var micCapture: MicCapture?
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var startHostTime: UInt64 = 0

    func start() async throws {}
    func stop() {}
}

private final class DoNothingRunner: PipelineRunning {
    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {}
    func cancel() {}
}

private final class PathSpy {
    var trashed: [String] = []

    func trash(_ url: URL) throws -> URL? {
        trashed.append(url.standardizedFileURL.path)
        return nil
    }
}

@MainActor
private func makeHermeticState(home: URL) -> AppState {
    let state = AppState(
        homeDir: home,
        muteDevice: SilentMuteDevice(),
        terminationSignals: TerminationSignalHandlers(
            makeSource: { _ in UnusedTerminationSource() },
            ignoreDefaultDisposition: { _ in },
            onTerminate: {}))
    state.systemCaptureFactory = { _ in FakeSystemCapture() }
    state.isMicCaptureEnabled = false
    state.micCaptureFactory = { nil }
    state.pipelineRunnerFactory = { DoNothingRunner() }
    return state
}

@MainActor
final class AppStateDeletionDefaultsTests: XCTestCase {
    private var home: URL!
    private var library: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("deletion-defaults-\(UUID().uuidString)")
        library = home.appendingPathComponent("clew")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testTheShippedAppStateReallyMovesAMeetingIntoTheTrash() throws {
        let marker = UUID().uuidString
        let name = "2026-01-02_0304_clew-trash-test-\(marker)"
        let meeting = library.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
        try "# Transcript".write(to: meeting.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
        let trashDirectory = try XCTUnwrap(FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first)
        let landed = trashDirectory.appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: landed) }
        let state = makeHermeticState(home: home)

        let outcome = state.deleteMeeting(directory: meeting)

        XCTAssertEqual(outcome, .trashed(count: 1))
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: meeting.path),
            "AppState's own default trash seam must move the folder. Every other AppState test replaces trashItem, so a default that does nothing reported .trashed and left the meeting (and the user's voice) on disk with the suite green.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: landed.path), "the folder must be recoverable from the Trash")

        try FileManager.default.removeItem(at: landed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: landed.path), "the test must leave nothing behind in ~/.Trash")
    }

    func testTheMeetingBeingRecordedIsRefusedBecauseTheAppRemembersItsFolder() async throws {
        let state = makeHermeticState(home: home)
        let spy = PathSpy()
        state.trashItem = spy.trash

        await state.toggleRecording()
        XCTAssertTrue(state.isRecording, "precondition: the fake capture started, no audio hardware involved")
        let recordedFolders = try FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)
        let recording = try XCTUnwrap(recordedFolders.first)
        XCTAssertEqual(recordedFolders.count, 1)

        let outcome = state.deleteMeeting(directory: recording)

        XCTAssertEqual(
            outcome, .refused(.busy),
            "startRecording() must tell AppState which folder it owns. The *.tmp.wav guard only protects a real capture; this marker is the layer that protects the meeting itself.")
        XCTAssertEqual(spy.trashed, [])

        await state.toggleRecording()
    }
}

final class LibrarySelectionRefreshTests: XCTestCase {
    func testASelectedMeetingIsReplacedByItsRefreshedCopyNotKeptStale() {
        let directory = URL(fileURLWithPath: "/tmp/clew/2026-11-05_0931")
        let stale = MeetingSummary(directory: directory, hasTranscript: true, hasSummary: false, transcriptModifiedAt: nil)
        let refreshed = MeetingSummary(
            directory: directory, hasTranscript: true, hasSummary: true,
            transcriptModifiedAt: Date(timeIntervalSince1970: 1_700_000_000))

        let newer = MeetingSummary(directory: URL(fileURLWithPath: "/tmp/clew/2026-11-06_1000"), hasTranscript: true, hasSummary: true)

        let resolved = LibrarySelection.resolve(current: stale, shown: [newer, refreshed])

        XCTAssertEqual(
            resolved, refreshed,
            "After a retranscription the list holds a new MeetingSummary for the same folder. Matching on the whole value lost the selection and jumped to the first row; the match must be by folder, and the refreshed copy must win over the stale one.")
        XCTAssertEqual(resolved?.hasSummary, true)
    }

    func testASelectedMeetingThatLeftTheListFallsBackToTheNewest() {
        let gone = MeetingSummary(directory: URL(fileURLWithPath: "/tmp/clew/2026-11-05_0931"), hasTranscript: true, hasSummary: true)
        let newest = MeetingSummary(directory: URL(fileURLWithPath: "/tmp/clew/2026-11-06_1000"), hasTranscript: true, hasSummary: true)
        let older = MeetingSummary(directory: URL(fileURLWithPath: "/tmp/clew/2026-11-04_0800"), hasTranscript: true, hasSummary: true)

        XCTAssertEqual(LibrarySelection.resolve(current: gone, shown: [newest, older]), newest)
    }
}

final class LibraryWindowDeleteWiringTests: XCTestCase {
    private func librarySource() throws -> String {
        try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Sources/OwnscribeMenuBar/LibraryWindow.swift"),
            encoding: .utf8)
    }

    private func balancedBlock(startingAt index: String.Index, in text: String) -> (body: String, end: String.Index)? {
        guard let open = text[index...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var cursor = open
        while cursor < text.endIndex {
            if text[cursor] == "{" { depth += 1 }
            if text[cursor] == "}" {
                depth -= 1
                if depth == 0 {
                    return (String(text[text.index(after: open)..<cursor]), text.index(after: cursor))
                }
            }
            cursor = text.index(after: cursor)
        }
        return nil
    }

    private func destructiveButtons(in source: String) -> [(action: String, label: String)] {
        var found: [(action: String, label: String)] = []
        var searchFrom = source.startIndex
        while let range = source.range(of: "Button(role: .destructive)", range: searchFrom..<source.endIndex) {
            searchFrom = range.upperBound
            guard let action = balancedBlock(startingAt: range.upperBound, in: source),
                  let label = balancedBlock(startingAt: action.end, in: source)
            else { continue }
            found.append((action.body, label.body))
        }
        return found
    }

    func testTheToolbarTrashButtonOpensTheConfirmationForTheSelectedMeeting() throws {
        let buttons = destructiveButtons(in: try librarySource())
        let toolbar = try XCTUnwrap(buttons.first { $0.label.contains("\"Mettre à la corbeille…\"") }, "no toolbar trash button found")

        XCTAssertTrue(
            toolbar.action.contains("meetingPendingDeletion = selectedMeeting"),
            "The toolbar trash button must ask for confirmation of the selected meeting; an empty action is a dead control the suite never noticed.")
    }

    func testTheRowContextMenuOpensTheConfirmationForThatRow() throws {
        let buttons = destructiveButtons(in: try librarySource())
        let menu = try XCTUnwrap(
            buttons.first { $0.action.contains("onDelete(meeting)") },
            "no context-menu delete found: the row menu's destructive item must hand its own row to onDelete")
        XCTAssertTrue(menu.label.contains("Mettre à la corbeille…"), "the menu and the toolbar use the same verb, and the dialog confirms it")

        XCTAssertTrue(menu.action.contains("onDelete(meeting)"), "the right-click delete must hand its own row to the confirmation")
    }

    func testBackspaceOnTheSelectedRowAsksForConfirmation() throws {
        let source = try librarySource()
        let marker = try XCTUnwrap(source.range(of: ".onDeleteCommand"), "⌫ on the selected row must ask too")
        let action = try XCTUnwrap(balancedBlock(startingAt: marker.upperBound, in: source)).body

        XCTAssertTrue(
            action.contains("onDelete(selection)"),
            "The ⌫ handler must hand the selected row to the confirmation; an empty handler is a dead shortcut the suite never noticed.")
    }

    func testDeleteMeetingHasExactlyOneCallerAndItsOutcomeFeedsTheAlert() throws {
        let source = try librarySource()
        let marker = try XCTUnwrap(source.range(of: "private func confirmDeletion(of meeting: MeetingSummary)"), "confirmDeletion is gone")
        let body = try XCTUnwrap(balancedBlock(startingAt: marker.upperBound, in: source)).body

        XCTAssertEqual(
            source.components(separatedBy: "appState.deleteMeeting(").count - 1, 1,
            "deleteMeeting must have exactly one caller so no control can bypass the dialog")
        XCTAssertTrue(body.contains("appState.deleteMeeting(directory: meeting.directory)"), "confirmDeletion must perform the deletion")
        XCTAssertTrue(
            body.contains("deletionAlert = MeetingDeletionPrompt.alert(for:"),
            "the outcome of the deletion must reach the alert; dropping it turns a refusal into silence, which looks like success")
        XCTAssertTrue(source.contains(".confirmationDialog("), "a delete must never happen without confirmation")
    }

    func testAnUnsuccessfulDeletionKeepsTheSelectionBecauseTheListDecidesWhatIsSelectedAfterwards() throws {
        let source = try librarySource()
        let marker = try XCTUnwrap(source.range(of: "private func confirmDeletion(of meeting: MeetingSummary)"), "confirmDeletion is gone")
        let body = try XCTUnwrap(balancedBlock(startingAt: marker.upperBound, in: source)).body

        XCTAssertFalse(
            body.contains("selectedMeeting = nil"),
            "Clearing the selection before the outcome is known strands the detail pane on a refusal: the refreshed list is equal, onChange never fires, and nothing re-selects. LibrarySelection.resolve already falls back to the newest row when the deleted one leaves the list.")
    }

    func testTheConfirmationButtonActuallyPerformsTheDeletion() throws {
        let source = try librarySource()
        let marker = try XCTUnwrap(
            source.range(of: "Button(\"Mettre à la corbeille\", role: .destructive)"), "no confirmation button found")
        let action = try XCTUnwrap(balancedBlock(startingAt: marker.upperBound, in: source)).body

        XCTAssertTrue(
            action.contains("confirmDeletion(of: meeting)"),
            "The dialog's destructive button must call confirmDeletion; without it every delete path opens the dialog and nothing is ever deleted.")
    }
}

final class MenuBarMeetingListTests: XCTestCase {
    func testTheMenuBarStillTrimsTheMeetingListToFiveWhileTheLibraryShowsEverything() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Sources/OwnscribeMenuBar/PopoverRecentsZone.swift"),
            encoding: .utf8)

        XCTAssertTrue(
            source.contains("limit: PopoverLayout.recentLimit"),
            "refreshRecentMeetings() no longer limits the list, so the menu bar must trim it itself or a 60-meeting archive becomes a 60-row menu.")
        XCTAssertEqual(PopoverLayout.recentLimit, 5)
        XCTAssertFalse(source.contains("ForEach(appState.recentMeetings)"), "an untrimmed ForEach over the whole archive in the menu bar")
    }
}
