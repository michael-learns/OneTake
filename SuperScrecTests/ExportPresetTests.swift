import AVFoundation
import VideoToolbox
import XCTest
@testable import SuperScrec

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

        XCTAssertEqual(fullFrameBitRate, 3_500_000)
        XCTAssertLessThan(windowBitRate, fullFrameBitRate)
        XCTAssertGreaterThan(windowBitRate, 1_000_000)
    }

    func testCompressionPropertiesMatchPresetTargets() {
        let properties = ExportPreset.standard1080p.compressionProperties(
            for: CGSize(width: 1920, height: 1080),
            sourceFPS: 60
        )

        XCTAssertEqual(properties[AVVideoProfileLevelKey] as? String, kVTProfileLevel_HEVC_Main_AutoLevel as String)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_AverageBitRate as String] as? Int, 1_400_000)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_ExpectedFrameRate as String] as? Int, 30)
        XCTAssertEqual(properties[kVTCompressionPropertyKey_MaxKeyFrameInterval as String] as? Int, 60)
    }
}
