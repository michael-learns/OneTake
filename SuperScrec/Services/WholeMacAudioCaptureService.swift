@preconcurrency import AVFoundation
import CoreAudio
import CoreAudioTypes
import CoreMedia
import Foundation

protocol WholeMacAudioCaptureServiceDelegate: AnyObject {
    func wholeMacAudioCaptureService(_ service: WholeMacAudioCaptureService, didOutputAudio sampleBuffer: CMSampleBuffer)
    func wholeMacAudioCaptureService(_ service: WholeMacAudioCaptureService, didFailWithError error: Error)
}

enum WholeMacAudioCaptureError: LocalizedError {
    case unsupportedOS
    case createTapFailed(OSStatus)
    case createAggregateDeviceFailed(OSStatus)
    case queryTapUIDFailed(OSStatus)
    case queryTapFormatFailed(OSStatus)
    case createIOProcFailed(OSStatus)
    case startDeviceFailed(OSStatus)
    case stopDeviceFailed(OSStatus)
    case destroyIOProcFailed(OSStatus)
    case destroyAggregateDeviceFailed(OSStatus)
    case destroyTapFailed(OSStatus)
    case invalidTapFormat
    case invalidTimestamp
    case sampleBufferCreationFailed(OSStatus)
    case dataBufferCreationFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unsupportedOS:
            return "Whole-Mac audio requires macOS 14.2 or later."
        case let .createTapFailed(status):
            return "SuperScrec could not create the whole-Mac audio tap. (OSStatus \(status))"
        case let .createAggregateDeviceFailed(status):
            return "SuperScrec could not create the whole-Mac audio device. (OSStatus \(status))"
        case let .queryTapUIDFailed(status):
            return "SuperScrec could not read the whole-Mac audio tap identifier. (OSStatus \(status))"
        case let .queryTapFormatFailed(status):
            return "SuperScrec could not read the whole-Mac audio format. (OSStatus \(status))"
        case let .createIOProcFailed(status):
            return "SuperScrec could not start the whole-Mac audio stream. (OSStatus \(status))"
        case let .startDeviceFailed(status):
            return "SuperScrec could not start whole-Mac audio capture. (OSStatus \(status))"
        case let .stopDeviceFailed(status):
            return "SuperScrec could not stop whole-Mac audio capture cleanly. (OSStatus \(status))"
        case let .destroyIOProcFailed(status):
            return "SuperScrec could not release the whole-Mac audio stream. (OSStatus \(status))"
        case let .destroyAggregateDeviceFailed(status):
            return "SuperScrec could not release the whole-Mac audio device. (OSStatus \(status))"
        case let .destroyTapFailed(status):
            return "SuperScrec could not release the whole-Mac audio tap. (OSStatus \(status))"
        case .invalidTapFormat:
            return "SuperScrec received an unsupported whole-Mac audio format."
        case .invalidTimestamp:
            return "SuperScrec received invalid whole-Mac audio timing data."
        case let .sampleBufferCreationFailed(status):
            return "SuperScrec could not package whole-Mac audio. (OSStatus \(status))"
        case let .dataBufferCreationFailed(status):
            return "SuperScrec could not copy whole-Mac audio data. (OSStatus \(status))"
        }
    }
}

final class WholeMacAudioCaptureService: @unchecked Sendable {
    weak var delegate: WholeMacAudioCaptureServiceDelegate?

    private let lifecycleQueue = DispatchQueue(label: "SuperScrec.whole-mac-audio.lifecycle")
    private let callbackQueue = DispatchQueue(label: "SuperScrec.whole-mac-audio.callback")
    private let stateLock = NSLock()

    private var tapID: AudioObjectID?
    private var aggregateDeviceID: AudioObjectID?
    private var ioProcID: AudioDeviceIOProcID?
    private var streamDescription: AudioStreamBasicDescription?
    private var format: AVAudioFormat?
    private var firstSampleTime: Float64?
    private var nextSamplePosition: Int64 = 0

    func start() throws {
        guard #available(macOS 14.2, *) else {
            throw WholeMacAudioCaptureError.unsupportedOS
        }

