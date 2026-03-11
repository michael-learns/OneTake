import SwiftUI

struct PermissionCenterView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            VStack(alignment: .leading, spacing: 10) {
                ForEach(appState.permissionCenterRows) { requirement in
                    PermissionCenterRowView(
                        requirement: requirement,
                        performPrimaryAction: {
                            await appState.performPrimaryPermissionAction(for: requirement.kind)
                        },
                        refresh: {
                            await appState.refreshPermissionCenter()
                        }
                    )
                }
            }

            HStack {
                Button("Refresh Status") {
                    Task { await appState.refreshPermissionCenter() }
                }
                .buttonStyle(FlatPrimaryButtonStyle())

                Spacer()

                if !appState.blockingPermissionsForCurrentRecordingAttempt.isEmpty {
                    Text(footerText)
                        .font(.appFont(12))
                        .foregroundStyle(Color.appTextSecondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 200)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Permissions")
                .font(.appFont(22, weight: .bold))
                .foregroundStyle(Color.appTextPrimary)

            Text(headerText)
                .font(.appFont(12))
                .foregroundStyle(Color.appTextSecondary)
        }
    }

    private var headerText: String {
        let blockers = appState.blockingPermissionsForCurrentRecordingAttempt
        if appState.permissionState.screenRecording == .restartRequired {
            return appState.systemAudioEnabled
                ? "Screen & System Audio Recording was enabled, but macOS will not apply it to the current app session. Quit and reopen SuperScrec, then refresh if needed."
                : "Screen Recording was enabled, but macOS will not apply it to the current app session. Quit and reopen SuperScrec, then refresh if needed."
        }
        if blockers.isEmpty {
            return "SuperScrec can't change macOS permissions for you, but it can guide you to the exact System Settings screen and refresh status after you return."
        }
        let titles = blockers.map(\.title).joined(separator: ", ")
        if appState.systemAudioEnabled {
            return appState.systemAudioCaptureMode == .wholeMac
                ? "Recording is blocked by: \(titles). Enable Screen Recording so SuperScrec can capture video and whole-Mac audio, then refresh status here."
                : "Recording is blocked by: \(titles). Enable Screen Recording so SuperScrec can capture video and source-scoped system audio, then refresh status here."
        }
        return "Recording is blocked by: \(titles). Enable them in System Settings, then refresh status here."
    }

    private var footerText: String {
        appState.permissionState.screenRecording == .restartRequired
            ? "Recording is blocked until SuperScrec is reopened."
            : (appState.systemAudioEnabled
                ? "Recording blocked until screen/system-audio access is authorized."
                : "Recording blocked until required permissions are authorized.")
    }
}

private struct PermissionCenterRowView: View {
    let requirement: PermissionRequirement
    let performPrimaryAction: () async -> Void
    let refresh: () async -> Void

    var body: some View {
        GlassPanel(cornerRadius: 22, padding: 16) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    titleRow
                    statusText
                    descriptionText
                }

                Spacer(minLength: 14)

                VStack(alignment: .trailing, spacing: 6) {
                    primaryButton
                    if requirement.showsRefreshAction {
                        refreshButton
                    }
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            Text(requirement.kind.title)
                .font(.appFont(14, weight: .semibold))
            FlatBadge(title: requirement.badgeTitle, color: badgeColor)
        }
    }

    private var statusText: some View {
        Text(requirement.statusTitle)
            .font(.appFont(12, weight: .semibold))
            .foregroundStyle(statusColor)
    }

    private var descriptionText: some View {
        Text(requirement.description)
            .font(.appFont(12))
            .foregroundStyle(Color.appTextSecondary)
    }

    private var primaryButton: some View {
        Group {
            if requirement.status == .authorized {
                Button(requirement.primaryActionTitle) {
                    Task { await performPrimaryAction() }
                }
                .buttonStyle(FlatSecondaryButtonStyle())
            } else {
                Button(requirement.primaryActionTitle) {
                    Task { await performPrimaryAction() }
                }
                .buttonStyle(FlatPrimaryButtonStyle())
            }
        }
    }

    private var refreshButton: some View {
        Button("I Enabled It") {
            Task { await refresh() }
        }
        .buttonStyle(FlatSecondaryButtonStyle())
    }

    private var badgeColor: Color {
        if requirement.blocksRecording { return .orange }
        if requirement.isRequiredForCurrentTask { return .appAccent }
        return Color(white: 0.4)
    }

    private var statusColor: Color {
        switch requirement.status {
        case .authorized:            return .green
        case .notDetermined:         return .appAccent
        case .restartRequired:       return .orange
        case .denied, .unknown:      return .orange
        }
    }

    private var borderColor: Color {
        requirement.blocksRecording ? Color.orange.opacity(0.4) : Color.appCardBorder
    }
}
