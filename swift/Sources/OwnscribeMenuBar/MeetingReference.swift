import AppKit

protocol PasteboardWriting {
    @discardableResult func clearContents() -> Int
    func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool
}

extension NSPasteboard: PasteboardWriting {}

enum MeetingReference {
    static func identifier(for directory: URL) -> String {
        directory.lastPathComponent
    }

    static func reference(for utterance: Utterance, in directory: URL) -> String {
        "\(identifier(for: directory)) [\(utterance.timecode)]"
    }

    @discardableResult
    static func copyIdentifier(
        of directory: URL,
        to pasteboard: any PasteboardWriting = NSPasteboard.general,
        announcer: any AccessibilityAnnouncing = SystemAccessibilityAnnouncer()
    ) -> Bool {
        let copied = write(identifier(for: directory), to: pasteboard)
        if copied { announcer.announce(CopyAnnouncement.identifier) }
        return copied
    }

    @discardableResult
    static func copyReference(
        of utterance: Utterance,
        in directory: URL,
        to pasteboard: any PasteboardWriting = NSPasteboard.general,
        announcer: any AccessibilityAnnouncing = SystemAccessibilityAnnouncer()
    ) -> Bool {
        let copied = write(reference(for: utterance, in: directory), to: pasteboard)
        if copied { announcer.announce(CopyAnnouncement.reference) }
        return copied
    }

    private static func write(_ text: String, to pasteboard: any PasteboardWriting) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }
}
