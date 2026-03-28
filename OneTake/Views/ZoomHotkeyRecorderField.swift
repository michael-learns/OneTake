import AppKit
import Carbon
import SwiftUI

struct ZoomHotkeyRecorderField: NSViewRepresentable {
    let combo: ZoomHotkeyCombo
    let onCapture: (ZoomHotkeyCombo) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.onCapture = onCapture
        button.updateTitle(combo.displayString(style: .long))
        return button
    }

    func updateNSView(_ nsView: ShortcutRecorderButton, context: Context) {
        nsView.onCapture = onCapture
        if nsView.isRecording == false {
            nsView.updateTitle(combo.displayString(style: .long))
        }
    }
}

final class ShortcutRecorderButton: NSButton {
    var onCapture: ((ZoomHotkeyCombo) -> Void)?

    fileprivate private(set) var isRecording = false
    private var lastDisplayTitle = "Click to record"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        isBordered = true
        font = .systemFont(ofSize: 12, weight: .semibold)
        title = lastDisplayTitle
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
        title = "Press shortcut"
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == UInt16(kVK_Escape) {
            stopRecording()
            return
        }

        let modifiers = ShortcutDisplayFormatter.carbonModifiers(from: event.modifierFlags)
        let keyCode = UInt32(event.keyCode)
        guard modifiers != 0,
              ShortcutDisplayFormatter.isRecordableKeyCode(keyCode),
              let keyDisplay = ShortcutDisplayFormatter.keyDisplay(for: event)
        else {
            NSSound.beep()
            return
        }

        onCapture?(ZoomHotkeyCombo(
            keyCode: keyCode,
            modifiers: modifiers,
            keyDisplay: keyDisplay
        ))
        stopRecording()
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    fileprivate func updateTitle(_ title: String) {
        lastDisplayTitle = title
        if isRecording == false {
            self.title = title
        }
    }

    private func stopRecording() {
        isRecording = false
        title = lastDisplayTitle
    }
}
