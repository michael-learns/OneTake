import SwiftUI

@main
struct SuperScrecApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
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

        Settings {
            SettingsView()
                .environmentObject(appState)
                .frame(width: 580, height: 620)
                .task {
                    await appState.bootstrapIfNeeded()
                }
        }
    }
}
