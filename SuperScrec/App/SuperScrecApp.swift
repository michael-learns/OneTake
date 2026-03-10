import SwiftUI

@main
struct SuperScrecApp: App {
    private static let mainWindowSceneID = "main-window"
    private static let mainWindowValue = "main"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        WindowGroup("SuperScrec", id: Self.mainWindowSceneID, for: String.self) { _ in
            SettingsView()
                .environmentObject(appState)
                .frame(minWidth: 920, minHeight: 640)
                .task {
                    await appState.bootstrapIfNeeded()
                }
        } defaultValue: {
            Self.mainWindowValue
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    appState.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(appState)
                .task {
                    await appState.bootstrapIfNeeded()
                }
        } label: {
            Label("SuperScrec", systemImage: appState.recordingState.menuBarSymbolName)
        }
        .menuBarExtraStyle(.window)
    }
}
