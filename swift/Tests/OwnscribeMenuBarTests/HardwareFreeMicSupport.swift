import Foundation
@testable import OwnscribeCapture

final class HardwareFreeMic: MicCapture {
    private(set) var startCalls = 0
    private(set) var stopCalls = 0

    override func start(outputPath: String, deviceName: String?, echoCancellation: String = "off") throws {
        startCalls += 1
    }

    override func stop() {
        stopCalls += 1
        super.stop()
    }
}
