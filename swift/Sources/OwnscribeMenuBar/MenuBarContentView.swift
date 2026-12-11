import SwiftUI

struct MenuBarContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverRecordZone()
            zoneDivider
            PopoverMicZone()
            zoneDivider
            PopoverRecentsZone()
            zoneDivider
            footer
        }
        .padding(PopoverLayout.padding)
        .frame(width: PopoverLayout.width)
        .task {
            appState.refreshRecentMeetings()
            appState.refreshMuteStateFromHardware()
        }
    }

    private var zoneDivider: some View {
        Divider()
            .padding(.vertical, PopoverLayout.padding)
            .padding(.horizontal, -PopoverLayout.padding)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("Ouvrir Clew") {
                openWindow(id: LibraryWindow.sceneID)
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
            .buttonStyle(PopoverFooterStyle(shortcut: "⌘0"))
            .keyboardShortcut("0", modifiers: .command)

            SettingsLink {
                Text("Réglages…")
            }
            .buttonStyle(PopoverFooterStyle(shortcut: nil))

            Button("Quitter Clew") {
                appState.quitApplication()
            }
            .buttonStyle(PopoverFooterStyle(shortcut: nil))
        }
    }
}

private struct PopoverFooterStyle: ButtonStyle {
    let shortcut: String?

    func makeBody(configuration: Configuration) -> some View {
        PopoverFooterRow(label: configuration.label, isPressed: configuration.isPressed, shortcut: shortcut)
    }
}

private struct PopoverFooterRow<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let shortcut: String?
    @State private var isHovering = false

    var body: some View {
        HStack {
            label
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let shortcut {
                Text(shortcut)
                    .foregroundStyle(AppSurface.secondaryText.color)
            }
        }
        .font(.body)
        .padding(.horizontal, PopoverLayout.rowInset)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .background(
            isHovering || isPressed ? AppSurface.quaternaryFill.color : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { isHovering = $0 }
    }
}
