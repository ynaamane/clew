import Foundation

public struct BadgeText {
    public static let absent = "—"

    public static func badgeText(for item: LibrarySidebarItem) -> String? {
        guard let count = item.count else {
            return nil
        }
        guard item.hasUnknowns else { return String(count) }
        return count > 0 ? "\(count)+" : absent
    }

    public static func help(for item: LibrarySidebarItem) -> String? {
        guard let count = item.count, item.hasUnknowns else { return nil }
        return count > 0 ? "Au moins \(count) : pas encore calculé pour toutes les réunions" : "Pas encore calculé"
    }

    public static func spokenValue(for item: LibrarySidebarItem) -> String? {
        guard let count = item.count else { return nil }
        guard item.hasUnknowns else { return String(count) }
        return count > 0 ? "au moins \(count)" : "pas encore calculé"
    }
}
