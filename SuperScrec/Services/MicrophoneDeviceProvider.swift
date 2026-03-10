import AVFoundation
import Foundation

struct MicrophoneDeviceProvider {
    private let fetch: () -> [MicrophoneDeviceOption]

    init(fetch: @escaping () -> [MicrophoneDeviceOption] = MicrophoneDeviceProvider.defaultFetch) {
        self.fetch = fetch
    }

    func availableMicrophones() -> [MicrophoneDeviceOption] {
        fetch()
    }

    private static func defaultFetch() -> [MicrophoneDeviceOption] {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )

        let devices = discoverySession.devices
            .sorted { $0.localizedName.localizedCaseInsensitiveCompare($1.localizedName) == .orderedAscending }
            .map {
                MicrophoneDeviceOption(
                    id: $0.uniqueID,
                    name: $0.localizedName,
                    isSystemDefault: false
                )
            }

        return [
            MicrophoneDeviceOption(
                id: MicrophoneDeviceOption.systemDefaultID,
                name: "System Default",
                isSystemDefault: true
            )
        ] + devices
    }
}
