import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import VideoToolbox

enum RecordingPostProcessorError: LocalizedError {
    case videoTrackUnavailable
    case readerInitializationFailed
    case writerInitializationFailed
    case exportTimedOut
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .videoTrackUnavailable:
            return "The recording could not be optimized because no video track was found."
        case .readerInitializationFailed:
            return "The optimized export reader could not be created."
        case .writerInitializationFailed:
            return "The optimized export writer could not be created."
        case .exportTimedOut:
            return "The optimized export took too long and was cancelled."
        case let .exportFailed(message):
            return "The optimized export failed. \(message)"
        }
    }
}

struct RecordingOptimizationDecision {
    static let minimumSavingsRatio = 0.10
    static let minimumSavingsBytes: Int64 = 8 * 1_024 * 1_024

    static func shouldReplace(originalFileSize: Int64, optimizedFileSize: Int64) -> Bool {
        guard optimizedFileSize > 0, optimizedFileSize < originalFileSize else {
            return false
        }

        let savings = originalFileSize - optimizedFileSize
        let savingsRatio = Double(savings) / Double(originalFileSize)
        return savings >= minimumSavingsBytes || savingsRatio >= minimumSavingsRatio
    }
}

final class RecordingPostProcessor: @unchecked Sendable {
    private let debugLabel = "OneTake.recording-post-processor"
    private let exportTimeout: TimeInterval

    init(exportTimeout: TimeInterval = 8) {
        self.exportTimeout = exportTimeout
    }

    func optimizeRecording(
        at sourceURL: URL,
        preset: ExportPreset,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw RecordingPostProcessorError.videoTrackUnavailable
        }

        let sourceSize = try await orientedSize(for: videoTrack)
        let sourceFrameRate = try await frameRate(for: videoTrack, preset: preset)
        let assetDuration = try await asset.load(.duration)
        let durationSeconds = assetDuration.seconds.isFinite && assetDuration.seconds > 0
            ? assetDuration.seconds
            : nil
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let optimizedURL = makeOptimizedURL(for: sourceURL)
        let originalFileSize = fileSize(at: sourceURL)

        NSLog(
            "%@: optimize input=%@ output=%@ fps=%d targetBitrate=%@ originalSize=%@",
            debugLabel,
            Self.format(size: sourceSize),
            Self.format(size: preset.outputSize(for: sourceSize)),
            sourceFrameRate,
            Self.format(bitRate: preset.optimizedAverageBitRate(for: sourceSize, sourceFPS: sourceFrameRate)),
            Self.format(fileSize: originalFileSize)
        )

        do {
            try await transcodeAsset(
                asset: asset,
                videoTrack: videoTrack,
                preferredTransform: preferredTransform,
                sourceSize: sourceSize,
                sourceFrameRate: sourceFrameRate,
                durationSeconds: durationSeconds,
                optimizedURL: optimizedURL,
                codec: preset.codec,
                preset: preset,
                onProgress: onProgress
            )
        } catch {
            NSLog("%@: primary optimized export failed: %@", debugLabel, error.localizedDescription)

            guard preset.codec != .h264 else {
                try? FileManager.default.removeItem(at: optimizedURL)
                throw error
            }

            do {
                try await transcodeAsset(
                    asset: asset,
                    videoTrack: videoTrack,
                    preferredTransform: preferredTransform,
                    sourceSize: sourceSize,
                    sourceFrameRate: sourceFrameRate,
                    durationSeconds: durationSeconds,
                    optimizedURL: optimizedURL,
                    codec: .h264,
                    preset: preset,
                    onProgress: onProgress
                )
            } catch {
                try? FileManager.default.removeItem(at: optimizedURL)
                NSLog("%@: fallback optimized export failed: %@", debugLabel, error.localizedDescription)
                throw error
            }
        }

        let optimizedFileSize = fileSize(at: optimizedURL)
        let shouldReplace = RecordingOptimizationDecision.shouldReplace(
            originalFileSize: originalFileSize,
            optimizedFileSize: optimizedFileSize
        )

        guard shouldReplace else {
            NSLog(
                "%@: keeping original file optimizedSize=%@ originalSize=%@ savings=%@",
                debugLabel,
                Self.format(fileSize: optimizedFileSize),
                Self.format(fileSize: originalFileSize),
                Self.format(fileSize: max(originalFileSize - optimizedFileSize, 0))
            )
            try? FileManager.default.removeItem(at: optimizedURL)
            return sourceURL
        }

