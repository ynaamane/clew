import AppKit
import CoreGraphics

enum ReadingMeasure {
    static let columnWidth: CGFloat = 560
    static let pageMargin: CGFloat = 24
    static let gutterWidth: CGFloat = 44
    static let trailingSlotWidth: CGFloat = 56
    static let lineInset: CGFloat = 12
    static let lineHeightMultiple: CGFloat = 1.45

    static var textWidth: CGFloat {
        columnWidth - gutterWidth - trailingSlotWidth - 2 * lineInset
    }

    static var transcriptFont: NSFont {
        let base = NSFont.preferredFont(forTextStyle: .title3)
        let serif = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        return NSFont(descriptor: serif, size: base.pointSize) ?? base
    }

    static var lineSpacing: CGFloat {
        let font = transcriptFont
        return max(0, font.pointSize * lineHeightMultiple - (font.ascender - font.descender))
    }
}
