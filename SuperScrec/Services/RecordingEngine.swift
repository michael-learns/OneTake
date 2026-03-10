import AVFoundation
import CoreImage
import Foundation
import ScreenCaptureKit

enum RecordingEngineError: LocalizedError {
    case captureTargetUnavailable
    case assetWriterUnavailable
    case outputBufferUnavailable
    case recordingNotActive

    var errorDescription: String? {
        switch self {
        case .captureTargetUnavailable:
            return "The selected display or window is no longer available."
        case .assetWriterUnavailable:
            return "The output writer could not be created."
        case .outputBufferUnavailable:
            return "The recording frame buffer could not be allocated."
        case .recordingNotActive:
            return "No recording is currently active."
        }
    }
}

final class RecordingEngine: NSObject {
    var onRecordingFailed: ((Error) -> Void)?
    var onPreviewChanged: ((OverlayPreviewState) -> Void)?

    private let sourceProvider: ScreenCaptureSourceProvider
    private let zoomController: ZoomController
    private let compositor = Compositor()
    private let cameraCaptureService = CameraCaptureService()
    private let screenQueue = DispatchQueue(label: "SuperScrec.screen-stream")
    private let audioQueue = DispatchQueue(label: "SuperScrec.system-audio-stream")
    private let stateLock = NSLock()

    private var stream: SCStream?
    private var assetWriter: AssetWriterCoordinator?
    private var audioMixer: AudioMixerCoordinator?
    private var latestCameraImage: CIImage?
    private var outputSize = CGSize.zero
    private var sourceFrame = CGRect.zero
    private var cameraVisible = true
    private var microphoneMuted = false
    private var cameraLayout = CameraLayoutState.default
    private var clickHighlightEnabled = false
    private var isRecording = false
    private var lastPreviewTime: CFTimeInterval = 0

    init(sourceProvider: ScreenCaptureSourceProvider, zoomController: ZoomController) {
        self.sourceProvider = sourceProvider
        self.zoomController = zoomController
        super.init()
        cameraCaptureService.delegate = self
    }

    @MainActor
    func startRecording(config: RecordingSessionConfig) async throws {
        let resolved = try sourceProvider.resolveTarget(id: config.captureTarget.id)
        sourceFrame = resolved.target.frame
        outputSize = config.exportPreset.outputSize(for: resolved.target.pixelSize)
        cameraVisible = config.cameraEnabled
        microphoneMuted = !config.microphoneEnabled
        cameraLayout = config.cameraLayout
        clickHighlightEnabled = config.clickHighlightEnabled

        let writer = try AssetWriterCoordinator(config: config, sourceSize: resolved.target.pixelSize)
        assetWriter = writer
        audioMixer = AudioMixerCoordinator(
            microphoneEnabled: config.microphoneEnabled,
            systemAudioEnabled: config.systemAudioEnabled,
            appendMixedSampleBuffer: { [weak self] sampleBuffer in
                self?.assetWriter?.appendMixedAudio(sampleBuffer)
            }
        )

        let streamConfiguration = SCStreamConfiguration()
        streamConfiguration.width = Int(resolved.target.pixelSize.width)
        streamConfiguration.height = Int(resolved.target.pixelSize.height)
        streamConfiguration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(config.exportPreset.effectiveFPS()))
        streamConfiguration.pixelFormat = kCVPixelFormatType_32BGRA
        streamConfiguration.queueDepth = 6
        streamConfiguration.showsCursor = true
        streamConfiguration.capturesAudio = config.systemAudioEnabled
        streamConfiguration.sampleRate = 48_000
        streamConfiguration.channelCount = 2
        streamConfiguration.excludesCurrentProcessAudio = true

