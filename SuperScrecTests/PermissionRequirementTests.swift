import CoreMedia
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

    func testRestartRequiredScreenRecordingStillBlocksRecording() throws {
        let state = CapturePermissionState(
            screenRecording: .restartRequired,
            camera: .authorized,
            microphone: .authorized,
            accessibility: .authorized
        )

        let rows = PermissionRequirementBuilder.rows(
            permissionState: state,
            cameraEnabled: false,
            microphoneEnabled: false,
            zoomHotkeyMode: .combo
        )

        let screenRecordingRow = try XCTUnwrap(rows.first(where: { $0.kind == .screenRecording }))
        XCTAssertTrue(screenRecordingRow.blocksRecording)
        XCTAssertEqual(screenRecordingRow.statusTitle, "Restart Required")
        XCTAssertEqual(screenRecordingRow.primaryActionTitle, "Quit SuperScrec")
        XCTAssertFalse(screenRecordingRow.showsRefreshAction)
    }

    func testDeniedScreenRecordingCanRequestAgain() throws {
        let state = CapturePermissionState(
            screenRecording: .denied,
            camera: .authorized,
            microphone: .authorized,
            accessibility: .authorized
        )

        let rows = PermissionRequirementBuilder.rows(
            permissionState: state,
            cameraEnabled: false,
            microphoneEnabled: false,
            zoomHotkeyMode: .combo
        )

        let screenRecordingRow = try XCTUnwrap(rows.first(where: { $0.kind == .screenRecording }))
        XCTAssertEqual(screenRecordingRow.primaryActionTitle, "Request Again")
    }

    func testDeniedAccessibilityCanRequestAgain() throws {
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
        XCTAssertEqual(accessibilityRow.primaryActionTitle, "Request Again")
    }

    func testRestartRequiredScreenRecordingIsTheOnlyBlockingKind() {
        let state = CapturePermissionState(
            screenRecording: .restartRequired,
            camera: .authorized,
            microphone: .authorized,
            accessibility: .authorized
        )

        let blockers = PermissionRequirementBuilder.blockingKinds(
            permissionState: state,
            cameraEnabled: false,
            microphoneEnabled: false,
            zoomHotkeyMode: .combo
        )

        XCTAssertEqual(blockers, [.screenRecording])
    }

    @MainActor
    func testAppStateDefaultsToRecordingSection() {
        let appState = AppState()

        XCTAssertEqual(appState.selectedAppSection, .recording)
    }

    @MainActor
    func testOpenSettingsRoutesToGeneralAndRequestsMainWindow() {
        let appState = AppState()
        var requestedSection: AppSection?

        appState.installMainWindowPresenter { section in
            requestedSection = section
        }
        appState.openSettings()

        XCTAssertEqual(appState.selectedAppSection, .general)
        XCTAssertEqual(requestedSection, .general)
    }

    @MainActor
    func testOpenPermissionCenterRoutesToPermissionsAndRequestsMainWindow() {
        let appState = AppState()
        var requestedSection: AppSection?

        appState.installMainWindowPresenter { section in
            requestedSection = section
        }
        appState.openPermissionCenter()

        XCTAssertEqual(appState.selectedAppSection, .permissions)
        XCTAssertEqual(requestedSection, .permissions)
    }

    @MainActor
    func testBlockedRecordingAttemptRoutesToPermissions() {
        let appState = AppState()
        var requestedSection: AppSection?

        appState.installMainWindowPresenter { section in
            requestedSection = section
        }
        appState.presentPermissionCenterForBlockedRecordingAttempt()

        XCTAssertEqual(appState.statusMessage, "Complete permissions before recording.")
        XCTAssertEqual(appState.selectedAppSection, .permissions)
        XCTAssertEqual(requestedSection, .permissions)
    }

    func testScreenRecordingRowMentionsSystemAudioWhenEnabled() throws {
        let state = CapturePermissionState(
            screenRecording: .authorized,
            camera: .authorized,
            microphone: .authorized,
            accessibility: .authorized
        )

        let rows = PermissionRequirementBuilder.rows(
            permissionState: state,
            cameraEnabled: false,
            microphoneEnabled: false,
            zoomHotkeyMode: .combo,
            systemAudioEnabled: true,
            systemAudioCaptureMode: .selectedSource
        )

        let screenRecordingRow = try XCTUnwrap(rows.first(where: { $0.kind == .screenRecording }))
        XCTAssertTrue(screenRecordingRow.description.contains("source-scoped system audio"))
        XCTAssertTrue(screenRecordingRow.description.contains("window app"))
    }

    func testReadyStatusMessageIncludesSystemAudioForWindowCapture() {
        let statusMessage = RecordingStatusMessageBuilder.readyStatusMessage(
            microphoneEnabled: false,
            microphoneLabel: "System Default",
            systemAudioEnabled: true,
            systemAudioCaptureMode: .selectedSource,
            captureTargetKind: .window
        )

        XCTAssertEqual(statusMessage, "Ready · App audio on")
    }

    func testScreenRecordingRowMentionsWholeMacAudioWhenEnabled() throws {
        let state = CapturePermissionState(
            screenRecording: .authorized,
            camera: .authorized,
            microphone: .authorized,
            accessibility: .authorized
        )

        let rows = PermissionRequirementBuilder.rows(
            permissionState: state,
            cameraEnabled: false,
            microphoneEnabled: false,
            zoomHotkeyMode: .combo,
            systemAudioEnabled: true,
            systemAudioCaptureMode: .wholeMac
        )

        let screenRecordingRow = try XCTUnwrap(rows.first(where: { $0.kind == .screenRecording }))
        XCTAssertTrue(screenRecordingRow.description.contains("whole-Mac system audio"))
    }

    func testReadyStatusMessageIncludesWholeMacAudioMode() {
        let statusMessage = RecordingStatusMessageBuilder.readyStatusMessage(
            microphoneEnabled: false,
            microphoneLabel: "System Default",
            systemAudioEnabled: true,
            systemAudioCaptureMode: .wholeMac,
            captureTargetKind: .window
        )

        XCTAssertEqual(statusMessage, "Ready · Mac audio on")
    }

    func testSystemAudioReadinessStartsAfterScreenFrame() {
        var readiness = SystemAudioReadinessState()
        readiness.reset(enabled: true, timeout: 3)

        let didStartMonitoring = readiness.noteScreenFrame(at: Date(timeIntervalSince1970: 100))

        XCTAssertTrue(didStartMonitoring)
        XCTAssertTrue(readiness.didObserveScreenFrame)
        XCTAssertNotNil(readiness.deadline)
        XCTAssertFalse(readiness.didReceiveSystemAudioSample)
    }

    func testSystemAudioSampleClearsReadinessFailure() {
        var readiness = SystemAudioReadinessState()
        readiness.reset(enabled: true, timeout: 3)
        _ = readiness.noteScreenFrame(at: Date(timeIntervalSince1970: 100))

        let didReceiveFirstSample = readiness.noteSystemAudioSample(
            timestamp: CMTime(value: 960, timescale: 48_000)
        )

        XCTAssertTrue(didReceiveFirstSample)
        XCTAssertTrue(readiness.didReceiveSystemAudioSample)
        XCTAssertEqual(readiness.firstSystemAudioSampleTimestamp, CMTime(value: 960, timescale: 48_000))
        XCTAssertNil(readiness.deadline)
        XCTAssertFalse(readiness.shouldFail(at: Date(timeIntervalSince1970: 200)))
    }

    func testMissingSystemAudioRequiresFailureAfterTimeout() {
        var readiness = SystemAudioReadinessState()
        readiness.reset(enabled: true, timeout: 3)
        _ = readiness.noteScreenFrame(at: Date(timeIntervalSince1970: 100))

        XCTAssertFalse(readiness.shouldFail(at: Date(timeIntervalSince1970: 102)))
        XCTAssertTrue(readiness.shouldFail(at: Date(timeIntervalSince1970: 103)))
    }

    func testMissingSystemAudioRequiresFailureWhenStoppingEarly() {
        var readiness = SystemAudioReadinessState()
        readiness.reset(enabled: true, timeout: 3)
        _ = readiness.noteScreenFrame(at: Date(timeIntervalSince1970: 100))

        XCTAssertTrue(readiness.shouldFailOnStop())
    }
}
