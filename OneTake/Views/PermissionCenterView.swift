import SwiftUI

struct PermissionCenterView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            VStack(spacing: 8) {
                ForEach(appState.permissionCenterRows) { requirement in
                    PermissionRowView(
                        requirement: requirement,
                        performPrimaryAction: {
                            await appState.performPrimaryPermissionAction(for: requirement.kind)
                        },
                        refresh: {
                            await appState.confirmPermissionEnabled(for: requirement.kind)
                        }
                    )
                }
            }

            HStack {
                Button("REFRESH STATUS") {
                    Task { await appState.refreshPermissionCenter() }
                }
                .buttonStyle(OutlineButtonStyle())

                Spacer()

                if !appState.blockingPermissionsForCurrentRecordingAttempt.isEmpty {
                    Text(footerText.uppercased())
                        .font(.system(size: 9, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(Color.appTextTertiary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 220)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PERMISSIONS")
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .tracking(3.0)
                .foregroundStyle(Color.appTextPrimary)

            Text(headerText.uppercased())
                .font(.system(size: 10, design: .monospaced))
                .tracking(0.3)
                .foregroundStyle(Color.appTextSecondary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var headerText: String {
        let blockers = appState.blockingPermissionsForCurrentRecordingAttempt
        if appState.permissionState.screenRecording == .restartRequired {
            return appState.systemAudioEnabled
                ? "Screen & System Audio Recording was enabled, but macOS will not apply it to the current app session. Quit and reopen OneTake, then refresh if needed."
                : "Screen Recording was enabled, but macOS will not apply it to the current app session. Quit and reopen OneTake, then refresh if needed."
        }
        if blockers.isEmpty {
            return "OneTake can't change macOS permissions for you, but it can guide you to the exact System Settings screen and refresh status after you return."
        }
        let titles = blockers.map(\.title).joined(separator: ", ")
        if appState.systemAudioEnabled {
            return appState.systemAudioCaptureMode == .wholeMac
                ? "Recording is blocked by: \(titles). Enable Screen Recording so OneTake can capture video and whole-Mac audio, then refresh status here."
                : "Recording is blocked by: \(titles). Enable Screen Recording so OneTake can capture video and source-scoped system audio, then refresh status here."
        }
        return "Recording is blocked by: \(titles). Enable them in System Settings, then refresh status here."
    }

    private var footerText: String {
        appState.permissionState.screenRecording == .restartRequired
            ? "Recording is blocked until OneTake is reopened."
            : (appState.systemAudioEnabled
                ? "Recording blocked until screen/system-audio access is authorized."
                : "Recording blocked until required permissions are authorized.")
    }
}

// MARK: - Permission Row

private struct PermissionRowView: View {
    let requirement: PermissionRequirement
    let performPrimaryAction: () async -> Void
    let refresh: () async -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Title row
            HStack(spacing: 10) {
                Text(statusDot)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(dotOpacity)

                Text(requirement.kind.title.uppercased())
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Color.appTextPrimary)

                Spacer()

                Text(requirement.badgeTitle.uppercased())
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(Color.appTextTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.04))

            TerminalDivider()

            // Status + description
            VStack(alignment: .leading, spacing: 4) {
                Text(requirement.statusTitle.uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(statusTextOpacity)

                Text(requirement.description)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            TerminalDivider()

            // Action buttons
            HStack(spacing: 8) {
                Spacer()

                if requirement.showsRefreshAction {
                    Button("I ENABLED IT") {
                        Task { await refresh() }
                    }
                    .buttonStyle(OutlineButtonStyle())
                }

                Button(requirement.primaryActionTitle.uppercased()) {
                    Task { await performPrimaryAction() }
                }
                .buttonStyle(OutlineButtonStyle())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .overlay {
            Rectangle().stroke(borderColor, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var statusDot: String {
        switch requirement.status {
        case .authorized:                    return "●"
        case .notDetermined, .restartRequired: return "○"
        case .denied, .unknown:              return "○"
        }
    }

    private var dotOpacity: Color {
        switch requirement.status {
        case .authorized:       return Color.white
        case .restartRequired:  return Color.white.opacity(0.55)
        default:                return Color.white.opacity(0.25)
        }
    }

    private var statusTextOpacity: Color {
        switch requirement.status {
        case .authorized:       return Color.white
        case .restartRequired:  return Color.appTextSecondary
        default:                return Color.appTextSecondary
        }
    }

    private var borderColor: Color {
        requirement.blocksRecording
            ? Color.white.opacity(0.35)
            : Color.appDivider
    }
}
