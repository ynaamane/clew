import Foundation

public struct LibrarySelection {
    public static func resolve(
        current: MeetingSummary?,
        shown: [MeetingSummary],
        requestedFolderName: String? = nil
    ) -> MeetingSummary? {
        if let requested = requestedMeeting(folderName: requestedFolderName, in: shown) {
            return requested
        }

        if let current, let refreshed = shown.first(where: { $0.id == current.id }) {
            return refreshed
        }

        return shown.first
    }

    public static func requestedMeeting(folderName: String?, in meetings: [MeetingSummary]) -> MeetingSummary? {
        guard let folderName else { return nil }
        return meetings.first { $0.directory.lastPathComponent == folderName }
    }
}
