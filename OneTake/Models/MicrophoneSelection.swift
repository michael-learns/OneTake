import Foundation

struct MicrophoneDeviceOption: Identifiable, Equatable {
    static let systemDefaultID = "system-default"

    let id: String
    let name: String
    let isSystemDefault: Bool
}

enum MicrophoneSelection: Codable, Equatable {
    case systemDefault
    case device(id: String)

    var id: String {
        switch self {
        case .systemDefault:
            return MicrophoneDeviceOption.systemDefaultID
        case let .device(id):
            return id
        }
    }

    init(id: String) {
        if id == MicrophoneDeviceOption.systemDefaultID {
            self = .systemDefault
        } else {
            self = .device(id: id)
        }
    }
}

enum MicrophoneSelectionStore {
    private static let userDefaultsKey = "OneTake.microphoneSelection"
    private static let legacyUserDefaultsKey = "SuperScrec.microphoneSelection"

    static func load() -> MicrophoneSelection {
        for key in [userDefaultsKey, legacyUserDefaultsKey] {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let selection = try? JSONDecoder().decode(MicrophoneSelection.self, from: data)
            else {
                continue
            }

            return selection
        }

        return .systemDefault
    }

    static func save(_ selection: MicrophoneSelection) {
        guard let data = try? JSONEncoder().encode(selection) else { return }
        UserDefaults.standard.set(data, forKey: userDefaultsKey)
    }
}
