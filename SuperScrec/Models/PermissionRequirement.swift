import Foundation

struct PermissionRequirement: Identifiable, Equatable {
    let kind: CapturePermissionKind
    let status: CapturePermissionStatus
    let isRequiredForCurrentTask: Bool
    let blocksRecording: Bool
    let description: String

    var id: CapturePermissionKind { kind }

    var statusTitle: String {
        switch status {
        case .authorized:
            return "Allowed"
        case .notDetermined:
            return "Needs Request"
        case .denied:
            return "Blocked"
        case .restartRequired:
            return "Restart Required"
        case .unknown:
            return "Unknown"
        }
    }

    var badgeTitle: String {
        if blocksRecording {
            return "Required to Record"
        }
        if isRequiredForCurrentTask {
            return "Required for Current Setup"
        }
        return "Optional"
    }

    var primaryActionTitle: String {
        switch status {
        case .notDetermined:
            return "Request"
        case .authorized:
            return "Manage"
        case .restartRequired:
            return "Quit SuperScrec"
        case .denied, .unknown:
            switch kind {
            case .screenRecording, .accessibility:
                return "Request Again"
            case .camera, .microphone:
                return "Open System Settings"
            }
        }
    }

    var showsRefreshAction: Bool {
        switch status {
        case .authorized, .restartRequired:
            return false
        case .notDetermined, .denied, .unknown:
            return true
        }
    }
}

enum PermissionRequirementBuilder {
    static func rows(
        permissionState: CapturePermissionState,
        cameraEnabled: Bool,
        microphoneEnabled: Bool,
        zoomHotkeyMode: ZoomHotkeyMode
    ) -> [PermissionRequirement] {
        rows(
            permissionState: permissionState,
            cameraEnabled: cameraEnabled,
            microphoneEnabled: microphoneEnabled,
            zoomHotkeyMode: zoomHotkeyMode,
            systemAudioEnabled: false
        )
    }

    static func rows(
        permissionState: CapturePermissionState,
        cameraEnabled: Bool,
        microphoneEnabled: Bool,
        zoomHotkeyMode: ZoomHotkeyMode,
        systemAudioEnabled: Bool = false
    ) -> [PermissionRequirement] {
        [
            PermissionRequirement(
                kind: .screenRecording,
                status: permissionState.screenRecording,
                isRequiredForCurrentTask: true,
                blocksRecording: permissionState.screenRecording != .authorized,
                description: permissionState.screenRecording == .restartRequired
                    ? (systemAudioEnabled
                        ? "macOS needs SuperScrec to quit and reopen before display and source-scoped system audio capture become available."
                        : "macOS needs SuperScrec to quit and reopen before screen capture becomes available.")
                    : (systemAudioEnabled
                        ? "Required to capture your display or selected window and its source-scoped system audio. For window capture, macOS records audio from the window app."
                        : "Required to capture your display or selected window.")
            ),
            PermissionRequirement(
                kind: .camera,
                status: permissionState.camera,
                isRequiredForCurrentTask: cameraEnabled,
                blocksRecording: cameraEnabled && permissionState.camera != .authorized,
                description: cameraEnabled
                    ? "Required because Camera overlay is turned on."
                    : "Optional unless you enable the presenter camera bubble."
            ),
            PermissionRequirement(
                kind: .microphone,
                status: permissionState.microphone,
                isRequiredForCurrentTask: microphoneEnabled,
                blocksRecording: microphoneEnabled && permissionState.microphone != .authorized,
                description: microphoneEnabled
                    ? "Required because Microphone is turned on."
                    : "Optional unless you enable narration capture."
            ),
            PermissionRequirement(
                kind: .accessibility,
                status: permissionState.accessibility,
                isRequiredForCurrentTask: zoomHotkeyMode == .modifierOnly,
                blocksRecording: false,
                description: zoomHotkeyMode == .modifierOnly
                    ? "Required for modifier-only zoom triggers like Shift or Fn."
                    : "Optional unless you switch zoom to a modifier-only trigger."
            )
        ]
    }

    static func blockingKinds(
        permissionState: CapturePermissionState,
        cameraEnabled: Bool,
        microphoneEnabled: Bool,
        zoomHotkeyMode: ZoomHotkeyMode
    ) -> [CapturePermissionKind] {
        blockingKinds(
            permissionState: permissionState,
            cameraEnabled: cameraEnabled,
            microphoneEnabled: microphoneEnabled,
            zoomHotkeyMode: zoomHotkeyMode,
            systemAudioEnabled: false
        )
    }

    static func blockingKinds(
        permissionState: CapturePermissionState,
        cameraEnabled: Bool,
        microphoneEnabled: Bool,
        zoomHotkeyMode: ZoomHotkeyMode,
        systemAudioEnabled: Bool = false
    ) -> [CapturePermissionKind] {
        rows(
            permissionState: permissionState,
            cameraEnabled: cameraEnabled,
            microphoneEnabled: microphoneEnabled,
            zoomHotkeyMode: zoomHotkeyMode,
            systemAudioEnabled: systemAudioEnabled
        )
        .filter(\.blocksRecording)
        .map(\.kind)
    }
}
