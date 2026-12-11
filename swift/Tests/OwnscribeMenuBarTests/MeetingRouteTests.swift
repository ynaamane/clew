import XCTest
@testable import OwnscribeMenuBar

final class WindowOpenRouteMeetingTests: XCTestCase {
    private func id(_ text: String) -> String? { WindowOpenRoute.meetingID(for: URL(string: text)!) }

    func testThePathFormCarriesTheFolderName() {
        XCTAssertEqual(id("clew://library/2026-11-26_1130_revue-plan-bascule"), "2026-11-26_1130_revue-plan-bascule")
    }

    func testTheTripleSlashFormAndTheQueryFormCarryItToo() {
        XCTAssertEqual(id("clew:///library/2026-11-26_1130_revue"), "2026-11-26_1130_revue")
        XCTAssertEqual(id("clew://library?meeting=2026-11-26_1130_revue"), "2026-11-26_1130_revue")
        XCTAssertEqual(id("clew://library/?meeting=2026-11-26_1130_revue"), "2026-11-26_1130_revue")
    }

    func testThePlainLibraryUrlCarriesNoMeeting() {
        XCTAssertNil(id("clew://library"))
        XCTAssertNil(id("clew://library/"))
        XCTAssertNil(id("clew://library?meeting="))
    }

    func testAForeignSchemeOrDestinationCarriesNoMeeting() {
        XCTAssertNil(id("http://library/2026-11-26_1130_revue"))
        XCTAssertNil(id("otherapp://library/2026-11-26_1130_revue"))
        XCTAssertNil(id("clew://record/2026-11-26_1130_revue"))
    }

    func testAFolderNameThatCouldEscapeTheLibraryIsRefused() {
        XCTAssertNil(id("clew://library/.."))
        XCTAssertNil(id("clew://library/%2E%2E"))
        XCTAssertNil(id("clew://library/a%2Fb"))
        XCTAssertNil(id("clew://library?meeting=../x"))
        XCTAssertNil(id("clew://library/a/b"), "one folder name, not a path")
    }

    func testTheSchemeIsMatchedCaseInsensitivelyAsForTheScene() {
        XCTAssertEqual(id("CLEW://Library/2026-11-26_1130_revue"), "2026-11-26_1130_revue")
    }

    func testAMeetingUrlStillOpensTheLibraryScene() {
        XCTAssertEqual(WindowOpenRoute.scene(for: URL(string: "clew://library/2026-11-26_1130_revue")!), LibraryWindow.sceneID)
        XCTAssertEqual(WindowOpenRoute.scene(for: URL(string: "clew:///library/2026-11-26_1130_revue")!), LibraryWindow.sceneID)
        XCTAssertEqual(WindowOpenRoute.scene(for: URL(string: "clew://library?meeting=2026-11-26_1130_revue")!), LibraryWindow.sceneID)
    }

    func testTheDestinationIsTheFirstSegmentSoALibraryNamedFolderUnderAnotherDestinationDoesNotOpenIt() {
        XCTAssertNil(WindowOpenRoute.scene(for: URL(string: "clew://record/library")!))
        XCTAssertNil(WindowOpenRoute.scene(for: URL(string: "clew:///record/library")!))
    }
}

@MainActor
final class UrlOpenHandlerMeetingTests: XCTestCase {
    override func tearDown() {
        UrlOpenHandler.shared.openScene = nil
        UrlOpenHandler.shared.openMeeting = nil
        super.tearDown()
    }

    func testAMeetingUrlRequestsTheMeetingBeforeItOpensTheWindowSoTheWindowFindsItOnAppear() {
        var events: [String] = []
        UrlOpenHandler.shared.openMeeting = { events.append("meeting:\($0)") }
        UrlOpenHandler.shared.openScene = { _ in events.append("scene") }

        UrlOpenHandler.shared.handle(URL(string: "clew://library/2026-11-26_1130_revue")!)

        XCTAssertEqual(events, ["meeting:2026-11-26_1130_revue", "scene"])
    }

    func testThePlainLibraryUrlRequestsNoMeeting() {
        var meetings: [String] = []
        var scenes = 0
        UrlOpenHandler.shared.openMeeting = { meetings.append($0) }
        UrlOpenHandler.shared.openScene = { _ in scenes += 1 }

        UrlOpenHandler.shared.handle(URL(string: "clew://library")!)

        XCTAssertTrue(meetings.isEmpty)
        XCTAssertEqual(scenes, 1)
    }

