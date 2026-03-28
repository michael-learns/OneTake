import AppKit
import Carbon
import Foundation

enum ZoomHotkeyMode: String, CaseIterable, Codable, Identifiable {
    case combo
    case modifierOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .combo:
            return "Shortcut Combo"
        case .modifierOnly:
            return "Hold Modifier"
        }
    }
}

enum ZoomModifierKey: String, CaseIterable, Codable, Identifiable {
    case shift
    case function

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shift:
            return "Shift"
        case .function:
            return "Fn"
        }
    }

    var compactTitle: String {
        switch self {
        case .shift:
            return "⇧"
        case .function:
            return "Fn"
        }
    }

    var eventFlags: NSEvent.ModifierFlags {
        switch self {
        case .shift:
            return .shift
        case .function:
            return .function
        }
    }
}

struct ZoomHotkeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var keyDisplay: String

    static let `default` = ZoomHotkeyCombo(
        keyCode: 6,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyDisplay: "Z"
    )

    func displayString(style: ShortcutDisplayStyle) -> String {
        ShortcutDisplayFormatter.string(for: self, style: style)
    }
}

struct ZoomHotkeyPreference: Codable, Equatable {
    var mode: ZoomHotkeyMode
    var combo: ZoomHotkeyCombo
    var modifier: ZoomModifierKey

    static let `default` = ZoomHotkeyPreference(
        mode: .combo,
        combo: .default,
        modifier: .shift
    )

    func displayString(style: ShortcutDisplayStyle) -> String {
        switch mode {
        case .combo:
            combo.displayString(style: style)
        case .modifierOnly:
            ShortcutDisplayFormatter.string(for: modifier, style: style)
        }
    }
}

enum ShortcutDisplayStyle {
    case long
    case compact
}

enum ShortcutDisplayFormatter {
    static func string(for combo: ZoomHotkeyCombo, style: ShortcutDisplayStyle) -> String {
        let modifierParts = modifierParts(from: combo.modifiers, style: style)
        switch style {
        case .long:
            return (modifierParts + [combo.keyDisplay]).joined(separator: " + ")
        case .compact:
            return modifierParts.joined() + combo.keyDisplay
        }
    }

    static func string(for modifier: ZoomModifierKey, style: ShortcutDisplayStyle) -> String {
        switch style {
        case .long:
            return modifier.title
        case .compact:
            return modifier.compactTitle
        }
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        let deviceIndependentFlags = flags.intersection(.deviceIndependentFlagsMask)
        var carbonFlags: UInt32 = 0

        if deviceIndependentFlags.contains(.control) {
            carbonFlags |= UInt32(controlKey)
        }
        if deviceIndependentFlags.contains(.option) {
            carbonFlags |= UInt32(optionKey)
        }
        if deviceIndependentFlags.contains(.command) {
            carbonFlags |= UInt32(cmdKey)
        }
        if deviceIndependentFlags.contains(.shift) {
            carbonFlags |= UInt32(shiftKey)
        }

        return carbonFlags
    }

    static func keyDisplay(for event: NSEvent) -> String? {
        guard let characters = event.charactersIgnoringModifiers?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              characters.isEmpty == false
        else {
            return nil
        }

        return characters.uppercased()
    }

    static func isRecordableKeyCode(_ keyCode: UInt32) -> Bool {
        !modifierKeyCodes.contains(UInt16(keyCode))
    }

    private static func modifierParts(from carbonModifiers: UInt32, style: ShortcutDisplayStyle) -> [String] {
        var parts: [String] = []

        if carbonModifiers & UInt32(controlKey) != 0 {
            parts.append(style == .compact ? "⌃" : "Control")
        }
        if carbonModifiers & UInt32(optionKey) != 0 {
            parts.append(style == .compact ? "⌥" : "Option")
        }
        if carbonModifiers & UInt32(shiftKey) != 0 {
            parts.append(style == .compact ? "⇧" : "Shift")
        }
        if carbonModifiers & UInt32(cmdKey) != 0 {
            parts.append(style == .compact ? "⌘" : "Command")
        }

        return parts
    }

    private static let modifierKeyCodes: Set<UInt16> = [
        UInt16(kVK_Shift),
        UInt16(kVK_RightShift),
        UInt16(kVK_Control),
        UInt16(kVK_RightControl),
        UInt16(kVK_Option),
        UInt16(kVK_RightOption),
        UInt16(kVK_Command),
        UInt16(kVK_RightCommand),
        UInt16(kVK_Function)
    ]
}

enum ZoomHotkeyPreferenceStore {
    private static let userDefaultsKey = "OneTake.zoomHotkeyPreference"
    private static let legacyUserDefaultsKey = "SuperScrec.zoomHotkeyPreference"

    static func load() -> ZoomHotkeyPreference {
        for key in [userDefaultsKey, legacyUserDefaultsKey] {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let preference = try? JSONDecoder().decode(ZoomHotkeyPreference.self, from: data)
            else {
                continue
            }

            return preference
        }

        return .default
    }

    static func save(_ preference: ZoomHotkeyPreference) {
        guard let data = try? JSONEncoder().encode(preference) else { return }
        UserDefaults.standard.set(data, forKey: userDefaultsKey)
    }
}
