@preconcurrency import AVFoundation
import CoreImage
import Foundation
import ImageIO

protocol CameraCaptureServiceDelegate: AnyObject {
    func cameraCaptureService(_ service: CameraCaptureService, didOutputVideo image: CIImage)
}

final class CameraCaptureService: NSObject {
    weak var delegate: CameraCaptureServiceDelegate?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "OneTake.camera-session")
    private let videoOutputQueue = DispatchQueue(label: "OneTake.camera-video-output")

    func start(cameraEnabled: Bool) throws {
        try configureSession(cameraEnabled: cameraEnabled)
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

    private func configureSession(cameraEnabled: Bool) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.sessionPreset = .high

        let preferredCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)

        let cameraAuthorized = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if cameraEnabled, cameraAuthorized, let camera = preferredCamera {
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
    }
}

extension CameraCaptureService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let image = makeNormalizedImage(from: sampleBuffer, connection: connection) else { return }
        delegate?.cameraCaptureService(self, didOutputVideo: image)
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
