import SwiftUI

// MARK: - Font

extension Font {
    static func appFont(_ size: CGFloat, weight: Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Colors

extension Color {
    static let appBackgroundTop = Color(red: 0.10, green: 0.11, blue: 0.12)
    static let appBackgroundBottom = Color(red: 0.06, green: 0.07, blue: 0.08)
    static let appBackground = Color(red: 0.08, green: 0.085, blue: 0.095)
    static let appSurface = Color.white.opacity(0.07)
    static let appSurfaceStrong = Color.white.opacity(0.10)
    static let appCardBorder = Color.white.opacity(0.12)
    static let appDivider = Color.white.opacity(0.08)
    static let appAccent = Color(red: 0.43, green: 0.74, blue: 0.60)
    static let appAccentStrong = Color(red: 0.30, green: 0.59, blue: 0.46)
    static let appTextPrimary = Color.white.opacity(0.96)
    static let appTextSecondary = Color.white.opacity(0.68)
    static let appTextTertiary = Color.white.opacity(0.48)
}

// MARK: - Shell

struct AppBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.appBackgroundTop, .appBackgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            LinearGradient(
                colors: [Color.white.opacity(0.04), .clear, Color.black.opacity(0.12)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

struct GlassPanel<Content: View>: View {
    let cornerRadius: CGFloat
    let padding: CGFloat
    let content: Content

    init(cornerRadius: CGFloat = 22, padding: CGFloat = 18, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.06), Color.white.opacity(0.02)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(Color.appCardBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.16), radius: 14, y: 8)
            )
    }
}

struct AppPanelDivider: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.clear, Color.appDivider, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1)
    }
}

struct AppControlRow<Content: View>: View {
    let label: String
    let content: Content

    init(label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 14) {
            Text(label)
                .font(.appFont(13, weight: .medium))
                .foregroundStyle(Color.appTextPrimary)
            Spacer(minLength: 12)
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
        )
    }
}

struct AppSectionEyebrow: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.appFont(11, weight: .semibold))
            .tracking(1.1)
            .foregroundStyle(Color.appTextTertiary)
            .textCase(.uppercase)
    }
}

// MARK: - Button Styles

struct FlatPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.appFont(13, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(configuration.isPressed ? Color.appAccentStrong : Color.appAccent)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .foregroundStyle(.white)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct FlatSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.appFont(13, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(configuration.isPressed ? Color.white.opacity(0.10) : Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.appCardBorder, lineWidth: 1)
                    )
            )
            .foregroundStyle(Color.appTextPrimary)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct FlatDestructiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.appFont(13, weight: .medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(configuration.isPressed ? Color.red.opacity(0.18) : Color.red.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.red.opacity(0.28), lineWidth: 1)
                    )
            )
            .foregroundStyle(Color.white)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Full-width record/stop button — red when recording, teal when idle.
struct RecordButtonStyle: ButtonStyle {
    let isRecording: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.appFont(13, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        isRecording
                            ? (configuration.isPressed ? Color.red.opacity(0.82) : Color.red.opacity(0.92))
                            : (configuration.isPressed ? Color.appAccentStrong : Color.appAccent)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .foregroundStyle(.white)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Card

struct FlatCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        GlassPanel(padding: 20) { content }
    }
}

// MARK: - Badge
// Tinted background with hairline border.

struct FlatBadge: View {
    let title: String
    let color: Color

    var body: some View {
        Text(title)
            .font(.appFont(10, weight: .semibold))
            .tracking(0.5)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .foregroundStyle(.white)
            .background(color.opacity(0.16))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(color.opacity(0.24), lineWidth: 1)
            )
    }
}
