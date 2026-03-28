import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import Foundation

@MainActor
final class PermissionManager {
    func currentState() async -> CapturePermissionState {
        CapturePermissionState(
            screenRecording: screenRecordingStatus(),
            camera: AVCaptureDevice.authorizationStatus(for: .video).capturePermissionStatus,
            microphone: AVCaptureDevice.authorizationStatus(for: .audio).capturePermissionStatus,
            accessibility: accessibilityStatus()
        )
    }

    func requestScreenCaptureAccess() async {
        _ = CGRequestScreenCaptureAccess()
    }

    func requestCameraAccess() async {
        _ = await AVCaptureDevice.requestAccess(for: .video)
    }

    func requestMicrophoneAccess() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }

    func requestAccessibilityAccess() {
        PermissionPromptHistoryStore.markRequested(.accessibility)
        ModifierHotkeyMonitor.requestPermissionPrompt()
    }

    func requestAccessIfPossible(for kind: CapturePermissionKind) async {
        switch kind {
        case .screenRecording:
            PermissionPromptHistoryStore.markRequested(.screenRecording)
            _ = CGRequestScreenCaptureAccess()
        case .camera:
            _ = await AVCaptureDevice.requestAccess(for: .video)
        case .microphone:
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        case .accessibility:
            PermissionPromptHistoryStore.markRequested(.accessibility)
            ModifierHotkeyMonitor.requestPermissionPrompt()
        }
    }

    func openSystemSettings(for kind: CapturePermissionKind) {
        let urlString: String
        switch kind {
        case .screenRecording:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .camera:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        case .microphone:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .accessibility:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }

        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    private func screenRecordingStatus() -> CapturePermissionStatus {
        if CGPreflightScreenCaptureAccess() {
            return .authorized
        }

        return PermissionPromptHistoryStore.wasRequested(.screenRecording) ? .denied : .notDetermined
    }

    private func accessibilityStatus() -> CapturePermissionStatus {
        if ModifierHotkeyMonitor.permissionStatus() == .authorized {
            return .authorized
        }

        return PermissionPromptHistoryStore.wasRequested(.accessibility) ? .denied : .notDetermined
    }
}

private enum PermissionPromptHistoryStore {
    private static let keyPrefix = "OneTake.permissionRequested."
    private static let legacyKeyPrefix = "SuperScrec.permissionRequested."

    static func wasRequested(_ kind: CapturePermissionKind) -> Bool {
        UserDefaults.standard.bool(forKey: keyPrefix + kind.rawValue)
            || UserDefaults.standard.bool(forKey: legacyKeyPrefix + kind.rawValue)
    }

    static func markRequested(_ kind: CapturePermissionKind) {
        UserDefaults.standard.set(true, forKey: keyPrefix + kind.rawValue)
    }
}
