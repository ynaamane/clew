import XCTest
@testable import OwnscribeMenuBar

@MainActor
final class UrlOpenHandlerTests: XCTestCase {
    override func tearDown() {
        UrlOpenHandler.shared.openScene = nil
        super.tearDown()
    }

    func testTheLibraryUrlReachesTheSceneOpener() {
        var opened: [String] = []
        UrlOpenHandler.shared.openScene = { opened.append($0) }

        UrlOpenHandler.shared.handle(URL(string: "clew://library")!)

        XCTAssertEqual(
            opened, [LibraryWindow.sceneID],
            "the URL must reach the opener, not merely parse: the window is otherwise reachable only "
                + "by a mouse click on an accessibility-opaque popover")
    }

    func testAnUnknownUrlOpensNothing() {
        var opened: [String] = []
        UrlOpenHandler.shared.openScene = { opened.append($0) }

        UrlOpenHandler.shared.handle(URL(string: "clew://nope")!)
        UrlOpenHandler.shared.handle(URL(string: "http://library")!)

        XCTAssertTrue(
            opened.isEmpty,
            "opening a window for any URL would let a web page pop this app to the foreground")
    }

    func testTheBundleDeclaresTheSchemeItHandles() throws {
        let plist = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/MenuBarApp-Info.plist")

        let contents = try XCTUnwrap(
            NSDictionary(contentsOf: plist) as? [String: Any],
            "the shipped Info.plist must be readable; build-app.sh copies this exact file")

        let schemes = (contents["CFBundleURLTypes"] as? [[String: Any]])?
            .compactMap { $0["CFBundleURLSchemes"] as? [String] }
            .flatMap { $0 } ?? []

        XCTAssertTrue(
            schemes.contains(WindowOpenRoute.scheme),
            "the handler is inert without the declaration: macOS routes clew:// only to a bundle "
                + "that claims the scheme, so shipping the code alone changes nothing")
    }

    func testAUrlThatArrivesBeforeTheOpenersAreRegisteredIsReplayedOnceTheyAre() {
        let handler = UrlOpenHandler()
        var scenes: [String] = []
        var meetings: [String] = []

        handler.handle(URL(string: "clew://library/2026-11-26_1130_revue-plan-bascule")!)
        XCTAssertTrue(scenes.isEmpty && meetings.isEmpty, "precondition: nothing to open it with yet")
        handler.register(openScene: { scenes.append($0) }, openMeeting: { meetings.append($0) })

        XCTAssertEqual(scenes, [LibraryWindow.sceneID], "a cold start is the case where the URL comes first")
        XCTAssertEqual(meetings, ["2026-11-26_1130_revue-plan-bascule"])
    }

    func testAReplayedUrlIsConsumedAndNotReplayedAgainByALaterRegistration() {
        let handler = UrlOpenHandler()
        var scenes: [String] = []

        handler.handle(URL(string: "clew://library")!)
        handler.register(openScene: { scenes.append($0) }, openMeeting: { _ in })
        handler.register(openScene: { scenes.append($0) }, openMeeting: { _ in })

        XCTAssertEqual(scenes.count, 1)
    }

    func testOnlyTheLatestEarlyUrlIsKept() {
        let handler = UrlOpenHandler()
        var meetings: [String] = []

        handler.handle(URL(string: "clew://library/2026-11-25_1000_a")!)
        handler.handle(URL(string: "clew://library/2026-11-26_1130_b")!)
        handler.register(openScene: { _ in }, openMeeting: { meetings.append($0) })

        XCTAssertEqual(meetings, ["2026-11-26_1130_b"])
    }

    func testAForeignUrlIsNeverQueued() {
        let handler = UrlOpenHandler()
        var scenes: [String] = []

        handler.handle(URL(string: "http://library")!)
        handler.handle(URL(string: "clew://nope")!)
        handler.register(openScene: { scenes.append($0) }, openMeeting: { _ in })

        XCTAssertTrue(scenes.isEmpty, "queuing anything would let a web page pop the app to the foreground at the next registration")
    }

    func testAUrlThatArrivesAfterRegistrationStillOpensImmediately() {
        let handler = UrlOpenHandler()
        var scenes: [String] = []
        handler.register(openScene: { scenes.append($0) }, openMeeting: { _ in })

        handler.handle(URL(string: "clew://library")!)

        XCTAssertEqual(scenes, [LibraryWindow.sceneID])
    }

    func testTheAppRegistersTheOpenersFromTheAlwaysAliveMenuBarLabelToo() throws {
        let app = try SourceGuard.text("OwnscribeMenuBarApp.swift")
        let labelStart = try XCTUnwrap(app.range(of: "label: {"))
        let label = String(app[labelStart.upperBound...].prefix(160))
        let contentStart = try XCTUnwrap(app.range(of: "MenuBarContentView()"))
        let content = String(app[contentStart.upperBound...].prefix(160))

        XCTAssertTrue(label.contains("MenuBarStatusLabel(appState: appState)"))
        XCTAssertTrue(label.contains(".task { registerUrlOpeners() }"), "the popover content only appears on the first click; the label exists from launch: \(label)")
        XCTAssertTrue(content.contains(".task { registerUrlOpeners() }"), content)
        XCTAssertTrue(try SourceGuard.block(after: "private func registerUrlOpeners()", in: app).contains("UrlOpenHandler.shared.register("))
    }
}
