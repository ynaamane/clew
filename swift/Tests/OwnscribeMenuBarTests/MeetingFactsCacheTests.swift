import XCTest
@testable import OwnscribeMenuBar

private let realParser: @Sendable (URL) -> MeetingTranscriptFacts? = { MeetingTranscriptFacts.load(from: $0) }

private final class ParseLog: @unchecked Sendable {
    private let lock = NSLock()
    private var parsed: [String] = []
    private var mainThreadFlags: [Bool] = []

    var count: Int { lock.withLock { parsed.count } }
    var onMainThread: [Bool] { lock.withLock { mainThreadFlags } }
    var paths: [String] { lock.withLock { parsed } }

    func recording(_ real: @escaping @Sendable (URL) -> MeetingTranscriptFacts?) -> @Sendable (URL) -> MeetingTranscriptFacts? {
        { [self] url in
            lock.withLock {
                parsed.append(url.path)
                mainThreadFlags.append(Thread.isMainThread)
            }
            return real(url)
        }
    }
}

final class MeetingFactsCacheTests: XCTestCase {
    private var root: URL!
    private let log = ParseLog()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("facts-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func markdown(duration: String, speakers: [String], opening: String = "Bonjour à tous, on commence la réunion.") -> String {
        var text = "# Transcript\n\n**Language:** fr  \n**Duration:** \(duration)  \n\n"
        for (index, speaker) in speakers.enumerated() {
            let stamp = String(format: "00:%02d", index * 5)
            text += "**\(speaker)** [\(stamp)]\n[\(stamp)] \(index == 0 ? opening : "Une réponse de \(speaker) pour la suite.")\n\n"
        }
        return text
    }

    @discardableResult
    private func writeTranscript(
        meeting: String, text: String, modifiedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) throws -> URL {
        let dir = root.appendingPathComponent(meeting)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("transcript.md")
        try text.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
        return url
    }

    private func makeCache() -> MeetingFactsCache {
        MeetingFactsCache(parse: log.recording(realParser))
    }

    func testAnUnchangedTranscriptIsParsedOnceNoMatterHowOftenItIsAsked() throws {
        let url = try writeTranscript(meeting: "2026-11-05_0931", text: markdown(duration: "28:17", speakers: ["Owner", "Bruno"]))
        let cache = makeCache()

        let first = cache.facts(forTranscriptAt: url)
        let second = cache.facts(forTranscriptAt: url)
        let third = cache.facts(forTranscriptAt: url)

        XCTAssertEqual(
            log.count, 1,
            "Every row body, every search keystroke and the window subtitle asked for the same transcript facts and each one re-parsed the whole file on the main thread (measured: 112 ms for one body pass over 57 meetings).")
        XCTAssertEqual(first?.duration, 28 * 60 + 17)
        XCTAssertEqual(first?.speakerCount, 2)
        XCTAssertEqual(first, second)
        XCTAssertEqual(second, third)
    }

