import AVFoundation
import CoreMedia
import XCTest
@testable import SuperScrec

final class AudioMixerCoordinatorTests: XCTestCase {
    func testMicrophoneOnlyInputProducesContinuousAudio() throws {
        let expectation = expectation(description: "Emits microphone chunks")
        expectation.expectedFulfillmentCount = 2
        var emitted: [CMSampleBuffer] = []
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: true,
            systemAudioEnabled: false
        ) { sampleBuffer in
            emitted.append(sampleBuffer)
            expectation.fulfill()
        }

        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .microphone
        )

        wait(for: [expectation], timeout: 1)

        XCTAssertEqual(emitted.count, 2)
        XCTAssertEqual(samplePositions(in: emitted), [0, 480])
        XCTAssertEqual(emitted.map(CMSampleBufferGetNumSamples), [480, 480])
        XCTAssertEqual(channelCount(in: emitted[0]), 2)
    }

    func testSystemOnlyInputProducesContinuousAudio() throws {
        let expectation = expectation(description: "Emits system chunks")
        expectation.expectedFulfillmentCount = 2
        var emitted: [CMSampleBuffer] = []
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: false,
            systemAudioEnabled: true
        ) { sampleBuffer in
            emitted.append(sampleBuffer)
            expectation.fulfill()
        }

        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .system
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .system
        )

        wait(for: [expectation], timeout: 1)

        XCTAssertEqual(emitted.count, 2)
        XCTAssertEqual(samplePositions(in: emitted), [0, 480])
        XCTAssertEqual(emitted.map(CMSampleBufferGetNumSamples), [480, 480])
        XCTAssertEqual(channelCount(in: emitted[0]), 2)
    }

    func testSystemOnlyInputRendersWhenMicrophoneStartsMuted() throws {
        let expectation = expectation(description: "Emits system chunks while microphone is muted")
        expectation.expectedFulfillmentCount = 2
        var emitted: [CMSampleBuffer] = []
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: true,
            systemAudioEnabled: true
        ) { sampleBuffer in
            emitted.append(sampleBuffer)
            expectation.fulfill()
        }

        mixer.setMicrophoneMuted(true)
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .system
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .system
        )

        wait(for: [expectation], timeout: 1)

        XCTAssertEqual(emitted.count, 2)
        XCTAssertEqual(samplePositions(in: emitted), [0, 480])
        XCTAssertEqual(emitted.map(CMSampleBufferGetNumSamples), [480, 480])
        XCTAssertEqual(channelCount(in: emitted[0]), 2)
    }

    func testSkewedMicrophoneAndSystemInputRendersContiguousOutput() throws {
        let expectation = expectation(description: "Emits contiguous mixed chunks")
        expectation.expectedFulfillmentCount = 2
        var emitted: [CMSampleBuffer] = []
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: true,
            systemAudioEnabled: true
        ) { sampleBuffer in
            emitted.append(sampleBuffer)
            expectation.fulfill()
        }

        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 240, timescale: 48_000)
            ),
            source: .system
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 720, timescale: 48_000)
            ),
            source: .system
        )

        wait(for: [expectation], timeout: 1)

        XCTAssertEqual(emitted.count, 2)
        XCTAssertEqual(samplePositions(in: emitted), [0, 480])
        XCTAssertEqual(emitted.map(CMSampleBufferGetNumSamples), [480, 480])
    }

    func testMicrophoneMuteToggleKeepsOutputTimelineContinuous() throws {
        let expectation = expectation(description: "Emits chunks across mute toggles")
        expectation.expectedFulfillmentCount = 3
        var emitted: [CMSampleBuffer] = []
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: true,
            systemAudioEnabled: true
        ) { sampleBuffer in
            emitted.append(sampleBuffer)
            expectation.fulfill()
        }

        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .system
        )

        mixer.setMicrophoneMuted(true)
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 480, timescale: 48_000)
            ),
            source: .system
        )

        mixer.setMicrophoneMuted(false)
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 960, timescale: 48_000)
            ),
            source: .microphone
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 960, timescale: 48_000)
            ),
            source: .system
        )

        wait(for: [expectation], timeout: 1)

        XCTAssertEqual(emitted.count, 3)
        XCTAssertEqual(samplePositions(in: emitted), [0, 480, 960])
        XCTAssertEqual(Set(emitted.map(channelCount(in:))), Set([2]))
    }

    func testFinishFlushesPendingMicrophoneBuffer() throws {
        let expectation = expectation(description: "Flushes pending microphone audio")
        var emitted: [CMSampleBuffer] = []
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: true,
            systemAudioEnabled: true
        ) { sampleBuffer in
            emitted.append(sampleBuffer)
            expectation.fulfill()
        }

        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 1,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .microphone
        )
        mixer.finish()

        wait(for: [expectation], timeout: 1)

        XCTAssertEqual(emitted.count, 1)
        XCTAssertEqual(samplePositions(in: emitted), [0])
        XCTAssertGreaterThan(CMSampleBufferGetNumSamples(emitted[0]), 0)
    }

    func testOverlappingSystemAudioIsTrimmedInsteadOfFailing() throws {
        let emittedExpectation = expectation(description: "Emits contiguous system chunks")
        emittedExpectation.expectedFulfillmentCount = 2
        let errorExpectation = expectation(description: "No timestamp regression")
        errorExpectation.isInverted = true

        var emitted: [CMSampleBuffer] = []
        let mixer = AudioMixerCoordinator(
            microphoneEnabled: false,
            systemAudioEnabled: true
        ) { sampleBuffer in
            emitted.append(sampleBuffer)
            emittedExpectation.fulfill()
        }
        mixer.onAudioError = { _ in
            errorExpectation.fulfill()
        }

        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: .zero
            ),
            source: .system
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 400, timescale: 48_000)
            ),
            source: .system
        )
        mixer.append(
            sampleBuffer: try makeAudioSampleBuffer(
                channels: 2,
                interleaved: false,
                presentationTimeStamp: CMTime(value: 880, timescale: 48_000)
            ),
            source: .system
        )

        wait(for: [emittedExpectation, errorExpectation], timeout: 1)

        XCTAssertEqual(emitted.count, 2)
        XCTAssertEqual(samplePositions(in: emitted), [0, 480])
        XCTAssertEqual(emitted.map(CMSampleBufferGetNumSamples), [480, 480])
    }

    private func samplePositions(in sampleBuffers: [CMSampleBuffer]) -> [Int64] {
        sampleBuffers.map {
            CMTimeConvertScale(
                CMSampleBufferGetPresentationTimeStamp($0),
                timescale: 48_000,
                method: .default
            ).value
        }
    }

    private func channelCount(in sampleBuffer: CMSampleBuffer) -> UInt32? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)
        else {
            return nil
        }

        return description.pointee.mChannelsPerFrame
    }

    private func makeAudioSampleBuffer(
        channels: AVAudioChannelCount,
        interleaved: Bool,
        presentationTimeStamp: CMTime,
        frameCount: AVAudioFrameCount = 480
    ) throws -> CMSampleBuffer {
        try AudioTestSupport.makeAudioSampleBuffer(
            channels: channels,
            interleaved: interleaved,
            commonFormat: .pcmFormatFloat32,
            presentationTimeStamp: presentationTimeStamp,
            frameCount: frameCount
        )
    }
}

