import XCTest
@testable import SuperScrec

final class ZoomControllerTests: XCTestCase {
    func testZoomScaleRampsTowardSelectionWhileHeld() {
        let controller = ZoomController()
        controller.setFocusHeld(true)

        let first = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 400, y: 400),
            timestamp: 0
        )

        let second = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 400, y: 400),
            timestamp: 0.3
        )

        XCTAssertGreaterThan(second.scale, first.scale)
        XCTAssertLessThanOrEqual(second.scale, controller.selectedScale)
        XCTAssertTrue(second.isActive)
    }

    func testZoomBecomesActiveImmediatelyWhenFocusIsHeld() {
        let controller = ZoomController()
        controller.setFocusHeld(true)

        let snapshot = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 500, y: 500),
            timestamp: 0
        )

        XCTAssertTrue(snapshot.isActive)
    }

    func testZoomScaleReturnsTowardOneAfterRelease() {
        let controller = ZoomController()
        controller.setFocusHeld(true)
        _ = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 500, y: 500),
            timestamp: 0
        )
        let active = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 500, y: 500),
            timestamp: 0.4
        )

        controller.setFocusHeld(false)
        let released = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 500, y: 500),
            timestamp: 1.0
        )
        let settled = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 500, y: 500),
            timestamp: 2.0
        )

        XCTAssertLessThan(released.scale, active.scale)
        XCTAssertLessThan(settled.scale, 1.02)
        XCTAssertFalse(settled.isActive)
    }

    func testAdvanceZoomLevelWrapsBackToStart() {
        let controller = ZoomController()

        XCTAssertEqual(controller.advanceZoomLevel(), 2)
        XCTAssertEqual(controller.advanceZoomLevel(), 0)
        XCTAssertEqual(controller.selectedScale, 1.5)
    }

    func testClickPulseExpires() {
        let controller = ZoomController()
        controller.registerClick(at: CGPoint(x: 100, y: 100), timestamp: 0)

        let active = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 100, y: 100),
            timestamp: 0.1
        )
        XCTAssertNotNil(active.clickPulse)

        let expired = controller.snapshot(
            for: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mouseLocation: CGPoint(x: 100, y: 100),
            timestamp: 1.0
        )
        XCTAssertNil(expired.clickPulse)
    }
}