    func testARewrittenTranscriptIsParsedAgain() throws {
        let url = try writeTranscript(meeting: "2026-11-05_0931", text: markdown(duration: "10:00", speakers: ["Owner"]))
        let cache = makeCache()
        XCTAssertEqual(cache.facts(forTranscriptAt: url)?.duration, 600)

        try markdown(duration: "45:30", speakers: ["Owner", "Bruno", "Alice"]).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_500)], ofItemAtPath: url.path)
        let refreshed = cache.facts(forTranscriptAt: url)

        XCTAssertEqual(log.count, 2, "A retranscription rewrites transcript.md; a stale cache would show the old duration forever.")
        XCTAssertEqual(refreshed?.duration, 45 * 60 + 30)
        XCTAssertEqual(refreshed?.speakerCount, 3)
    }

    func testARewriteThatKeepsTheModificationTimeButChangesTheSizeIsStillDetected() throws {
        let sameInstant = Date(timeIntervalSince1970: 1_700_000_000)
        let url = try writeTranscript(
            meeting: "2026-11-05_0931", text: markdown(duration: "10:00", speakers: ["Owner"]), modifiedAt: sameInstant)
        let cache = makeCache()
        XCTAssertEqual(cache.facts(forTranscriptAt: url)?.speakerCount, 1)

        try markdown(duration: "10:00", speakers: ["Owner", "Bruno"]).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: sameInstant], ofItemAtPath: url.path)

        XCTAssertEqual(cache.facts(forTranscriptAt: url)?.speakerCount, 2)
        XCTAssertEqual(log.count, 2)
    }

    func testARewriteOfTheSameSizeWithANewModificationTimeIsStillDetected() throws {
        let url = try writeTranscript(
            meeting: "2026-11-05_0931", text: markdown(duration: "10:00", speakers: ["Owner"]),
            modifiedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let cache = makeCache()
        XCTAssertEqual(cache.facts(forTranscriptAt: url)?.duration, 600)

        try markdown(duration: "20:00", speakers: ["Owner"]).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_321)], ofItemAtPath: url.path)

        XCTAssertEqual(
            cache.facts(forTranscriptAt: url)?.duration, 1200,
            "Same byte count, different content (10:00 became 20:00): only the modification time can tell these apart.")
        XCTAssertEqual(log.count, 2)
    }

    func testAMissingTranscriptYieldsNilAndItsEntryIsEvicted() throws {
        let text = markdown(duration: "10:00", speakers: ["Owner"])
        let fixedInstant = Date(timeIntervalSince1970: 1_700_000_000)
        let url = try writeTranscript(meeting: "2026-11-05_0931", text: text, modifiedAt: fixedInstant)
        let cache = makeCache()
        XCTAssertNotNil(cache.facts(forTranscriptAt: url))

        try FileManager.default.removeItem(at: url)
        XCTAssertNil(cache.facts(forTranscriptAt: url), "a deleted transcript must not keep answering from memory")

        try writeTranscript(meeting: "2026-11-05_0931", text: text, modifiedAt: fixedInstant)
        XCTAssertNotNil(cache.facts(forTranscriptAt: url))
        XCTAssertEqual(
            log.count, 2,
            "The recreated file has the same size and modification time as the evicted entry; only a real eviction makes the cache parse it again, so an entry kept after its file vanished shows here as 1.")
    }

    func testRetainingAListForgetsEveryMeetingNoLongerInIt() throws {
        let keptURL = try writeTranscript(meeting: "2026-11-05_0931", text: markdown(duration: "10:00", speakers: ["Owner"]))
        let droppedURL = try writeTranscript(meeting: "2026-11-06_1000", text: markdown(duration: "20:00", speakers: ["Owner"]))
        let cache = makeCache()
        _ = cache.facts(forTranscriptAt: keptURL)
        _ = cache.facts(forTranscriptAt: droppedURL)
        XCTAssertEqual(log.count, 2)

        cache.retain(transcriptPaths: [keptURL.path])
        _ = cache.facts(forTranscriptAt: keptURL)
        XCTAssertEqual(log.count, 2, "a retained meeting stays cached")
        _ = cache.facts(forTranscriptAt: droppedURL)
        XCTAssertEqual(log.count, 3, "a meeting that left the list must not pin its facts in memory forever")
    }

    func testAnUnreadableTranscriptIsRememberedAsUnreadableNotReparsedOnEveryRender() throws {
        let dir = root.appendingPathComponent("2026-11-05_0931")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("transcript.md")
        var bytes = Data("**Duration:** 10:00\n".utf8)
        bytes.append(contentsOf: [0xFF, 0xFE, 0xC3, 0x28])
        try bytes.write(to: url)
        let cache = makeCache()

        XCTAssertNil(cache.facts(forTranscriptAt: url))
        XCTAssertNil(cache.facts(forTranscriptAt: url))

        XCTAssertEqual(log.count, 1)
    }

    func testTheFirstSubstantiveLineSkipsBackchannelsLikeTheOldTitleLogic() throws {
        let text = "**Duration:** 05:00\n\n**Owner** [00:00]\n[00:00] OK.\n\n**Bruno** [00:03]\n[00:03] Mm-hmm yeah\n\n**Owner** [00:09]\n[00:09] On commence par le budget du troisième trimestre.\n"
        let url = try writeTranscript(meeting: "2026-11-05_0931", text: text)

        let facts = makeCache().facts(forTranscriptAt: url)

        XCTAssertEqual(facts?.firstSubstantiveLine, "On commence par le budget du troisième trimestre.")
        XCTAssertEqual(facts?.speakerCount, 2)
    }
}

final class MeetingRowTitleFromCacheTests: XCTestCase {
    private var root: URL!
    private let log = ParseLog()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("row-title-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func meeting(_ name: String, transcript: String, modifiedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)) throws -> URL {
        let dir = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("transcript.md")
        try transcript.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
        return dir
    }

