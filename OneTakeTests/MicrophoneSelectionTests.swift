import CoreGraphics
import XCTest
@testable import OneTake

final class MicrophoneSelectionTests: XCTestCase {
    override func tearDown() {
        super.tearDown()
        clearSelectionDefaults()
    }

    func testMicrophoneSelectionStoreDefaultsToSystemDefault() {
        clearSelectionDefaults()

        XCTAssertEqual(MicrophoneSelectionStore.load(), .systemDefault)
    }

    func testMicrophoneSelectionStoreRoundTripsConcreteDevice() {
        let selection = MicrophoneSelection.device(id: "usb-mic")

        MicrophoneSelectionStore.save(selection)

        XCTAssertEqual(MicrophoneSelectionStore.load(), selection)
    }

    @MainActor
    func testRefreshMicrophonesKeepsSavedConcreteSelectionWhenAvailable() {
        let appState = AppState(
            microphoneDeviceProvider: MicrophoneDeviceProvider {
                [
                    MicrophoneDeviceOption(id: MicrophoneDeviceOption.systemDefaultID, name: "System Default", isSystemDefault: true),
                    MicrophoneDeviceOption(id: "usb-mic", name: "USB Mic", isSystemDefault: false)
                ]
            }
        )
        appState.selectedMicrophoneSelection = .device(id: "usb-mic")

        appState.refreshMicrophones()

        XCTAssertEqual(appState.selectedMicrophoneSelection, .device(id: "usb-mic"))
        XCTAssertEqual(appState.availableMicrophones.count, 2)
    }

    @MainActor
    func testRefreshMicrophonesFallsBackToSystemDefaultWhenDeviceIsMissing() {
        let appState = AppState(
            microphoneDeviceProvider: MicrophoneDeviceProvider {
                [
                    MicrophoneDeviceOption(id: MicrophoneDeviceOption.systemDefaultID, name: "System Default", isSystemDefault: true)
                ]
            }
        )
        appState.selectedMicrophoneSelection = .device(id: "missing-mic")

        appState.refreshMicrophones()

        XCTAssertEqual(appState.selectedMicrophoneSelection, .systemDefault)
        XCTAssertEqual(appState.statusMessage, "Selected microphone unavailable. Falling back to System Default.")
    }

    @MainActor
    func testRecordingSessionConfigIncludesMicrophoneSelection() {
        let appState = AppState(
            microphoneDeviceProvider: MicrophoneDeviceProvider {
                [
                    MicrophoneDeviceOption(id: MicrophoneDeviceOption.systemDefaultID, name: "System Default", isSystemDefault: true),
                    MicrophoneDeviceOption(id: "usb-mic", name: "USB Mic", isSystemDefault: false)
                ]
            }
        )
        let target = CaptureTarget(
            id: "display-1",
            kind: .display,
            name: "Display 1",
            detail: "Main display",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            pixelSize: CGSize(width: 1920, height: 1080)
        )
        let destinationURL = URL(fileURLWithPath: "/tmp/test.mp4")
        appState.selectedMicrophoneSelection = .device(id: "usb-mic")

        let config = appState.makeRecordingSessionConfig(captureTarget: target, destinationURL: destinationURL)

        XCTAssertEqual(config.microphoneSelection, .device(id: "usb-mic"))
    }

    func testResolveMicrophoneReturnsNilForMissingConcreteDevice() {
        XCTAssertNil(MicrophoneCaptureService.resolveMicrophone(for: .device(id: "missing-mic")))
    }

    @MainActor
    func testRecordingSessionConfigIncludesSystemAudioCaptureMode() {
        let appState = AppState()
        let target = CaptureTarget(
            id: "window-1",
            kind: .window,
            name: "Window",
            detail: "Preview",
            frame: CGRect(x: 0, y: 0, width: 800, height: 600),
            pixelSize: CGSize(width: 800, height: 600)
        )
        let destinationURL = URL(fileURLWithPath: "/tmp/test-mode.mp4")
        appState.systemAudioCaptureMode = .wholeMac

        let config = appState.makeRecordingSessionConfig(captureTarget: target, destinationURL: destinationURL)

        XCTAssertEqual(config.systemAudioCaptureMode, .wholeMac)
    }

    private func clearSelectionDefaults() {
        let defaults = UserDefaults.standard
        let keys = [
            "OneTake.microphoneSelection",
            "SuperScrec.microphoneSelection",
            "OneTake.systemAudioCaptureMode",
            "SuperScrec.systemAudioCaptureMode"
        ]

        for key in keys {
            defaults.removeObject(forKey: key)
        }
    }
}
