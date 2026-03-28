import AppKit
import Foundation
import QuartzCore

struct ClickPulseSnapshot: Equatable {
    let point: CGPoint
    let progress: CGFloat
}

struct ZoomSnapshot: Equatable {
    let scale: CGFloat
    let center: CGPoint
    let clickPulse: ClickPulseSnapshot?
    let isActive: Bool
}

final class ZoomController: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var zoomLevels: [CGFloat] = [1.5, 2.0, 3.0]
    private(set) var selectedZoomIndex = 1
    private var currentScale: CGFloat = 1
    private var smoothedCenter = CGPoint(x: 0.5, y: 0.5)
    private var lastTimestamp: CFTimeInterval = CACurrentMediaTime()
    private var focusHeld = false
    private var latestClickPoint: CGPoint?
    private var latestClickTimestamp: CFTimeInterval?

    var selectedScale: CGFloat {
        lock.withLock {
            zoomLevels[selectedZoomIndex]
        }
    }

    func advanceZoomLevel() -> Int {
        lock.withLock {
            selectedZoomIndex = (selectedZoomIndex + 1) % zoomLevels.count
            return selectedZoomIndex
        }
    }

    func setFocusHeld(_ isHeld: Bool) {
        lock.withLock {
            focusHeld = isHeld
        }
    }

    func registerClick(at globalLocation: CGPoint, timestamp: CFTimeInterval = CACurrentMediaTime()) {
        lock.withLock {
            latestClickPoint = globalLocation
            latestClickTimestamp = timestamp
        }
    }

    func snapshot(
        for sourceFrame: CGRect,
        mouseLocation: CGPoint? = nil,
        timestamp: CFTimeInterval = CACurrentMediaTime()
    ) -> ZoomSnapshot {
        lock.withLock {
            let rawPoint = normalizedPoint(for: mouseLocation ?? NSEvent.mouseLocation, in: sourceFrame)
            if timestamp < lastTimestamp {
                lastTimestamp = timestamp
            }
            let delta = max(1.0 / 120.0, timestamp - lastTimestamp)
            lastTimestamp = timestamp

            let cursorAlpha = 1 - exp(-9 * delta)
            smoothedCenter.x += (rawPoint.x - smoothedCenter.x) * cursorAlpha
            smoothedCenter.y += (rawPoint.y - smoothedCenter.y) * cursorAlpha

            let targetScale = focusHeld ? zoomLevels[selectedZoomIndex] : 1
            let zoomAlpha = 1 - exp(-7 * delta)
            currentScale += (targetScale - currentScale) * zoomAlpha

            var pulse: ClickPulseSnapshot?
            if let latestClickTimestamp, let latestClickPoint {
                let age = max(0, timestamp - latestClickTimestamp)
                if age <= 0.6 {
                    pulse = ClickPulseSnapshot(
                        point: normalizedPoint(for: latestClickPoint, in: sourceFrame),
                        progress: CGFloat(age / 0.6)
                    )
                } else {
                    self.latestClickTimestamp = nil
                    self.latestClickPoint = nil
                }
            }

            return ZoomSnapshot(
                scale: currentScale,
                center: smoothedCenter,
                clickPulse: pulse,
                isActive: focusHeld || currentScale > 1.02
            )
        }
    }

    private func normalizedPoint(for point: CGPoint, in frame: CGRect) -> CGPoint {
        guard frame.width > 0, frame.height > 0 else {
            return CGPoint(x: 0.5, y: 0.5)
        }

        let normalizedX = ((point.x - frame.minX) / frame.width).clamped(to: 0...1)
        let normalizedY = ((point.y - frame.minY) / frame.height).clamped(to: 0...1)
        return CGPoint(x: normalizedX, y: normalizedY)
    }
}
