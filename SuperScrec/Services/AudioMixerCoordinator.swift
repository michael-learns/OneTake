@preconcurrency import AVFoundation
import CoreMedia
import Foundation

enum MixedAudioSource {
    case microphone
    case system
}

private struct TimedAudioBuffer {
    let startSample: Int64
    let endSample: Int64
    let buffer: AVAudioPCMBuffer
}

private struct SourceState {
    var buffers: [TimedAudioBuffer] = []
    var latestEndSample: Int64?
    var hasReceivedData = false
}

enum AudioMixerCoordinatorError: LocalizedError {
    case missingFormatDescription(MixedAudioSource)
    case invalidTimestamp(MixedAudioSource)
    case timestampRegression(MixedAudioSource)
    case renderedTimestampRegression
    case unsupportedSampleCount(MixedAudioSource)
    case failedToAllocateSourceBuffer(MixedAudioSource)
    case failedToAllocateMixBuffer
    case failedToCopyPCMData(MixedAudioSource, OSStatus)
    case converterCreationFailed(MixedAudioSource)
    case sourceConversionFailed(MixedAudioSource, String)
    case writerConversionFailed(String)
    case sampleBufferCreationFailed(OSStatus)
    case dataBufferCreationFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case let .missingFormatDescription(source):
            return "Missing format description for \(source.debugName) audio."
        case let .invalidTimestamp(source):
            return "Invalid timestamp for \(source.debugName) audio."
        case let .timestampRegression(source):
            return "\(source.debugName.capitalized) audio timestamps moved backward."
        case .renderedTimestampRegression:
            return "Rendered audio timestamps moved backward."
        case let .unsupportedSampleCount(source):
            return "Unsupported sample count for \(source.debugName) audio."
        case let .failedToAllocateSourceBuffer(source):
            return "Unable to allocate \(source.debugName) audio buffer."
        case .failedToAllocateMixBuffer:
            return "Unable to allocate mixed audio buffer."
        case let .failedToCopyPCMData(source, status):
            return "Unable to copy \(source.debugName) audio PCM data (status \(status))."
        case let .converterCreationFailed(source):
            return "Unable to create converter for \(source.debugName) audio."
        case let .sourceConversionFailed(source, message):
            return "Unable to convert \(source.debugName) audio. \(message)"
        case let .writerConversionFailed(message):
            return "Unable to convert mixed audio for writing. \(message)"
        case let .sampleBufferCreationFailed(status):
            return "Unable to create audio sample buffer (status \(status))."
        case let .dataBufferCreationFailed(status):
            return "Unable to populate audio sample buffer data (status \(status))."
        }
    }
}

