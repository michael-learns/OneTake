import AppKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

final class Compositor {
    private let overlayPreviewSize = CGSize(width: 320, height: 180)
    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false
    ])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    func composite(
        screenPixelBuffer: CVPixelBuffer,
        cameraImage: CIImage?,
        into outputPixelBuffer: CVPixelBuffer,
        outputSize: CGSize,
        zoomSnapshot: ZoomSnapshot,
        cameraLayout: CameraLayoutState,
        includeCamera: Bool,
        clickHighlightEnabled: Bool
    ) {
        let screenImage = CIImage(cvPixelBuffer: screenPixelBuffer)
        let zoomedImage = makeZoomedImage(from: screenImage, outputSize: outputSize, zoomSnapshot: zoomSnapshot)
        ciContext.render(zoomedImage, to: outputPixelBuffer, bounds: CGRect(origin: .zero, size: outputSize), colorSpace: colorSpace)

        CVPixelBufferLockBaseAddress(outputPixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(outputPixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(outputPixelBuffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(outputPixelBuffer)
        let width = CVPixelBufferGetWidth(outputPixelBuffer)
        let height = CVPixelBufferGetHeight(outputPixelBuffer)

        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return
        }

        let containerRect = CGRect(origin: .zero, size: CGSize(width: width, height: height))
        if let overlayImage = makeBubbleContentImage(
            cameraImage: cameraImage,
            includeCamera: includeCamera
        ) {
            drawOverlay(
                image: overlayImage,
                in: context,
                rect: CameraBubbleGeometry.bubbleRect(in: containerRect, layout: cameraLayout),
                layout: cameraLayout
            )
        }

        if clickHighlightEnabled, let pulse = zoomSnapshot.clickPulse {
            drawClickPulse(pulse, in: context, outputSize: CGSize(width: width, height: height))
        }
    }

    func makeOverlayPreview(
        screenPixelBuffer: CVPixelBuffer,
        cameraImage: CIImage?,
        includeCamera: Bool,
        zoomSnapshot: ZoomSnapshot
    ) -> OverlayPreviewState {
        let screenImage = CIImage(cvPixelBuffer: screenPixelBuffer)
        let bubbleImage: CIImage
        let mode: OverlayPreviewState.Mode

        if zoomSnapshot.isActive {
            bubbleImage = makeZoomedImage(from: screenImage, outputSize: overlayPreviewSize, zoomSnapshot: zoomSnapshot)
            mode = .zoom
        } else if includeCamera, let cameraImage {
            bubbleImage = aspectFill(cameraImage, targetSize: overlayPreviewSize)
            mode = .camera
        } else {
            return .empty
        }

        return makePreviewState(
            from: bubbleImage,
            mode: mode,
            activeZoomScale: zoomSnapshot.scale
        )
    }

    func makeCameraPreview(cameraImage: CIImage, activeZoomScale: CGFloat) -> OverlayPreviewState {
        makePreviewState(
            from: aspectFill(cameraImage, targetSize: overlayPreviewSize),
            mode: .camera,
            activeZoomScale: activeZoomScale
        )
    }

    private func makePreviewState(
        from image: CIImage,
        mode: OverlayPreviewState.Mode,
        activeZoomScale: CGFloat
    ) -> OverlayPreviewState {
        return OverlayPreviewState(
            mode: mode,
            image: makeNSImage(from: image, size: overlayPreviewSize),
            activeZoomScale: activeZoomScale
        )
    }

    private func makeZoomedImage(from image: CIImage, outputSize: CGSize, zoomSnapshot: ZoomSnapshot) -> CIImage {
        let extent = image.extent
        let cropWidth = extent.width / zoomSnapshot.scale
        let cropHeight = extent.height / zoomSnapshot.scale

        let centerX = extent.minX + extent.width * zoomSnapshot.center.x
        let centerY = extent.minY + extent.height * zoomSnapshot.center.y

        let originX = max(extent.minX, min(centerX - cropWidth / 2, extent.maxX - cropWidth))
        let originY = max(extent.minY, min(centerY - cropHeight / 2, extent.maxY - cropHeight))
        let cropRect = CGRect(x: originX, y: originY, width: cropWidth, height: cropHeight)

        let scaleX = outputSize.width / cropRect.width
        let scaleY = outputSize.height / cropRect.height
        let transformed = image
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        return transformed.cropped(to: CGRect(origin: .zero, size: outputSize))
    }

    private func drawOverlay(
        image: CIImage,
        in context: CGContext,
        rect: CGRect,
        layout: CameraLayoutState
    ) {
        let cgRect = CGRect(origin: .zero, size: rect.size)
        let cropped = aspectFill(image, targetSize: rect.size)

        guard let cgImage = ciContext.createCGImage(cropped, from: cgRect) else { return }

        let shadowRect = rect.insetBy(dx: -6, dy: -6)
        context.setFillColor(NSColor.black.withAlphaComponent(0.16).cgColor)
        context.fillEllipse(in: shadowRect.offsetBy(dx: 0, dy: -2))

        let path = CGPath(
            roundedRect: rect,
            cornerWidth: CameraBubbleGeometry.cornerRadius,
            cornerHeight: CameraBubbleGeometry.cornerRadius,
            transform: nil
        )
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.draw(cgImage, in: rect)
        context.restoreGState()

        if layout.showsBorder {
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            context.setLineWidth(2)
            context.addPath(path)
            context.strokePath()
        }
    }

    private func makeBubbleContentImage(
        cameraImage: CIImage?,
        includeCamera: Bool
    ) -> CIImage? {
        guard includeCamera, let cameraImage else {
            return nil
        }

        return cameraImage
    }

    private func aspectFill(_ image: CIImage, targetSize: CGSize) -> CIImage {
        let scale = max(targetSize.width / image.extent.width, targetSize.height / image.extent.height)
        let transformed = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let centeredX = max(0, (transformed.extent.width - targetSize.width) / 2)
        let centeredY = max(0, (transformed.extent.height - targetSize.height) / 2)

        return transformed
            .cropped(to: CGRect(x: centeredX, y: centeredY, width: targetSize.width, height: targetSize.height))
            .transformed(by: CGAffineTransform(translationX: -centeredX, y: -centeredY))
    }

    private func makeNSImage(from image: CIImage, size: CGSize) -> NSImage? {
        guard let cgImage = ciContext.createCGImage(image, from: CGRect(origin: .zero, size: size)) else {
            return nil
        }

        let image = NSImage(cgImage: cgImage, size: size)
        image.size = size
        return image
    }

    private func drawClickPulse(_ pulse: ClickPulseSnapshot, in context: CGContext, outputSize: CGSize) {
        let center = CGPoint(x: pulse.point.x * outputSize.width, y: pulse.point.y * outputSize.height)
        let maxRadius: CGFloat = 72
        let radius = maxRadius * pulse.progress
        let alpha = max(0, 0.35 * (1 - pulse.progress))

        context.setStrokeColor(NSColor.white.withAlphaComponent(alpha).cgColor)
        context.setLineWidth(4)
        context.strokeEllipse(in: CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
    }

}