    func testAnUnsluggedMeetingTitleIsTheFirstSubstantiveLineAndTheTranscriptIsParsedOnce() throws {
        let dir = try meeting(
            "2026-11-05_0931",
            transcript: "**Duration:** 05:00\n\n**Owner** [00:00]\n[00:00] OK.\n\n**Owner** [00:04]\n[00:04] On commence par le budget.\n")
        let cache = MeetingFactsCache(parse: log.recording(realParser))

        let pairs = (0..<5).map { _ in MeetingRowTitle.resolve(directory: dir, cache: cache) }

        XCTAssertTrue(pairs.allSatisfy { $0.title == "On commence par le budget." }, "\(pairs.map(\.title))")
        XCTAssertEqual(
            log.count, 1,
            "displayTitle and displayDate each call resolve(), and every one of the 57 real meetings is unslugged, so each call re-parsed a full transcript: 2 parses per row per body pass.")
    }

    func testALongFirstLineIsTruncatedWithAnEllipsis() throws {
        let long = String(repeating: "mot ", count: 30)
        let dir = try meeting("2026-11-05_0931", transcript: "**Owner** [00:00]\n[00:00] \(long)\n")
        let cache = MeetingFactsCache(parse: log.recording(realParser))

        let title = MeetingRowTitle.resolve(directory: dir, cache: cache).title

        XCTAssertTrue(title.hasSuffix("…"), title)
        XCTAssertLessThanOrEqual(title.count, MeetingRowTitle.excerptBudget + 1, "the excerpt budget is 90 characters (it was 60, which cut every excerpt after one line): \(title)")
        XCTAssertFalse(title.hasSuffix(" …"), "the ellipsis is glued to the last word: \(title)")
    }

    func testARewrittenTranscriptChangesTheTitle() throws {
        let dir = try meeting(
            "2026-11-05_0931", transcript: "**Owner** [00:00]\n[00:00] Premier sujet de la réunion.\n")
        let cache = MeetingFactsCache(parse: log.recording(realParser))
        XCTAssertEqual(MeetingRowTitle.resolve(directory: dir, cache: cache).title, "Premier sujet de la réunion.")

        let url = dir.appendingPathComponent("transcript.md")
        try "**Owner** [00:00]\n[00:00] Un tout autre sujet maintenant.\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_009_999)], ofItemAtPath: url.path)

        XCTAssertEqual(MeetingRowTitle.resolve(directory: dir, cache: cache).title, "Un tout autre sujet maintenant.")
    }

    func testASluggedMeetingNeverTouchesTheTranscript() throws {
        let dir = try meeting("2026-11-05_0931_budget-review", transcript: "**Owner** [00:00]\n[00:00] Peu importe ce texte.\n")
        let cache = MeetingFactsCache(parse: log.recording(realParser))

        let pair = MeetingRowTitle.resolve(directory: dir, cache: cache)

        XCTAssertEqual(pair.title, "Budget review")
        XCTAssertEqual(log.count, 0)
    }
}

