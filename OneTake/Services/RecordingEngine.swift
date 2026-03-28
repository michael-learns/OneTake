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
    case systemAudioUnavailable(String)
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
        case let .systemAudioUnavailable(message):
            return "System audio capture failed. \(message)"
        case let .audioWriteFailed(message):
            return "Audio capture failed. \(message)"
        }
    }
}

struct SystemAudioReadinessState {
    private(set) var isEnabled = false
    private(set) var timeout: TimeInterval = 0
    private(set) var didObserveScreenFrame = false
    private(set) var didReceiveSystemAudioSample = false
    private(set) var firstSystemAudioSampleTimestamp: CMTime?
    private(set) var deadline: Date?

    mutating func reset(enabled: Bool, timeout: TimeInterval) {
        isEnabled = enabled
        self.timeout = timeout
        didObserveScreenFrame = false
        didReceiveSystemAudioSample = false
        firstSystemAudioSampleTimestamp = nil
        deadline = nil
    }

    mutating func noteScreenFrame(at now: Date = Date()) -> Bool {
        guard isEnabled, didObserveScreenFrame == false else {
            return false
        }

        didObserveScreenFrame = true
        if didReceiveSystemAudioSample == false {
            deadline = now.addingTimeInterval(timeout)
            return true
        }

        return false
    }

    mutating func noteSystemAudioSample(timestamp: CMTime) -> Bool {
        guard isEnabled else {
            return false
        }

        let isFirstSample = didReceiveSystemAudioSample == false
        didReceiveSystemAudioSample = true
        if firstSystemAudioSampleTimestamp == nil {
            firstSystemAudioSampleTimestamp = timestamp
        }
        deadline = nil
        return isFirstSample
    }

    func shouldFail(at now: Date = Date()) -> Bool {
        guard isEnabled,
              didObserveScreenFrame,
              didReceiveSystemAudioSample == false,
              let deadline
        else {
            return false
        }

        return now >= deadline
    }

    func shouldFailOnStop() -> Bool {
        isEnabled && didObserveScreenFrame && didReceiveSystemAudioSample == false
    }
}

enum ScreenCaptureVideoConfiguration {
    static func applyDetailPreservingSettings(
        to configuration: SCStreamConfiguration,
        captureTargetKind: CaptureTarget.Kind
    ) {
        if captureTargetKind == .window {
            configuration.scalesToFit = false
        }

        guard #available(macOS 14.0, *) else {
            return
        }

        configuration.captureResolution = .best
        configuration.preservesAspectRatio = true

        if captureTargetKind == .window {
            configuration.ignoreShadowsSingleWindow = true
        }
    }

    static func captureResolutionDescription(for configuration: SCStreamConfiguration) -> String {
        guard #available(macOS 14.0, *) else {
            return "automatic"
        }

        switch configuration.captureResolution {
        case .automatic:
            return "automatic"
        case .best:
            return "best"
        case .nominal:
            return "nominal"
        @unknown default:
            return "unknown"
        }
    }
}

private struct PreviewFrameLimiter {
    let maxFPS: Double
    private var lastEmissionTimestamp: CFTimeInterval?

    init(maxFPS: Double) {
        self.maxFPS = maxFPS
    }

    mutating func shouldEmit(at timestamp: CFTimeInterval) -> Bool {
        guard maxFPS > 0 else {
            lastEmissionTimestamp = timestamp
            return true
        }

        guard let lastEmissionTimestamp else {
            self.lastEmissionTimestamp = timestamp
            return true
        }

        guard timestamp - lastEmissionTimestamp >= (1.0 / maxFPS) else {
            return false
        }

        self.lastEmissionTimestamp = timestamp
        return true
    }

    mutating func reset() {
        lastEmissionTimestamp = nil
    }
}

final class RecordingEngine: NSObject {
    var onRecordingFailed: ((Error) -> Void)?
    var onPreviewChanged: ((OverlayPreviewState) -> Void)?
    var onSystemAudioUnavailable: ((String) -> Void)?

    private let sourceProvider: ScreenCaptureSourceProvider
    private let zoomController: ZoomController
    private let compositor = Compositor()
    private let postProcessor: RecordingPostProcessor
    private let cameraCaptureService = CameraCaptureService()
    private let microphoneCaptureService = MicrophoneCaptureService()
    private let wholeMacAudioCaptureService = WholeMacAudioCaptureService()
    private let screenQueue = DispatchQueue(label: "OneTake.screen-stream")
    private let audioQueue = DispatchQueue(label: "OneTake.system-audio-stream")
    private let stateLock = NSLock()
    private let systemAudioReadinessTimeout: TimeInterval