final class AudioMixerCoordinator: @unchecked Sendable {
    private let queue = DispatchQueue(label: "SuperScrec.audio-mixer")
    private let enabledSources: Set<MixedAudioSource>
    private let mixFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
    private let writerFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 2, interleaved: true)!
    private let appendMixedSampleBuffer: (CMSampleBuffer) -> Void
    private let renderQuantumFrames: Int64 = 480
    private let lateArrivalToleranceFrames: Int64 = 960

    private var sourceStates: [MixedAudioSource: SourceState] = [:]
    private var sourceConverters: [MixedAudioSource: AVAudioConverter] = [:]
    private var sourceFormatKeys: [MixedAudioSource: String] = [:]
    private lazy var writerConverter = AVAudioConverter(from: mixFormat, to: writerFormat)
    private var microphoneMuted = false
    private var nextRenderSample: Int64?
    private var lastRenderedStartSample: Int64?

    var onAudioError: ((Error) -> Void)?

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
        for source in sources {
            sourceStates[source] = SourceState()
        }
    }

    func append(sampleBuffer: CMSampleBuffer, source: MixedAudioSource) {
        guard enabledSources.contains(source) else { return }

        queue.async {
            guard let converted = self.convert(sampleBuffer: sampleBuffer, source: source) else {
                return
            }

            if self.enqueue(converted, for: source) == false {
                return
            }

            if self.nextRenderSample == nil {
                self.nextRenderSample = self.minimumQueuedStartSample()
            }

            self.renderAvailable()
        }
    }

    func setMicrophoneMuted(_ isMuted: Bool) {
        queue.async {
            self.microphoneMuted = isMuted
            self.renderAvailable()
        }
    }

    func finish() {
        queue.sync {
            self.renderAvailable(flushAll: true)
        }
    }

    private func enqueue(_ incomingBuffer: TimedAudioBuffer, for source: MixedAudioSource) -> Bool {
        var state = sourceStates[source] ?? SourceState()
        var buffer = incomingBuffer
        let minimumStartSample = max(nextRenderSample ?? .min, state.buffers.last?.endSample ?? .min)
        if buffer.startSample < minimumStartSample {
            guard let trimmedBuffer = trimLeadingFrames(
                in: buffer,
                keepingStartSampleAtOrAfter: minimumStartSample
            ) else {
                return true
            }
            buffer = trimmedBuffer
        }

        state.buffers.append(buffer)
        state.latestEndSample = max(state.latestEndSample ?? buffer.endSample, buffer.endSample)
        state.hasReceivedData = true
        sourceStates[source] = state
        return true
    }

    private func renderAvailable(flushAll: Bool = false) {
        guard let currentMaxEndSample = maximumReceivedEndSample() else {
            return
        }

        if nextRenderSample == nil {
            nextRenderSample = minimumQueuedStartSample()
        }

        while let startSample = nextRenderSample, startSample < currentMaxEndSample {
            let desiredEndSample = startSample + renderQuantumFrames
            let renderEndSample = flushAll ? min(desiredEndSample, currentMaxEndSample) : desiredEndSample
            guard renderEndSample > startSample else {
                break
            }

            if canRenderChunk(
                startSample: startSample,
                endSample: desiredEndSample,
                currentMaxEndSample: currentMaxEndSample,
                flushAll: flushAll
            ) == false {
                break
            }

            emitChunk(startSample: startSample, frameCount: AVAudioFrameCount(renderEndSample - startSample))
            nextRenderSample = renderEndSample
            pruneConsumedBuffers(before: renderEndSample)
        }
    }

    private func canRenderChunk(
        startSample: Int64,
        endSample: Int64,
        currentMaxEndSample: Int64,
        flushAll: Bool
    ) -> Bool {
        if flushAll {
            return true
        }

        guard currentMaxEndSample >= endSample else {
            return false
        }

        for source in enabledSources {
            if source == .microphone, microphoneMuted {
                continue
            }

            let state = sourceStates[source] ?? SourceState()
            if let firstBuffer = state.buffers.first {
                if firstBuffer.startSample >= endSample {
                    continue
                }

                if (state.latestEndSample ?? firstBuffer.endSample) >= endSample {
                    continue
                }
            }

            if let latestEndSample = state.latestEndSample,
               currentMaxEndSample - latestEndSample >= lateArrivalToleranceFrames {
                continue
            }

            if state.hasReceivedData == false,
               currentMaxEndSample - startSample >= lateArrivalToleranceFrames {
                continue
            }

            return false
        }

        return true
    }

    private func emitChunk(startSample: Int64, frameCount: AVAudioFrameCount) {
        guard frameCount > 0 else { return }

        if let lastRenderedStartSample, startSample < lastRenderedStartSample {
            report(error: AudioMixerCoordinatorError.renderedTimestampRegression)
            return
        }

        guard let mixedBuffer = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: frameCount),
              let outputChannels = mixedBuffer.floatChannelData
        else {
            report(error: AudioMixerCoordinatorError.failedToAllocateMixBuffer)
            return
        }

        mixedBuffer.frameLength = frameCount
        for channel in 0..<Int(mixFormat.channelCount) {
            let destination = outputChannels[channel]
            for frame in 0..<Int(frameCount) {
                destination[frame] = 0
            }
        }

        var contributorCounts = Array(repeating: UInt8(0), count: Int(frameCount))
        let endSample = startSample + Int64(frameCount)

        for source in enabledSources {
            if source == .microphone, microphoneMuted {
                continue
            }

            mix(
                source: source,
                startSample: startSample,
                endSample: endSample,
                into: mixedBuffer,
                contributorCounts: &contributorCounts
            )
        }

        for channel in 0..<Int(mixFormat.channelCount) {
            let destination = outputChannels[channel]
            for frame in 0..<Int(frameCount) {
                let contributors = contributorCounts[frame]
                if contributors > 1 {
                    destination[frame] /= Float(contributors)
                }
                destination[frame] = max(-1, min(1, destination[frame]))
            }
        }

        guard let writerBuffer = convertToWriterBuffer(mixedBuffer),
              let sampleBuffer = makeSampleBuffer(
                from: writerBuffer,
                at: CMTime(value: startSample, timescale: CMTimeScale(mixFormat.sampleRate))
              )
        else {
            return
        }

        lastRenderedStartSample = startSample
        appendMixedSampleBuffer(sampleBuffer)
    }

    private func mix(
        source: MixedAudioSource,
        startSample: Int64,
        endSample: Int64,
        into outputBuffer: AVAudioPCMBuffer,
        contributorCounts: inout [UInt8]
    ) {
        guard let outputChannels = outputBuffer.floatChannelData else { return }
        guard let state = sourceStates[source] else { return }

        for timedBuffer in state.buffers {
            if timedBuffer.endSample <= startSample {
                continue
            }
            if timedBuffer.startSample >= endSample {
                break
            }

            let overlapStart = max(startSample, timedBuffer.startSample)
            let overlapEnd = min(endSample, timedBuffer.endSample)
            guard overlapEnd > overlapStart,
                  let sourceChannels = timedBuffer.buffer.floatChannelData
            else {
                continue
            }

            let sourceOffset = Int(overlapStart - timedBuffer.startSample)
            let destinationOffset = Int(overlapStart - startSample)
            let frameCount = Int(overlapEnd - overlapStart)

            for frame in 0..<frameCount {
                contributorCounts[destinationOffset + frame] &+= 1
            }

            for channel in 0..<Int(mixFormat.channelCount) {
                let sourceSamples = sourceChannels[channel]
                let destinationSamples = outputChannels[channel]
                for frame in 0..<frameCount {
                    destinationSamples[destinationOffset + frame] += sourceSamples[sourceOffset + frame]
                }
            }
        }
    }

    private func pruneConsumedBuffers(before sample: Int64) {
        for source in enabledSources {
            guard var state = sourceStates[source] else { continue }
            while let firstBuffer = state.buffers.first, firstBuffer.endSample <= sample {
                state.buffers.removeFirst()
            }
            sourceStates[source] = state
        }
    }

    private func minimumQueuedStartSample() -> Int64? {
        sourceStates.values
            .compactMap { $0.buffers.first?.startSample }
            .min()
    }

    private func maximumReceivedEndSample() -> Int64? {
        sourceStates.values
            .compactMap(\.latestEndSample)
            .max()
    }

    private func convert(sampleBuffer: CMSampleBuffer, source: MixedAudioSource) -> TimedAudioBuffer? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            report(error: AudioMixerCoordinatorError.missingFormatDescription(source))
            return nil
        }
        let sourceFormat = AVAudioFormat(cmAudioFormatDescription: formatDescription)

