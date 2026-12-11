import XCTest
@testable import OwnscribeMenuBar
@testable import OwnscribeCapture

final class VoiceNameValidationTests: XCTestCase {
    func testAPersonsNameIsAcceptedAndTrimmed() {
        XCTAssertEqual(VoiceNaming.validate("  Lucie  "), .valid("Lucie"))
    }

    func testInnerWhitespaceIsCollapsed() {
        XCTAssertEqual(VoiceNaming.validate("Lucie   Durand"), .valid("Lucie Durand"))
        XCTAssertEqual(VoiceNaming.validate("Lucie\tDurand"), .valid("Lucie Durand"))
    }

    func testAnEmptyNameIsRefused() {
        XCTAssertEqual(VoiceNaming.validate(""), .empty)
        XCTAssertEqual(VoiceNaming.validate("   \n"), .empty)
    }

    func testTheLabelsTheTranscriptAlreadyUsesAreNotNames() {
        for reserved in ["Owner", "owner", "Moi", "MOI", "Inconnu", "Unknown", "Voix 3", "voix 12", " Voix 1 "] {
            XCTAssertEqual(VoiceNaming.validate(reserved), .reserved, "\(reserved) would erase the line between a person and a placeholder")
        }
    }

    func testANameThatOnlyStartsLikeAPlaceholderIsFine() {
        XCTAssertEqual(VoiceNaming.validate("Voix Off"), .valid("Voix Off"))
        XCTAssertEqual(VoiceNaming.validate("Moïse"), .valid("Moïse"))
    }
}

final class VoiceNamingSuggestionsTests: XCTestCase {
    func testTheVoiceItResemblesComesFirstThenTheEnrolledNames() {
        XCTAssertEqual(
            VoiceNaming.suggestions(candidate: "Alice", enrolled: ["Bob", "Carol"]),
            ["Alice", "Bob", "Carol"])
    }

    func testNoCandidateMeansOnlyEnrolledNames() {
        XCTAssertEqual(VoiceNaming.suggestions(candidate: nil, enrolled: ["Bob"]), ["Bob"])
    }

    func testANameAppearsOnceWhateverItsCase() {
        XCTAssertEqual(VoiceNaming.suggestions(candidate: "alice", enrolled: ["Alice", "Bob", "BOB"]), ["alice", "Bob"])
    }

    func testReservedLabelsAreNeverSuggested() {
        XCTAssertEqual(VoiceNaming.suggestions(candidate: nil, enrolled: ["Owner", "Voix 2", "Dana"]), ["Dana"])
    }
}

final class VoiceNamingArgumentsTests: XCTestCase {
    func testTheCommandNamesTheDirectoryTheLabelAndTheName() {
        XCTAssertEqual(
            VoiceNaming.arguments(directory: URL(fileURLWithPath: "/tmp/clew/meeting-a"), label: "Voix 2", name: "Alice"),
            ["name-voice", "/tmp/clew/meeting-a", "--label", "Voix 2", "--name", "Alice"])
    }
}

@MainActor
final class NameVoiceTests: XCTestCase {
    private func makeState(runner: NameVoiceRecordingRunner) -> AppState {
        let state = AppState(
            homeDir: FileManager.default.temporaryDirectory.appendingPathComponent("name-voice-\(UUID().uuidString)"),
            muteDevice: NameVoiceNeverMutesDevice(),
            terminationSignals: TerminationSignalHandlers(
                makeSource: { _ in NameVoiceUnusedSignalSource() },
                ignoreDefaultDisposition: { _ in },
                onTerminate: {}))
        state.pipelineRunnerFactory = { runner }
        state.systemCaptureFactory = { _ in NameVoiceStubSystemCapture() }
        state.isMicCaptureEnabled = false
        state.micCaptureFactory = { nil }
        return state
    }

    func testNamingAVoiceRunsTheNameVoiceCommandAndEndsDone() async {
        let runner = NameVoiceRecordingRunner()
        let state = makeState(runner: runner)
        let dir = URL(fileURLWithPath: "/tmp/clew/meeting-a")

        await state.nameVoice(directory: dir, label: "Voix 2", name: "  Alice ")

        XCTAssertEqual(runner.calls, [["name-voice", "/tmp/clew/meeting-a", "--label", "Voix 2", "--name", "Alice"]])
        XCTAssertEqual(state.phase, .done(directory: dir))
    }

    func testAReservedOrEmptyNameNeverReachesTheCommand() async {
        let runner = NameVoiceRecordingRunner()
        let state = makeState(runner: runner)
        let dir = URL(fileURLWithPath: "/tmp/clew/meeting-a")

        for name in ["", "  ", "Moi", "Owner", "Voix 1", "Inconnu"] {
            await state.nameVoice(directory: dir, label: "Voix 2", name: name)
        }

        XCTAssertEqual(runner.calls, [])
        XCTAssertEqual(state.phase, .idle)
    }

    func testAVoiceThatCannotBeNamedNeverReachesTheCommand() async {
        let runner = NameVoiceRecordingRunner()
        let state = makeState(runner: runner)

        for label in ["Owner", "Unknown", "Lucie", "Unknown-2"] {
            await state.nameVoice(directory: URL(fileURLWithPath: "/tmp/clew/m"), label: label, name: "Alice")
        }

        XCTAssertEqual(runner.calls, [])
    }

    func testNamingIsRefusedWhileRecordingOrProcessing() {
        XCTAssertFalse(AppState.canRetranscribe(during: .recording(startedAt: Date(timeIntervalSince1970: 0))))
        XCTAssertFalse(AppState.canRetranscribe(during: .processing(step: "transcribing", fraction: nil)))
    }
}

private final class NameVoiceRecordingRunner: PipelineRunning, @unchecked Sendable {
    private(set) var calls: [[String]] = []

    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {
        calls.append(arguments)
    }

    func cancel() {}
}

private final class NameVoiceStubSystemCapture: SystemAudioCapturing {
    var micCapture: MicCapture?
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var startHostTime: UInt64 = 0

    func start() async throws {}
    func stop() {}
}

private struct NameVoiceNeverMutesDevice: AudioMuteDevice {
    func readInputMute() -> Bool? { nil }
    func setInputMute(_ muted: Bool) -> Bool { false }
    func isBluetooth() -> Bool { false }
    func nominalSampleRate() -> Double? { nil }
}

@MainActor
private final class NameVoiceUnusedSignalSource: TerminationSignalSource {
    func setHandler(_ handler: @escaping () -> Void) {}
    func begin() {}
}
