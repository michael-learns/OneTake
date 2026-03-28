import Foundation

enum SystemAudioCaptureMode: String, CaseIterable, Codable, Identifiable {
    case selectedSource
    case wholeMac

    var id: String { rawValue }

    var title: String {
        switch self {
        case .selectedSource:
            return "Selected source"
        case .wholeMac:
            return "Whole Mac"
        }
    }

    var summary: String {
        switch self {
        case .selectedSource:
            return "Capture audio from the selected display or app."
        case .wholeMac:
            return "Capture all Mac audio, even when recording a single window."
        }
    }
}

enum SystemAudioCaptureModeStore {
    private static let userDefaultsKey = "OneTake.systemAudioCaptureMode"
    private static let legacyUserDefaultsKey = "SuperScrec.systemAudioCaptureMode"

    static func load() -> SystemAudioCaptureMode {
        for key in [userDefaultsKey, legacyUserDefaultsKey] {
            guard let rawValue = UserDefaults.standard.string(forKey: key),
                  let mode = SystemAudioCaptureMode(rawValue: rawValue)
            else {
                continue
            }

            return mode
        }

        return .selectedSource
    }

    static func save(_ mode: SystemAudioCaptureMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: userDefaultsKey)
    }
}
