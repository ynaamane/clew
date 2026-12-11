import CoreGraphics

enum LibraryLayout {
    struct Column: Equatable {
        let min: CGFloat
        let ideal: CGFloat
        let max: CGFloat
    }

    static let defaultWindow = CGSize(width: 1280, height: 800)
    static let minimumWindowHeight: CGFloat = 560

    static let sidebar = Column(min: 188, ideal: 204, max: 260)
    static let list = Column(min: 320, ideal: 320, max: 420)
    static let inspector = Column(min: 260, ideal: 280, max: 340)
    static let detailMinWidth: CGFloat = 460
    static let rowHeight: CGFloat = 72
    static let rowIndicatorWidth: CGFloat = 14
    static let processingBarWidth: CGFloat = 120
    static let floatingSidebarInset: CGFloat = 8
    static let columnDivider: CGFloat = 1

    static var minimumWindowWidth: CGFloat {
        sidebar.min + floatingSidebarInset + list.min + columnDivider + detailMinWidth
    }

    static func detailWidth(windowWidth: CGFloat, inspectorOpen: Bool) -> CGFloat {
        windowWidth - (sidebar.ideal + floatingSidebarInset) - list.ideal - columnDivider
            - (inspectorOpen ? inspector.ideal : 0)
    }
}
