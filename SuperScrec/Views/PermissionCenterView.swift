import SwiftUI

struct PermissionCenterView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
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
            }

            footer
        }
        .padding(24)
        .frame(width: 620, height: 520)
        .background(
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color(nsColor: .underPageBackgroundColor)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Permission Center")
                .font(.system(size: 24, weight: .semibold, design: .rounded))

            Text(headerText)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack {
            Button("Refresh Status") {
                Task { await appState.refreshPermissionCenter() }
            }

            Spacer()

            Button("Done") {
                appState.closePermissionCenter()
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var headerText: String {
        let blockers = appState.blockingPermissionsForCurrentRecordingAttempt
        if blockers.isEmpty {
            return "SuperScrec can’t change macOS permissions for you, but it can guide you back to the exact place to allow them."
        }

        let titles = blockers.map(\.title).joined(separator: ", ")
        return "Recording is currently blocked by: \(titles). Enable them in System Settings, then come back and refresh."
    }
}

private struct PermissionCenterRowView: View {
    let requirement: PermissionRequirement
    let performPrimaryAction: () async -> Void
    let refresh: () async -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                titleRow
                statusText
                descriptionText
            }

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 8) {
                primaryButton
                if requirement.showsRefreshAction {
                    refreshButton
                }
            }
        }
        .padding(16)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
    }

    private var titleRow: some View {
        HStack(spacing: 10) {
            Text(requirement.kind.title)
                .font(.system(size: 15, weight: .semibold))

            Text(requirement.badgeTitle)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(badgeColor, in: Capsule())
        }
    }

    private var statusText: some View {
        Text(requirement.statusTitle)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(statusColor)
    }

    private var descriptionText: some View {
        Text(requirement.description)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
    }

    private var primaryButton: some View {
        Group {
            if requirement.status == .authorized {
                Button(requirement.primaryActionTitle) {
                    Task { await performPrimaryAction() }
                }
                .buttonStyle(.bordered)
            } else {
                Button(requirement.primaryActionTitle) {
                    Task { await performPrimaryAction() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var refreshButton: some View {
        Button("I Enabled It") {
            Task { await refresh() }
        }
        .buttonStyle(.bordered)
    }

    private var badgeColor: Color {
        if requirement.blocksRecording {
            return Color.orange.opacity(0.18)
        }
        if requirement.isRequiredForCurrentTask {
            return Color.accentColor.opacity(0.18)
        }
        return Color.primary.opacity(0.08)
    }

    private var statusColor: Color {
        switch requirement.status {
        case .authorized:
            return .green
        case .notDetermined:
            return .accentColor
        case .denied, .unknown:
            return .orange
        }
    }

    private var borderColor: Color {
        requirement.blocksRecording ? Color.orange.opacity(0.5) : Color.white.opacity(0.12)
    }
}
