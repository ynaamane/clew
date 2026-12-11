import XCTest
@testable import OwnscribeMenuBar

private struct StreamsNoTokenStore: TokenSource {
    func loadHuggingFaceToken() -> String? { nil }
}

private final class EventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ProgressEvent] = []

    func append(_ event: ProgressEvent) {
        lock.lock()
        stored.append(event)
        lock.unlock()
    }

    var events: [ProgressEvent] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

@MainActor
final class PipelineRunnerStreamsTests: XCTestCase {
    private func runScript(printing eventLine: String) async throws -> (stdoutKind: String, events: [ProgressEvent]) {
        let script = FileManager.default.temporaryDirectory
            .appendingPathComponent("streams-\(UUID().uuidString).sh")
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("streams-\(UUID().uuidString).txt")
        defer {
            try? FileManager.default.removeItem(at: script)
            try? FileManager.default.removeItem(at: output)
        }

        try #"""
        #!/bin/sh
        if [ -p /dev/fd/1 ]; then printf pipe > "OUTPUT"; else printf notpipe > "OUTPUT"; fi
        printf '%s\n' 'EVENT' >&2
        sleep 0.3
        exit 0
        """#
            .replacingOccurrences(of: "OUTPUT", with: output.path)
            .replacingOccurrences(of: "EVENT", with: eventLine)
            .write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let runner = PipelineRunner(binary: script, tokenStore: StreamsNoTokenStore())
        runner.inheritedEnvironment = ["PATH": "/usr/bin:/bin"]
        let box = EventBox()
        try await runner.run(arguments: ["resume", "/tmp/nowhere"]) { box.append($0) }

        let observed = try String(contentsOf: output, encoding: .utf8)
        return (observed, box.events)
    }

    func testTheChildsStandardOutputIsNotAPipeTheAppNeverReads() async throws {
        let run = try await runScript(printing: #"{"event":"begin","step":"transcription"}"#)

        XCTAssertEqual(
            run.stdoutKind, "notpipe",
            "The app never reads the child's stdout. Left as a Pipe it deadlocks once 64 KB is written, and when the app quits the first click.echo after the transcript raises BrokenPipeError: the summary, the title and the index refresh never happen")
    }

    func testTheProgressEventsStillArriveOnStandardError() async throws {
        let run = try await runScript(printing: #"{"event":"begin","step":"transcription"}"#)

        XCTAssertEqual(
            run.events, [ProgressEvent(event: .begin, step: "transcription")],
            "Sending stdout to the null device must not take stderr with it: it is the progress channel")
    }
}
