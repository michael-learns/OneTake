import Foundation

struct RecordingSessionConfig {
    let captureTarget: CaptureTarget
    let exportPreset: ExportPreset
    let destinationURL: URL
    let cameraEnabled: Bool
    let microphoneEnabled: Bool
    let microphoneSelection: MicrophoneSelection
    let systemAudioEnabled: Bool
    let clickHighlightEnabled: Bool
    let cameraLayout: CameraLayoutState
    let initialZoomScale: CGFloat
}
