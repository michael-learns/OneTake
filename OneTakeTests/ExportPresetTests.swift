import AVFoundation
import CoreGraphics
import ScreenCaptureKit
import VideoToolbox
import XCTest
@testable import OneTake

final class ExportPresetTests: XCTestCase {
    func testStandardPresetUsesHEVCForSmallerFiles() {
        XCTAssertEqual(ExportPreset.standard1080p.codec, .hevc)
        XCTAssertEqual(ExportPreset.high1440p.codec, .hevc)
        XCTAssertEqual(ExportPreset.high4K.codec, .hevc)
    }

    func test1080PresetFitsSourceWithoutUpscaling() {
        let output = ExportPreset.standard1080p.outputSize(for: CGSize(width: 5120, height: 2880))
        XCTAssertEqual(output, CGSize(width: 1920, height: 1080))
    }

    func testWindowCaptureKeepsAspectRatio() {
        let output = ExportPreset.high1440p.outputSize(for: CGSize(width: 1512, height: 982))
        XCTAssertEqual(output.width / output.height, 1512 / 982, accuracy: 0.02)
    }

    func testOutputSizeFallsBackToPresetCanvasForInvalidSourceSize() {
        XCTAssertEqual(
            ExportPreset.high4K.outputSize(for: .zero),
            ExportPreset.high4K.maxCanvasSize
        )
    }

    func testOutputSizeRoundsScaledDimensionsDownToEvenNumbers() {
        let output = ExportPreset.high1440p.outputSize(for: CGSize(width: 3001, height: 2001))

        XCTAssertEqual(output.width.truncatingRemainder(dividingBy: 2), 0)
        XCTAssertEqual(output.height.truncatingRemainder(dividingBy: 2), 0)
        XCTAssertLessThanOrEqual(output.width, ExportPreset.high1440p.maxCanvasSize.width)
        XCTAssertLessThanOrEqual(output.height, ExportPreset.high1440p.maxCanvasSize.height)
    }

    func testEffectiveFPSDoesNotExceedSourceFPS() {
        XCTAssertEqual(ExportPreset.high4K.effectiveFPS(for: 24), 24)
        XCTAssertEqual(ExportPreset.standard1080p.effectiveFPS(for: 120), 30)
    }

    func testAverageBitRateScalesDownForSmallerWindowCaptures() {
        let fullFrameBitRate = ExportPreset.high1440p.averageBitRate(for: CGSize(width: 2560, height: 1440))
        let windowBitRate = ExportPreset.high1440p.averageBitRate(for: CGSize(width: 1512, height: 982))

        XCTAssertEqual(fullFrameBitRate, 24_000_000)
        XCTAssertLessThan(windowBitRate, fullFrameBitRate)
        XCTAssertGreaterThanOrEqual(windowBitRate, 10_000_000)
    }

    func testAverageBitRateRespectsPresetQualityFloorForSmallCaptures() {
        XCTAssertEqual(
            ExportPreset.standard1080p.averageBitRate(for: CGSize(width: 640, height: 360)),
            6_000_000
        )
        XCTAssertEqual(
            ExportPreset.high4K.averageBitRate(for: CGSize(width: 640, height: 360)),
            14_000_000
        )
    }

    func testOptimizedAverageBitRateTargetsSmallerDeliveryFiles() {
        let captureBitRate = ExportPreset.high4K.averageBitRate(for: CGSize(width: 3840, height: 2160))
        let optimizedBitRate = ExportPreset.high4K.optimizedAverageBitRate(for: CGSize(width: 3840, height: 2160))

        XCTAssertEqual(optimizedBitRate, 24_000_000)
        XCTAssertLessThan(optimizedBitRate, captureBitRate)
    }

    func testCompressionPropertiesMatchPresetTargets() {
        let properties = ExportPreset.standard1080p.compressionProperties(
            for: CGSize(width: 1920, height: 1080),
            sourceFPS: 60
        )

        XCTAssertEqual(properties[AVVideoProfileLevelKey] as? String, kVTProfileLevel_HEVC_Main_AutoLevel as String)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_AverageBitRate as String] as? Int, 12_000_000)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_ExpectedFrameRate as String] as? Int, 30)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_MaxKeyFrameInterval as String] as? Int, 60)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_AllowFrameReordering as String] as? Bool, false)
    }

    func testOptimizedCompressionPropertiesEnableFrameReordering() {
        let properties = ExportPreset.high1440p.optimizedCompressionProperties(
            for: CGSize(width: 2560, height: 1440),
            sourceFPS: 60
        )

        XCTAssertEqual(properties[kVTCompressionPropertyKey_AverageBitRate as String] as? Int, 14_000_000)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_AllowFrameReordering as String] as? Bool, true)
    }

    func testOptimizationDecisionRequiresMeaningfulSavings() {
        XCTAssertFalse(
            RecordingOptimizationDecision.shouldReplace(
                originalFileSize: 60 * 1_024 * 1_024,
                optimizedFileSize: 56 * 1_024 * 1_024
            )
        )
        XCTAssertTrue(
            RecordingOptimizationDecision.shouldReplace(
                originalFileSize: 60 * 1_024 * 1_024,
                optimizedFileSize: 48 * 1_024 * 1_024
            )
        )
    }

    func testWindowPixelSizeUsesDisplayScaleFactor() {
        let windowPixelSize = CaptureGeometryResolver.pixelSize(
            for: CGRect(x: 100, y: 100, width: 1512, height: 982),
            displays: [
                CaptureGeometryResolver.DisplayGeometry(
                    frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                    pixelSize: CGSize(width: 3024, height: 1964)
                )
            ]
        )

        XCTAssertEqual(windowPixelSize, CGSize(width: 3024, height: 1964))
    }

    func testWindowPixelSizeUsesDisplayWithLargestIntersection() {
        let windowPixelSize = CaptureGeometryResolver.pixelSize(
            for: CGRect(x: 900, y: 100, width: 900, height: 700),
            displays: [
                CaptureGeometryResolver.DisplayGeometry(
                    frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                    pixelSize: CGSize(width: 3024, height: 1964)
                ),
                CaptureGeometryResolver.DisplayGeometry(
                    frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080),
                    pixelSize: CGSize(width: 1920, height: 1080)
                )
            ]
        )

        XCTAssertEqual(windowPixelSize, CGSize(width: 1800, height: 1400))
    }

    func testWindowStreamConfigurationPrefersSharpNativeContent() {
        let configuration = SCStreamConfiguration()
        configuration.scalesToFit = true

        ScreenCaptureVideoConfiguration.applyDetailPreservingSettings(
            to: configuration,
            captureTargetKind: .window
        )

        XCTAssertFalse(configuration.scalesToFit)

        if #available(macOS 14.0, *) {
            XCTAssertEqual(configuration.captureResolution, .best)
            XCTAssertTrue(configuration.preservesAspectRatio)
            XCTAssertTrue(configuration.ignoreShadowsSingleWindow)
        }
    }

    func testDisplayStreamConfigurationKeepsBestResolutionWithoutChangingFitBehavior() {
        let configuration = SCStreamConfiguration()
        configuration.scalesToFit = true

        ScreenCaptureVideoConfiguration.applyDetailPreservingSettings(
            to: configuration,
            captureTargetKind: .display
        )

        XCTAssertTrue(configuration.scalesToFit)

        if #available(macOS 14.0, *) {
            XCTAssertEqual(configuration.captureResolution, .best)
            XCTAssertTrue(configuration.preservesAspectRatio)
        }
    }
}
