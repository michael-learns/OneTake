@preconcurrency import AVFoundation
import CoreMedia
import Foundation

enum MixedAudioSource {
    case microphone
    case system
}

private struct TimedAudioBuffer {
    let presentationTimeStamp: CMTime
    let buffer: AVAudioPCMBuffer
}

final class AudioMixerCoordinator: @unchecked Sendable {
    private let queue = DispatchQueue(label: "SuperScrec.audio-mixer")
    private let enabledSources: Set<MixedAudioSource>
    private let mixFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
    private let writerFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 2, interleaved: true)!
    private let appendMixedSampleBuffer: (CMSampleBuffer) -> Void
    private let matchingThreshold = CMTime(value: 1, timescale: 20)

    private var pendingMicrophone: [TimedAudioBuffer] = []
    private var pendingSystem: [TimedAudioBuffer] = []
    private var sourceConverters: [MixedAudioSource: AVAudioConverter] = [:]
    private var sourceFormatKeys: [MixedAudioSource: String] = [:]
    private lazy var writerConverter = AVAudioConverter(from: mixFormat, to: writerFormat)

    init(
        microphoneEnabled: Bool,
        systemAudioEnabled: Bool,
        appendMixedSampleBuffer: @escaping (CMSampleBuffer) -> Void
    ) {
        var sources = Set<MixedAudioSource>()
        if microphoneEnabled {
            sources.insert(.microphone)
        }
        if systemAudioEnabled {
            sources.insert(.system)
        }
        enabledSources = sources
        self.appendMixedSampleBuffer = appendMixedSampleBuffer
    }

    func append(sampleBuffer: CMSampleBuffer, source: MixedAudioSource) {
        guard enabledSources.contains(source) else { return }

        queue.async {
            guard let converted = self.convert(sampleBuffer: sampleBuffer, source: source) else {
                return
            }

            if self.enabledSources.count == 1 {
                self.emit(buffer: converted.buffer, at: converted.presentationTimeStamp)
                return
            }

            self.enqueue(converted, for: source)
            self.processPendingMatches()
        }
    }

    func finish() {
        queue.sync {
            self.processPendingMatches(flushAll: true)
            self.flushRemaining(&self.pendingMicrophone)
            self.flushRemaining(&self.pendingSystem)
        }
    }

    private func enqueue(_ buffer: TimedAudioBuffer, for source: MixedAudioSource) {
        switch source {
        case .microphone:
            pendingMicrophone.append(buffer)
        case .system:
            pendingSystem.append(buffer)
        }
    }

    private func processPendingMatches(flushAll: Bool = false) {
        while !pendingMicrophone.isEmpty || !pendingSystem.isEmpty {
            if let microphoneBuffer = pendingMicrophone.first, let systemBuffer = pendingSystem.first {
                let delta = CMTimeSubtract(microphoneBuffer.presentationTimeStamp, systemBuffer.presentationTimeStamp)
                let absoluteDelta = CMTimeAbsoluteValue(delta)

                if absoluteDelta <= matchingThreshold {
                    pendingMicrophone.removeFirst()
                    pendingSystem.removeFirst()
                    let mixedBuffer = mix(microphone: microphoneBuffer.buffer, system: systemBuffer.buffer)
                    let startTime = CMTimeMinimum(microphoneBuffer.presentationTimeStamp, systemBuffer.presentationTimeStamp)
                    emit(buffer: mixedBuffer, at: startTime)
                    continue
                }

                if CMTimeCompare(microphoneBuffer.presentationTimeStamp, systemBuffer.presentationTimeStamp) < 0 {
                    if flushAll || absoluteDelta > matchingThreshold {
                        let next = pendingMicrophone.removeFirst()
                        emit(buffer: next.buffer, at: next.presentationTimeStamp)
                        continue
                    }
                } else if flushAll || absoluteDelta > matchingThreshold {
                    let next = pendingSystem.removeFirst()
                    emit(buffer: next.buffer, at: next.presentationTimeStamp)
                    continue
                }

                break
            }

            if flushAll {
                if !pendingMicrophone.isEmpty {
                    let next = pendingMicrophone.removeFirst()
                    emit(buffer: next.buffer, at: next.presentationTimeStamp)
                    continue
                }
                if !pendingSystem.isEmpty {
                    let next = pendingSystem.removeFirst()
                    emit(buffer: next.buffer, at: next.presentationTimeStamp)
                    continue
                }
            }

            break
        }
    }

    private func flushRemaining(_ pending: inout [TimedAudioBuffer]) {
        while !pending.isEmpty {
            let next = pending.removeFirst()
            emit(buffer: next.buffer, at: next.presentationTimeStamp)
        }
    }

    private func mix(microphone: AVAudioPCMBuffer, system: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        let frameLength = max(microphone.frameLength, system.frameLength)
        let output = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: frameLength)!
        output.frameLength = frameLength

        guard let outputChannels = output.floatChannelData else {
            return output
        }

        let microphoneChannels = microphone.floatChannelData
        let systemChannels = system.floatChannelData
        let microphoneChannelCount = Int(microphone.format.channelCount)
        let systemChannelCount = Int(system.format.channelCount)

        for channel in 0..<Int(mixFormat.channelCount) {
            let destination = outputChannels[channel]
            for frame in 0..<Int(frameLength) {
                var mixedSample: Float = 0

                if let microphoneChannels, frame < Int(microphone.frameLength) {
                    mixedSample += microphoneChannels[min(channel, microphoneChannelCount - 1)][frame] * 0.7
                }

                if let systemChannels, frame < Int(system.frameLength) {
                    mixedSample += systemChannels[min(channel, systemChannelCount - 1)][frame] * 0.7
                }

                destination[frame] = max(-1, min(1, mixedSample))
            }
        }

        return output
    }

    private func emit(buffer: AVAudioPCMBuffer, at presentationTimeStamp: CMTime) {
        guard let writerBuffer = convertToWriterBuffer(buffer),
              let sampleBuffer = makeSampleBuffer(from: writerBuffer, at: presentationTimeStamp)
        else {
            return
        }

        appendMixedSampleBuffer(sampleBuffer)
    }

    private func convert(sampleBuffer: CMSampleBuffer, source: MixedAudioSource) -> TimedAudioBuffer? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            return nil
        }
        let sourceFormat = AVAudioFormat(cmAudioFormatDescription: formatDescription)

        let sampleCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard sampleCount > 0,
              let sourceBuffer = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                frameCapacity: AVAudioFrameCount(sampleCount)
              )
        else {
            return nil
        }

        sourceBuffer.frameLength = AVAudioFrameCount(sampleCount)
        let copyStatus = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(sampleCount),
            into: sourceBuffer.mutableAudioBufferList
        )
        guard copyStatus == noErr else {
            return nil
        }

        let converter = sourceConverter(for: source, sourceFormat: sourceFormat)
        let ratio = mixFormat.sampleRate / sourceFormat.sampleRate
        let outputCapacity = AVAudioFrameCount((Double(sourceBuffer.frameLength) * ratio).rounded(.up) + 32)
        guard let convertedBuffer = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: outputCapacity) else {
            return nil
        }

        var error: NSError?
        var didProvideInput = false
        let status = converter.convert(to: convertedBuffer, error: &error) { _, outStatus in
            if didProvideInput {
                outStatus.pointee = .endOfStream
                return nil
            }

            didProvideInput = true
            outStatus.pointee = .haveData
            return sourceBuffer
        }

        guard status != .error else {
            return nil
        }

        return TimedAudioBuffer(
            presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
            buffer: convertedBuffer
        )
    }

    private func convertToWriterBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let writerConverter else {
            return nil
        }

        let ratio = writerFormat.sampleRate / mixFormat.sampleRate
        let outputCapacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up) + 32)
        guard let writerBuffer = AVAudioPCMBuffer(pcmFormat: writerFormat, frameCapacity: outputCapacity) else {
            return nil
        }

        var error: NSError?
        var didProvideInput = false
        let status = writerConverter.convert(to: writerBuffer, error: &error) { _, outStatus in
            if didProvideInput {
                outStatus.pointee = .endOfStream
                return nil
            }

            didProvideInput = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard status != .error else {
            return nil
        }

        return writerBuffer
    }

    private func makeSampleBuffer(from buffer: AVAudioPCMBuffer, at presentationTimeStamp: CMTime) -> CMSampleBuffer? {
        var streamDescriptionValue = buffer.format.streamDescription.pointee
        var formatDescription: CMAudioFormatDescription?
        let formatStatus = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &streamDescriptionValue,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDescription
        )
        guard formatStatus == noErr, let formatDescription else {
            return nil
        }

        var sampleBuffer: CMSampleBuffer?
        let createStatus = CMAudioSampleBufferCreateWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: nil,
            dataReady: false,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDescription,
            sampleCount: CMItemCount(buffer.frameLength),
            presentationTimeStamp: presentationTimeStamp,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard createStatus == noErr, let sampleBuffer else {
            return nil
        }

        let setStatus = CMSampleBufferSetDataBufferFromAudioBufferList(
            sampleBuffer,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0,
            bufferList: buffer.mutableAudioBufferList
        )
        guard setStatus == noErr else {
            return nil
        }

        return sampleBuffer
    }

    private func sourceConverter(for source: MixedAudioSource, sourceFormat: AVAudioFormat) -> AVAudioConverter {
        let formatKey = [
            String(sourceFormat.commonFormat.rawValue),
            String(sourceFormat.sampleRate),
            String(sourceFormat.channelCount),
            sourceFormat.isInterleaved ? "1" : "0"
        ]
        .joined(separator: "-")

        if let existingKey = sourceFormatKeys[source],
           existingKey == formatKey,
           let existingConverter = sourceConverters[source] {
            return existingConverter
        }

        let converter = AVAudioConverter(from: sourceFormat, to: mixFormat)!
        sourceFormatKeys[source] = formatKey
        sourceConverters[source] = converter
        return converter
    }
}
