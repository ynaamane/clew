import SwiftUI

extension FocusedValues {
    @Entry var selectedMeeting: MeetingSummary?
}

enum LibraryCommandsContent {
    static let copyIdentifierTitle = "Copier l’identifiant"
    static let copyTranscriptTitle = "Copier la transcription"

    static func recordTitle(isRecording: Bool) -> String {
        isRecording ? "Arrêter l’enregistrement" : "Démarrer l’enregistrement"
    }

    static func canCopyIdentifier(of meeting: MeetingSummary?) -> Bool {
        meeting != nil
    }

    static func canCopyTranscript(of meeting: MeetingSummary?) -> Bool {
        meeting?.hasTranscript == true
    }
}

struct LibraryCommands: Commands {
    let appState: AppState
    @FocusedValue(\.selectedMeeting) private var meeting

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Button(LibraryCommandsContent.copyIdentifierTitle) {
                if let meeting { _ = MeetingReference.copyIdentifier(of: meeting.directory) }
            }
            .disabled(!LibraryCommandsContent.canCopyIdentifier(of: meeting))
            Button(LibraryCommandsContent.copyTranscriptTitle) {
                if let meeting { TranscriptClipboard.copyTranscript(of: meeting.directory) }
            }
            .disabled(!LibraryCommandsContent.canCopyTranscript(of: meeting))
        }
        CommandMenu("Enregistrement") {
            Button(LibraryCommandsContent.recordTitle(isRecording: appState.isRecording)) {
                Task { await appState.toggleRecording() }
            }
        }
    }
}
