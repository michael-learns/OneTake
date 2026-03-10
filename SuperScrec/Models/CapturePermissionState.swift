import AVFoundation
import Foundation

enum CapturePermissionStatus: String {
    case unknown
    case authorized
    case denied
    case notDetermined
    case restartRequired
}

enum CapturePermissionKind: String, CaseIterable, Identifiable {
    case screenRecording
    case camera
    case microphone
    case accessibility

    static var allCases: [CapturePermissionKind] {
        [.screenRecording, .camera, .microphone, .accessibility]
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenRecording:
            return "Screen Recording"
        case .camera:
            return "Camera"
        case .microphone:
            return "Microphone"
        case .accessibility:
            return "Accessibility"
        }
    }
}

struct CapturePermissionState: Equatable {
    var screenRecording: CapturePermissionStatus
    var camera: CapturePermissionStatus
    var microphone: CapturePermissionStatus
    var accessibility: CapturePermissionStatus

    static let unknown = CapturePermissionState(
        screenRecording: .unknown,
        camera: .unknown,
        microphone: .unknown,
        accessibility: .unknown
    )
}

extension CapturePermissionState {
    func status(for kind: CapturePermissionKind) -> CapturePermissionStatus {
        switch kind {
        case .screenRecording:
            return screenRecording
        case .camera:
            return camera
        case .microphone:
            return microphone
        case .accessibility:
            return accessibility
        }
    }
}

extension AVAuthorizationStatus {
    var capturePermissionStatus: CapturePermissionStatus {
        switch self {
        case .authorized:
            return .authorized
        case .denied, .restricted:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .unknown
        }
    }
}