        _ = try FileManager.default.replaceItemAt(
            sourceURL,
            withItemAt: optimizedURL,
            backupItemName: nil,
            options: []
        )
        NSLog(
            "%@: replaced original optimizedSize=%@ originalSize=%@ savings=%@",
            debugLabel,
            Self.format(fileSize: optimizedFileSize),
            Self.format(fileSize: originalFileSize),
            Self.format(fileSize: originalFileSize - optimizedFileSize)
        )
        return sourceURL
    }

    private func transcodeAsset(
        asset: AVAsset,
        videoTrack: AVAssetTrack,
        preferredTransform: CGAffineTransform,
        sourceSize: CGSize,
        sourceFrameRate: Int,
        durationSeconds: Double?,
        optimizedURL: URL,
        codec: ExportCodec,
        preset: ExportPreset,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws {
        try? FileManager.default.removeItem(at: optimizedURL)

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw RecordingPostProcessorError.readerInitializationFailed
        }

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: optimizedURL, fileType: preset.fileType)
        } catch {
            throw RecordingPostProcessorError.writerInitializationFailed
        }

        let outputSize = preset.outputSize(for: sourceSize)

        let videoOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            ]
        )
        videoOutput.alwaysCopiesSampleData = false

        guard reader.canAdd(videoOutput) else {
            throw RecordingPostProcessorError.readerInitializationFailed
        }
        reader.add(videoOutput)

        let videoInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: codec.avCodec,
                AVVideoWidthKey: Int(outputSize.width),
                AVVideoHeightKey: Int(outputSize.height),
                AVVideoCompressionPropertiesKey: optimizedCompressionProperties(
                    codec: codec,
                    preset: preset,
                    sourceSize: sourceSize,
                    sourceFPS: sourceFrameRate
                )
            ]
        )
        videoInput.expectsMediaDataInRealTime = false
        videoInput.transform = preferredTransform

        guard writer.canAdd(videoInput) else {
            throw RecordingPostProcessorError.writerInitializationFailed
        }
        writer.add(videoInput)

        var audioInput: AVAssetWriterInput?
        var audioOutput: AVAssetReaderTrackOutput?
        if let sourceAudioTrack = try await asset.loadTracks(withMediaType: .audio).first {
            let trackOutput = AVAssetReaderTrackOutput(
                track: sourceAudioTrack,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsNonInterleaved: false
                ]
            )
            trackOutput.alwaysCopiesSampleData = false
            if reader.canAdd(trackOutput) {
                reader.add(trackOutput)
                audioOutput = trackOutput
            }

            let trackInput = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 48_000,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 128_000
                ]
            )
            trackInput.expectsMediaDataInRealTime = false
            if writer.canAdd(trackInput) {
                writer.add(trackInput)
                audioInput = trackInput
            }
        }

        NSLog(
            "%@: transcode codec=%@ output=%@ bitrate=%@",
            debugLabel,
            codec.avCodec.rawValue,
            Self.format(size: outputSize),
            Self.format(bitRate: preset.optimizedAverageBitRate(for: sourceSize, sourceFPS: sourceFrameRate))
        )

        try await transcode(
            reader: reader,
            writer: writer,
            videoInput: videoInput,
            videoOutput: videoOutput,
            audioInput: audioInput,
            audioOutput: audioOutput,
            durationSeconds: durationSeconds,
            onProgress: onProgress
        )
    }

    private func transcode(
        reader: AVAssetReader,
        writer: AVAssetWriter,
        videoInput: AVAssetWriterInput,
        videoOutput: AVAssetReaderTrackOutput,
        audioInput: AVAssetWriterInput?,
        audioOutput: AVAssetReaderTrackOutput?,
        durationSeconds: Double?,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let completionLock = NSLock()
            let progressLock = NSLock()
            var hasCompleted = false
            var reportedProgress = 0.0
            let dispatchGroup = DispatchGroup()
            let completionQueue = DispatchQueue(label: "OneTake.recording-post-processor.completion")
            let videoQueue = DispatchQueue(label: "OneTake.recording-post-processor.video")
            let audioQueue = DispatchQueue(label: "OneTake.recording-post-processor.audio")

            func finish(with result: Result<Void, Error>) {
                completionLock.lock()
                defer { completionLock.unlock() }
                guard !hasCompleted else { return }
                hasCompleted = true

                switch result {
                case .success:
                    continuation.resume()
                case .failure(let error):
                    reader.cancelReading()
                    writer.cancelWriting()
                    continuation.resume(throwing: error)
                }
            }

            func reportProgress(for sampleBuffer: CMSampleBuffer) {
                guard let onProgress, let durationSeconds, durationSeconds > 0 else {
                    return
                }

                let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                let currentSeconds = presentationTime.seconds
                guard currentSeconds.isFinite else {
                    return
                }

                let clampedProgress = min(max(currentSeconds / durationSeconds, 0), 0.99)
                var nextProgress: Double?
                progressLock.lock()
                if clampedProgress >= reportedProgress + 0.02 || clampedProgress >= 0.99 {
                    reportedProgress = clampedProgress
                    nextProgress = clampedProgress
                }
                progressLock.unlock()

                if let nextProgress {
                    onProgress(nextProgress)
                }
            }

            completionQueue.asyncAfter(deadline: .now() + exportTimeout) {
                finish(with: .failure(RecordingPostProcessorError.exportTimedOut))
            }

            func process(
                input: AVAssetWriterInput,
                output: AVAssetReaderOutput,
                queue: DispatchQueue
            ) {
                dispatchGroup.enter()
                input.requestMediaDataWhenReady(on: queue) {
                    while input.isReadyForMoreMediaData {
                        if reader.status == .failed {
                            input.markAsFinished()
                            dispatchGroup.leave()
                            finish(with: .failure(reader.error ?? RecordingPostProcessorError.exportFailed("Reader failed.")))
                            return
                        }

                        if writer.status == .failed {
                            input.markAsFinished()
                            dispatchGroup.leave()
                            finish(with: .failure(writer.error ?? RecordingPostProcessorError.exportFailed("Writer failed.")))
                            return
                        }

                        guard let sampleBuffer = output.copyNextSampleBuffer() else {
                            input.markAsFinished()
                            dispatchGroup.leave()
                            return
                        }

                        if input.append(sampleBuffer) == false {
                            input.markAsFinished()
                            dispatchGroup.leave()
                            let error = writer.error ?? RecordingPostProcessorError.exportFailed("Could not append media during optimized export.")
                            finish(with: .failure(error))
                            return
                        }

                        reportProgress(for: sampleBuffer)
                    }
                }
            }

            guard writer.startWriting() else {
                finish(with: .failure(writer.error ?? RecordingPostProcessorError.exportFailed("Writer failed to start.")))
                return
            }

            guard reader.startReading() else {
                finish(with: .failure(reader.error ?? RecordingPostProcessorError.exportFailed("Reader failed to start.")))
                return
            }
            writer.startSession(atSourceTime: .zero)

            process(input: videoInput, output: videoOutput, queue: videoQueue)
            if let audioInput, let audioOutput {
                process(input: audioInput, output: audioOutput, queue: audioQueue)
            }

            dispatchGroup.notify(queue: completionQueue) {
                if reader.status == .failed {
                    finish(with: .failure(reader.error ?? RecordingPostProcessorError.exportFailed("Reader failed.")))
                    return
                }

                writer.finishWriting {
                    if let error = writer.error {
                        finish(with: .failure(error))
                    } else {
                        onProgress?(1)
                        finish(with: .success(()))
                    }
                }
            }
        }
    }

    private func orientedSize(for videoTrack: AVAssetTrack) async throws -> CGSize {
        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        return CGSize(width: abs(transformedRect.width), height: abs(transformedRect.height))
    }

    private func frameRate(for videoTrack: AVAssetTrack, preset: ExportPreset) async throws -> Int {
        let nominalFrameRate = try await videoTrack.load(.nominalFrameRate)
        guard nominalFrameRate > 0 else {
            return preset.preferredFPS
        }

        return max(Int(nominalFrameRate.rounded()), 1)
    }

    private func makeOptimizedURL(for sourceURL: URL) -> URL {
        sourceURL
            .deletingPathExtension()
            .appendingPathExtension("optimized")
            .appendingPathExtension("mp4")
    }

    private func optimizedCompressionProperties(
        codec: ExportCodec,
        preset: ExportPreset,
        sourceSize: CGSize,
        sourceFPS: Int
    ) -> [String: Any] {
        let effectiveFrameRate = preset.effectiveFPS(for: sourceFPS)
        var properties: [String: Any] = [
            AVVideoProfileLevelKey: codec.profileLevel,
            kVTCompressionPropertyKey_AverageBitRate as String: preset.optimizedAverageBitRate(
                for: sourceSize,
                sourceFPS: sourceFPS
            ),
            kVTCompressionPropertyKey_ExpectedFrameRate as String: effectiveFrameRate,
            kVTCompressionPropertyKey_MaxKeyFrameInterval as String: max(effectiveFrameRate * 2, 30),
            kVTCompressionPropertyKey_AllowFrameReordering as String: codec == .hevc
        ]

        if codec == .h264 {
            properties[AVVideoH264EntropyModeKey] = AVVideoH264EntropyModeCABAC
        }

        return properties
    }

    private func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private static func format(size: CGSize) -> String {
        "\(Int(size.width.rounded()))x\(Int(size.height.rounded()))"
    }

    private static func format(bitRate: Int) -> String {
        String(format: "%.1f Mbps", Double(bitRate) / 1_000_000)
    }

    private static func format(fileSize: Int64) -> String {
        guard fileSize > 0 else { return "0 B" }

        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: fileSize)
    }
}
