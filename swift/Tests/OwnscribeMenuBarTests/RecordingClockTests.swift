import XCTest
@testable import OwnscribeCapture
@testable import OwnscribeMenuBar

@MainActor
final class RecordingClockTests: XCTestCase {
    func testTheClockStartsWhenARecordingStartsAndNotBefore() async {
        let clock = FakeRecordingClock()
        let state = SliceDTestState.make(clock: clock)

        XCTAssertEqual(clock.startCount, 0, "an idle app ticks nothing")

        await state.toggleRecording()

        XCTAssertTrue(state.isRecording)
        XCTAssertEqual(clock.startCount, 1)
        XCTAssertTrue(clock.isRunning)
    }

    func testTheClockStopsWhenTheRecordingStopsSoNothingTicksForeverInTheMenuBar() async {
        let clock = FakeRecordingClock()
        let state = SliceDTestState.make(clock: clock)

        await state.toggleRecording()
        await state.toggleRecording()

        XCTAssertFalse(state.isRecording)
        XCTAssertEqual(clock.stopCount, 1)
        XCTAssertFalse(clock.isRunning)
    }

    func testEveryTickMovesTheObservedNowThatTheMenuBarLabelReads() async {
        let clock = FakeRecordingClock()
        let state = SliceDTestState.make(clock: clock)
        await state.toggleRecording()
        let later = Date().addingTimeInterval(1234)

        clock.fire(at: later)

        XCTAssertEqual(state.clockNow, later)
    }

    func testTheObservedNowIsNotOlderThanTheStartOfTheRecordingTheMomentItBegins() async throws {
        let clock = FakeRecordingClock()
        let state = SliceDTestState.make(clock: clock)

        await state.toggleRecording()

        guard case .recording(let startedAt) = state.phase else { return XCTFail("\(state.phase)") }
        XCTAssertGreaterThanOrEqual(state.clockNow, startedAt, "a label drawn before the first tick would otherwise compute a negative elapsed time")
    }

    func testAFailedStartNeverStartsTheClock() async {
        let clock = FakeRecordingClock()
        let state = SliceDTestState.make(clock: clock)
        state.systemCaptureFactory = { _ in FailingFakeCapture() }

        await state.toggleRecording()

        XCTAssertFalse(state.isRecording)
        XCTAssertEqual(clock.startCount, 0)
    }

    func testTheDefaultClockIsTheRealOneAndItTicksOnTheMainRunLoop() async throws {
        let real = SystemRecordingClock()
        var ticks: [Date] = []

        real.start { ticks.append($0) }
        try await Task.sleep(for: .milliseconds(2300))
        real.stop()
        let afterStop = ticks.count
        try await Task.sleep(for: .milliseconds(1200))

        XCTAssertGreaterThanOrEqual(afterStop, 2, "a one-second timer must have fired at least twice in 2.3 s")
        XCTAssertEqual(ticks.count, afterStop, "stop() must end the timer")
    }
}

private final class FailingFakeCapture: SystemAudioCapturing {
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var micCapture: MicCapture?
    var startHostTime: UInt64 = 0

    func start() async throws { throw CocoaError(.fileNoSuchFile) }
    func stop() {}
}
