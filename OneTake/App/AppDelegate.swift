import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Appearance is managed per-window via .preferredColorScheme(.light)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in
            await AppState.shared.refreshPermissions()
            await AppState.shared.refreshSources()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        .terminateNow
    }
}
