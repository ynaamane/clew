import Foundation

final class MuteWriteLedger: AudioMuteDevice {
    private let wrapped: AudioMuteDevice
    private(set) var lastSetAccepted = false

    init(_ wrapped: AudioMuteDevice) {
        self.wrapped = wrapped
    }

    func isBluetooth() -> Bool { wrapped.isBluetooth() }

    func setInputMute(_ muted: Bool) -> Bool {
        let accepted = wrapped.setInputMute(muted)
        lastSetAccepted = accepted
        return accepted
    }

    func readInputMute() -> Bool? { wrapped.readInputMute() }

    func nominalSampleRate() -> Double? { wrapped.nominalSampleRate() }
}

enum MuteOwnership {
    static func ownsMute(
        afterRequestingMuted requestedMuted: Bool,
        setAccepted: Bool,
        hardwareReadback: Bool?,
        previouslyOwned: Bool
    ) -> Bool {
        if hardwareReadback == true { return true }
        if requestedMuted && setAccepted { return true }
        if hardwareReadback == false { return false }
        return previouslyOwned
    }
}
