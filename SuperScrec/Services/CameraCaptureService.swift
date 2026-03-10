import AVFoundation
import CoreImage
import Foundation
import ImageIO

protocol CameraCaptureServiceDelegate: AnyObject {
    func cameraCaptureService(_ service: CameraCaptureService, didOutputVideo image: CIImage)
    func cameraCaptureService(_ service: CameraCaptureService, didOutputAudio sampleBuffer: CMSampleBuffer)
}

final class CameraCaptureService: NSObject {
    weak var delegate: CameraCaptureServiceDelegate?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "SuperScrec.camera-session")
    private let videoOutputQueue = DispatchQueue(label: "SuperScrec.camera-video-output")
    private let audioOutputQueue = DispatchQueue(label: "SuperScrec.camera-audio-output")

    func start(cameraEnabled: Bool, microphoneEnabled: Bool) throws {
        try configureSession(cameraEnabled: cameraEnabled, microphoneEnabled: microphoneEnabled)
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

    private func configureSession(cameraEnabled: Bool, microphoneEnabled: Bool) throws {
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.sessionPreset = .high

        let preferredCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)

        if cameraEnabled, let camera = preferredCamera {
            let input = try AVCaptureDeviceInput(device: camera)
            if session.canAddInput(input) {
                session.addInput(input)
            }

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: videoOutputQueue)
            if session.canAddOutput(output) {
                session.addOutput(output)
            }

            if let connection = output.connection(with: .video) {
                connection.automaticallyAdjustsVideoMirroring = false
                if connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = camera.position == .front
                }
                if connection.isVideoRotationAngleSupported(0) {
                    connection.videoRotationAngle = 0
                }
            }
        }

        if microphoneEnabled, let microphone = AVCaptureDevice.default(for: .audio) {
            let input = try AVCaptureDeviceInput(device: microphone)
            if session.canAddInput(input) {
                session.addInput(input)
            }

            let output = AVCaptureAudioDataOutput()
            output.setSampleBufferDelegate(self, queue: audioOutputQueue)
            if session.canAddOutput(output) {
                session.addOutput(output)
            }
        }

        session.commitConfiguration()
    }
}

extension CameraCaptureService: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output is AVCaptureVideoDataOutput {
            guard let image = makeNormalizedImage(from: sampleBuffer, connection: connection) else { return }
            delegate?.cameraCaptureService(self, didOutputVideo: image)
        } else {
            delegate?.cameraCaptureService(self, didOutputAudio: sampleBuffer)
        }
    }

    private func makeNormalizedImage(from sampleBuffer: CMSampleBuffer, connection: AVCaptureConnection) -> CIImage? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return nil
        }

        var image = CIImage(cvPixelBuffer: pixelBuffer)
        if let orientation = orientationAttachment(for: sampleBuffer) {
            image = image.oriented(orientation)
        }

        // Keep presenter preview and exported overlay in parity for front cameras.
        if connection.isVideoMirrored {
            image = image.oriented(.upMirrored)
        }

        return image
    }

    private func orientationAttachment(for sampleBuffer: CMSampleBuffer) -> CGImagePropertyOrientation? {
        guard let value = CMGetAttachment(
            sampleBuffer,
            key: kCGImagePropertyOrientation as CFString,
            attachmentModeOut: nil
        ) as? NSNumber else {
            return nil
        }

        return CGImagePropertyOrientation(rawValue: value.uint32Value)
    }
}