        let stream = SCStream(filter: resolved.filter, configuration: streamConfiguration, delegate: self)
        self.stream = stream
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: screenQueue)
        if config.systemAudioEnabled {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        }

        if config.cameraEnabled || config.microphoneEnabled {
            try cameraCaptureService.start(cameraEnabled: config.cameraEnabled, microphoneEnabled: config.microphoneEnabled)
        }

        try await stream.startCapture()
        stateLock.withLock {
            isRecording = true
        }
    }

    @MainActor
    func stopRecording() async throws -> URL {
        guard let assetWriter else {
            throw RecordingEngineError.recordingNotActive
        }

        if let stream {
            try? await stream.stopCapture()
        }
        cameraCaptureService.stop()
        audioMixer?.finish()
        stateLock.withLock {
            isRecording = false
            latestCameraImage = nil
        }

        self.stream = nil
        self.assetWriter = nil
        self.audioMixer = nil
        onPreviewChanged?(.empty)
        return try await assetWriter.finishWriting()
    }

    func setCameraVisible(_ isVisible: Bool) {
        stateLock.withLock {
            cameraVisible = isVisible
        }
    }

    func setMicrophoneMuted(_ isMuted: Bool) {
        stateLock.withLock {
            microphoneMuted = isMuted
        }
    }

    func updateCameraLayout(_ layout: CameraLayoutState) {
        stateLock.withLock {
            cameraLayout = layout
        }
    }

    private func stateSnapshot() -> (cameraImage: CIImage?, cameraVisible: Bool, microphoneMuted: Bool, cameraLayout: CameraLayoutState, clickHighlightEnabled: Bool) {
        stateLock.withLock {
            (latestCameraImage, cameraVisible, microphoneMuted, cameraLayout, clickHighlightEnabled)
        }
    }

    private func handle(error: Error) {
        onRecordingFailed?(error)
    }
}

extension RecordingEngine: CameraCaptureServiceDelegate {
    func cameraCaptureService(_ service: CameraCaptureService, didOutputVideo image: CIImage) {
        stateLock.withLock {
            latestCameraImage = image
        }
    }

    func cameraCaptureService(_ service: CameraCaptureService, didOutputAudio sampleBuffer: CMSampleBuffer) {
        let state = stateSnapshot()
        guard !state.microphoneMuted else { return }
        audioMixer?.append(sampleBuffer: sampleBuffer, source: .microphone)
    }
}

extension RecordingEngine: SCStreamOutput, SCStreamDelegate {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        switch outputType {
        case .screen:
            guard let screenPixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                  let assetWriter,
                  let outputBufferPool = assetWriter.outputPixelBufferPool
            else {
                return
            }

            var outputBuffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, outputBufferPool, &outputBuffer)
            guard let outputBuffer else {
                handle(error: RecordingEngineError.outputBufferUnavailable)
                return
            }

            let snapshot = stateSnapshot()
            let zoomSnapshot = zoomController.snapshot(for: sourceFrame)
            compositor.composite(
                screenPixelBuffer: screenPixelBuffer,
                cameraImage: snapshot.cameraVisible ? snapshot.cameraImage : nil,
                into: outputBuffer,
                outputSize: outputSize,
                zoomSnapshot: zoomSnapshot,
                cameraLayout: snapshot.cameraLayout,
                includeCamera: snapshot.cameraVisible,
                clickHighlightEnabled: snapshot.clickHighlightEnabled
            )
            assetWriter.appendVideo(pixelBuffer: outputBuffer, at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            emitPreview(
                screenPixelBuffer: screenPixelBuffer,
                cameraImage: snapshot.cameraImage,
                includeCamera: snapshot.cameraVisible,
                zoomSnapshot: zoomSnapshot
            )
        case .audio:
            audioMixer?.append(sampleBuffer: sampleBuffer, source: .system)
        case .microphone:
            break
        @unknown default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        handle(error: error)
    }

    private func emitPreview(
        screenPixelBuffer: CVPixelBuffer,
        cameraImage: CIImage?,
        includeCamera: Bool,
        zoomSnapshot: ZoomSnapshot
    ) {
        let now = CACurrentMediaTime()
        guard now - lastPreviewTime >= (1.0 / 12.0) else { return }

        lastPreviewTime = now
        onPreviewChanged?(
            compositor.makeOverlayPreview(
                screenPixelBuffer: screenPixelBuffer,
                cameraImage: cameraImage,
                includeCamera: includeCamera,
                zoomSnapshot: zoomSnapshot
            )
        )
    }
}
