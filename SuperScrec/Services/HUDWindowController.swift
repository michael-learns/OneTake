import AppKit
import SwiftUI

@MainActor
final class HUDWindowController: NSObject, NSWindowDelegate {
    var onFrameChanged: ((CGRect) -> Void)?

    private var panel: NSPanel?
    private var suppressFrameNotifications = false

    func show(with appState: AppState) {
        if panel == nil {
            let contentView = FloatingHUDView()
                .environmentObject(appState)
            let hostingController = NSHostingController(rootView: contentView)

            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 202),
                styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.isMovableByWindowBackground = false
            panel.contentViewController = hostingController
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            self.panel = panel
        }

        update(with: appState)
        panel?.orderFrontRegardless()
    }

    func update(with appState: AppState) {
        guard let panel, let frame = appState.presenterBubbleFrame else { return }
        let alignedFrame = CameraBubbleGeometry.pixelAligned(frame)
        guard panel.frame != alignedFrame else { return }

        suppressFrameNotifications = true
        panel.setFrame(alignedFrame, display: true)
        suppressFrameNotifications = false
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func windowDidMove(_ notification: Notification) {
        guard suppressFrameNotifications == false,
              let panel
        else {
            return
        }
        onFrameChanged?(panel.frame)
    }
}
