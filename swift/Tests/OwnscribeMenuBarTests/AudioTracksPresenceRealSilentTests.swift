import AVFoundation
import Testing
import Foundation
@testable import OwnscribeMenuBar

@Suite struct AudioTracksPresenceRealSilentTests {
    @Test func silentRecordingDoesNotRenderAsCheckmark() throws {
        let silentDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: silentDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: silentDir) }

        try Self.writeSilentWav(at: silentDir.appendingPathComponent("recording.wav"), seconds: 33.5)

        let tracks = AudioTracksPresence.checkTracks(in: silentDir)
        let recording = tracks.first { $0.filename == "recording.wav" }

        #expect(recording != nil)
        #expect(recording?.isPresent == true)

        let duration = try #require(recording?.duration)
        #expect(duration > 33, "the silent recording must be read as the 33.5 seconds it is, not skipped as empty")
        #expect(recording?.hasContent == false, "33.5s of silence should not render as having content")
    }

    private static func writeSilentWav(at url: URL, seconds: Double) throws {
        let sampleRate = 16000.0
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false))
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }

    @Test func zeroBytesFileDoesNotRenderAsCheckmark() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let zeroPath = tempDir.appendingPathComponent("system.wav")
        try Data().write(to: zeroPath)

        let tracks = AudioTracksPresence.checkTracks(in: tempDir)
        let system = tracks.first { $0.filename == "system.wav" }

        #expect(system?.isPresent == true)
        #expect(system?.hasContent == false)
    }
}