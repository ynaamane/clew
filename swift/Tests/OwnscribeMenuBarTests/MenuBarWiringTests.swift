import XCTest
@testable import OwnscribeMenuBar

final class MenuBarWiringTests: XCTestCase {
    func testTheMenuBarItemIsBuiltFromALabelViewNotFromATitleAndASymbol() throws {
        let app = try SourceGuard.text("OwnscribeMenuBarApp.swift")

        XCTAssertFalse(app.contains("MenuBarExtra(\"Clew\", systemImage:"), "a title-and-symbol item can show a glyph but never a word or a time")
        XCTAssertTrue(app.contains("} label: {\n            MenuBarStatusLabel(appState: appState)"), "the label reads the live state")
        XCTAssertTrue(app.contains(".menuBarExtraStyle(.window)"))
    }

    func testTheLabelDrawsTheStatusFromThePhaseTheMuteAndTheObservedClock() throws {
        let label = try SourceGuard.text("MenuBarStatus.swift")

        XCTAssertTrue(
            label.contains("MenuBarStatus.presentation(phase: appState.phase, indicator: appState.muteIndicator, now: appState.clockNow)"),
            "every input is live: a constant here would draw a state the app is not in")
        XCTAssertFalse(label.contains("TimelineView"), "a TimelineView in a status item label may freeze; the observed clock is the tested route")
        XCTAssertTrue(label.contains(".monospacedDigit()"))
        XCTAssertTrue(label.contains(".accessibilityLabel(\"Clew\")"))
        XCTAssertTrue(label.contains(".accessibilityValue(status.accessibilityValue)"))
        XCTAssertTrue(label.contains(".help(status.help)"))
    }

    func testTheLabelShowsShapeAndWordsSoItSurvivesTheMonochromeTemplate() throws {
        let label = try SourceGuard.text("MenuBarStatus.swift")

        XCTAssertTrue(label.contains("if let symbol = status.leadingSymbol"))
        XCTAssertTrue(label.contains("if let word = status.word"))
        XCTAssertTrue(label.contains("if status.showsRecordingDot"))
        XCTAssertTrue(label.contains("Image(systemName: \"circle.fill\")"))
        XCTAssertTrue(label.contains("if let elapsed = status.elapsed"))
    }

    func testTheAppRegistersTheMeetingOpenerNextToTheSceneOpener() throws {
        let app = try SourceGuard.text("OwnscribeMenuBarApp.swift")
        let registration = try SourceGuard.block(after: "private func registerUrlOpeners()", in: app)

        XCTAssertTrue(registration.contains("openScene: { _ in showLibrary() }"), registration)
        XCTAssertTrue(
            registration.contains("openMeeting: { folderName in appState.requestMeeting(folderName: folderName) }"),
            "both openers are handed over together, so a URL that arrived early is replayed with its meeting: \(registration)")
    }
}

final class LibraryRequestWiringTests: XCTestCase {
    func testTheWindowAppliesAPendingRequestOnAppearAndWheneverOneArrives() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let task = try SourceGuard.block(after: ".task", in: window)

        XCTAssertTrue(task.contains("applyRequestedMeeting()"), "the window may open because of the request: the first thing it does is honour it")
        XCTAssertTrue(window.contains(".onChange(of: appState.requestedMeetingFolder)"))
    }

    func testApplyingTheRequestWidensTheViewResolvesThroughTheSelectionRuleAndConsumesIt() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let apply = try SourceGuard.block(after: "private func applyRequestedMeeting()", in: window)

        XCTAssertTrue(apply.contains("guard appState.requestedMeetingFolder != nil"))
        XCTAssertTrue(apply.contains("selectedFilter = .all"), "a filter that hides the requested meeting would make the request look ignored")
        XCTAssertTrue(apply.contains("searchQuery = \"\""))
        XCTAssertTrue(apply.contains("LibrarySelection.resolve(current: selectedMeeting, shown: appState.recentMeetings, requestedFolderName: appState.requestedMeetingFolder)"))
        XCTAssertTrue(apply.contains("appState.consumeRequestedMeeting()"), "an unconsumed request would re-select the same meeting on every refresh")
        let resolve = try XCTUnwrap(SourceGuard.position(of: "LibrarySelection.resolve(", in: apply))
        let consume = try XCTUnwrap(SourceGuard.position(of: "appState.consumeRequestedMeeting()", in: apply))
        XCTAssertLessThan(resolve, consume)
    }

    func testTheEmptyDetailComesFromTheTestedContentAndOffersRecordingOnlyWhenIdle() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let empty = try SourceGuard.block(after: "private struct LibraryEmptyState: View", in: window)

        XCTAssertTrue(empty.contains("LibraryEmptyContent.make(\n            hasMeetings: hasMeetings, isRecording: isRecording, hasShownMeetings: hasShownMeetings)"))
        XCTAssertTrue(empty.contains("ContentUnavailableView"))
        XCTAssertTrue(empty.contains("if let actionTitle = content.actionTitle"))
        XCTAssertTrue(empty.contains("Task { await appState.toggleRecording() }"))
        XCTAssertTrue(window.contains("LibraryEmptyState(\n                    hasMeetings: !appState.recentMeetings.isEmpty,"))
    }
}
