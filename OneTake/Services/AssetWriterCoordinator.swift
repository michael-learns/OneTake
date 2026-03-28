import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation

enum AssetWriterCoordinatorError: LocalizedError {
    case audioInputUnavailable
    case audioSampleBufferNotReady
    case audioInputNotReadyForMoreMediaData
    case noSamplesWritten
    case appendFailed(String)

    var errorDescription: String? {
        switch self {
        case .audioInputUnavailable:
            return "Audio capture is enabled, but the output writer has no audio input."
        case .audioSampleBufferNotReady:
            return "Audio sample buffer was not ready for writing."
        case .audioInputNotReadyForMoreMediaData:
            return "Audio input could not accept more media data."
        case .noSamplesWritten:
            return "Recording finished before any video or audio samples were captured."
        case let .appendFailed(message):
            return "Audio append failed. \(message)"
        }
    }
}

final class AssetWriterCoordinator: @unchecked Sendable {
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audioInput: AVAssetWriterInput?
    private let stateLock = NSLock()
    private var hasStartedSession = false
    private var isFinishing = false
    private var isCancelled = false
    private var pendingAppendReservations = 0
    private let writingQueue = DispatchQueue(label: "OneTake.asset-writer")
    private let debugLabel = "OneTake.asset-writer"

    var onAudioWriteFailed: ((Error) -> Void)?