@MainActor
final class MeetingFactsLoaderTests: XCTestCase {
    private var root: URL!
    private let log = ParseLog()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("facts-loader-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func meeting(_ name: String, transcript: String?) throws -> MeetingSummary {
        let dir = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let transcript {
            try transcript.write(to: dir.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
        }
        return MeetingSummary(directory: dir, hasTranscript: transcript != nil, hasSummary: false)
    }

    private func transcript(duration: String) -> String {
        "**Language:** fr  \n**Duration:** \(duration)  \n\n**Owner** [00:00]\n[00:00] Bonjour à tous, on commence.\n"
    }

    func testDurationsAreParsedOffTheMainThreadEvenWhenAskedFromIt() async throws {
        let meetings = [
            try meeting("2026-11-05_0931", transcript: transcript(duration: "10:00")),
            try meeting("2026-11-06_1000", transcript: transcript(duration: "20:00")),
            try meeting("2026-11-07_1100", transcript: transcript(duration: "30:00")),
        ]
        let cache = MeetingFactsCache(parse: log.recording(realParser))
        XCTAssertTrue(Thread.isMainThread, "the test must call the loader from the main thread for the claim to mean anything")

        let durations = await MeetingFactsLoader.durations(for: meetings, cache: cache)

        XCTAssertEqual(log.count, 3)
        XCTAssertEqual(
            log.onMainThread, [false, false, false],
            "Parsing every transcript on the main thread froze the Library window for the whole archive each time the list changed.")
        XCTAssertEqual(durations[meetings[0].id], 600)
        XCTAssertEqual(durations[meetings[1].id], 1200)
        XCTAssertEqual(durations[meetings[2].id], 1800)
    }

    func testOnlyMeetingsWithAKnownPositiveDurationAreReported() async throws {
        let withDuration = try meeting("2026-11-05_0931", transcript: transcript(duration: "10:00"))
        let withoutTranscript = try meeting("2026-11-06_1000", transcript: nil)
        let zeroDuration = try meeting("2026-11-07_1100", transcript: transcript(duration: "00:00"))
        let cache = MeetingFactsCache(parse: log.recording(realParser))

        let durations = await MeetingFactsLoader.durations(for: [withDuration, withoutTranscript, zeroDuration], cache: cache)

        XCTAssertEqual(durations, [withDuration.id: 600], "absent and zero must stay absent, never be reported as a duration")
    }

    func testASecondPassOverTheSameListParsesNothing() async throws {
        let meetings = [
            try meeting("2026-11-05_0931", transcript: transcript(duration: "10:00")),
            try meeting("2026-11-06_1000", transcript: transcript(duration: "20:00")),
        ]
        let cache = MeetingFactsCache(parse: log.recording(realParser))

        _ = await MeetingFactsLoader.durations(for: meetings, cache: cache)
        _ = await MeetingFactsLoader.durations(for: meetings, cache: cache)

        XCTAssertEqual(log.count, 2)
    }

    func testTheLoaderForgetsMeetingsThatLeftTheList() async throws {
        let stays = try meeting("2026-11-05_0931", transcript: transcript(duration: "10:00"))
        let leaves = try meeting("2026-11-06_1000", transcript: transcript(duration: "20:00"))
        let cache = MeetingFactsCache(parse: log.recording(realParser))
        _ = await MeetingFactsLoader.durations(for: [stays, leaves], cache: cache)

        _ = await MeetingFactsLoader.durations(for: [stays], cache: cache)
        _ = cache.facts(forTranscriptAt: leaves.directory.appendingPathComponent("transcript.md"))

        XCTAssertEqual(log.count, 3, "the evicted meeting is parsed again if it ever comes back")
    }

    func testRowFactsAreLoadedOffTheMainThreadToo() async throws {
        let one = try meeting("2026-11-05_0931", transcript: transcript(duration: "10:00"))
        let cache = MeetingFactsCache(parse: log.recording(realParser))

        let facts = await MeetingFactsLoader.facts(for: one, cache: cache)

        XCTAssertEqual(facts?.duration, 600)
        XCTAssertEqual(facts?.speakerCount, 1)
        XCTAssertEqual(log.onMainThread, [false])
    }
}

final class LibraryWindowReadsFactsThroughTheCacheTests: XCTestCase {
    private func librarySource() throws -> String {
        try ["LibraryWindow.swift", "MeetingRowView.swift"].map { name in
            try String(
                contentsOf: URL(fileURLWithPath: #filePath)
                    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                    .appendingPathComponent("Sources/OwnscribeMenuBar/\(name)"),
                encoding: .utf8)
        }.joined(separator: "\n")
    }

    func testTheLibraryWindowNeverParsesATranscriptItself() throws {
        let source = try librarySource()

        XCTAssertFalse(
            source.contains("TranscriptDocument(contentsOf"),
            "LibraryWindow parsed transcripts straight on the main thread, twice per meeting (subtitle durations and row facts). Go through MeetingFactsLoader so the parse is cached and off the main thread.")
        XCTAssertTrue(source.contains("MeetingFactsLoader.durations("), "the window subtitle must read the shared loader")
        XCTAssertTrue(source.contains("MeetingFactsLoader.facts("), "each row must read the shared loader")
    }

    func testTheDurationsAreFilledByATaskKeyedOnTheMeetingListNotByASynchronousCall() throws {
        let source = try librarySource()

        XCTAssertFalse(source.contains("loadMeetingDurations"), "a synchronous loadMeetingDurations() is the main-thread parse this guard exists to keep out")
        XCTAssertTrue(
            source.contains(".task(id: appState.recentMeetings)"),
            "the durations must be refilled whenever the list changes, and cancelled when it changes again")
    }
}
