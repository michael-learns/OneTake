import AVFoundation
import CoreImage
import Foundation
import ScreenCaptureKit

enum RecordingEngineError: LocalizedError {
    case captureTargetUnavailable
    case assetWriterUnavailable
    case outputBufferUnavailable
    case recordingNotActive
    case microphoneCaptureUnavailable(String)
    case audioWriteFailed(String)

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
        case let .microphoneCaptureUnavailable(message):
            return "Microphone capture failed. \(message)"
        case let .audioWriteFailed(message):
            return "Audio capture failed. \(message)"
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
    private let microphoneCaptureService = MicrophoneCaptureService()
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
    private var microphoneSelection: MicrophoneSelection = .systemDefault
    private var systemAudioEnabled = false
    private var cameraLayout = CameraLayoutState.default
    private var clickHighlightEnabled = false
    private var isRecording = false
    private var isHandlingFailure = false
    private var lastPreviewTime: CFTimeInterval = 0

    init(sourceProvider: ScreenCaptureSourceProvider, zoomController: ZoomController) {
        self.sourceProvider = sourceProvider
        self.zoomController = zoomController
        super.init()
        cameraCaptureService.delegate = self
        microphoneCaptureService.delegate = self
    }

    @MainActor
    func startRecording(config: RecordingSessionConfig) async throws {
        let resolved = try sourceProvider.resolveTarget(id: config.captureTarget.id)
        sourceFrame = resolved.target.frame
        outputSize = config.exportPreset.outputSize(for: resolved.target.pixelSize)
        cameraVisible = config.cameraEnabled
        microphoneMuted = !config.microphoneEnabled
        microphoneSelection = config.microphoneSelection
        systemAudioEnabled = config.systemAudioEnabled
        cameraLayout = config.cameraLayout
        clickHighlightEnabled = config.clickHighlightEnabled
        stateLock.withLock {
            isHandlingFailure = false
        }

        let writer = try AssetWriterCoordinator(config: config, sourceSize: resolved.target.pixelSize)
        writer.onAudioWriteFailed = { [weak self] error in
            self?.handle(error: RecordingEngineError.audioWriteFailed(error.localizedDescription))
        }
        assetWriter = writer
        if config.microphoneEnabled || config.systemAudioEnabled {
            let mixer = AudioMixerCoordinator(
                microphoneEnabled: config.microphoneEnabled,
                systemAudioEnabled: config.systemAudioEnabled,
                appendMixedSampleBuffer: { [weak self] sampleBuffer in
                    self?.assetWriter?.appendMixedAudio(sampleBuffer)
                }
            )
            mixer.setMicrophoneMuted(!config.microphoneEnabled)
            mixer.onAudioError = { [weak self] error in
                self?.handle(error: RecordingEngineError.audioWriteFailed(error.localizedDescription))
            }
            audioMixer = mixer
        } else {
            audioMixer = nil
        }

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

        do {
            try await stream.startCapture()

            if config.cameraEnabled {
                try cameraCaptureService.start(cameraEnabled: true)
            }

            if config.microphoneEnabled {
                do {
                    try microphoneCaptureService.start(microphoneSelection: config.microphoneSelection)
                } catch {
                    throw RecordingEngineError.microphoneCaptureUnavailable(error.localizedDescription)
                }
            }

            stateLock.withLock {
                isRecording = true
            }
        } catch {
            try? await stream.stopCapture()
            cameraCaptureService.stop()
            microphoneCaptureService.stop()
            self.stream = nil
            self.assetWriter = nil
            self.audioMixer = nil
            onPreviewChanged?(.empty)
            throw error
        }
    }

    @MainActor
    func stopRecording() async throws -> URL {
        guard let assetWriter else {
            throw RecordingEngineError.recordingNotActive
        }

        stateLock.withLock {
            isHandlingFailure = false
        }

        if let stream {
            try? await stream.stopCapture()
        }
        cameraCaptureService.stop()
        microphoneCaptureService.stop()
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
        audioMixer?.setMicrophoneMuted(isMuted)
    }

    func updateMicrophoneSelection(_ selection: MicrophoneSelection) throws {
        let shouldReconfigureCapture = stateLock.withLock { () -> Bool in
            microphoneSelection = selection
            return isRecording && !microphoneMuted
        }

        guard shouldReconfigureCapture else { return }
        try microphoneCaptureService.updateMicrophoneSelection(selection)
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
        let shouldHandle = stateLock.withLock { () -> Bool in
            guard !isHandlingFailure else { return false }
            isHandlingFailure = true
            isRecording = false
            latestCameraImage = nil
            return true
        }

        guard shouldHandle else { return }

        let stream = self.stream
        let assetWriter = self.assetWriter
        self.stream = nil
        self.assetWriter = nil
        self.audioMixer = nil
        cameraCaptureService.stop()
        microphoneCaptureService.stop()
        onPreviewChanged?(.empty)

        let notifyFailure = { [weak self] in
            if let onRecordingFailed = self?.onRecordingFailed {
                onRecordingFailed(error)
            }
        }

        guard let stream else {
            assetWriter?.cancelWriting(completion: notifyFailure)
            return
        }

        stream.stopCapture { _ in
            assetWriter?.cancelWriting(completion: notifyFailure)
        }
    }
}

extension RecordingEngine: CameraCaptureServiceDelegate {
    func cameraCaptureService(_ service: CameraCaptureService, didOutputVideo image: CIImage) {
        stateLock.withLock {
            latestCameraImage = image
        }
    }
}

extension RecordingEngine: MicrophoneCaptureServiceDelegate {
    func microphoneCaptureService(_ service: MicrophoneCaptureService, didOutputAudio sampleBuffer: CMSampleBuffer) {
        audioMixer?.append(sampleBuffer: sampleBuffer, source: .microphone)
    }

    func microphoneCaptureService(_ service: MicrophoneCaptureService, didFailWithError error: Error) {
        handle(error: RecordingEngineError.microphoneCaptureUnavailable(error.localizedDescription))
    }
}

extension RecordingEngine: SCStreamOutput, SCStreamDelegate {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else {
#if DEBUG
            if outputType == .audio {
                NSLog("SuperScrec.recording-engine system-audio sample dropped because data was not ready")
            }
#endif
            return
        }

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
            if !systemAudioEnabled {
                break
            }

#if DEBUG
            debugLogStreamAudioSampleBuffer(sampleBuffer, label: "system-audio")
#endif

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

#if DEBUG
    private func debugLogStreamAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer, label: String) {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            NSLog("SuperScrec.recording-engine %@ formatDescription=nil samples=%d", label, CMSampleBufferGetNumSamples(sampleBuffer))
            return
        }

        let format = AVAudioFormat(cmAudioFormatDescription: formatDescription)
        NSLog(
            "SuperScrec.recording-engine %@ samples=%d rate=%.0f channels=%d format=%d interleaved=%@",
            label,
            CMSampleBufferGetNumSamples(sampleBuffer),
            format.sampleRate,
            format.channelCount,
            format.commonFormat.rawValue,
            format.isInterleaved.description
        )
    }
#endif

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
