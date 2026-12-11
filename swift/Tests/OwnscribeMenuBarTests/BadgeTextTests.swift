import XCTest
@testable import OwnscribeMenuBar

final class BadgeTextTests: XCTestCase {
    private func meeting(
        _ name: String,
        transcript: Bool = true,
        summary: Bool = true,
        actions: Int? = 0,
        unanchored: Int? = 0
    ) -> MeetingSummary {
        MeetingSummary(
            directory: URL(fileURLWithPath: "/tmp/\(name)"),
            hasTranscript: transcript,
            hasSummary: summary,
            actionItemCount: actions,
            unanchoredClaimCount: unanchored
        )
    }

    func testBadgeForNilCountReturnsNil() {
        let item = LibrarySidebarItem(
            id: "test", title: "Test", filter: .all, count: nil, hasUnknowns: false, children: [])

        let badge = BadgeText.badgeText(for: item)

        XCTAssertNil(badge, "No count means no badge")
    }

    func testBadgeForZeroCountShowsZero() {
        let item = LibrarySidebarItem(
            id: "test", title: "Test", filter: .all, count: 0, hasUnknowns: false, children: [])

        let badge = BadgeText.badgeText(for: item)

        XCTAssertEqual(badge, "0", "A real zero count renders as '0'")
    }

    func testBadgeForPositiveCountShowsNumber() {
        let item = LibrarySidebarItem(
            id: "test", title: "Test", filter: .all, count: 3, hasUnknowns: false, children: [])

        let badge = BadgeText.badgeText(for: item)

        XCTAssertEqual(badge, "3")
    }

    private func badge(for filter: LibraryFilter, in meetings: [MeetingSummary]) -> String? {
        let item = LibrarySidebar.sections(for: meetings)
            .flatMap(\.items)
            .first { $0.filter == filter }
        return item.flatMap(BadgeText.badgeText(for:))
    }

    func testUnanchoredBadgeShowsPlusWhenSomeMeetingsLackAnchoringData() {
        let badge = badge(
            for: .unanchored,
            in: [meeting("checked", unanchored: 1), meeting("unchecked", unanchored: nil)])

        XCTAssertEqual(
            badge, "1+",
            "When some meetings lack anchoring data, the badge must show '1+' not '1' — a bare number claims completeness")
    }

    func testUnanchoredBadgeShowsPlainNumberWhenAllMeetingsAreChecked() {
        let badge = badge(
            for: .unanchored,
            in: [
                meeting("checked1", unanchored: 1),
                meeting("checked2", unanchored: 0),
                meeting("checked3", unanchored: 2)
            ])

        XCTAssertEqual(badge, "2", "When all meetings have anchoring data, show the plain count")
    }

    func testUnanchoredBadgeShowsZeroWhenAllCheckedAndNoneHaveIssues() {
        let badge = badge(
            for: .unanchored,
            in: [meeting("checked1", unanchored: 0), meeting("checked2", unanchored: 0)])

        XCTAssertEqual(badge, "0", "When all meetings are checked and clean, show '0' not nil")
    }

    func testActionsBadgeShowsPlusWhenSomeMeetingsLackActionData() {
        let badge = badge(
            for: .withActions,
            in: [meeting("checked", actions: 2), meeting("unchecked", actions: nil)])

        XCTAssertEqual(
            badge, "1+",
            "Same principle applies to action items: nil means unknown, not zero")
    }

    func testTheRealLibraryOnDiskWouldNotClaimCompleteness() {
        let sixMeetingsLikeTheUsersDisk = (1...6).map { meeting("m\($0)", unanchored: nil) }

        XCTAssertEqual(
            badge(for: .unanchored, in: sixMeetingsLikeTheUsersDisk), "—",
            "no meeting on the real disk has usable anchors, so a '0' would read as 'zero problems' when the truth is that nothing was checked; a dash says it was not computed")
    }

    func testZeroKnownWithUnknownsIsADashButZeroKnownWithNoUnknownsIsAnAnswer() {
        let noneChecked = badge(for: .unanchored, in: [meeting("a", unanchored: nil)])
        let allCheckedAndClean = badge(for: .unanchored, in: [meeting("a", unanchored: 0)])

        XCTAssertEqual(noneChecked, "—", "a count of zero over unchecked meetings is not a finding, and not a zero either")
        XCTAssertNotEqual(noneChecked, "0")
        XCTAssertEqual(
            allCheckedAndClean, "0",
            "but a real zero, measured over meetings that were all checked, is information worth showing")
    }

    func testTheActionsCountIsADashUntilAnyMeetingHasBeenIndexed() {
        XCTAssertEqual(badge(for: .withActions, in: [meeting("a", actions: nil)]), "—")
        XCTAssertEqual(badge(for: .withActions, in: [meeting("a", actions: 0)]), "0")
    }

    func testTheHelpExplainsAnAbsentCountInsteadOfLeavingItUnexplained() {
        let dash = LibrarySidebarItem(id: "u", title: "Non ancrées", filter: .unanchored, count: 0, hasUnknowns: true, children: [])
        let partial = LibrarySidebarItem(id: "u", title: "Non ancrées", filter: .unanchored, count: 2, hasUnknowns: true, children: [])
        let exact = LibrarySidebarItem(id: "a", title: "Toutes", filter: .all, count: 3, hasUnknowns: false, children: [])
        let none = LibrarySidebarItem(id: "s", title: "Sam", filter: .speaker("Sam"), count: nil, hasUnknowns: false, children: [])

        XCTAssertEqual(BadgeText.help(for: dash), "Pas encore calculé")
        XCTAssertEqual(BadgeText.help(for: partial), "Au moins 2 : pas encore calculé pour toutes les réunions")
        XCTAssertNil(BadgeText.help(for: exact), "a real count needs no excuse")
        XCTAssertNil(BadgeText.help(for: none))
    }

    func testTheSpokenValueNeverReadsADashAsPunctuation() {
        func item(count: Int?, unknowns: Bool) -> LibrarySidebarItem {
            LibrarySidebarItem(id: "u", title: "Non ancrées", filter: .unanchored, count: count, hasUnknowns: unknowns, children: [])
        }

        XCTAssertEqual(BadgeText.spokenValue(for: item(count: 0, unknowns: true)), "pas encore calculé")
        XCTAssertEqual(BadgeText.spokenValue(for: item(count: 2, unknowns: true)), "au moins 2")
        XCTAssertEqual(BadgeText.spokenValue(for: item(count: 5, unknowns: false)), "5")
        XCTAssertNil(BadgeText.spokenValue(for: item(count: nil, unknowns: false)))
    }

    func testTheSidebarRowRendersThatHelpAndNoBareZeroFallback() throws {
        let sidebar = try SourceGuard.text("LibrarySidebarView.swift")

        XCTAssertTrue(sidebar.contains("BadgeText.help(for: item)"), "the tested help text must reach the row")
        XCTAssertTrue(sidebar.contains("BadgeText.badgeText(for: item)"))
        XCTAssertTrue(sidebar.contains("BadgeText.spokenValue(for: item)"), "VoiceOver must not read the dash as punctuation")
        XCTAssertFalse(sidebar.contains("?? \"0\""), "an absent count rendered as 0 is the lie this type exists to prevent")
    }
}
