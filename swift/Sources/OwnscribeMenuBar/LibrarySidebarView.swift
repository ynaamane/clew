import SwiftUI

struct LibrarySidebarView: View {
    let sections: [LibrarySidebarSection]
    @Binding var selection: LibraryFilter

    var body: some View {
        List(selection: $selection) {
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.items) { item in
                        LibrarySidebarRow(item: item)
                            .tag(item.filter)
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: LibraryLayout.sidebar.min, ideal: LibraryLayout.sidebar.ideal, max: LibraryLayout.sidebar.max)
        .accessibilityIdentifier("library.sidebar")
    }
}

private struct LibrarySidebarRow: View {
    let item: LibrarySidebarItem

    var body: some View {
        Label(item.title, systemImage: item.filter.symbolName)
            .badge(BadgeText.badgeText(for: item))
            .help(BadgeText.help(for: item) ?? "")
            .accessibilityValue(BadgeText.spokenValue(for: item) ?? "")
    }
}