    private var stream: SCStream?
    private var assetWriter: AssetWriterCoordinator?
    private var audioMixer: AudioMixerCoordinator?
    private var latestCameraImage: CIImage?
    private var outputSize = CGSize.zero
    private var sourceFrame = CGRect.zero
    private var captureTargetKind: CaptureTarget.Kind?
    private var cameraVisible = true
    private var microphoneMuted = false
    private var microphoneSelection: MicrophoneSelection = .systemDefault
    private var systemAudioEnabled = false
    private var systemAudioCaptureMode: SystemAudioCaptureMode = .selectedSource
    private var exportPreset: ExportPreset = .high4K
    private var cameraLayout = CameraLayoutState.default
    private var clickHighlightEnabled = false
    private var isRecording = false
    private var isPreviewingCamera = false
    private var isHandlingFailure = false
    private var cameraPreviewLimiter = PreviewFrameLimiter(maxFPS: 60)
    private var screenPreviewLimiter = PreviewFrameLimiter(maxFPS: 60)
    private var systemAudioReadiness = SystemAudioReadinessState()
    private var systemAudioReadinessWorkItem: DispatchWorkItem?

    init(
        sourceProvider: ScreenCaptureSourceProvider,
        zoomController: ZoomController,
        postProcessor: RecordingPostProcessor = RecordingPostProcessor(),
        systemAudioReadinessTimeout: TimeInterval = 3
    ) {
        self.sourceProvider = sourceProvider
        self.zoomController = zoomController
        self.postProcessor = postProcessor
        self.systemAudioReadinessTimeout = systemAudioReadinessTimeout
        super.init()
        cameraCaptureService.delegate = self
        microphoneCaptureService.delegate = self
        wholeMacAudioCaptureService.delegate = self
    }

    @MainActor
    func startRecording(config: RecordingSessionConfig) async throws {
        let resolved = try sourceProvider.resolveTarget(id: config.captureTarget.id)
        sourceFrame = resolved.target.frame
        captureTargetKind = resolved.target.kind
        outputSize = config.exportPreset.outputSize(for: resolved.target.pixelSize)
        exportPreset = config.exportPreset
        cameraVisible = config.cameraEnabled
        microphoneMuted = !config.microphoneEnabled
        microphoneSelection = config.microphoneSelection
        systemAudioEnabled = config.systemAudioEnabled
        systemAudioCaptureMode = config.systemAudioCaptureMode
        cameraLayout = config.cameraLayout
        clickHighlightEnabled = config.clickHighlightEnabled
        cameraPreviewLimiter.reset()
        screenPreviewLimiter.reset()
        systemAudioReadinessWorkItem?.cancel()
        stateLock.withLock {
            isHandlingFailure = false
            systemAudioReadiness.reset(enabled: config.systemAudioEnabled, timeout: systemAudioReadinessTimeout)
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

        let streamConfiguration = makeVideoStreamConfiguration(
            sourceSize: resolved.target.pixelSize,
            preset: config.exportPreset,
            captureTargetKind: resolved.target.kind,
            capturesAudio: usesScreenCaptureKitSystemAudio(for: config)
        )

        let stream = SCStream(filter: resolved.filter, configuration: streamConfiguration, delegate: self)
        self.stream = stream
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: screenQueue)
        if usesScreenCaptureKitSystemAudio(for: config) {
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

            if usesWholeMacSystemAudio(for: config) {
                do {
                    try wholeMacAudioCaptureService.start()
                } catch {
                    throw RecordingEngineError.systemAudioUnavailable(error.localizedDescription)
                }
            }

            stateLock.withLock {
                isRecording = true
            }
        } catch {
            try? await stream.stopCapture()
            cameraCaptureService.stop()
            microphoneCaptureService.stop()
            wholeMacAudioCaptureService.stop()
            systemAudioReadinessWorkItem?.cancel()
            self.stream = nil
            self.assetWriter = nil
            self.audioMixer = nil
            self.captureTargetKind = nil
            self.exportPreset = .high4K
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

        assetWriter.beginFinishing()

        if let stream {
            try? await stream.stopCapture()
        }
        cameraCaptureService.stop()
        microphoneCaptureService.stop()
        wholeMacAudioCaptureService.stop()
        systemAudioReadinessWorkItem?.cancel()
        audioMixer?.finish()
        let missingSystemAudioTargetKind = stateLock.withLock { () -> CaptureTarget.Kind? in
            systemAudioReadiness.shouldFailOnStop() ? captureTargetKind : nil
        }
        stateLock.withLock {
            isRecording = false
            latestCameraImage = nil
        }
        cameraPreviewLimiter.reset()
        screenPreviewLimiter.reset()

        if let missingSystemAudioTargetKind {
            self.stream = nil
            self.assetWriter = nil
            self.audioMixer = nil
            self.captureTargetKind = nil
            self.exportPreset = .high4K
            onPreviewChanged?(.empty)
            await Self.cancelRecordingOutput(assetWriter)
            throw RecordingEngineError.systemAudioUnavailable(systemAudioUnavailableMessage(for: missingSystemAudioTargetKind))
        }

        self.stream = nil
        self.assetWriter = nil
        self.audioMixer = nil
        self.captureTargetKind = nil
        self.exportPreset = .high4K
        onPreviewChanged?(.empty)
        return try await assetWriter.finishWriting()
    }

    func optimizeRecording(
        at outputURL: URL,
        preset: ExportPreset,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        try await postProcessor.optimizeRecording(at: outputURL, preset: preset, onProgress: onProgress)
    }

    func startCameraPreview() {
        stateLock.withLock {
            isPreviewingCamera = true
        }
        try? cameraCaptureService.start(cameraEnabled: true)
    }

    func stopCameraPreview() {
        let wasRecording = stateLock.withLock { () -> Bool in
            isPreviewingCamera = false
            return isRecording
        }
        if !wasRecording {
            cameraCaptureService.stop()
        }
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
        self.captureTargetKind = nil
        self.exportPreset = .high4K
        systemAudioReadinessWorkItem?.cancel()
        cameraPreviewLimiter.reset()
        screenPreviewLimiter.reset()
        cameraCaptureService.stop()
        microphoneCaptureService.stop()
        wholeMacAudioCaptureService.stop()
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

    private func noteScreenFrameForSystemAudioReadiness() {
        let shouldStartMonitoring = stateLock.withLock {
            systemAudioReadiness.noteScreenFrame()
        }
        guard shouldStartMonitoring else { return }

        systemAudioReadinessWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.evaluateSystemAudioReadiness()
        }
        systemAudioReadinessWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + systemAudioReadinessTimeout, execute: workItem)
    }

