import AppKit

protocol AccessibilityAnnouncing {
    func announce(_ message: String)
}

enum CopyAnnouncement {
    static let identifier = "Identifiant copié"
    static let reference = "Référence copiée"
}

struct SystemAccessibilityAnnouncer: AccessibilityAnnouncing {
    static func userInfo(for message: String) -> [NSAccessibility.NotificationUserInfoKey: Any] {
        [
            .announcement: message,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ]
    }

    func announce(_ message: String) {
        guard let application = NSApp else { return }
        NSAccessibility.post(element: application, notification: .announcementRequested, userInfo: Self.userInfo(for: message))
    }
}

enum LineAccessibility {
    static let copyActionName = "Copier la référence"

    static func label(speaker: String, timecode: String, text: String) -> String {
        "\(timecode), \(SpeakerDisplay.name(for: speaker)) : \(text)"
    }
}
