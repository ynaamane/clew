import Foundation

public struct WindowOpenRoute {
    public static let scheme = "clew"
    private static let libraryDestination = "library"
    private static let meetingQueryKey = "meeting"
    private static let longestFolderName = 255

    public static func scene(for url: URL) -> String? {
        guard isOurs(url), segments(of: url).first?.lowercased() == libraryDestination else { return nil }
        return LibraryWindow.sceneID
    }

    public static func meetingID(for url: URL) -> String? {
        guard isOurs(url) else { return nil }
        let parts = segments(of: url)
        guard parts.first?.lowercased() == libraryDestination else { return nil }

        let candidate: String?
        switch parts.count {
        case 1: candidate = queryValue(in: url)
        case 2: candidate = parts[1]
        default: candidate = nil
        }
        guard let candidate, isFolderName(candidate) else { return nil }
        return candidate
    }

    private static func isOurs(_ url: URL) -> Bool {
        url.scheme?.lowercased() == scheme
    }

    private static func segments(of url: URL) -> [String] {
        var parts: [String] = []
        if let host = url.host, !host.isEmpty { parts.append(host) }
        parts += url.pathComponents.filter { $0 != "/" }
        return parts
    }

    private static func queryValue(in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first { $0.name == meetingQueryKey }?
            .value
    }

    private static func isFolderName(_ text: String) -> Bool {
        !text.isEmpty
            && text.count <= longestFolderName
            && text != "." && text != ".."
            && !text.contains("/")
            && !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}
