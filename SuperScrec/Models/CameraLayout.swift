import CoreGraphics
import Foundation

enum CameraCardSize: String, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        rawValue.capitalized
    }

    var widthFraction: CGFloat {
        switch self {
        case .small:
            return 0.18
        case .medium:
            return 0.24
        case .large:
            return 0.30
        }
    }
}

struct CameraBubbleGeometry {
    static let aspectRatio: CGFloat = 16 / 9
    static let cornerRadius: CGFloat = 28
    static let defaultOrigin = CGPoint(x: 1, y: 0)

    static func bubbleSize(in containerSize: CGSize, layout: CameraLayoutState) -> CGSize {
        let width = containerSize.width * layout.size.widthFraction
        let height = width / aspectRatio
        return CGSize(width: width, height: height)
    }

    static func margin(in containerSize: CGSize, marginFraction: CGFloat = 0.04) -> CGFloat {
        min(containerSize.width, containerSize.height) * marginFraction
    }

    static func availableTravel(in containerSize: CGSize, layout: CameraLayoutState, marginFraction: CGFloat = 0.04) -> CGSize {
        let size = bubbleSize(in: containerSize, layout: layout)
        let safeMargin = margin(in: containerSize, marginFraction: marginFraction)
        return CGSize(
            width: max(0, containerSize.width - size.width - (safeMargin * 2)),
            height: max(0, containerSize.height - size.height - (safeMargin * 2))
        )
    }

    static func clampedOrigin(_ origin: CGPoint) -> CGPoint {
        CGPoint(
            x: origin.x.clamped(to: 0...1),
            y: origin.y.clamped(to: 0...1)
        )
    }

    static func bubbleRect(in containerRect: CGRect, layout: CameraLayoutState, marginFraction: CGFloat = 0.04) -> CGRect {
        let size = bubbleSize(in: containerRect.size, layout: layout)
        let safeMargin = margin(in: containerRect.size, marginFraction: marginFraction)
        let travel = availableTravel(in: containerRect.size, layout: layout, marginFraction: marginFraction)
        let normalizedOrigin = clampedOrigin(layout.origin)
        let origin = CGPoint(
            x: containerRect.minX + safeMargin + (travel.width * normalizedOrigin.x),
            y: containerRect.minY + safeMargin + (travel.height * normalizedOrigin.y)
        )

        return pixelAligned(CGRect(origin: origin, size: size))
    }

    static func normalizedOrigin(
        forBubbleRect bubbleRect: CGRect,
        in containerRect: CGRect,
        layout: CameraLayoutState,
        marginFraction: CGFloat = 0.04
    ) -> CGPoint {
        let safeMargin = margin(in: containerRect.size, marginFraction: marginFraction)
        let travel = availableTravel(in: containerRect.size, layout: layout, marginFraction: marginFraction)

        let x: CGFloat
        if travel.width > 0 {
            x = (bubbleRect.minX - containerRect.minX - safeMargin) / travel.width
        } else {
            x = defaultOrigin.x
        }

        let y: CGFloat
        if travel.height > 0 {
            y = (bubbleRect.minY - containerRect.minY - safeMargin) / travel.height
        } else {
            y = defaultOrigin.y
        }

        return clampedOrigin(CGPoint(x: x, y: y))
    }

    static func originByApplyingScreenTranslation(
        _ translation: CGSize,
        from origin: CGPoint,
        in containerSize: CGSize,
        layout: CameraLayoutState,
        marginFraction: CGFloat = 0.04
    ) -> CGPoint {
        let travel = availableTravel(in: containerSize, layout: layout, marginFraction: marginFraction)
        let deltaX = travel.width > 0 ? translation.width / travel.width : 0
        let deltaY = travel.height > 0 ? translation.height / travel.height : 0

        return clampedOrigin(CGPoint(x: origin.x + deltaX, y: origin.y + deltaY))
    }

    static func originByApplyingPreviewTranslation(
        _ translation: CGSize,
        from origin: CGPoint,
        in containerSize: CGSize,
        layout: CameraLayoutState,
        marginFraction: CGFloat = 0.04
    ) -> CGPoint {
        let travel = availableTravel(in: containerSize, layout: layout, marginFraction: marginFraction)
        let deltaX = travel.width > 0 ? translation.width / travel.width : 0
        let deltaY = travel.height > 0 ? translation.height / travel.height : 0

        return clampedOrigin(CGPoint(x: origin.x + deltaX, y: origin.y - deltaY))
    }

    static func pixelAligned(_ rect: CGRect) -> CGRect {
        CGRect(
            x: rect.origin.x.rounded(),
            y: rect.origin.y.rounded(),
            width: rect.size.width.rounded(),
            height: rect.size.height.rounded()
        )
    }
}

struct CameraLayoutState: Equatable {
    var origin: CGPoint
    var size: CameraCardSize
    var showsBorder: Bool

    static let `default` = CameraLayoutState(
        origin: CameraBubbleGeometry.defaultOrigin,
        size: .medium,
        showsBorder: true
    )
}