    init(config: RecordingSessionConfig, sourceSize: CGSize) throws {
        try FileManager.default.createDirectory(
            at: config.destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        writer = try AVAssetWriter(outputURL: config.destinationURL, fileType: config.exportPreset.fileType)
        let outputSize = config.exportPreset.outputSize(for: sourceSize)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: config.exportPreset.codec.avCodec,
            AVVideoWidthKey: Int(outputSize.width),
            AVVideoHeightKey: Int(outputSize.height),
            AVVideoCompressionPropertiesKey: config.exportPreset.compressionProperties(for: sourceSize)
        ]

        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true

        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(outputSize.width),
                kCVPixelBufferHeightKey as String: Int(outputSize.height)
            ]
        )

        if writer.canAdd(videoInput) {
            writer.add(videoInput)
        }

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 96_000
        ]

        if config.microphoneEnabled || config.systemAudioEnabled {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            audioInput = input
            if writer.canAdd(input) {
                writer.add(input)
            }
        } else {
            audioInput = nil
        }

        let averageBitRate = config.exportPreset.averageBitRate(for: sourceSize)
        NSLog(
            "%@: capture source=%@ output=%@ fps=%d bitrate=%@ codec=%@",
            debugLabel,
            Self.format(size: sourceSize),
            Self.format(size: outputSize),
            config.exportPreset.effectiveFPS(),
            Self.format(bitRate: averageBitRate),
            config.exportPreset.codec.avCodec.rawValue
        )

        writer.startWriting()
    }

    var outputPixelBufferPool: CVPixelBufferPool? {
        adaptor.pixelBufferPool
    }

    func appendVideo(pixelBuffer: CVPixelBuffer, at time: CMTime) {
        guard reserveAppendSlot() else { return }

        writingQueue.async {
            defer { self.releaseAppendSlot() }
            guard self.shouldProcessReservedAppend else { return }
            guard self.writer.status == .writing else { return }
            self.startSessionIfNeeded(at: time)
            guard self.videoInput.isReadyForMoreMediaData else { return }
            self.adaptor.append(pixelBuffer, withPresentationTime: time)
        }
    }

    func appendMixedAudio(_ sampleBuffer: CMSampleBuffer) {
        appendAudio(sampleBuffer, to: audioInput)
    }

    func appendSourceAudio(_ sampleBuffer: CMSampleBuffer) {
        appendAudio(sampleBuffer, to: audioInput)
    }

    func beginFinishing() {
        stateLock.withLock {
            isFinishing = true
        }
    }

    func finishWriting() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            beginFinishing()

            writingQueue.async {
                guard self.hasStartedSession else {
                    if self.writer.status == .writing || self.writer.status == .unknown {
                        self.writer.cancelWriting()
                    }

                    let outputURL = self.writer.outputURL
                    if FileManager.default.fileExists(atPath: outputURL.path) {
                        try? FileManager.default.removeItem(at: outputURL)
                    }

                    continuation.resume(throwing: AssetWriterCoordinatorError.noSamplesWritten)
                    return
                }

                if self.writer.status == .writing {
                    self.videoInput.markAsFinished()
                    self.audioInput?.markAsFinished()
                }

                self.writer.finishWriting {
                    if let error = self.writer.error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: self.writer.outputURL)
                    }
                }
            }
        }
    }

    func cancelWriting(completion: (() -> Void)? = nil) {
        stateLock.withLock {
            isCancelled = true
            isFinishing = true
        }

        writingQueue.async {
            if self.writer.status == .writing {
                self.videoInput.markAsFinished()
                self.audioInput?.markAsFinished()
                self.writer.cancelWriting()
            } else if self.writer.status == .unknown {
                self.writer.cancelWriting()
            }

            let outputURL = self.writer.outputURL
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try? FileManager.default.removeItem(at: outputURL)
            }

            completion?()
        }
    }

    private func appendAudio(_ sampleBuffer: CMSampleBuffer, to input: AVAssetWriterInput?) {
        guard reserveAppendSlot() else { return }

        writingQueue.async {
            defer { self.releaseAppendSlot() }
            guard self.shouldProcessReservedAppend else { return }
            guard self.writer.status == .writing else { return }

            guard let input else {
                self.onAudioWriteFailed?(AssetWriterCoordinatorError.audioInputUnavailable)
                return
            }

            guard CMSampleBufferDataIsReady(sampleBuffer) else {
                self.onAudioWriteFailed?(AssetWriterCoordinatorError.audioSampleBufferNotReady)
                return
            }

            self.startSessionIfNeeded(at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            guard input.isReadyForMoreMediaData else {
                self.onAudioWriteFailed?(AssetWriterCoordinatorError.audioInputNotReadyForMoreMediaData)
                return
            }

            let didAppend = input.append(sampleBuffer)
            guard didAppend else {
                let message = self.writer.error?.localizedDescription ?? "Unknown AVAssetWriter error."
                self.onAudioWriteFailed?(AssetWriterCoordinatorError.appendFailed(message))
                return
            }

#if DEBUG
            self.debugLogAudioSampleBuffer(sampleBuffer)
#endif
        }
    }

    private func startSessionIfNeeded(at time: CMTime) {
        guard !hasStartedSession else { return }
        hasStartedSession = true
        writer.startSession(atSourceTime: time)
    }

    private func reserveAppendSlot() -> Bool {
        stateLock.withLock {
            guard !isFinishing && !isCancelled else {
                return false
            }

            pendingAppendReservations += 1
            return true
        }
    }

    private func releaseAppendSlot() {
        stateLock.withLock {
            pendingAppendReservations = max(pendingAppendReservations - 1, 0)
        }
    }

    private var shouldProcessReservedAppend: Bool {
        stateLock.withLock {
            !isCancelled
        }
    }

#if DEBUG
    private func debugLogAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
        let format = AVAudioFormat(cmAudioFormatDescription: formatDescription)
        NSLog(
            "%@: wrote audio sample count=%d rate=%.0f channels=%d format=%d interleaved=%@",
            debugLabel,
            CMSampleBufferGetNumSamples(sampleBuffer),
            format.sampleRate,
            format.channelCount,
            format.commonFormat.rawValue,
            format.isInterleaved.description
        )
    }
#endif

    private static func format(size: CGSize) -> String {
        "\(Int(size.width.rounded()))x\(Int(size.height.rounded()))"
    }

    private static func format(bitRate: Int) -> String {
        String(format: "%.1f Mbps", Double(bitRate) / 1_000_000)
    }
}
