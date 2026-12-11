import SwiftUI

@main
struct OwnscribeMenuBarApp: App {
    @State private var appState = AppState()
    @Environment(\.openWindow) private var openWindow
    @AppStorage(LibraryDefaults.inspectorPresentedKey) private var inspectorPresented = false

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        UrlOpenHandler.shared.install()
        if let override = HomeDirectory.activeOverride() {
            AppLogger.library.warning("CLEW_HOME override active, using \(override, privacy: .public) as home")
        }
    }

    var body: some Scene {
        Window("Réunions", id: LibraryWindow.sceneID) {
            LibraryWindow()
                .environment(appState)
                .onAppear { WindowActivationPolicy.shared.windowDidOpen() }
                .onDisappear { WindowActivationPolicy.shared.windowDidClose() }
        }
        .defaultSize(width: LibraryLayout.defaultWindow.width, height: LibraryLayout.defaultWindow.height)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Ouvrir Clew") { showLibrary() }
                    .keyboardShortcut("0", modifiers: .command)
            }
            CommandGroup(after: .sidebar) {
                Button(inspectorPresented ? "Masquer l’inspecteur" : "Afficher l’inspecteur") {
                    inspectorPresented.toggle()
                }
                .keyboardShortcut("0", modifiers: [.option, .command])
            }
            LibraryCommands(appState: appState)
        }

        MenuBarExtra {
            MenuBarContentView()
                .environment(appState)
                .task { registerUrlOpeners() }
        } label: {
            MenuBarStatusLabel(appState: appState)
                .task { registerUrlOpeners() }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }

    private func registerUrlOpeners() {
        UrlOpenHandler.shared.register(
            openScene: { _ in showLibrary() },
            openMeeting: { folderName in appState.requestMeeting(folderName: folderName) })
    }

    private func showLibrary() {
        openWindow(id: LibraryWindow.sceneID)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
