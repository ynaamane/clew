import Foundation

struct FoldPresentation: Equatable {
    let title: String
    let preview: String
    let accessibilityLabel: String
    let accessibilityValue: String
    let chevronDegrees: Double

    static func make(label: BackchannelFoldLabel, expanded: Bool) -> FoldPresentation {
        let plural = label.count > 1
        let title = "\(label.count) intervention\(plural ? "s" : "") courte\(plural ? "s" : "")"
        return FoldPresentation(
            title: title,
            preview: expanded ? "" : label.examples.map { "« \($0) »" }.joined(separator: " "),
            accessibilityLabel: title,
            accessibilityValue: expanded ? "développé" : "réduit",
            chevronDegrees: expanded ? 90 : 0)
    }
}