enum AudioTestSupport {
    static func makeAudioSampleBuffer(
        channels: AVAudioChannelCount,
        interleaved: Bool,
        commonFormat: AVAudioCommonFormat,
        presentationTimeStamp: CMTime,
        frameCount: AVAudioFrameCount = 480
    ) throws -> CMSampleBuffer {
        let format = AVAudioFormat(
            commonFormat: commonFormat,
            sampleRate: 48_000,
            channels: channels,
            interleaved: interleaved
        )!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount

        fill(buffer: buffer, channels: channels, interleaved: interleaved, commonFormat: commonFormat)

        var streamDescription = format.streamDescription.pointee
        var formatDescription: CMAudioFormatDescription?
        XCTAssertEqual(
            CMAudioFormatDescriptionCreate(
                allocator: kCFAllocatorDefault,
                asbd: &streamDescription,
                layoutSize: 0,
                layout: nil,
                magicCookieSize: 0,
                magicCookie: nil,
                extensions: nil,
                formatDescriptionOut: &formatDescription
            ),
            noErr
        )
        guard let formatDescription else {
            throw NSError(domain: "AudioTestSupport", code: 1)
        }

        var sampleBuffer: CMSampleBuffer?
        XCTAssertEqual(
            CMAudioSampleBufferCreateWithPacketDescriptions(
                allocator: kCFAllocatorDefault,
                dataBuffer: nil,
                dataReady: false,
                makeDataReadyCallback: nil,
                refcon: nil,
                formatDescription: formatDescription,
                sampleCount: CMItemCount(frameCount),
                presentationTimeStamp: presentationTimeStamp,
                packetDescriptions: nil,
                sampleBufferOut: &sampleBuffer
            ),
            noErr
        )
        guard let sampleBuffer else {
            throw NSError(domain: "AudioTestSupport", code: 2)
        }

        XCTAssertEqual(
            CMSampleBufferSetDataBufferFromAudioBufferList(
                sampleBuffer,
                blockBufferAllocator: kCFAllocatorDefault,
                blockBufferMemoryAllocator: kCFAllocatorDefault,
                flags: 0,
                bufferList: buffer.mutableAudioBufferList
            ),
            noErr
        )

        return sampleBuffer
    }

    private static func fill(
        buffer: AVAudioPCMBuffer,
        channels: AVAudioChannelCount,
        interleaved: Bool,
        commonFormat: AVAudioCommonFormat
    ) {
        let audioBufferList = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        for (bufferIndex, audioBuffer) in audioBufferList.enumerated() {
            guard let rawData = audioBuffer.mData else { continue }

            switch commonFormat {
            case .pcmFormatFloat32:
                let stride = interleaved ? Int(buffer.frameLength) * Int(channels) : Int(buffer.frameLength)
                let samples = rawData.bindMemory(to: Float.self, capacity: stride)
                if interleaved {
                    for sampleIndex in 0..<stride {
                        samples[sampleIndex] = sampleIndex.isMultiple(of: 2) ? 0.25 : -0.25
                    }
                } else {
                    for frameIndex in 0..<Int(buffer.frameLength) {
                        samples[frameIndex] = bufferIndex.isMultiple(of: 2) ? 0.25 : -0.25
                    }
                }
            case .pcmFormatInt16:
                let stride = interleaved ? Int(buffer.frameLength) * Int(channels) : Int(buffer.frameLength)
                let samples = rawData.bindMemory(to: Int16.self, capacity: stride)
                if interleaved {
                    for sampleIndex in 0..<stride {
                        samples[sampleIndex] = sampleIndex.isMultiple(of: 2) ? 6_000 : -6_000
                    }
                } else {
                    for frameIndex in 0..<Int(buffer.frameLength) {
                        samples[frameIndex] = bufferIndex.isMultiple(of: 2) ? 6_000 : -6_000
                    }
                }
            default:
                break
            }
        }
    }
}