    private func noteSystemAudioSampleReceived(_ sampleBuffer: CMSampleBuffer) {
        let didReceiveFirstSample = stateLock.withLock {
            systemAudioReadiness.noteSystemAudioSample(timestamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        }

        if didReceiveFirstSample {
            systemAudioReadinessWorkItem?.cancel()
        }
    }

    private func evaluateSystemAudioReadiness() {
        let targetKind = stateLock.withLock { () -> CaptureTarget.Kind? in
            guard systemAudioReadiness.shouldFail() else {
                return nil
            }
            // Disable system audio so recording continues without it
            systemAudioEnabled = false
            systemAudioReadiness.reset(enabled: false, timeout: systemAudioReadinessTimeout)
            return captureTargetKind
        }

        guard let targetKind else { return }
        let message = systemAudioUnavailableMessage(for: targetKind)
        onSystemAudioUnavailable?(message)
    }

    private func systemAudioUnavailableMessage(for targetKind: CaptureTarget.Kind) -> String {
        if systemAudioCaptureMode == .wholeMac {
            return "No whole-Mac audio was detected. Start playback on your Mac and make sure Privacy & Security allows Screen & System Audio Recording."
        }

        switch targetKind {
        case .window:
            return "No app audio was detected for the selected window. Start playback in the captured app and make sure Privacy & Security allows Screen & System Audio Recording. macOS captures window audio at the app level."
        case .display:
            return "No system audio was detected for the selected display. Start playback on that display and make sure Privacy & Security allows Screen & System Audio Recording."
        }
    }

    private func usesScreenCaptureKitSystemAudio(for config: RecordingSessionConfig) -> Bool {
        config.systemAudioEnabled
            && config.systemAudioCaptureMode == .selectedSource
    }

    private func usesWholeMacSystemAudio(for config: RecordingSessionConfig) -> Bool {
        config.systemAudioEnabled && config.systemAudioCaptureMode == .wholeMac
    }

    private func makeVideoStreamConfiguration(
        sourceSize: CGSize,
        preset: ExportPreset,
        captureTargetKind: CaptureTarget.Kind,
        capturesAudio: Bool
    ) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = max(Int(sourceSize.width), 2)
        configuration.height = max(Int(sourceSize.height), 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(preset.effectiveFPS()))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.queueDepth = 6
        configuration.showsCursor = true
        configuration.capturesAudio = capturesAudio
        configuration.sampleRate = 48_000
        configuration.channelCount = 2
        configuration.excludesCurrentProcessAudio = true
        ScreenCaptureVideoConfiguration.applyDetailPreservingSettings(
            to: configuration,
            captureTargetKind: captureTargetKind
        )
        NSLog(
            "OneTake.recording-engine stream-config target=%@ size=%dx%d fps=%d captureResolution=%@ scalesToFit=%@ audio=%@",
            captureTargetKind == .window ? "window" : "display",
            configuration.width,
            configuration.height,
            preset.effectiveFPS(),
            ScreenCaptureVideoConfiguration.captureResolutionDescription(for: configuration),
            configuration.scalesToFit.description,
            capturesAudio.description
        )
        return configuration
    }

