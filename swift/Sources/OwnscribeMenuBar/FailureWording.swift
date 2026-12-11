import CoreAudio
import Foundation
import OwnscribeCapture

enum FailureWording {
    enum Context {
        case recordingStart
        case recordingStop
        case pipeline
        case settingsSave

        fileprivate var lead: String {
            switch self {
            case .recordingStart: return "L’enregistrement n’a pas démarré."
            case .recordingStop: return "L’enregistrement n’a pas pu être finalisé."
            case .pipeline: return "La transcription a échoué."
            case .settingsSave: return "Le réglage n’a pas pu être enregistré."
            }
        }
    }

    private static let startLead = Context.recordingStart.lead
    private static let privacyPane = "Réglages Système › Confidentialité et sécurité"
    private static let systemAudioPermission =
        "\(startLead) L’accès à l’audio système est désactivé pour Clew. Ouvrez \(privacyPane) › Enregistrement de l’écran et de l’audio système, activez Clew, puis quittez et rouvrez l’app."

    static func message(for error: Error, context: Context) -> String {
        knownMessage(for: error) ?? "\(context.lead) Détail technique : \(technicalDetail(of: error))"
    }

    private static func knownMessage(for error: Error) -> String? {
        switch error {
        case let error as RecordingController.RecordingError: return recording(error)
        case let error as PipelineRunner.RunError: return pipeline(error)
        case let error as CoreAudioTapCapture.CaptureError: return tap(error)
        case let error as MicCapture.MicError: return microphone(error)
        case let error as SettingsAudioForm.ValidationError: return error.description
        case is MergeError: return "Les pistes audio n’ont pas pu être fusionnées. L’enregistrement n’a pas pu être finalisé."
        default: return nil
        }
    }

    private static func recording(_ error: RecordingController.RecordingError) -> String {
        switch error {
        case .systemAudioPermissionDenied:
            return systemAudioPermission
        case .microphonePermissionDenied:
            return "\(startLead) L’accès au microphone est désactivé pour Clew. Ouvrez \(privacyPane) › Microphone et activez Clew."
        case .permissionDenied:
            return "\(startLead) Clew n’a pas l’autorisation d’enregistrer l’audio système ou le microphone. Ouvrez \(privacyPane), autorisez Clew, puis quittez et rouvrez l’app."
        case .unsupportedOSVersion:
            return "\(startLead) La capture audio de Clew demande macOS 14.2 ou une version plus récente."
        case .notRecording:
            return "Aucun enregistrement n’est en cours. Il n’y a rien à arrêter."
        case .alreadyRecording:
            return "Un enregistrement est déjà en cours. Arrêtez-le avant d’en démarrer un autre."
        }
    }

    private static func pipeline(_ error: PipelineRunner.RunError) -> String {
        switch error {
        case .binaryNotFound:
            return "La transcription n’a pas démarré. Le programme clew est introuvable (.venv/bin/clew). L’audio enregistré est conservé."
        case .processExitedNonZero(let code):
            return "La transcription a échoué (code \(code)). L’audio enregistré est conservé : relancez-la avec Retranscrire."
        }
    }

    private static func tap(_ error: CoreAudioTapCapture.CaptureError) -> String {
        switch error {
        case .tapCreationFailed(let status) where status == kAudioDevicePermissionsError:
            return systemAudioPermission
        case .tapCreationFailed(let status):
            return "\(startLead) La capture de l’audio système a échoué (code \(status))."
        case .aggregateDeviceCreationFailed(let status):
            return "\(startLead) La création du périphérique audio virtuel a échoué (code \(status))."
        case .ioProcCreationFailed(let status):
            return "\(startLead) Le traitement du flux audio n’a pas pu être mis en place (code \(status))."
        case .deviceStartFailed(let status):
            return "\(startLead) Le périphérique audio n’a pas pu démarrer (code \(status))."
        case .unsupportedTapFormat:
            return "\(startLead) Le format de l’audio système n’est pas pris en charge."
        }
    }

    private static func microphone(_ error: MicCapture.MicError) -> String {
        switch error {
        case .deviceNotFound(let name):
            return "\(startLead) Le micro « \(name) » est introuvable. Vérifiez qu’il est branché."
        case .cannotSetDevice(let name):
            return "\(startLead) Le micro « \(name) » ne peut pas être utilisé. Vérifiez qu’il est branché."
        case .noInputAvailable:
            return "\(startLead) Aucun micro n’est disponible. Vérifiez qu’un micro est branché."
        }
    }

    private static func technicalDetail(of error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription { return description }
        let bridged = error as NSError
        if bridged.domain == NSCocoaErrorDomain || bridged.domain == NSPOSIXErrorDomain { return error.localizedDescription }
        return String(describing: error)
    }
}
