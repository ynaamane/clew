import XCTest
@testable import OwnscribeMenuBar

final class ProcessingRowTextTests: XCTestCase {
    func testAnAbsentFractionHasNoPercentRatherThanZero() {
        XCTAssertNil(ProcessingRowText.percent(fraction: nil))
        XCTAssertNil(ProcessingRowText.percent(fraction: .nan))
    }

    func testAFractionRoundsToAWholePercent() {
        XCTAssertEqual(ProcessingRowText.percent(fraction: 0.624), "62 %")
        XCTAssertEqual(ProcessingRowText.percent(fraction: 0.626), "63 %")
        XCTAssertEqual(ProcessingRowText.percent(fraction: 0), "0 %", "a real zero is an answer; only an absent fraction is silent")
        XCTAssertEqual(ProcessingRowText.percent(fraction: 1), "100 %")
    }

    func testAFractionOutsideTheRangeIsClamped() {
        XCTAssertEqual(ProcessingRowText.percent(fraction: 1.4), "100 %")
        XCTAssertEqual(ProcessingRowText.percent(fraction: -0.2), "0 %")
    }

    func testEveryPipelineStepHasAFrenchTitle() {
        XCTAssertEqual(ProcessingRowText.title(step: "transcribing"), "Transcription en cours")
        XCTAssertEqual(ProcessingRowText.title(step: "diarizing"), "Attribution des voix en cours")
        XCTAssertEqual(ProcessingRowText.title(step: "embeddings"), "Attribution des voix en cours")
        XCTAssertEqual(ProcessingRowText.title(step: "summarizing"), "Résumé en cours")
        XCTAssertEqual(ProcessingRowText.title(step: "starting"), "Préparation en cours")
        XCTAssertEqual(ProcessingRowText.title(step: "preparing_models"), "Préparation en cours")
        XCTAssertEqual(ProcessingRowText.title(step: "downloading_model"), "Téléchargement du modèle en cours")
    }

    func testAnUnknownStepNeverLeaksItsEnglishKey() {
        XCTAssertEqual(ProcessingRowText.title(step: "some_new_step"), "Traitement en cours")
    }
}

final class ProcessingRowStateTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/tmp/clew-fixture/2026-11-26_1302_x")

    func testOnlyAProcessingPhaseWithADirectoryProducesARowState() {
        let processing = AppState.Phase.processing(step: "transcribing", fraction: 0.62, detail: nil)

        XCTAssertEqual(
            ProcessingRowState.resolve(phase: processing, activeDirectory: directory),
            ProcessingRowState(directory: directory, step: "transcribing", fraction: 0.62))
        XCTAssertNil(ProcessingRowState.resolve(phase: processing, activeDirectory: nil), "without a folder no row can be identified")
        for phase in [AppState.Phase.idle, .recording(startedAt: Date()), .done(directory: directory), .failed("x")] {
            XCTAssertNil(ProcessingRowState.resolve(phase: phase, activeDirectory: directory), "\(phase) is not processing")
        }
    }

    func testItAppliesToTheMeetingOfThatFolderOnly() {
        let state = ProcessingRowState(directory: directory, step: "transcribing", fraction: nil)
        let same = FrenchCalendarFixture.meeting("2026-11-26_1302_x")
        let other = FrenchCalendarFixture.meeting("2026-11-26_0915_y")

        XCTAssertTrue(state.applies(to: same))
        XCTAssertFalse(state.applies(to: other), "only the folder of the running pipeline shows progress")
        XCTAssertFalse(
            state.applies(to: FrenchCalendarFixture.meeting("2026-11-26_1302_x-but-another-meeting")),
            "a prefix of another folder's name is not the same folder")
    }

    func testATrailingSlashOrDotSegmentDoesNotHideTheMatch() {
        let state = ProcessingRowState(directory: URL(fileURLWithPath: "/tmp/clew-fixture/./2026-11-26_1302_x/"), step: "transcribing", fraction: nil)

        XCTAssertTrue(state.applies(to: MeetingSummary(directory: directory, hasTranscript: false, hasSummary: false)))
    }
}

@MainActor
final class ActiveMeetingDirectoryTests: XCTestCase {
    func testTheAppStateExposesTheFolderOfTheRunningPipeline() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("active-dir-\(UUID().uuidString)")
        let meeting = home.appendingPathComponent("clew/2026-11-26_1302_x")
        try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let state = AppState(
            homeDir: home,
            muteDevice: InertMuteDevice(),
            terminationSignals: TerminationSignalHandlers(
                makeSource: { _ in InertSignalSource() }, ignoreDefaultDisposition: { _ in }, onTerminate: {}))
        let seen = SeenDirectory()
        state.pipelineRunnerFactory = { ObservingRunner { seen.value = state.activeMeetingDirectory } }

        XCTAssertNil(state.activeMeetingDirectory)
        await state.retranscribe(directory: meeting, modelID: "any-model")

        XCTAssertEqual(seen.value, meeting, "while the pipeline runs, the row of this folder is the one that shows progress")
        XCTAssertNil(state.activeMeetingDirectory, "nothing is processing once the pipeline returns")
    }
}

private final class SeenDirectory: @unchecked Sendable {
    var value: URL?
}

private struct ObservingRunner: PipelineRunning {
    let duringRun: @MainActor @Sendable () -> Void

    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {
        await duringRun()
    }

    func cancel() {}
}

private struct InertMuteDevice: AudioMuteDevice {
    func readInputMute() -> Bool? { nil }
    func setInputMute(_ muted: Bool) -> Bool { false }
    func isBluetooth() -> Bool { false }
    func nominalSampleRate() -> Double? { nil }
}

@MainActor
private final class InertSignalSource: TerminationSignalSource {
    func setHandler(_ handler: @escaping () -> Void) {}
    func begin() {}
}
