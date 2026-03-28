import AVFoundation
import CoreMedia
import CoreVideo
import XCTest
@testable import OneTake

final class AssetWriterCoordinatorTests: XCTestCase {
    func testAppendMixedAudioWritesAudioTrack() async throws {
        let destinationURL = temporaryURL(named: "mixed-audio.mp4")
        let config = makeConfig(destinationURL: destinationURL, microphoneEnabled: true, systemAudioEnabled: true)
        let writer = try AssetWriterCoordinator(config: config, sourceSize: CGSize(width: 1280, height: 720))

        let didFail = expectation(description: "No writer failure")
        didFail.isInverted = true
        writer.onAudioWriteFailed = { _ in
            didFail.fulfill()
        }

        let pixelBuffer = try makePixelBuffer(width: 1280, height: 720)
        writer.appendVideo(pixelBuffer: pixelBuffer, at: .zero)
        writer.appendMixedAudio(
            try AudioTestSupport.makeAudioSampleBuffer(
                channels: 2,
                interleaved: true,
                commonFormat: .pcmFormatInt16,
                presentationTimeStamp: .zero
            )
        )

        let outputURL = try await writer.finishWriting()
        await fulfillment(of: [didFail], timeout: 0.2)

        let asset = AVURLAsset(url: outputURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)
    }

    func testAppendSourceAudioWritesAudioTrack() async throws {
        let destinationURL = temporaryURL(named: "source-audio.mp4")
        let config = makeConfig(destinationURL: destinationURL, microphoneEnabled: true, systemAudioEnabled: false)
        let writer = try AssetWriterCoordinator(config: config, sourceSize: CGSize(width: 1280, height: 720))

        let didFail = expectation(description: "No writer failure")
        didFail.isInverted = true
        writer.onAudioWriteFailed = { _ in
            didFail.fulfill()
        }

        let pixelBuffer = try makePixelBuffer(width: 1280, height: 720)
        writer.appendVideo(pixelBuffer: pixelBuffer, at: .zero)
        writer.appendSourceAudio(
            try AudioTestSupport.makeAudioSampleBuffer(
                channels: 1,
                interleaved: true,
                commonFormat: .pcmFormatFloat32,
                presentationTimeStamp: .zero
            )
        )

        let outputURL = try await writer.finishWriting()
        await fulfillment(of: [didFail], timeout: 0.2)

        let asset = AVURLAsset(url: outputURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)
    }

    func testMixedAudioRemainsPlayableAcrossMicrophoneMuteToggles() async throws {
        let destinationURL = temporaryURL(named: "mute-toggle-audio.mp4")
        let config = makeConfig(destinationURL: destinationURL, microphoneEnabled: true, systemAudioEnabled: true)
        let writer = try AssetWriterCoordinator(config: config, sourceSize: CGSize(width: 1280, height: 720))
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: true,
            systemAudioEnabled: true
        ) { sampleBuffer in
            writer.appendMixedAudio(sampleBuffer)
        }

        let didFail = expectation(description: "No writer failure")
        didFail.isInverted = true
        writer.onAudioWriteFailed = { _ in
            didFail.fulfill()
        }

        let pixelBuffer = try makePixelBuffer(width: 1280, height: 720)
        writer.appendVideo(pixelBuffer: pixelBuffer, at: .zero)

        mixer.append(
            sampleBuffer: try AudioTestSupport.makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                commonFormat: .pcmFormatFloat32,
                presentationTimeStamp: .zero
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try AudioTestSupport.makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                commonFormat: .pcmFormatFloat32,
                presentationTimeStamp: .zero
            ),
            source: .system
        )

        mixer.setMicrophoneMuted(true)
        mixer.append(
            sampleBuffer: try AudioTestSupport.makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                commonFormat: .pcmFormatFloat32,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try AudioTestSupport.makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                commonFormat: .pcmFormatFloat32,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .system
        )

        mixer.setMicrophoneMuted(false)
        mixer.append(
            sampleBuffer: try AudioTestSupport.makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                commonFormat: .pcmFormatFloat32,
                presentationTimeStamp: CMTime(value: 960, timescale: 48_000)
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try AudioTestSupport.makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                commonFormat: .pcmFormatFloat32,
                presentationTimeStamp: CMTime(value: 960, timescale: 48_000)
            ),
            source: .system
        )

        mixer.finish()
        let outputURL = try await writer.finishWriting()
        await fulfillment(of: [didFail], timeout: 0.2)

        let asset = AVURLAsset(url: outputURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)
    }

    func testCancelWritingRemovesPartialOutput() throws {
        let destinationURL = temporaryURL(named: "cancelled-audio.mp4")
        let config = makeConfig(destinationURL: destinationURL, microphoneEnabled: true, systemAudioEnabled: true)
        let writer = try AssetWriterCoordinator(config: config, sourceSize: CGSize(width: 1280, height: 720))
        let pixelBuffer = try makePixelBuffer(width: 1280, height: 720)
        writer.appendVideo(pixelBuffer: pixelBuffer, at: .zero)
        writer.appendMixedAudio(
            try AudioTestSupport.makeAudioSampleBuffer(
                channels: 2,
                interleaved: true,
                commonFormat: .pcmFormatInt16,
                presentationTimeStamp: .zero
            )
        )

        let cancelled = expectation(description: "Writer cancelled")
        writer.cancelWriting {
            cancelled.fulfill()
        }

        wait(for: [cancelled], timeout: 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationURL.path))
    }

    func testFinishWritingThrowsWhenNoSamplesWereAppended() async throws {
        let destinationURL = temporaryURL(named: "empty-recording.mp4")
        let config = makeConfig(destinationURL: destinationURL, microphoneEnabled: true, systemAudioEnabled: true)
        let writer = try AssetWriterCoordinator(config: config, sourceSize: CGSize(width: 1280, height: 720))

        do {
            _ = try await writer.finishWriting()
            XCTFail("Expected finishing without any samples to throw.")
        } catch let error as AssetWriterCoordinatorError {
            guard case .noSamplesWritten = error else {
                return XCTFail("Unexpected asset writer error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: destinationURL.path))
    }

    private func makeConfig(destinationURL: URL, microphoneEnabled: Bool, systemAudioEnabled: Bool) -> RecordingSessionConfig {
        RecordingSessionConfig(
            captureTarget: CaptureTarget(
                id: "display-1",
                kind: .display,
                name: "Display 1",
                detail: "Main display",
                frame: CGRect(x: 0, y: 0, width: 1280, height: 720),
                pixelSize: CGSize(width: 1280, height: 720)
            ),
            exportPreset: .standard1080p,
            destinationURL: destinationURL,
            cameraEnabled: false,
            microphoneEnabled: microphoneEnabled,
            microphoneSelection: .systemDefault,
            systemAudioEnabled: systemAudioEnabled,
            systemAudioCaptureMode: .selectedSource,
            clickHighlightEnabled: false,
            cameraLayout: .default,
            initialZoomScale: 1
        )
    }

    private func temporaryURL(named name: String) -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        return url
    }

    private func makePixelBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            nil,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        guard let pixelBuffer else {
            throw NSError(domain: "AssetWriterCoordinatorTests", code: 1)
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        memset(CVPixelBufferGetBaseAddress(pixelBuffer), 0x44, CVPixelBufferGetDataSize(pixelBuffer))
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        return pixelBuffer
    }
}
