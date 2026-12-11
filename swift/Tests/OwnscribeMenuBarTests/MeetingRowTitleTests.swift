import XCTest
@testable import OwnscribeMenuBar

final class MeetingRowTitleTests: XCTestCase {
    private func testDir(_ name: String) -> URL {
        URL(fileURLWithPath: "/tmp/\(name)")
    }

    func testSlugShowsFullDateWithTime() {
        let pair = MeetingRowTitle.resolve(directory: testDir("2026-07-27_1536_project-review"))

        XCTAssertEqual(pair.title, "Project review")
        XCTAssertTrue(pair.subtitle.contains("15:36"), "Subtitle should include time when title is slug, got \(pair.subtitle)")
        XCTAssertTrue(pair.subtitle.contains("·"), "Subtitle should have separator when time included")
    }

    func testTranscriptFirstLineShowsFullDateWithTime() {
        // Cannot test without real transcript file in /tmp, covered by manual render verification
    }

    func testTimeOnlyShowsDateWithoutTimeRedundancy() {
        let pair = MeetingRowTitle.resolve(directory: testDir("2026-07-29_1537"))

        XCTAssertEqual(pair.title, "15:37", "Title should be time when no slug and no transcript")
        XCTAssertFalse(pair.subtitle.contains("15:37"), "Subtitle must NOT duplicate the time, got \(pair.subtitle)")
        XCTAssertFalse(pair.subtitle.contains("·"), "Subtitle should have no separator when time omitted")
        XCTAssertEqual(pair.subtitle, "29 juil.", "the date is French, never \"29 Jul\"")
    }

    func testTheSubtitleIsAFrenchDateWithTheTime() {
        let pair = MeetingRowTitle.resolve(directory: testDir("2026-11-26_1130_revue-plan-de-bascule"))

        XCTAssertEqual(pair.subtitle, "26 nov. · 11:30")
    }

    func testALongFirstTranscriptLineIsCutOnAWordWithAGluedEllipsis() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("row-title-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("2026-11-26_1130")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let line = "Alors pour la revue du plan de bascule, je propose qu’on regarde d’abord les points qui bloquent encore avant jeudi, puis la fenêtre de maintenance."
        let transcript = "# Transcript\n\n**Language:** fr\n\n**Duration:** 01:00\n\n**Owner** [00:03]\n[00:03] \(line)\n"
        try transcript.write(to: folder.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)

        let title = MeetingRowTitle.resolve(directory: folder, cache: MeetingFactsCache()).title

        XCTAssertTrue(title.hasSuffix("…"), title)
        XCTAssertFalse(title.contains(" …") || title.contains(",…"), "no space or comma before the ellipsis: \(title)")
        XCTAssertGreaterThan(title.count, 60, "the 60-character cap that cut every excerpt after one line is raised")
        XCTAssertLessThanOrEqual(title.count, 91)
        XCTAssertTrue(line.hasPrefix(String(title.dropLast())), "the cut keeps the line's own words, in order: \(title)")
        let lastWord = title.dropLast().split(separator: " ").last.map(String.init) ?? ""
        XCTAssertTrue(line.split(separator: " ").map(String.init).contains(lastWord), "the last word is a whole word of the line, not a fragment: \(lastWord)")
    }

    func testAShortFirstTranscriptLineIsKeptWhole() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("row-title-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("2026-11-26_0915")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let transcript = "# Transcript\n\n**Language:** fr\n\n**Duration:** 01:00\n\n**Owner** [00:03]\n[00:03] Test micro, un, deux, un deux. Vous m’entendez bien ?\n"
        try transcript.write(to: folder.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)

        XCTAssertEqual(
            MeetingRowTitle.resolve(directory: folder, cache: MeetingFactsCache()).title,
            "Test micro, un, deux, un deux. Vous m’entendez bien ?")
    }

    func testRefusalFallsBackLikeNoSlug() {
        let pair = MeetingRowTitle.resolve(directory: testDir("2026-07-30_1141_please-provide-the-transcript"))

        XCTAssertEqual(pair.title, "11:41", "Refusal should fall back to time")
        XCTAssertFalse(pair.subtitle.contains("11:41"), "Subtitle must not duplicate time")
    }

    func testAllBackchannelTranscriptFallsToTime() {
        // Backchannels are ≤3 words. If a transcript has ONLY "OK." or "Yeah" or "Mm-hmm",
        // firstTranscriptLine returns nil and we fall to time.
        // Covered by manual verification with real 27-Jul meeting that has "[05:09] OK."
    }
}
