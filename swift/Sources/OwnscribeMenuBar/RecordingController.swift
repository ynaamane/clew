import CoreGraphics
import Foundation
import OwnscribeCapture

@MainActor
@Observable
public final class RecordingController {
    public enum State: Equatable {
        case idle
        case recording(startedAt: Date)
        case stopping
    }

    public enum RecordingError: Error, Equatable, CustomStringConvertible {
        case permissionDenied
        case systemAudioPermissionDenied
        case microphonePermissionDenied
        case unsupportedOSVersion
        case notRecording
        case alreadyRecording

        public var description: String {
            switch self {
            case .systemAudioPermissionDenied:
                return "System Audio Recording is off for Clew. Open System Settings → "
                    + "Privacy & Security → Screen & System Audio Recording, enable Clew, "
                    + "then quit and reopen the app."
            case .microphonePermissionDenied:
                return "Microphone access is off for Clew. Open System Settings → "
                    + "Privacy & Security → Microphone and enable Clew. The call will still "
                    + "be recorded without it, but your own voice will be missing."
            case .permissionDenied: return "System Audio Recording or Microphone permission is not granted."
            case .unsupportedOSVersion: return "CoreAudio process-tap capture requires macOS 14.2 or later."
            case .notRecording: return "No recording is in progress."
            case .alreadyRecording: return "A recording is already in progress."
            }
        }
    }

    public private(set) var state: State = .idle

    public var enableMic: Bool = true
    public var micDeviceName: String?
    public var silenceTimeout: TimeInterval = 0
    public var onSilenceTimeout: (() -> Void)?

    private var systemCapture: SystemAudioCapturing?
    private var micCapture: MicCapture?
    private var currentOutputPath: String?
    private var currentTempPaths: RecordingTempPaths?
    private var isStarting = false

    var mergeAudioFilesImpl: (String, String, UInt64, UInt64, String) throws -> Void = mergeAudioFiles

    var makeSystemCapture: ((String) -> SystemAudioCapturing)?

    var systemPermissionCheck: (Bool) async -> Bool = { needsMic in
        if !preflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        if needsMic {
            _ = await requestMicrophoneAccessIfUnanswered()
        }
        return runCoreAudioTapPermissionPreflight(needsMic: needsMic)
    }

    var missingPermission: (Bool) -> RecordingError? = { needsMic in
        RecordingController.attributedPermissionDenial(
            needsMic: needsMic,
            hasScreenCaptureAccess: preflightScreenCaptureAccess(),
            hasMicrophoneAccess: preflightMicrophoneAccess())
    }

    nonisolated static func attributedPermissionDenial(
        needsMic: Bool,
        hasScreenCaptureAccess: Bool,
        hasMicrophoneAccess: Bool
    ) -> RecordingError? {
        if !hasScreenCaptureAccess { return .systemAudioPermissionDenied }
        if needsMic && !hasMicrophoneAccess { return .microphonePermissionDenied }
        return nil
    }

    var makeMicCapture: (() -> MicCapture?) = { MicCapture() }

    var startMicCapture: ((MicCapture, String, String?) throws -> Void) = { mic, path, deviceName in
        try mic.start(outputPath: path, deviceName: deviceName, echoCancellation: "off")
    }

    public init() {}

    public var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    public var isLocalMicMuted: Bool {
        micCapture?.isMuted ?? false
    }

    @discardableResult
    public func setLocalMicMute(_ muted: Bool) -> Bool {
        guard let mic = micCapture else { return false }
        if mic.isMuted != muted {
            mic.toggleMute()
        }
        return mic.isMuted
    }

    private func makeCapture(outputPath: String) throws -> SystemAudioCapturing {
        if let makeSystemCapture {
            return makeSystemCapture(outputPath)
        }
        guard #available(macOS 14.2, *) else {
            throw RecordingError.unsupportedOSVersion
        }
        CoreAudioTapCapture.cleanupStaleAggregateDevices()
        return CoreAudioTapCapture(outputPath: outputPath)
    }

    public func start(outputPath: String) async throws {
        guard state == .idle, !isStarting else { throw RecordingError.alreadyRecording }
        isStarting = true
        defer { isStarting = false }

        if makeSystemCapture == nil {
            let permitted = await systemPermissionCheck(enableMic)
            guard permitted else {
                throw missingPermission(enableMic) ?? RecordingError.permissionDenied
            }
            guard #available(macOS 14.2, *) else {
                throw RecordingError.unsupportedOSVersion
            }
        }

        let tempPaths = RecordingTempPaths(outputPath: outputPath, micEnabled: enableMic)
        currentOutputPath = outputPath
        currentTempPaths = tempPaths

        var startedCapture: SystemAudioCapturing?
        var startedMic: MicCapture?
        do {
            var capture = try makeCapture(outputPath: tempPaths.systemPath)
            startedCapture = capture
            capture.silenceTimeout = silenceTimeout
            capture.onSilenceTimeout = { [weak self] in
                Task { @MainActor [weak self] in
                    self?.onSilenceTimeout?()
                }
            }

            if enableMic, let mic = makeMicCapture() {
                startedMic = mic
                try startMicCapture(mic, tempPaths.micPath, micDeviceName)
                micCapture = mic
                capture.micCapture = mic
            }

            try await capture.start()
            systemCapture = capture
            state = .recording(startedAt: Date())
        } catch {
            abandonFailedStart(capture: startedCapture, mic: startedMic, tempPaths: tempPaths)
            throw error
        }
    }

    private func abandonFailedStart(
        capture: SystemAudioCapturing?,
        mic: MicCapture?,
        tempPaths: RecordingTempPaths
    ) {
        capture?.stop()
        capture?.micCapture = nil
        mic?.stop()
        micCapture = nil
        systemCapture = nil
        currentOutputPath = nil
        currentTempPaths = nil
        state = .idle

        let fileManager = FileManager.default
        try? fileManager.removeItem(atPath: tempPaths.micPath)
        try? fileManager.removeItem(atPath: tempPaths.systemPath)
    }

    public func stop() throws -> URL {
        guard case .recording = state, let outputPath = currentOutputPath else {
            throw RecordingError.notRecording
        }
        state = .stopping

        defer {
            systemCapture = nil
            micCapture = nil
            currentOutputPath = nil
            currentTempPaths = nil
            state = .idle
        }

        systemCapture?.stop()
        micCapture?.stop()

        if enableMic, let tempPaths = currentTempPaths,
           let capture = systemCapture, let mic = micCapture {
            try mergeAudioFilesImpl(
                tempPaths.systemPath,
                tempPaths.micPath,
                capture.startHostTime,
                mic.startHostTime,
                outputPath)
        }

        return URL(fileURLWithPath: outputPath)
    }
}