        try lifecycleQueue.sync {
            try stopLocked(reportErrors: false)

            let excludedProcessObjectIDs = currentProcessObjectID().map { [$0] } ?? []
            let tapDescription = CATapDescription(
                stereoGlobalTapButExcludeProcesses: excludedProcessObjectIDs
            )
            tapDescription.name = "SuperScrec Whole Mac Audio"
            tapDescription.isPrivate = true
            tapDescription.muteBehavior = .unmuted

            var tapID = AudioObjectID()
            var status = AudioHardwareCreateProcessTap(tapDescription, &tapID)
            guard status == noErr else {
                throw WholeMacAudioCaptureError.createTapFailed(status)
            }

            do {
                let tapUID = try tapUID(for: tapID)
                let streamDescription = try tapFormat(for: tapID)
                guard streamDescription.mSampleRate > 0, streamDescription.mChannelsPerFrame > 0 else {
                    throw WholeMacAudioCaptureError.invalidTapFormat
                }

                var streamDescriptionCopy = streamDescription
                guard let format = AVAudioFormat(streamDescription: &streamDescriptionCopy) else {
                    throw WholeMacAudioCaptureError.invalidTapFormat
                }

                let aggregateDeviceID = try makeAggregateDevice(tapUID: tapUID)
                var ioProcID: AudioDeviceIOProcID?
                status = AudioDeviceCreateIOProcIDWithBlock(
                    &ioProcID,
                    aggregateDeviceID,
                    callbackQueue
                ) { [weak self] _, inputData, inputTime, _, _ in
                    self?.handleAudioInput(
                        inputData: inputData,
                        inputTime: inputTime,
                        streamDescription: streamDescription,
                        format: format
                    )
                }
                guard status == noErr, let ioProcID else {
                    throw WholeMacAudioCaptureError.createIOProcFailed(status)
                }

                status = AudioDeviceStart(aggregateDeviceID, ioProcID)
                guard status == noErr else {
                    AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
                    throw WholeMacAudioCaptureError.startDeviceFailed(status)
                }

                stateLock.withLock {
                    self.tapID = tapID
                    self.aggregateDeviceID = aggregateDeviceID
                    self.ioProcID = ioProcID
                    self.streamDescription = streamDescription
                    self.format = format
                    firstSampleTime = nil
                    nextSamplePosition = 0
                }
            } catch {
                _ = try? destroyProcessTap(tapID)
                throw error
            }
        }
    }

    func stop() {
        lifecycleQueue.async { [weak self] in
            try? self?.stopLocked(reportErrors: true)
        }
    }

    private func stopLocked(reportErrors: Bool) throws {
        let state = stateLock.withLock { () -> (AudioObjectID?, AudioObjectID?, AudioDeviceIOProcID?) in
            let state = (tapID, aggregateDeviceID, ioProcID)
            tapID = nil
            aggregateDeviceID = nil
            ioProcID = nil
            streamDescription = nil
            format = nil
            firstSampleTime = nil
            nextSamplePosition = 0
            return state
        }

        if let aggregateDeviceID = state.1, let ioProcID = state.2 {
            let stopStatus = AudioDeviceStop(aggregateDeviceID, ioProcID)
            if stopStatus != noErr, reportErrors {
                delegate?.wholeMacAudioCaptureService(self, didFailWithError: WholeMacAudioCaptureError.stopDeviceFailed(stopStatus))
            }

            let destroyIOStatus = AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
            if destroyIOStatus != noErr, reportErrors {
                delegate?.wholeMacAudioCaptureService(self, didFailWithError: WholeMacAudioCaptureError.destroyIOProcFailed(destroyIOStatus))
            }
        }

        if let aggregateDeviceID = state.1 {
            let destroyAggregateStatus = AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            if destroyAggregateStatus != noErr, reportErrors {
                delegate?.wholeMacAudioCaptureService(self, didFailWithError: WholeMacAudioCaptureError.destroyAggregateDeviceFailed(destroyAggregateStatus))
            }
        }

        if let tapID = state.0 {
            try destroyProcessTap(tapID, reportErrors: reportErrors)
        }
    }

    private func handleAudioInput(
        inputData: UnsafePointer<AudioBufferList>?,
        inputTime: UnsafePointer<AudioTimeStamp>?,
        streamDescription: AudioStreamBasicDescription,
        format: AVAudioFormat
    ) {
        guard let inputData, let inputTime else { return }

        do {
            let frameCount = try frameCount(for: inputData, streamDescription: streamDescription)
            guard frameCount > 0 else { return }

            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
                throw WholeMacAudioCaptureError.invalidTapFormat
            }
            buffer.frameLength = frameCount
            copyAudioBufferList(inputData, into: buffer)

            let presentationTimeStamp = try presentationTimeStamp(
                for: inputTime.pointee,
                frameCount: frameCount,
                sampleRate: streamDescription.mSampleRate
            )

            guard let sampleBuffer = makeSampleBuffer(from: buffer, at: presentationTimeStamp) else {
                return
            }

            delegate?.wholeMacAudioCaptureService(self, didOutputAudio: sampleBuffer)
        } catch {
            delegate?.wholeMacAudioCaptureService(self, didFailWithError: error)
        }
    }

    private func presentationTimeStamp(
        for inputTime: AudioTimeStamp,
        frameCount: AVAudioFrameCount,
        sampleRate: Double
    ) throws -> CMTime {
        let samplePosition = stateLock.withLock { () -> Int64 in
            let proposedPosition: Int64
            if (inputTime.mFlags.rawValue & AudioTimeStampFlags.sampleTimeValid.rawValue) != 0 {
                let currentSampleTime = inputTime.mSampleTime
                if firstSampleTime == nil {
                    firstSampleTime = currentSampleTime
                }
                let relativeSampleTime = currentSampleTime - (firstSampleTime ?? currentSampleTime)
                proposedPosition = max(nextSamplePosition, Int64(relativeSampleTime.rounded()))
            } else {
                proposedPosition = nextSamplePosition
            }

            nextSamplePosition = proposedPosition + Int64(frameCount)
            return proposedPosition
        }

        guard sampleRate > 0 else {
            throw WholeMacAudioCaptureError.invalidTimestamp
        }

        return CMTime(
            value: samplePosition,
            timescale: CMTimeScale(sampleRate.rounded())
        )
    }

    private func frameCount(
        for inputData: UnsafePointer<AudioBufferList>,
        streamDescription: AudioStreamBasicDescription
    ) throws -> AVAudioFrameCount {
        let sourceBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        guard let firstPopulatedBuffer = sourceBuffers.first(where: { $0.mData != nil && $0.mDataByteSize > 0 }) else {
            return 0
        }
        guard streamDescription.mBytesPerFrame > 0 else {
            throw WholeMacAudioCaptureError.invalidTapFormat
        }

        return AVAudioFrameCount(firstPopulatedBuffer.mDataByteSize / streamDescription.mBytesPerFrame)
    }

    private func copyAudioBufferList(_ inputData: UnsafePointer<AudioBufferList>, into buffer: AVAudioPCMBuffer) {
        let sourceBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        let destinationBuffers = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let buffersToCopy = min(sourceBuffers.count, destinationBuffers.count)

        for index in 0..<buffersToCopy {
            let sourceBuffer = sourceBuffers[index]
            let bytesToCopy = min(sourceBuffer.mDataByteSize, destinationBuffers[index].mDataByteSize)
            destinationBuffers[index].mDataByteSize = bytesToCopy
            if let sourceData = sourceBuffer.mData, let destinationData = destinationBuffers[index].mData {
                memcpy(destinationData, sourceData, Int(bytesToCopy))
            }
        }

        if destinationBuffers.count > buffersToCopy {
            for index in buffersToCopy..<destinationBuffers.count {
                if let destinationData = destinationBuffers[index].mData {
                    memset(destinationData, 0, Int(destinationBuffers[index].mDataByteSize))
                }
            }
        }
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
            delegate?.wholeMacAudioCaptureService(self, didFailWithError: WholeMacAudioCaptureError.sampleBufferCreationFailed(formatStatus))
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
            delegate?.wholeMacAudioCaptureService(self, didFailWithError: WholeMacAudioCaptureError.sampleBufferCreationFailed(createStatus))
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
            delegate?.wholeMacAudioCaptureService(self, didFailWithError: WholeMacAudioCaptureError.dataBufferCreationFailed(setStatus))
            return nil
        }

        return sampleBuffer
    }

    private func makeAggregateDevice(tapUID: String) throws -> AudioObjectID {
        let aggregateUID = "com.michaelbayron.superscrec.whole-mac.\(UUID().uuidString)"
        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "SuperScrec Whole Mac Audio",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceTapAutoStartKey: 1,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: tapUID,
                kAudioSubTapDriftCompensationKey: 0
            ]]
        ]

        var aggregateDeviceID = AudioObjectID()
        let status = AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregateDeviceID)
        guard status == noErr else {
            throw WholeMacAudioCaptureError.createAggregateDeviceFailed(status)
        }

        return aggregateDeviceID
    }

    private func currentProcessObjectID() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid = getpid()
        var processObjectID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafePointer(to: &pid) { pidPointer in
            withUnsafeMutablePointer(to: &processObjectID) { processPointer in
                AudioObjectGetPropertyData(
                    AudioObjectID(kAudioObjectSystemObject),
                    &address,
                    UInt32(MemoryLayout<pid_t>.size),
                    pidPointer,
                    &size,
                    processPointer
                )
            }
        }

        guard status == noErr, processObjectID != AudioObjectID(kAudioObjectUnknown) else {
            return nil
        }

        return processObjectID
    }

    private func tapUID(for tapID: AudioObjectID) throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedUID: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &unmanagedUID) {
            AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, $0)
        }
        guard status == noErr, let unmanagedUID else {
            throw WholeMacAudioCaptureError.queryTapUIDFailed(status)
        }

        return unmanagedUID.takeRetainedValue() as String
    }

    private func tapFormat(for tapID: AudioObjectID) throws -> AudioStreamBasicDescription {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var streamDescription = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = withUnsafeMutablePointer(to: &streamDescription) {
            AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, $0)
        }
        guard status == noErr else {
            throw WholeMacAudioCaptureError.queryTapFormatFailed(status)
        }

        return streamDescription
    }

    private func destroyProcessTap(_ tapID: AudioObjectID, reportErrors: Bool = false) throws {
        guard #available(macOS 14.2, *) else { return }
        let status = AudioHardwareDestroyProcessTap(tapID)
        guard status == noErr else {
            if reportErrors {
                delegate?.wholeMacAudioCaptureService(self, didFailWithError: WholeMacAudioCaptureError.destroyTapFailed(status))
                return
            }

            throw WholeMacAudioCaptureError.destroyTapFailed(status)
        }
    }
}