#if DEBUG
        debugLogInputFormat(sourceFormat, source: source, sampleCount: CMSampleBufferGetNumSamples(sampleBuffer))
#endif

        let sampleCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard sampleCount > 0 else {
            report(error: AudioMixerCoordinatorError.unsupportedSampleCount(source))
            return nil
        }

        let presentationTimeStamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard presentationTimeStamp.isValid, presentationTimeStamp.isNumeric else {
            report(error: AudioMixerCoordinatorError.invalidTimestamp(source))
            return nil
        }

        guard let sourceBuffer = AVAudioPCMBuffer(
            pcmFormat: sourceFormat,
            frameCapacity: AVAudioFrameCount(sampleCount)
        ) else {
            report(error: AudioMixerCoordinatorError.failedToAllocateSourceBuffer(source))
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
            report(error: AudioMixerCoordinatorError.failedToCopyPCMData(source, copyStatus))
            return nil
        }

        let mixedFormatBuffer: AVAudioPCMBuffer
        if formatsMatch(sourceFormat, mixFormat) {
            mixedFormatBuffer = sourceBuffer
        } else if let manuallyConvertedBuffer = manuallyNormalizeToMix(sourceBuffer) {
            mixedFormatBuffer = manuallyConvertedBuffer
        } else {
            guard let converter = sourceConverter(for: source, sourceFormat: sourceFormat) else {
                report(error: AudioMixerCoordinatorError.converterCreationFailed(source))
                return nil
            }

            let ratio = mixFormat.sampleRate / sourceFormat.sampleRate
            let outputCapacity = AVAudioFrameCount((Double(sourceBuffer.frameLength) * ratio).rounded(.up) + 32)
            guard let convertedBuffer = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: outputCapacity) else {
                report(error: AudioMixerCoordinatorError.failedToAllocateSourceBuffer(source))
                return nil
            }

            var error: NSError?
            let conversionResult = convertBuffer(
                converter: converter,
                inputBuffer: sourceBuffer,
                outputBuffer: convertedBuffer,
                error: &error
            )

            guard convertedBuffer.frameLength > 0 else {
                let message = conversionFailureMessage(
                    status: conversionResult.status,
                    error: error,
                    providedInput: conversionResult.didProvideInput
                )
                report(error: AudioMixerCoordinatorError.sourceConversionFailed(source, message))
                return nil
            }

            mixedFormatBuffer = convertedBuffer
        }

        let startSample = samplePosition(for: presentationTimeStamp)
        let endSample = startSample + Int64(mixedFormatBuffer.frameLength)
        return TimedAudioBuffer(startSample: startSample, endSample: endSample, buffer: mixedFormatBuffer)
    }

    private func samplePosition(for time: CMTime) -> Int64 {
        let scaledTime = CMTimeConvertScale(
            time,
            timescale: CMTimeScale(mixFormat.sampleRate),
            method: .default
        )
        return scaledTime.value
    }

    private func convertToWriterBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if let manuallyConvertedBuffer = manuallyConvertMixToWriter(buffer) {
            return manuallyConvertedBuffer
        }

        guard let writerConverter else {
            report(error: AudioMixerCoordinatorError.writerConversionFailed("Unable to create writer converter."))
            return nil
        }

        let ratio = writerFormat.sampleRate / mixFormat.sampleRate
        let outputCapacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up) + 32)
        guard let writerBuffer = AVAudioPCMBuffer(pcmFormat: writerFormat, frameCapacity: outputCapacity) else {
            report(error: AudioMixerCoordinatorError.writerConversionFailed("Unable to allocate writer buffer."))
            return nil
        }

        var error: NSError?
        let conversionResult = convertBuffer(
            converter: writerConverter,
            inputBuffer: buffer,
            outputBuffer: writerBuffer,
            error: &error
        )

        guard writerBuffer.frameLength > 0 else {
            let message = conversionFailureMessage(
                status: conversionResult.status,
                error: error,
                providedInput: conversionResult.didProvideInput
            )
            report(error: AudioMixerCoordinatorError.writerConversionFailed(message))
            return nil
        }

        return writerBuffer
    }

    private func trimLeadingFrames(
        in timedBuffer: TimedAudioBuffer,
        keepingStartSampleAtOrAfter minimumStartSample: Int64
    ) -> TimedAudioBuffer? {
        let framesToTrim = minimumStartSample - timedBuffer.startSample
        guard framesToTrim > 0 else {
            return timedBuffer
        }

        let availableFrames = Int64(timedBuffer.buffer.frameLength)
        guard framesToTrim < availableFrames else {
            return nil
        }

        let trimmedFrameCount = AVAudioFrameCount(availableFrames - framesToTrim)
        guard let trimmedBuffer = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: trimmedFrameCount),
              let sourceChannels = timedBuffer.buffer.floatChannelData,
              let destinationChannels = trimmedBuffer.floatChannelData
        else {
            report(error: AudioMixerCoordinatorError.failedToAllocateMixBuffer)
            return nil
        }

        trimmedBuffer.frameLength = trimmedFrameCount
        let sourceOffset = Int(framesToTrim)
        for channel in 0..<Int(mixFormat.channelCount) {
            let source = sourceChannels[channel]
            let destination = destinationChannels[channel]
            for frame in 0..<Int(trimmedFrameCount) {
                destination[frame] = source[sourceOffset + frame]
            }
        }

        let startSample = timedBuffer.startSample + framesToTrim
        return TimedAudioBuffer(
            startSample: startSample,
            endSample: startSample + Int64(trimmedFrameCount),
            buffer: trimmedBuffer
        )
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
            report(error: AudioMixerCoordinatorError.sampleBufferCreationFailed(formatStatus))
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
            report(error: AudioMixerCoordinatorError.sampleBufferCreationFailed(createStatus))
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
            report(error: AudioMixerCoordinatorError.dataBufferCreationFailed(setStatus))
            return nil
        }

        return sampleBuffer
    }

    private func sourceConverter(for source: MixedAudioSource, sourceFormat: AVAudioFormat) -> AVAudioConverter? {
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

        guard let converter = AVAudioConverter(from: sourceFormat, to: mixFormat) else {
            return nil
        }
        sourceFormatKeys[source] = formatKey
        sourceConverters[source] = converter
        return converter
    }

    private func report(error: Error) {
        onAudioError?(error)
    }

    private func formatsMatch(_ lhs: AVAudioFormat, _ rhs: AVAudioFormat) -> Bool {
        lhs.commonFormat == rhs.commonFormat &&
        lhs.sampleRate == rhs.sampleRate &&
        lhs.channelCount == rhs.channelCount &&
        lhs.isInterleaved == rhs.isInterleaved
    }

    private func manuallyNormalizeToMix(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.format.sampleRate == mixFormat.sampleRate,
              buffer.format.channelCount > 0,
              buffer.frameLength > 0,
              buffer.format.commonFormat == .pcmFormatFloat32 || buffer.format.commonFormat == .pcmFormatInt16,
              let outputBuffer = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: buffer.frameLength),
              let outputChannels = outputBuffer.floatChannelData
        else {
            return nil
        }

        outputBuffer.frameLength = buffer.frameLength

        for channel in 0..<Int(mixFormat.channelCount) {
            let destination = outputChannels[channel]
            let sourceChannel = min(channel, max(Int(buffer.format.channelCount) - 1, 0))

            for frame in 0..<Int(buffer.frameLength) {
                destination[frame] = sampleValue(in: buffer, channel: sourceChannel, frame: frame) ?? 0
            }
        }

        return outputBuffer
    }

    private func manuallyConvertMixToWriter(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard formatsMatch(buffer.format, mixFormat),
              buffer.frameLength > 0,
              let writerBuffer = AVAudioPCMBuffer(pcmFormat: writerFormat, frameCapacity: buffer.frameLength),
              let inputChannels = buffer.floatChannelData
        else {
            return nil
        }

        writerBuffer.frameLength = buffer.frameLength
        let audioBuffers = UnsafeMutableAudioBufferListPointer(writerBuffer.mutableAudioBufferList)
        guard let rawData = audioBuffers.first?.mData else {
            report(error: AudioMixerCoordinatorError.writerConversionFailed("Unable to access writer buffer data."))
            return nil
        }

        let samples = rawData.assumingMemoryBound(to: Int16.self)
        let frameLength = Int(buffer.frameLength)
        for frame in 0..<frameLength {
            let leftSample = max(-1, min(1, inputChannels[0][frame]))
            let rightSample = max(-1, min(1, inputChannels[1][frame]))
            samples[(frame * 2)] = Int16((leftSample * Float(Int16.max)).rounded())
            samples[(frame * 2) + 1] = Int16((rightSample * Float(Int16.max)).rounded())
        }

        return writerBuffer
    }

    private func sampleValue(in buffer: AVAudioPCMBuffer, channel: Int, frame: Int) -> Float? {
        let audioBuffers = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let sourceChannel = min(channel, max(Int(buffer.format.channelCount) - 1, 0))

        switch buffer.format.commonFormat {
        case .pcmFormatFloat32:
            if buffer.format.isInterleaved {
                guard let rawData = audioBuffers.first?.mData else { return nil }
                let samples = rawData.assumingMemoryBound(to: Float.self)
                return samples[(frame * Int(buffer.format.channelCount)) + sourceChannel]
            }

            guard sourceChannel < audioBuffers.count, let rawData = audioBuffers[sourceChannel].mData else {
                return nil
            }
            let samples = rawData.assumingMemoryBound(to: Float.self)
            return samples[frame]
        case .pcmFormatInt16:
            if buffer.format.isInterleaved {
                guard let rawData = audioBuffers.first?.mData else { return nil }
                let samples = rawData.assumingMemoryBound(to: Int16.self)
                return Float(samples[(frame * Int(buffer.format.channelCount)) + sourceChannel]) / Float(Int16.max)
            }

            guard sourceChannel < audioBuffers.count, let rawData = audioBuffers[sourceChannel].mData else {
                return nil
            }
            let samples = rawData.assumingMemoryBound(to: Int16.self)
            return Float(samples[frame]) / Float(Int16.max)
        default:
            return nil
        }
    }

    private func convertBuffer(
        converter: AVAudioConverter,
        inputBuffer: AVAudioPCMBuffer,
        outputBuffer: AVAudioPCMBuffer,
        error: inout NSError?
    ) -> (status: AVAudioConverterOutputStatus, didProvideInput: Bool) {
        final class ConversionState {
            var didProvideInput = false
        }

        let state = ConversionState()
        var finalStatus: AVAudioConverterOutputStatus = .inputRanDry

        for _ in 0..<3 {
            outputBuffer.frameLength = 0
            finalStatus = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
                if state.didProvideInput {
                    outStatus.pointee = .noDataNow
                    return nil
                }

                state.didProvideInput = true
                outStatus.pointee = .haveData
                return inputBuffer
            }

            if outputBuffer.frameLength > 0 {
                return (finalStatus, state.didProvideInput)
            }

            if finalStatus == .error || finalStatus == .endOfStream {
                return (finalStatus, state.didProvideInput)
            }
        }

        return (finalStatus, state.didProvideInput)
    }

    private func conversionFailureMessage(
        status: AVAudioConverterOutputStatus,
        error: NSError?,
        providedInput: Bool
    ) -> String {
        if let error {
            return error.localizedDescription
        }

        switch status {
        case .inputRanDry:
            return providedInput ? "Converter ran dry before producing output." : "Converter requested more input before producing output."
        case .endOfStream:
            return "Converter reached end of stream without producing output."
        case .error:
            return "Converter returned an error."
        case .haveData:
            return "Converter produced no output frames."
        @unknown default:
            return "Converter returned no frames."
        }
    }

#if DEBUG
    private func debugLogInputFormat(_ format: AVAudioFormat, source: MixedAudioSource, sampleCount: Int) {
        NSLog(
            "SuperScrec.audio-mixer input=%@ samples=%d rate=%.0f channels=%d format=%d interleaved=%@",
            source.debugName,
            sampleCount,
            format.sampleRate,
            format.channelCount,
            format.commonFormat.rawValue,
            format.isInterleaved.description
        )
    }
#endif
}

private extension MixedAudioSource {
    var debugName: String {
        switch self {
        case .microphone:
            return "microphone"
        case .system:
            return "system"
        }
    }
}
