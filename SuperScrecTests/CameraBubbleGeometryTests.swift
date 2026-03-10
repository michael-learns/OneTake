import XCTest
@testable import SuperScrec

final class CameraBubbleGeometryTests: XCTestCase {
    func testBubbleRectPlacesBottomRightBubbleInsideContainer() {
        let rect = CameraBubbleGeometry.bubbleRect(
            in: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            layout: .default
        )

        XCTAssertGreaterThan(rect.minX, 0)
        XCTAssertGreaterThan(rect.minY, 0)
        XCTAssertEqual(rect.width / rect.height, CameraBubbleGeometry.aspectRatio, accuracy: 0.01)
    }

    func testNormalizedOriginRoundTripsThroughBubbleRect() {
        let layout = CameraLayoutState(
            origin: CGPoint(x: 0.37, y: 0.61),
            size: .medium,
            showsBorder: true
        )
        let container = CGRect(x: 100, y: 100, width: 1000, height: 600)
        let rect = CameraBubbleGeometry.bubbleRect(in: container, layout: layout)

        XCTAssertEqual(
            CameraBubbleGeometry.normalizedOrigin(forBubbleRect: rect, in: container, layout: layout).x,
            layout.origin.x,
            accuracy: 0.01
        )
        XCTAssertEqual(
            CameraBubbleGeometry.normalizedOrigin(forBubbleRect: rect, in: container, layout: layout).y,
            layout.origin.y,
            accuracy: 0.01
        )
    }

    func testScreenTranslationMovesOriginFreelyAndClamps() {
        let layout = CameraLayoutState.default
        let movedLeft = CameraBubbleGeometry.originByApplyingScreenTranslation(
            CGSize(width: -2_000, height: 0),
            from: layout.origin,
            in: CGSize(width: 1280, height: 720),
            layout: layout
        )
        XCTAssertEqual(movedLeft.x, 0, accuracy: 0.001)
        XCTAssertEqual(movedLeft.y, 0, accuracy: 0.001)

        let movedUp = CameraBubbleGeometry.originByApplyingScreenTranslation(
            CGSize(width: 0, height: 2_000),
            from: layout.origin,
            in: CGSize(width: 1280, height: 720),
            layout: layout
        )
        XCTAssertEqual(movedUp.x, 1, accuracy: 0.001)
        XCTAssertEqual(movedUp.y, 1, accuracy: 0.001)
    }

    func testPreviewTranslationInvertsVerticalDirection() {
        let layout = CameraLayoutState(
            origin: CGPoint(x: 0.5, y: 0.5),
            size: .medium,
            showsBorder: true
        )

        let moved = CameraBubbleGeometry.originByApplyingPreviewTranslation(
            CGSize(width: 120, height: 80),
            from: layout.origin,
            in: CGSize(width: 1280, height: 720),
            layout: layout
        )

        XCTAssertGreaterThan(moved.x, layout.origin.x)
        XCTAssertLessThan(moved.y, layout.origin.y)
    }

    func testNormalizedOriginClampsOutOfBoundsBubbleRect() {
        let layout = CameraLayoutState(
            origin: CGPoint(x: 0.2, y: 0.8),
            size: .large,
            showsBorder: false
        )
        let container = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let rect = CGRect(x: -400, y: 2_000, width: 384, height: 216)

        XCTAssertEqual(
            CameraBubbleGeometry.normalizedOrigin(forBubbleRect: rect, in: container, layout: layout),
            CGPoint(x: 0, y: 1)
        )
    }
}
