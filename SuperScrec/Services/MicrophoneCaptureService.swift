@preconcurrency import AVFoundation
import Foundation

protocol MicrophoneCaptureServiceDelegate: AnyObject {
    func microphoneCaptureService(_ service: MicrophoneCaptureService, didOutputAudio sampleBuffer: CMSampleBuffer)
    func microphoneCaptureService(_ service: MicrophoneCaptureService, didFailWithError error: Error)
}

enum MicrophoneCaptureError: LocalizedError {
    case unavailableSelection
    case unableToAddInput
    case unableToAddOutput
    case runtimeFailure(String)

    var errorDescription: String? {
        switch self {
        case .unavailableSelection:
            return "The selected microphone is unavailable."
        case .unableToAddInput:
            return "SuperScrec could not start the selected microphone input."
        case .unableToAddOutput:
            return "SuperScrec could not configure microphone audio capture."
        case let .runtimeFailure(message):
            return "Microphone capture stopped unexpectedly. \(message)"
        }
    }
}

final class MicrophoneCaptureService: NSObject, @unchecked Sendable {
    weak var delegate: MicrophoneCaptureServiceDelegate?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "SuperScrec.microphone-session")
    private let audioOutputQueue = DispatchQueue(label: "SuperScrec.microphone-audio-output")
    private var activeAudioInput: AVCaptureDeviceInput?
    private var activeAudioOutput: AVCaptureAudioDataOutput?
    private var runtimeErrorObserver: NSObjectProtocol?

    override init() {
        super.init()
        runtimeErrorObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureSessionRuntimeError,
            object: session,
            queue: nil
        ) { [weak self] notification in
            guard let self else { return }
            let error = notification.userInfo?[AVCaptureSessionErrorKey] as? Error
            let resolvedError = error ?? MicrophoneCaptureError.runtimeFailure("Unknown capture error.")
            self.delegate?.microphoneCaptureService(self, didFailWithError: resolvedError)
        }
    }

    deinit {
        if let runtimeErrorObserver {
            NotificationCenter.default.removeObserver(runtimeErrorObserver)
        }
    }

    func start(microphoneSelection: MicrophoneSelection) throws {
        try configureSession(microphoneSelection: microphoneSelection)
        sessionQueue.async { [session] in
            guard !session.isRunning else { return }
            session.startRunning()
        }
    }

    func stop() {
        sessionQueue.async { [session] in
            guard session.isRunning else { return }
            session.stopRunning()
        }
    }

    func updateMicrophoneSelection(_ selection: MicrophoneSelection) throws {
        var capturedError: Error?
        sessionQueue.sync {
            do {
                session.beginConfiguration()
                try reconfigureMicrophone(selection: selection)
                session.commitConfiguration()
            } catch {
                session.commitConfiguration()
                capturedError = error
            }
        }

        if let capturedError {
            throw capturedError
        }
    }

    static func resolveMicrophone(for selection: MicrophoneSelection) -> AVCaptureDevice? {
        switch selection {
        case .systemDefault:
            return AVCaptureDevice.default(for: .audio)
        case let .device(id):
            let discoverySession = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.microphone, .external],
                mediaType: .audio,
                position: .unspecified
            )
            return discoverySession.devices.first(where: { $0.uniqueID == id })
        }
    }

    private func configureSession(microphoneSelection: MicrophoneSelection) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        activeAudioInput = nil
        activeAudioOutput = nil

        try reconfigureMicrophone(selection: microphoneSelection)
    }

    private func reconfigureMicrophone(selection: MicrophoneSelection) throws {
        if let activeAudioInput {
            session.removeInput(activeAudioInput)
            self.activeAudioInput = nil
        }

        if let activeAudioOutput {
            session.removeOutput(activeAudioOutput)
            self.activeAudioOutput = nil
        }

        guard let microphone = Self.resolveMicrophone(for: selection) else {
            throw MicrophoneCaptureError.unavailableSelection
        }

        let input = try AVCaptureDeviceInput(device: microphone)
        guard session.canAddInput(input) else {
            throw MicrophoneCaptureError.unableToAddInput
        }
        session.addInput(input)

        let output = AVCaptureAudioDataOutput()
        output.setSampleBufferDelegate(self, queue: audioOutputQueue)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            throw MicrophoneCaptureError.unableToAddOutput
        }

        session.addOutput(output)
        activeAudioInput = input
        activeAudioOutput = output
    }
}

extension MicrophoneCaptureService: AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        delegate?.microphoneCaptureService(self, didOutputAudio: sampleBuffer)
    }
}
