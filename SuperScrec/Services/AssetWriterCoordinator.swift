import AVFoundation
import CoreMedia
import Foundation

final class AssetWriterCoordinator: @unchecked Sendable {
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audioInput: AVAssetWriterInput?
    private var hasStartedSession = false
    private let writingQueue = DispatchQueue(label: "SuperScrec.asset-writer")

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
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: config.exportPreset.averageBitRate,
                AVVideoExpectedSourceFrameRateKey: config.exportPreset.preferredFPS,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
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
            AVEncoderBitRateKey: 128_000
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

        writer.startWriting()
    }

    var outputPixelBufferPool: CVPixelBufferPool? {
        adaptor.pixelBufferPool
    }

    func appendVideo(pixelBuffer: CVPixelBuffer, at time: CMTime) {
        writingQueue.async {
            guard self.writer.status == .writing else { return }
            self.startSessionIfNeeded(at: time)
            guard self.videoInput.isReadyForMoreMediaData else { return }
            self.adaptor.append(pixelBuffer, withPresentationTime: time)
        }
    }

    func appendMixedAudio(_ sampleBuffer: CMSampleBuffer) {
        appendAudio(sampleBuffer, to: audioInput)
    }

    func finishWriting() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            writingQueue.async {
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

    private func appendAudio(_ sampleBuffer: CMSampleBuffer, to input: AVAssetWriterInput?) {
        writingQueue.async {
            guard let input,
                  self.writer.status == .writing,
                  CMSampleBufferDataIsReady(sampleBuffer)
            else {
                return
            }

            self.startSessionIfNeeded(at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            guard input.isReadyForMoreMediaData else { return }
            input.append(sampleBuffer)
        }
    }

    private func startSessionIfNeeded(at time: CMTime) {
        guard !hasStartedSession else { return }
        hasStartedSession = true
        writer.startSession(atSourceTime: time)
    }
}
