import XCTest
@testable import OwnscribeMenuBar

final class InventedLibraryTests: XCTestCase {
    private var home: URL!
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_795_000_000)

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("invented-library-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    private func meetings(variant: InventedLibrary.Variant = .richestNewest) -> [MeetingSummary] {
        InventedLibrary.build(at: home, now: now, calendar: calendar, variant: variant)
        return RecentTranscriptsStore.recentMeetings(in: home.appendingPathComponent("clew"))
    }

    func testTheProductionStoreListsTheInventedMeetingsNewestFirstWithTheirSummaries() {
        let listed = meetings()

        XCTAssertGreaterThanOrEqual(listed.count, 6)
        XCTAssertEqual(listed.map(\.id), listed.sorted { $0.directory.lastPathComponent > $1.directory.lastPathComponent }.map(\.id))
        XCTAssertTrue(listed.contains { $0.hasSummary }, "the positive state, a meeting with a summary, must exist")
        XCTAssertTrue(listed.contains { !$0.hasSummary }, "the default state, a meeting without a summary, must exist")
    }

    func testTheRichMeetingParsesAsThreeVoicesWithShortInterjections() throws {
        let rich = try XCTUnwrap(meetings().first { $0.directory.lastPathComponent.hasSuffix("revue-plan-de-bascule") })

        let transcript = try TranscriptDocument(contentsOf: rich.directory.appendingPathComponent("transcript.md"))

        XCTAssertEqual(transcript.speakers, ["Owner", "Lucie", "Hugo"])
        XCTAssertEqual(transcript.duration, 72 * 60)
        XCTAssertGreaterThanOrEqual(transcript.utterances.filter(\.isBackchannel).count, 8)
        XCTAssertGreaterThanOrEqual(transcript.utterances.filter { !$0.isBackchannel }.count, 20)
    }

    func testSixOfSevenKeyPointsAreAnchoredThroughTheProductionLoaders() throws {
        let rich = try XCTUnwrap(meetings().first { $0.directory.lastPathComponent.hasSuffix("revue-plan-de-bascule") })
        let configURL = home.appendingPathComponent(".config/clew/config.toml")

        let keyPoints = try XCTUnwrap(
            MeetingInspectorState.loadKeyPointsWithAnchors(from: rich.directory, configURL: configURL))
        let summary = try XCTUnwrap(AnchoringSummaryCalculator.summary(for: keyPoints))

        XCTAssertEqual(summary, AnchoringSummary(anchored: 6, total: 7))
        XCTAssertEqual(rich.actionItemCount, 2)
        XCTAssertEqual(rich.unanchoredClaimCount, 1)
    }

    func testMeetingsWithoutASummaryHaveNoSlugSoTheirRowShowsTheFirstSpokenLine() {
        let listed = meetings()
        let slugless = listed.filter { $0.directory.lastPathComponent.filter { $0 == "_" }.count == 1 }

        XCTAssertGreaterThanOrEqual(slugless.count, 3, "the real library's summary-less meetings have no title slug, so their list row is the first spoken line")
        for meeting in slugless {
            XCTAssertFalse(meeting.hasSummary, "\(meeting.directory.lastPathComponent)")
            XCTAssertTrue(meeting.displayTitle.count > 40, "a spoken line, not a time: \(meeting.displayTitle)")
        }
    }

    func testTheEnvelopeIs500BucketsAndTheEngineIsDeclared() throws {
        let rich = try XCTUnwrap(meetings().first { $0.directory.lastPathComponent.hasSuffix("revue-plan-de-bascule") })

        XCTAssertEqual(EnvelopeDocument.load(from: rich.directory)?.buckets.count, 500)
        XCTAssertNotNil(TranscriptionEngineInfo.load(from: rich.directory))
    }

    func testAMeetingWithASingleVoiceAndNoSummaryExists() throws {
        let single = try XCTUnwrap(meetings().first { $0.directory.lastPathComponent.hasSuffix("test-micro") })

        let transcript = try TranscriptDocument(contentsOf: single.directory.appendingPathComponent("transcript.md"))

        XCTAssertEqual(transcript.speakers.count, 1)
        XCTAssertFalse(single.hasSummary)
    }

    func testFolderNamesAreRelativeToNowSoTodayAndYesterdayExist() {
        let names = meetings().map { $0.directory.lastPathComponent }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: now)
        let yesterday = formatter.string(from: calendar.date(byAdding: .day, value: -1, to: now)!)

        XCTAssertTrue(names.contains { $0.hasPrefix(today) })
        XCTAssertTrue(names.contains { $0.hasPrefix(yesterday) })
    }

    func testTheTwinVariantPutsADifferentMeetingFirstSoTheRichRowCanBeSeenUnselected() {
        let richestNewest = meetings(variant: .richestNewest).first?.directory.lastPathComponent
        try? FileManager.default.removeItem(at: home)
        let twin = meetings(variant: .plainNewest).first?.directory.lastPathComponent

        XCTAssertNotEqual(richestNewest, twin)
        XCTAssertTrue(richestNewest?.hasSuffix("revue-plan-de-bascule") == true)
    }

    func testNothingInventedLooksLikeAnAudioOrAnInProgressRecording() throws {
        _ = meetings()
        let all = try XCTUnwrap(
            FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)?.allObjects as? [URL])

        XCTAssertFalse(all.contains { $0.pathExtension == "wav" || $0.lastPathComponent.hasSuffix(".tmp.wav") })
    }
}
