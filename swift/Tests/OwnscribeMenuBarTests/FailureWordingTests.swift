import CoreAudio
import XCTest
@testable import OwnscribeCapture
@testable import OwnscribeMenuBar

final class FailureWordingTests: XCTestCase {
    private let englishMarkers = [
        "Open System", "Privacy & Security", "enable Clew", "Could not", "is not granted", "requires macOS", "exited with",
        "No recording is", "already in progress", "Process tap", "Aggregate device", "IO proc", "Device start", "Input device",
        "No audio input", "Cannot set", "PERMISSION_MISSING", "System Audio Recording", "Microphone access",
    ]

    private func message(_ error: Error, _ context: FailureWording.Context = .recordingStart) -> String {
        FailureWording.message(for: error, context: context)
    }

    private var knownErrors: [(name: String, error: Error)] {
        [
            ("systemAudioPermissionDenied", RecordingController.RecordingError.systemAudioPermissionDenied),
            ("microphonePermissionDenied", RecordingController.RecordingError.microphonePermissionDenied),
            ("permissionDenied", RecordingController.RecordingError.permissionDenied),
            ("unsupportedOSVersion", RecordingController.RecordingError.unsupportedOSVersion),
            ("notRecording", RecordingController.RecordingError.notRecording),
            ("alreadyRecording", RecordingController.RecordingError.alreadyRecording),
            ("binaryNotFound", PipelineRunner.RunError.binaryNotFound),
            ("processExitedNonZero", PipelineRunner.RunError.processExitedNonZero(2)),
            ("tapPermission", CoreAudioTapCapture.CaptureError.tapCreationFailed(kAudioDevicePermissionsError)),
            ("tapCreation", CoreAudioTapCapture.CaptureError.tapCreationFailed(-50)),
            ("aggregate", CoreAudioTapCapture.CaptureError.aggregateDeviceCreationFailed(-50)),
            ("ioProc", CoreAudioTapCapture.CaptureError.ioProcCreationFailed(-50)),
            ("deviceStart", CoreAudioTapCapture.CaptureError.deviceStartFailed(-50)),
            ("tapFormat", CoreAudioTapCapture.CaptureError.unsupportedTapFormat),
            ("micDeviceNotFound", MicCapture.MicError.deviceNotFound("Studio")),
            ("micCannotSet", MicCapture.MicError.cannotSetDevice("Studio")),
            ("micNoInput", MicCapture.MicError.noInputAvailable),
            ("merge", MergeError.audioConverterCreationFailed),
        ]
    }

    func testEveryKnownErrorReadsInFrenchAndNothingOfTheEnglishDescriptionSurvives() {
        for (name, error) in knownErrors {
            let text = message(error)
            XCTAssertNotEqual(text, String(describing: error), name)
            XCTAssertFalse(text.isEmpty, name)
            XCTAssertFalse(text.contains("'"), "\(name): typographic apostrophes only: \(text)")
            for marker in englishMarkers {
                XCTAssertFalse(text.contains(marker), "\(name) still carries the English fragment \(marker): \(text)")
            }
        }
    }

    func testEveryKnownErrorSaysWhatToDoOrWhatHappenedInAtLeastTwoSentences() {
        for (name, error) in knownErrors {
            let sentences = message(error).split(separator: ".").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            XCTAssertGreaterThanOrEqual(sentences.count, 2, "\(name): a headline sentence and the next step: \(message(error))")
        }
    }

    func testThePermissionFailuresNameTheSettingsToOpen() {
        let system = message(RecordingController.RecordingError.systemAudioPermissionDenied)
        let microphone = message(RecordingController.RecordingError.microphonePermissionDenied)

        XCTAssertTrue(system.contains("Réglages Système") && system.contains("audio système"), system)
        XCTAssertTrue(microphone.contains("Réglages Système") && microphone.contains("Microphone"), microphone)
        XCTAssertNotEqual(system, microphone, "two different settings panes, two different messages")
    }

    func testAMissingPermissionNeverPromisesARecordingBecauseTheStartIsRefused() {
        for error in [RecordingController.RecordingError.systemAudioPermissionDenied, .microphonePermissionDenied, .permissionDenied] {
            let text = message(error)
            XCTAssertTrue(text.contains("L’enregistrement n’a pas démarré."), text)
            XCTAssertFalse(text.contains("sera enregistr"), "with the permission missing the start is refused: \(text)")
        }
    }

    func testTheCoreAudioPermissionStatusIsRecognisedAndAnyOtherStatusKeepsItsCode() {
        XCTAssertEqual(
            message(CoreAudioTapCapture.CaptureError.tapCreationFailed(kAudioDevicePermissionsError)),
            message(RecordingController.RecordingError.systemAudioPermissionDenied))
        XCTAssertTrue(message(CoreAudioTapCapture.CaptureError.tapCreationFailed(-50)).contains("-50"))
        XCTAssertNotEqual(
            message(CoreAudioTapCapture.CaptureError.tapCreationFailed(-50)),
            message(RecordingController.RecordingError.systemAudioPermissionDenied))
    }

    func testTheExitCodeOfTheTranscriptionIsKept() {
        XCTAssertTrue(message(PipelineRunner.RunError.processExitedNonZero(7), .pipeline).contains("7"))
        XCTAssertNotEqual(
            message(PipelineRunner.RunError.processExitedNonZero(7), .pipeline),
            message(PipelineRunner.RunError.processExitedNonZero(9), .pipeline))
    }

