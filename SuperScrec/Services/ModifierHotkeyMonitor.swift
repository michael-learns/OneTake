import AppKit
import ApplicationServices
import Foundation

final class ModifierHotkeyMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var callback: ((Bool) -> Void)?
    private var selectedModifier: ZoomModifierKey?
    private var lastKnownState = false

    func start(modifier: ZoomModifierKey, callback: @escaping (Bool) -> Void) {
        stop()

        selectedModifier = modifier
        self.callback = callback

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event: event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event: event)
            return event
        }
    }

    func stop() {
        if lastKnownState {
            callback?(false)
        }

        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }

        callback = nil
        selectedModifier = nil
        lastKnownState = false
    }

    private func handle(event: NSEvent) {
        guard let selectedModifier else { return }

        let isPressed = event.modifierFlags.contains(selectedModifier.eventFlags)
        guard isPressed != lastKnownState else { return }

        lastKnownState = isPressed
        callback?(isPressed)
    }

    static func permissionStatus() -> CapturePermissionStatus {
        AXIsProcessTrusted() ? .authorized : .denied
    }

    static func requestPermissionPrompt() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    deinit {
        stop()
    }
}