    private static func cancelRecordingOutput(_ assetWriter: AssetWriterCoordinator) async {
        await withCheckedContinuation { continuation in
            assetWriter.cancelWriting {
                continuation.resume()
            }
        }
    }
}

extension RecordingEngine: CameraCaptureServiceDelegate {
    func cameraCaptureService(_ service: CameraCaptureService, didOutputVideo image: CIImage) {
        let shouldEmitCameraPreview = stateLock.withLock { () -> Bool in
            latestCameraImage = image
            return (isRecording && cameraVisible) || isPreviewingCamera
        }

        guard shouldEmitCameraPreview else { return }

        let zoomSnapshot = zoomController.snapshot(for: sourceFrame)
        guard !zoomSnapshot.isActive else { return }

        emitCameraPreview(
            cameraImage: image,
            activeZoomScale: zoomSnapshot.scale
        )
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

extension RecordingEngine: WholeMacAudioCaptureServiceDelegate {
    func wholeMacAudioCaptureService(_ service: WholeMacAudioCaptureService, didOutputAudio sampleBuffer: CMSampleBuffer) {
#if DEBUG
        debugLogStreamAudioSampleBuffer(sampleBuffer, label: "whole-mac-audio")
#endif
        noteSystemAudioSampleReceived(sampleBuffer)
        audioMixer?.append(sampleBuffer: sampleBuffer, source: .system)
    }

    func wholeMacAudioCaptureService(_ service: WholeMacAudioCaptureService, didFailWithError error: Error) {
        handle(error: RecordingEngineError.systemAudioUnavailable(error.localizedDescription))
    }
}

extension RecordingEngine: SCStreamOutput, SCStreamDelegate {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else {
#if DEBUG
            if outputType == .audio {
                NSLog("OneTake.recording-engine system-audio sample dropped because data was not ready")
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

            if systemAudioEnabled {
                noteScreenFrameForSystemAudioReadiness()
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
            emitScreenPreview(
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

            noteSystemAudioSampleReceived(sampleBuffer)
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
            NSLog("OneTake.recording-engine %@ formatDescription=nil samples=%d", label, CMSampleBufferGetNumSamples(sampleBuffer))
            return
        }

        let format = AVAudioFormat(cmAudioFormatDescription: formatDescription)
        NSLog(
            "OneTake.recording-engine %@ samples=%d rate=%.0f channels=%d format=%d interleaved=%@",
            label,
            CMSampleBufferGetNumSamples(sampleBuffer),
            format.sampleRate,
            format.channelCount,
            format.commonFormat.rawValue,
            format.isInterleaved.description
        )
    }
#endif

    private func emitScreenPreview(
        screenPixelBuffer: CVPixelBuffer,
        cameraImage: CIImage?,
        includeCamera: Bool,
        zoomSnapshot: ZoomSnapshot
    ) {
        let now = CACurrentMediaTime()
        guard zoomSnapshot.isActive || !includeCamera else { return }
        guard screenPreviewLimiter.shouldEmit(at: now) else { return }

        onPreviewChanged?(
            compositor.makeOverlayPreview(
                screenPixelBuffer: screenPixelBuffer,
                cameraImage: cameraImage,
                includeCamera: includeCamera,
                zoomSnapshot: zoomSnapshot
            )
        )
    }

    private func emitCameraPreview(cameraImage: CIImage, activeZoomScale: CGFloat) {
        let now = CACurrentMediaTime()
        guard cameraPreviewLimiter.shouldEmit(at: now) else { return }

        onPreviewChanged?(
            compositor.makeCameraPreview(
                cameraImage: cameraImage,
                activeZoomScale: activeZoomScale
            )
        )
    }
}