    func testTheMissingProgramMessageKeepsTheAudioPromise() {
        let text = message(PipelineRunner.RunError.binaryNotFound, .pipeline)

        XCTAssertTrue(text.contains("clew") && text.contains("introuvable"), text)
        XCTAssertTrue(text.contains("audio"), "the recording itself is safe, and the message says so: \(text)")
    }

    private struct Unforeseen: LocalizedError {
        var errorDescription: String? { "Disk is full" }
    }

    func testAnUnforeseenErrorGetsAFrenchLeadForItsContextAndKeepsTheRawTextAsTechnicalDetail() {
        let start = message(Unforeseen(), .recordingStart)
        let stop = message(Unforeseen(), .recordingStop)
        let pipeline = message(Unforeseen(), .pipeline)

        XCTAssertTrue(start.hasPrefix("L’enregistrement n’a pas démarré."), start)
        XCTAssertTrue(stop.hasPrefix("L’enregistrement n’a pas pu être finalisé."), stop)
        XCTAssertTrue(pipeline.hasPrefix("La transcription a échoué."), pipeline)
        for text in [start, stop, pipeline] {
            XCTAssertTrue(text.hasSuffix("Détail technique : Disk is full"), text)
        }
        XCTAssertEqual(Set([start, stop, pipeline]).count, 3, "the context decides the lead")
    }

    func testAKnownCaseDoesNotDependOnTheContextItWasRaisedIn() {
        XCTAssertEqual(
            message(RecordingController.RecordingError.notRecording, .recordingStart),
            message(RecordingController.RecordingError.notRecording, .pipeline))
    }
}

@MainActor
final class FailureWordingAppStateTests: XCTestCase {
    private final class ThrowingCapture: SystemAudioCapturing {
        let error: Error
        var silenceTimeout: TimeInterval = 0
        var onSilenceTimeout: (() -> Void)?
        var micCapture: MicCapture?
        var startHostTime: UInt64 = 0

        init(error: Error) { self.error = error }

        func start() async throws { throw error }
        func stop() {}
    }

    private struct ThrowingRunner: PipelineRunning {
        let error: Error
        func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws { throw error }
        func cancel() {}
    }

    private func failureMessage(of state: AppState, file: StaticString = #filePath, line: UInt = #line) -> String? {
        guard case .failed(let message) = state.phase else {
            XCTFail("expected .failed, got \(state.phase)", file: file, line: line)
            return nil
        }
        return message
    }

    func testARecordingThatCannotStartShowsTheFrenchPermissionMessageNotTheEnglishDescription() async throws {
        let state = SliceDTestState.make()
        state.systemCaptureFactory = { _ in ThrowingCapture(error: RecordingController.RecordingError.systemAudioPermissionDenied) }

        await state.toggleRecording()

        let message = try XCTUnwrap(failureMessage(of: state))
        XCTAssertEqual(message, FailureWording.message(for: RecordingController.RecordingError.systemAudioPermissionDenied, context: .recordingStart))
        XCTAssertFalse(message.contains("System Audio Recording"), message)
        XCTAssertEqual(
            BannerState.bannerState(phase: state.phase, muteWarning: nil, muteIndicator: .notMuted, isCliAvailable: true)?.message,
            message, "the banner and the popover notice both show this text")
    }

    func testATranscriptionThatExitsWithACodeShowsTheFrenchMessage() async throws {
        let state = SliceDTestState.make()
        state.pipelineRunnerFactory = { ThrowingRunner(error: PipelineRunner.RunError.processExitedNonZero(2)) }

        await state.toggleRecording()
        await state.toggleRecording()

        let message = try XCTUnwrap(failureMessage(of: state))
        XCTAssertEqual(message, FailureWording.message(for: PipelineRunner.RunError.processExitedNonZero(2), context: .pipeline))
        XCTAssertFalse(message.contains("exited with"), message)
    }

    func testAMissingCliShowsTheFrenchMessageWhenTheTranscriptionIsAttempted() async throws {
        let state = SliceDTestState.make()
        state.pipelineRunnerFactory = { nil }

        await state.retranscribe(directory: FileManager.default.temporaryDirectory, modelID: "any")

        let message = try XCTUnwrap(failureMessage(of: state))
        XCTAssertEqual(message, FailureWording.message(for: PipelineRunner.RunError.binaryNotFound, context: .pipeline))
        XCTAssertFalse(message.contains("Could not find"), message)
    }
}

final class FailureWordingWiringTests: XCTestCase {
    func testEveryFailureThatReachesThePhaseGoesThroughTheWordingWithItsContext() throws {
        let state = try SourceGuard.text("AppState.swift")

        XCTAssertTrue(state.contains("phase = .failed(FailureWording.message(for: error, context: .recordingStart))"))
        XCTAssertTrue(state.contains("phase = .failed(FailureWording.message(for: error, context: .recordingStop))"))
        XCTAssertTrue(state.contains("failure: FailureWording.message(for: error, context: .pipeline)"))
        XCTAssertTrue(state.contains("phase = .failed(FailureWording.message(for: PipelineRunner.RunError.binaryNotFound, context: .pipeline))"))
        XCTAssertFalse(state.contains(".failed(String(describing:"), "a raw Swift description is English and reaches the popover")
        XCTAssertFalse(state.contains(".failed(PipelineRunner.RunError.binaryNotFound.description)"))
    }

    func testTheRawErrorStillGoesToTheLogAtEveryFailureSite() throws {
        let state = try SourceGuard.text("AppState.swift")

        XCTAssertGreaterThanOrEqual(
            state.components(separatedBy: "(String(describing: error))").count - 1, 3,
            "the French text replaces the display, never the diagnostic: start, stop and pipeline each log the raw error")
    }
}
