import Foundation

public struct MuteFailure: Equatable {
    public let requestedMuted: Bool
    public let isBluetoothDevice: Bool

    public init(requestedMuted: Bool, isBluetoothDevice: Bool) {
        self.requestedMuted = requestedMuted
        self.isBluetoothDevice = isBluetoothDevice
    }
}

struct MuteRecordingState: Equatable {
    let isLive: Bool
    let micLocallyMuted: Bool

    static let idle = MuteRecordingState(isLive: false, micLocallyMuted: false)

    var voiceIsMuted: Bool { isLive && micLocallyMuted }
}

struct MuteWarning: Equatable {
    let headline: String
    let detail: String

    var text: String { "\(headline) \(detail)" }
}

enum MuteWording {
    static let notRestoredOnQuit = MuteWarning(
        headline: "Le micro reste coupé.",
        detail: "Clew n’a pas pu le réactiver avant de se fermer. Réactivez-le dans Réglages Système › Son › Entrée.")

    private static let bluetoothNote = "La coupure d’un micro Bluetooth est connue pour être peu fiable sur certaines versions de macOS."

    static func warning(for failure: MuteFailure, recording: MuteRecordingState) -> MuteWarning {
        failure.requestedMuted
            ? unconfirmedMute(for: failure, recording: recording)
            : unconfirmedUnmute(for: failure)
    }

    private static func unconfirmedMute(for failure: MuteFailure, recording: MuteRecordingState) -> MuteWarning {
        var sentences = ["Les autres participants peuvent encore vous entendre."]
        if recording.voiceIsMuted { sentences.append("Votre voix n’est pas enregistrée.") }
        if failure.isBluetoothDevice { sentences.append(bluetoothNote) }
        sentences.append("Coupez aussi le micro dans votre application d’appel.")
        return MuteWarning(headline: "Coupure non confirmée.", detail: sentences.joined(separator: " "))
    }

    private static func unconfirmedUnmute(for failure: MuteFailure) -> MuteWarning {
        var sentences = ["Les autres participants peuvent ne pas vous entendre."]
        if failure.isBluetoothDevice { sentences.append(bluetoothNote) }
        sentences.append("Vérifiez la coupure dans votre application d’appel.")
        return MuteWarning(headline: "Réactivation non confirmée.", detail: sentences.joined(separator: " "))
    }
}
