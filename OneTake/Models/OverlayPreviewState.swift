import AppKit
import Foundation

struct OverlayPreviewState: Equatable {
    enum Mode: String {
        case empty
        case camera
        case zoom
    }

    let mode: Mode
    let image: NSImage?
    let activeZoomScale: CGFloat

    static let empty = OverlayPreviewState(
        mode: .empty,
        image: nil,
        activeZoomScale: 1
    )
}
