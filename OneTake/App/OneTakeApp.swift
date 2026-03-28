import SwiftUI

@main
struct OneTakeApp: App {
    private static let mainWindowSceneID = "main-window"
    private static let mainWindowValue = "main"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        WindowGroup("OneTake", id: Self.mainWindowSceneID, for: String.self) { _ in
            SettingsView()
                .environmentObject(appState)
                .frame(minWidth: 660, maxWidth: 700, minHeight: 540)
                .task {
                    await appState.bootstrapIfNeeded()
                }
        } defaultValue: {
            Self.mainWindowValue
        }
        .windowResizability(.contentSize)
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
            Label("OneTake", systemImage: appState.recordingState.menuBarSymbolName)
        }
        .menuBarExtraStyle(.window)
    }
}
