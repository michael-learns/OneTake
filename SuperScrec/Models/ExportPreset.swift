import AVFoundation
import CoreGraphics
import Foundation

enum ExportCodec {
    case h264
    case hevc

    var avCodec: AVVideoCodecType {
        switch self {
        case .h264:
            return .h264
        case .hevc:
            return .hevc
        }
    }
}

enum ExportPreset: String, CaseIterable, Identifiable {
    case standard1080p
    case high1440p
    case high4K

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard1080p:
            return "1080p Standard"
        case .high1440p:
            return "1440p High"
        case .high4K:
            return "4K High"
        }
    }

    var codec: ExportCodec {
        switch self {
        case .standard1080p, .high1440p:
            return .h264
        case .high4K:
            return .hevc
        }
    }

    var preferredFPS: Int {
        switch self {
        case .standard1080p:
            return 30
        case .high1440p:
            return 60
        case .high4K:
            return 60
        }
    }

    var maxCanvasSize: CGSize {
        switch self {
        case .standard1080p:
            return CGSize(width: 1920, height: 1080)
        case .high1440p:
            return CGSize(width: 2560, height: 1440)
        case .high4K:
            return CGSize(width: 3840, height: 2160)
        }
    }

    var averageBitRate: Int {
        switch self {
        case .standard1080p:
            return 10_000_000
        case .high1440p:
            return 18_000_000
        case .high4K:
            return 32_000_000
        }
    }

    var fileType: AVFileType {
        .mp4
    }

    func isSupportedOnCurrentHardware() -> Bool {
        if codec == .hevc {
            return ProcessInfo.processInfo.isOperatingSystemAtLeast(
                OperatingSystemVersion(majorVersion: 13, minorVersion: 0, patchVersion: 0)
            )
        }
        return true
    }

    func outputSize(for sourceSize: CGSize) -> CGSize {
        guard sourceSize.width > 0, sourceSize.height > 0 else {
            return maxCanvasSize
        }

        let widthScale = maxCanvasSize.width / sourceSize.width
        let heightScale = maxCanvasSize.height / sourceSize.height
        let scale = min(widthScale, heightScale, 1)
        let scaled = CGSize(width: floor(sourceSize.width * scale), height: floor(sourceSize.height * scale))
        return CGSize(
            width: max(2, scaled.width.rounded(.down).truncatingRemainder(dividingBy: 2) == 0 ? scaled.width : scaled.width - 1),
            height: max(2, scaled.height.rounded(.down).truncatingRemainder(dividingBy: 2) == 0 ? scaled.height : scaled.height - 1)
        )
    }

    func effectiveFPS(for sourceFPS: Int = 60) -> Int {
        min(preferredFPS, sourceFPS)
    }
}

extension ExportCodec: Equatable {}
