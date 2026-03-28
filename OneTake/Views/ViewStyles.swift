import SwiftUI

// MARK: - Font
// SF Pro for UI text. SF Mono reserved for data: timecodes, values, shortcuts, eyebrows.

extension Font {
    /// Default UI font — SF Pro. Use appMonoFont where SF Mono is explicitly wanted.
    static func appFont(_ size: CGFloat, weight: Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    /// Monospaced UI font — SF Mono. Used in main window chrome, data values, labels.
    static func appMonoFont(_ size: CGFloat, weight: Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func appDataFont(_ size: CGFloat, weight: Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Colors

extension Color {
    // ─── Brand — tally red. Record state, wordmark, live indicator only. ──
    static let appBrand       = Color(red: 0.898, green: 0.098, blue: 0.059)  // #E5190F
    static let appBrandStrong = Color(red: 0.720, green: 0.070, blue: 0.040)  // #B81209

    // ─── Text (for white surfaces) ───────────────────────────────────────
    static let appTextPrimary   = Color(red: 0.15, green: 0.44, blue: 0.85)  // rich blue #2670D9
    static let appTextSecondary = Color(red: 0.15, green: 0.44, blue: 0.85).opacity(0.80)
    static let appTextTertiary  = Color(red: 0.15, green: 0.44, blue: 0.85).opacity(0.60)

    // ─── Cards / cells ────────────────────────────────────────────────────
    static let appCard       = Color(red: 0.15, green: 0.44, blue: 0.85).opacity(0.06)
    static let appCardBorder = Color(red: 0.15, green: 0.44, blue: 0.85).opacity(0.20)
    static let appDivider    = Color(red: 0.15, green: 0.44, blue: 0.85).opacity(0.18)

    // ─── Accent — sky blue ────────────────────────────────────────────────
    static let appAccent     = Color(red: 0.15, green: 0.44, blue: 0.85)  // #2670D9
    static let appAccentSoft = Color(red: 0.15, green: 0.44, blue: 0.85).opacity(0.12)

    // ─── App background — white ──────────────────────────────────────────
    static let appBackground = Color.white

    // ─── Glass tint (kept for HUD / sheets that still use material) ───────
    static let appGlassTint  = Color(red: 0.051, green: 0.051, blue: 0.051).opacity(0.96)

    // ─── HUD-only ────────────────────────────────────────────────────────
    static let appSurface    = Color(white: 0.08)
}

// MARK: - GlassCard

struct GlassCard<Content: View>: View {
    let cornerRadius: CGFloat
    let padding: CGFloat
    let content: Content

    init(cornerRadius: CGFloat = 20, padding: CGFloat = 20, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.appCard)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(Color.appCardBorder, lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.10), radius: 12, y: 2)
            }
    }
}

// MARK: - AppInfoRow

struct AppInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.appMonoFont(12))
                .foregroundStyle(Color.appTextSecondary)
            Spacer(minLength: 16)
            Text(value)
                .multilineTextAlignment(.trailing)
                .font(.appMonoFont(12, weight: .medium))
                .foregroundStyle(Color.appTextPrimary)
        }
    }
}

// MARK: - AppPanelDivider

struct AppPanelDivider: View {
    var body: some View {
        Divider()
            .overlay(Color.appDivider)
    }
}

// MARK: - AppSectionEyebrow

struct AppSectionEyebrow: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.appMonoFont(11, weight: .semibold))
            .foregroundStyle(Color.appTextSecondary)
    }
}

typealias AppSectionLabel = AppSectionEyebrow

// MARK: - AppControlRow

struct AppControlRow<Content: View>: View {
    let label: String
    let content: Content

    init(label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.appFont(13, weight: .medium))
                .foregroundStyle(Color.appTextPrimary)
            Spacer(minLength: 8)
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .overlay(
            Rectangle()
                .fill(Color.appDivider)
                .frame(height: 0.5),
            alignment: .bottom
        )
    }
}

// MARK: - Button Styles

/// Primary: flat white fill, no gradient.
struct SkeuPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    struct StyleBody: View {
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .font(.appFont(13, weight: .semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(configuration.isPressed ? 0.85 : 1.0))
                        .shadow(color: .black.opacity(configuration.isPressed ? 0 : 0.08), radius: 4, y: 1)
                }
                .foregroundStyle(Color(red: 0.051, green: 0.051, blue: 0.051))
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(.spring(response: 0.18, dampingFraction: 0.75), value: configuration.isPressed)
        }
    }
}

/// Secondary: flat transparent fill, outlined.
struct SkeuSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    struct StyleBody: View {
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .font(.appFont(13, weight: .medium))
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        }
                }
                .foregroundStyle(Color.white)
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(.spring(response: 0.18, dampingFraction: 0.75), value: configuration.isPressed)
        }
    }
}

/// Destructive: flat red tint, border.
struct SkeuDestructiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    struct StyleBody: View {
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .font(.appFont(13, weight: .medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.appBrand.opacity(configuration.isPressed ? 0.20 : 0.08))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.appBrand.opacity(0.40), lineWidth: 1)
                        }
                }
                .foregroundStyle(Color.appBrand)
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(.spring(response: 0.18, dampingFraction: 0.75), value: configuration.isPressed)
        }
    }
}

/// Record button: idle = flat white; recording = flat brand red with glow.
struct RecordButtonStyle: ButtonStyle {
    let isRecording: Bool

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration, isRecording: isRecording)
    }

    struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        let isRecording: Bool

        var body: some View {
            configuration.label
                .font(.appFont(15, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background {
                    if isRecording {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.appBrand.opacity(configuration.isPressed ? 0.85 : 1.0))
                            .shadow(color: Color.appBrand.opacity(0.35), radius: 12, y: 3)
                    } else {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(configuration.isPressed ? 0.88 : 1.0))
                            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                    }
                }
                .foregroundStyle(isRecording ? Color.white : Color(red: 0.051, green: 0.051, blue: 0.051))
                .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
                .animation(.spring(response: 0.18, dampingFraction: 0.75), value: configuration.isPressed)
        }
    }
}

