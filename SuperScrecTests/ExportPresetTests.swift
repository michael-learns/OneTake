import XCTest
@testable import SuperScrec

final class ExportPresetTests: XCTestCase {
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
}
