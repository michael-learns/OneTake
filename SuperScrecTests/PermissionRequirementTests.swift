import XCTest
@testable import SuperScrec

final class PermissionRequirementTests: XCTestCase {
    func testBlockingKindsIncludeScreenAndEnabledInputs() {
        let state = CapturePermissionState(
            screenRecording: .denied,
            camera: .denied,
            microphone: .authorized,
            accessibility: .authorized
        )

        let blockers = PermissionRequirementBuilder.blockingKinds(
            permissionState: state,
            cameraEnabled: true,
            microphoneEnabled: false,
            zoomHotkeyMode: .combo
        )

        XCTAssertEqual(blockers, [.screenRecording, .camera])
    }

    func testAccessibilityIsRequiredForModifierZoomButDoesNotBlockRecording() throws {
        let state = CapturePermissionState(
            screenRecording: .authorized,
            camera: .authorized,
            microphone: .authorized,
            accessibility: .denied
        )

        let rows = PermissionRequirementBuilder.rows(
            permissionState: state,
            cameraEnabled: false,
            microphoneEnabled: false,
            zoomHotkeyMode: .modifierOnly
        )

        let accessibilityRow = try XCTUnwrap(rows.first(where: { $0.kind == .accessibility }))
        XCTAssertTrue(accessibilityRow.isRequiredForCurrentTask)
        XCTAssertFalse(accessibilityRow.blocksRecording)
    }

    func testDisabledOptionalInputsDoNotBlockRecording() {
        let state = CapturePermissionState(
            screenRecording: .authorized,
            camera: .denied,
            microphone: .denied,
            accessibility: .notDetermined
        )

        let blockers = PermissionRequirementBuilder.blockingKinds(
            permissionState: state,
            cameraEnabled: false,
            microphoneEnabled: false,
            zoomHotkeyMode: .combo
        )

        XCTAssertTrue(blockers.isEmpty)
    }
}