    func testAnUnsafeFolderNameStillOpensTheLibraryButSelectsNothing() {
        var meetings: [String] = []
        var scenes = 0
        UrlOpenHandler.shared.openMeeting = { meetings.append($0) }
        UrlOpenHandler.shared.openScene = { _ in scenes += 1 }

        UrlOpenHandler.shared.handle(URL(string: "clew://library/..")!)

        XCTAssertTrue(meetings.isEmpty)
        XCTAssertEqual(scenes, 1)
    }

    func testAForeignUrlRequestsNothingAtAll() {
        var meetings: [String] = []
        UrlOpenHandler.shared.openMeeting = { meetings.append($0) }
        UrlOpenHandler.shared.openScene = { _ in }

        UrlOpenHandler.shared.handle(URL(string: "http://library/2026-11-26_1130_revue")!)

        XCTAssertTrue(meetings.isEmpty)
    }
}

final class LibrarySelectionRequestTests: XCTestCase {
    private func meeting(_ folder: String) -> MeetingSummary { FrenchCalendarFixture.meeting(folder) }
    private let a = "2026-11-26_1130_a"
    private let b = "2026-11-25_1640_b"
    private let c = "2026-11-24_1530_c"

    func testARequestedFolderWinsOverTheCurrentSelection() {
        let shown = [meeting(a), meeting(b), meeting(c)]

        let selected = LibrarySelection.resolve(current: shown[0], shown: shown, requestedFolderName: c)

        XCTAssertEqual(selected?.directory.lastPathComponent, c)
    }

    func testARequestedFolderThatIsNotShownFallsBackToTheUsualRule() {
        let shown = [meeting(a), meeting(b)]

        let selected = LibrarySelection.resolve(current: shown[1], shown: shown, requestedFolderName: c)

        XCTAssertEqual(selected?.directory.lastPathComponent, b)
    }

    func testNoRequestKeepsTheCurrentBehaviour() {
        let shown = [meeting(a), meeting(b)]

        XCTAssertEqual(LibrarySelection.resolve(current: shown[1], shown: shown, requestedFolderName: nil), shown[1])
        XCTAssertEqual(LibrarySelection.resolve(current: nil, shown: shown, requestedFolderName: nil), shown[0])
    }

    func testTheFolderNameIsMatchedExactlyNotByPrefix() {
        let shown = [meeting("2026-11-26_1130_revue-plan"), meeting("2026-11-26_1130_revue")]

        let selected = LibrarySelection.resolve(current: nil, shown: shown, requestedFolderName: "2026-11-26_1130_revue")

        XCTAssertEqual(
            selected?.directory.lastPathComponent, "2026-11-26_1130_revue",
            "the longer name comes first in the list: a prefix match would take it for the shorter request")
    }

    func testTheRequestedMeetingIsLookedUpInTheWholeLibraryNotOnlyInTheFilteredList() {
        let all = [meeting(a), meeting(b), meeting(c)]

        XCTAssertEqual(LibrarySelection.requestedMeeting(folderName: c, in: all)?.directory.lastPathComponent, c)
        XCTAssertNil(LibrarySelection.requestedMeeting(folderName: "absent", in: all))
        XCTAssertNil(LibrarySelection.requestedMeeting(folderName: nil, in: all))
    }
}

@MainActor
final class AppStateRequestedMeetingTests: XCTestCase {
    private func makeState() -> AppState {
        SliceDTestState.make()
    }

    func testARequestIsKeptUntilTheLibraryConsumesIt() {
        let state = makeState()

        XCTAssertNil(state.requestedMeetingFolder)
        state.requestMeeting(folderName: "2026-11-26_1130_revue")
        XCTAssertEqual(state.requestedMeetingFolder, "2026-11-26_1130_revue")
        state.consumeRequestedMeeting()
        XCTAssertNil(state.requestedMeetingFolder)
    }

    func testALaterRequestReplacesAnEarlierOneThatNobodyConsumed() {
        let state = makeState()

        state.requestMeeting(folderName: "2026-11-26_1130_a")
        state.requestMeeting(folderName: "2026-11-25_1640_b")

        XCTAssertEqual(state.requestedMeetingFolder, "2026-11-25_1640_b")
    }
}
