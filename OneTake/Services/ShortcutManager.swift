import Carbon
import Foundation

enum ShortcutAction: Int, CaseIterable {
    case startStop = 1
    case focus = 2
    case nextZoom = 3
    case toggleCamera = 4
    case toggleMicrophone = 5
}

struct ShortcutDefinition: Identifiable {
    let action: ShortcutAction
    let keyCode: UInt32
    let modifiers: UInt32
    let title: String
    let display: String

    var id: Int { action.rawValue }

    static let fixedDefaults: [ShortcutDefinition] = [
        ShortcutDefinition(action: .startStop, keyCode: 15, modifiers: UInt32(controlKey | optionKey | cmdKey), title: "Start / Stop", display: "Control + Option + Command + R"),
        ShortcutDefinition(action: .nextZoom, keyCode: 30, modifiers: UInt32(controlKey | optionKey | cmdKey), title: "Cycle Zoom", display: "Control + Option + Command + ]"),
        ShortcutDefinition(action: .toggleCamera, keyCode: 8, modifiers: UInt32(controlKey | optionKey | cmdKey), title: "Toggle Camera", display: "Control + Option + Command + C"),
        ShortcutDefinition(action: .toggleMicrophone, keyCode: 46, modifiers: UInt32(controlKey | optionKey | cmdKey), title: "Toggle Microphone", display: "Control + Option + Command + M")
    ]

    static func focusDefinition(display: String, combo: ZoomHotkeyCombo) -> ShortcutDefinition {
        ShortcutDefinition(
            action: .focus,
            keyCode: combo.keyCode,
            modifiers: combo.modifiers,
            title: "Hold Focus Zoom",
            display: display
        )
    }

    static func descriptions(zoomPreference: ZoomHotkeyPreference) -> [ShortcutDefinition] {
        let focusDefinition = ShortcutDefinition(
            action: .focus,
            keyCode: zoomPreference.combo.keyCode,
            modifiers: zoomPreference.combo.modifiers,
            title: "Hold Focus Zoom",
            display: zoomPreference.displayString(style: .long)
        )

        return [fixedDefaults[0], focusDefinition] + fixedDefaults.dropFirst()
    }
}

final class ShortcutManager {
    private var hotKeyRefs: [ShortcutAction: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?
    private var callback: ((ShortcutAction, Bool) -> Void)?

    func registerShortcuts(zoomCombo: ZoomHotkeyCombo?, callback: @escaping (ShortcutAction, Bool) -> Void) {
        self.callback = callback
        unregisterAll()

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]

        let result = InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, eventRef, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<ShortcutManager>.fromOpaque(userData).takeUnretainedValue()
                return manager.handle(event: eventRef)
            },
            eventTypes.count,
            &eventTypes,
            UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
            &eventHandler
        )

        guard result == noErr else { return }

        let definitions = ShortcutDefinition.fixedDefaults + (zoomCombo.map {
            [ShortcutDefinition.focusDefinition(display: $0.displayString(style: .long), combo: $0)]
        } ?? [])

        for definition in definitions {
            var ref: EventHotKeyRef?
            var hotKeyID = EventHotKeyID(signature: OSType(0x53534352), id: UInt32(definition.action.rawValue))
            RegisterEventHotKey(
                definition.keyCode,
                definition.modifiers,
                hotKeyID,
                GetEventDispatcherTarget(),
                0,
                &ref
            )
            if let ref {
                hotKeyRefs[definition.action] = ref
            }
        }
    }

    func unregisterAll() {
        hotKeyRefs.values.forEach { UnregisterEventHotKey($0) }
        hotKeyRefs.removeAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    private func handle(event: EventRef?) -> OSStatus {
        guard let event else { return noErr }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr,
              let action = ShortcutAction(rawValue: Int(hotKeyID.id))
        else {
            return status
        }

        let eventKind = GetEventKind(event)
        callback?(action, eventKind == UInt32(kEventHotKeyPressed))
        return noErr
    }

    deinit {
        unregisterAll()
    }
}
