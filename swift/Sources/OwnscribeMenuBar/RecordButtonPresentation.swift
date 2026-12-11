enum LibraryToolbarSymbols {
    static let retranscribe = "arrow.triangle.2.circlepath"
    static let voices = "person.wave.2"
    static let copy = "doc.on.doc"
    static let copied = "checkmark"
    static let trash = "trash"
    static let inspector = "sidebar.right"
    static let recordIdle = "record.circle"
    static let recordActive = "stop.fill"
    static let cancel = "stop.circle"
    static let processing = "circle.lefthalf.filled"
    static let failure = "exclamationmark.circle.fill"

    static let all = [
        retranscribe, voices, copy, copied, trash, inspector, recordIdle, recordActive, cancel, processing, failure,
    ]
}

enum RecordButtonPresentation {
    enum Style: Equatable {
        case glassProminent
        case borderedProminent
    }

    static func style(reduceTransparency: Bool, increasedContrast: Bool) -> Style {
        reduceTransparency || increasedContrast ? .borderedProminent : .glassProminent
    }

    static func tint(isRecording: Bool) -> AppColorToken {
        isRecording ? AppSurface.recording : AppSurface.ink
    }

    static func symbolName(isRecording: Bool) -> String {
        isRecording ? LibraryToolbarSymbols.recordActive : LibraryToolbarSymbols.recordIdle
    }
}
