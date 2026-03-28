import XCTest
@testable import OneTake

final class PersistenceMigrationTests: XCTestCase {
    override func tearDown() {
        super.tearDown()
        let defaults = UserDefaults.standard
        let keys = [
            "OneTake.microphoneSelection",
            "SuperScrec.microphoneSelection",
            "OneTake.systemAudioCaptureMode",
            "SuperScrec.systemAudioCaptureMode",
            "OneTake.zoomHotkeyPreference",
            "SuperScrec.zoomHotkeyPreference"
        ]

        for key in keys {
            defaults.removeObject(forKey: key)
        }
    }

    func testMicrophoneSelectionLoadsLegacyValue() throws {
        let selection = MicrophoneSelection.device(id: "legacy-mic")
        let data = try XCTUnwrap(try? JSONEncoder().encode(selection))
        UserDefaults.standard.set(data, forKey: "SuperScrec.microphoneSelection")

        XCTAssertEqual(MicrophoneSelectionStore.load(), selection)
    }

    func testSystemAudioCaptureModeLoadsLegacyValue() {
        UserDefaults.standard.set(
            SystemAudioCaptureMode.wholeMac.rawValue,
            forKey: "SuperScrec.systemAudioCaptureMode"
        )

        XCTAssertEqual(SystemAudioCaptureModeStore.load(), .wholeMac)
    }

    func testZoomHotkeyPreferenceLoadsLegacyValue() throws {
        let preference = ZoomHotkeyPreference(
            mode: .modifierOnly,
            combo: .default,
            modifier: .function
        )
        let data = try XCTUnwrap(try? JSONEncoder().encode(preference))
        UserDefaults.standard.set(data, forKey: "SuperScrec.zoomHotkeyPreference")

        XCTAssertEqual(ZoomHotkeyPreferenceStore.load(), preference)
    }
}
