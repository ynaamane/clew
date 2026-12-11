import Foundation
import Observation

@MainActor
@Observable
final class LineFocusModel {
    var hovered: UUID?

    func hoverChanged(_ id: UUID, isHovering: Bool) {
        if isHovering {
            hovered = id
        } else if hovered == id {
            hovered = nil
        }
    }
}
