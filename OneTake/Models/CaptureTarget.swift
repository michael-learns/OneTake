import CoreGraphics
import Foundation

struct CaptureTarget: Identifiable, Hashable {
    enum Kind: String {
        case display
        case window
    }

    let id: String
    let kind: Kind
    let name: String
    let detail: String
    let frame: CGRect
    let pixelSize: CGSize

    var title: String {
        "\(kind == .display ? "Display" : "Window"): \(name)"
    }
}
