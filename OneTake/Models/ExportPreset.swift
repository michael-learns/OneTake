import AVFoundation
import CoreGraphics
import Foundation
import VideoToolbox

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

    var profileLevel: String {
        switch self {
        case .h264:
            return AVVideoProfileLevelH264HighAutoLevel
        case .hevc:
            return kVTProfileLevel_HEVC_Main_AutoLevel as String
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
        case .standard1080p, .high1440p, .high4K:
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

    private var referenceAverageBitRate: Int {
        switch self {
        case .standard1080p:
            return 12_000_000
        case .high1440p:
            return 24_000_000
        case .high4K:
            return 40_000_000
        }
    }

    private var minimumAverageBitRate: Int {
        switch self {
        case .standard1080p:
            return 6_000_000
        case .high1440p:
            return 10_000_000
        case .high4K:
            return 14_000_000
        }
    }

    private var optimizedReferenceAverageBitRate: Int {
        switch self {
        case .standard1080p:
            return 8_000_000
        case .high1440p:
            return 14_000_000
        case .high4K:
            return 24_000_000
        }
    }

    private var optimizedMinimumAverageBitRate: Int {
        switch self {
        case .standard1080p:
            return 4_000_000
        case .high1440p:
            return 7_000_000
        case .high4K:
            return 12_000_000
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

    func averageBitRate(for sourceSize: CGSize, sourceFPS: Int = 60) -> Int {
        let outputSize = outputSize(for: sourceSize)
        let outputPixelCount = max(outputSize.width * outputSize.height, 1)
        let presetPixelCount = max(maxCanvasSize.width * maxCanvasSize.height, 1)
        let resolutionScale = outputPixelCount / presetPixelCount
        let frameRateScale = CGFloat(effectiveFPS(for: sourceFPS)) / CGFloat(preferredFPS)
        let scaledBitRate = CGFloat(referenceAverageBitRate) * resolutionScale * frameRateScale
        return max(Int(scaledBitRate.rounded()), minimumAverageBitRate)
    }

    func compressionProperties(for sourceSize: CGSize, sourceFPS: Int = 60) -> [String: Any] {
        let effectiveFrameRate = effectiveFPS(for: sourceFPS)
        var properties: [String: Any] = [
            AVVideoProfileLevelKey: codec.profileLevel,
            kVTCompressionPropertyKey_AverageBitRate as String: averageBitRate(for: sourceSize, sourceFPS: sourceFPS),
            kVTCompressionPropertyKey_ExpectedFrameRate as String: effectiveFrameRate,
            kVTCompressionPropertyKey_MaxKeyFrameInterval as String: max(effectiveFrameRate * 2, 30),
            kVTCompressionPropertyKey_AllowFrameReordering as String: false,
            kVTCompressionPropertyKey_RealTime as String: true
        ]

        if codec == .h264 {
            properties[AVVideoH264EntropyModeKey] = AVVideoH264EntropyModeCABAC
        }

        return properties
    }

    func optimizedAverageBitRate(for sourceSize: CGSize, sourceFPS: Int = 60) -> Int {
        let outputSize = outputSize(for: sourceSize)
        let outputPixelCount = max(outputSize.width * outputSize.height, 1)
        let presetPixelCount = max(maxCanvasSize.width * maxCanvasSize.height, 1)
        let resolutionScale = outputPixelCount / presetPixelCount
        let frameRateScale = CGFloat(effectiveFPS(for: sourceFPS)) / CGFloat(preferredFPS)
        let scaledBitRate = CGFloat(optimizedReferenceAverageBitRate) * resolutionScale * frameRateScale
        return max(Int(scaledBitRate.rounded()), optimizedMinimumAverageBitRate)
    }

    func optimizedCompressionProperties(for sourceSize: CGSize, sourceFPS: Int = 60) -> [String: Any] {
        let effectiveFrameRate = effectiveFPS(for: sourceFPS)
        var properties: [String: Any] = [
            AVVideoProfileLevelKey: codec.profileLevel,
            kVTCompressionPropertyKey_AverageBitRate as String: optimizedAverageBitRate(for: sourceSize, sourceFPS: sourceFPS),
            kVTCompressionPropertyKey_ExpectedFrameRate as String: effectiveFrameRate,
            kVTCompressionPropertyKey_MaxKeyFrameInterval as String: max(effectiveFrameRate * 2, 30),
            kVTCompressionPropertyKey_AllowFrameReordering as String: true
        ]

        if codec == .h264 {
            properties[AVVideoH264EntropyModeKey] = AVVideoH264EntropyModeCABAC
        }

        return properties
    }
}

extension ExportCodec: Equatable {}
