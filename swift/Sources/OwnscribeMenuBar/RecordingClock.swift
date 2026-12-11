import Foundation

@MainActor
public protocol RecordingClockTicking: AnyObject {
    func start(onTick: @escaping @MainActor (Date) -> Void)
    func stop()
}

@MainActor
public final class SystemRecordingClock: RecordingClockTicking {
    private var timer: Timer?

    public init() {}

    public func start(onTick: @escaping @MainActor (Date) -> Void) {
        stop()
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { onTick(Date()) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }
}