// MARK: - Toggle Style

struct PhysicalToggleTrack: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            // Recessed track
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isOn
                            ? [Color.appAccent, Color.appAccent.opacity(0.85)]
                            : [Color.white.opacity(0.28), Color.white.opacity(0.20)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.black.opacity(isOn ? 0.18 : 0.12), lineWidth: 1)
                        .blendMode(.multiply)
                }
                .frame(width: 38, height: 22)

            // Raised thumb
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white, Color(white: 0.95)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 18, height: 18)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1.5)
                .offset(x: isOn ? 8 : -8)
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isOn)
    }
}

struct PhysicalToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            PhysicalToggleTrack(isOn: configuration.isOn)
                .onTapGesture { configuration.isOn.toggle() }
        }
    }
}

// MARK: - Badge

struct AppBadge: View {
    let title: String
    let color: Color

    var body: some View {
        Text(title)
            .font(.appFont(10, weight: .semibold))
            .tracking(0.2)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background {
                Capsule()
                    .fill(color.opacity(0.12))
                    .overlay {
                        Capsule()
                            .stroke(color.opacity(0.40), lineWidth: 1)
                    }
            }
    }
}

// MARK: - Terminal Components

/// 1px horizontal hairline divider.
struct TerminalDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.appDivider)
            .frame(height: 1)
    }
}

/// 1px vertical hairline divider.
struct TerminalVDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.appDivider)
            .frame(width: 1)
    }
}

/// Small ALL-CAPS cell label — used as the top-left eyebrow inside grid cells.
struct GridCellLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .tracking(1.5)
            .foregroundStyle(Color.appTextTertiary)
    }
}

/// Outline-only button — 1px white border, no fill; hover = white bg + blue text; press = white bg + black text.
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(1.2)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .foregroundStyle(
                    (configuration.isPressed || isHovered) ? Color.white : Color.appTextPrimary
                )
                .background {
                    Rectangle()
                        .fill(
                            configuration.isPressed ? Color.appAccent.opacity(0.85) :
                            isHovered ? Color.appAccent : Color.clear
                        )
                        .overlay {
                            Rectangle()
                                .stroke(Color.appTextPrimary.opacity(0.50), lineWidth: 1)
                        }
                }
                .animation(.easeInOut(duration: 0.08), value: configuration.isPressed)
                .animation(.easeInOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// Full-width terminal record button — outline when idle, filled when recording.
struct TerminalRecordButtonStyle: ButtonStyle {
    let isRecording: Bool

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration, isRecording: isRecording)
    }

    struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        let isRecording: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .tracking(2.5)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .foregroundStyle(
                    isRecording
                        ? Color.white
                        : (isHovered || configuration.isPressed) ? Color.white : Color.appTextPrimary
                )
                .background {
                    Rectangle()
                        .fill(isRecording
                            ? (configuration.isPressed ? Color.appBrand.opacity(0.85) : Color.appBrand)
                            : (configuration.isPressed ? Color.appAccent.opacity(0.85) :
                               isHovered ? Color.appAccent : Color.clear))
                        .overlay {
                            Rectangle()
                                .stroke(Color.appTextPrimary.opacity(0.50), lineWidth: 1)
                        }
                }
                .animation(.easeInOut(duration: 0.08), value: configuration.isPressed)
                .animation(.easeInOut(duration: 0.10), value: isRecording)
                .animation(.easeInOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// Terminal-style segmented control — outline box, hairline-divided cells,
/// active cell = white fill + black text, inactive = transparent + white text.
struct TerminalSegmentedControl<T: Hashable>: View {
    @Binding var selection: T
    let options: [(value: T, label: String)]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let isSelected = selection == option.value
                Button {
                    withAnimation(.easeInOut(duration: 0.10)) { selection = option.value }
                } label: {
                    Text(option.label)
                        .font(.system(size: 10, weight: isSelected ? .semibold : .regular, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(isSelected ? Color.white : Color.appTextPrimary.opacity(0.65))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(isSelected ? Color.appTextPrimary : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .animation(.easeInOut(duration: 0.10), value: selection)

                if index < options.count - 1 {
                    TerminalVDivider()
                }
            }
        }
        .overlay {
            Rectangle().stroke(Color.appTextPrimary.opacity(0.55), lineWidth: 1).allowsHitTesting(false)
        }
    }
}

/// Tappable grid cell — hover = white background + blue text; press = dim flash.
struct TerminalCellButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(
                    configuration.isPressed ? Color.appAccent.opacity(0.15) :
                    isHovered ? Color.appAccent.opacity(0.10) : Color.clear
                )
                .animation(.easeInOut(duration: 0.08), value: configuration.isPressed)
                .animation(.easeInOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

// MARK: - Legacy aliases (kept so FloatingHUDView compiles unchanged)

typealias FlatPrimaryButtonStyle = SkeuPrimaryButtonStyle
typealias FlatSecondaryButtonStyle = SkeuSecondaryButtonStyle
typealias FlatDestructiveButtonStyle = SkeuDestructiveButtonStyle
typealias LiquidToggleStyle = PhysicalToggleStyle
typealias FlatBadge = AppBadge
typealias GlassPanel = GlassCard

/// Deprecated — kept for backward compatibility.
struct FlatCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        GlassCard(padding: 16) { content }
    }
}

/// Deprecated InfoRow alias.
typealias InfoRow = AppInfoRow
