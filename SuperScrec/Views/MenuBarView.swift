import SwiftUI

struct MenuBarView: View {
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            zoomHint
            sourceSection
            optionsSection
            actionsSection
        }
        .padding(18)
        .frame(width: 360)
        .background(.ultraThinMaterial)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("SuperScrec")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Text(appState.statusMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Text(appState.recordingState.isActivelyRecording ? "REC" : "READY")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(appState.recordingState.isActivelyRecording ? Color.red.opacity(0.18) : Color.primary.opacity(0.08))
                .clipShape(Capsule())
        }
    }

    private var zoomHint: some View {
        HStack(spacing: 10) {
            Text("Hold \(appState.zoomShortcutDisplayCompact) to zoom at \(String(format: "%.1f", Double(activeZoomScale)))x")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(appState.isZoomHotkeyHeld ? Color.accentColor : .secondary)
            Spacer()
            Text("Cycle: ⌃⌥⌘]")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Source")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") {
                    Task { await appState.refreshSources() }
                }
                .buttonStyle(.borderless)
            }

            Picker("Source", selection: $appState.selectedTargetID) {
                ForEach(appState.availableTargets) { target in
                    VStack(alignment: .leading) {
                        Text(target.title)
                        Text(target.detail).font(.caption2)
                    }
                    .tag(Optional(target.id))
                }
            }
            .pickerStyle(.menu)

            Picker("Preset", selection: $appState.exportPreset) {
                ForEach(ExportPreset.allCases) { preset in
                    Text(preset.title)
                        .tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .disabled(appState.recordingState.isActivelyRecording)
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Camera overlay", isOn: Binding(
                get: { appState.cameraEnabled },
                set: { _ in appState.toggleCamera() }
            ))

            Toggle("Microphone", isOn: Binding(
                get: { appState.microphoneEnabled },
                set: { _ in appState.toggleMicrophone() }
            ))

            Toggle("System audio", isOn: $appState.systemAudioEnabled)
            Toggle("Click highlight", isOn: $appState.clickHighlightEnabled)

            HStack {
                Text("Zoom")
                Spacer()
                Button("Cycle") {
                    appState.cycleZoomLevel()
                }
            }
            .font(.system(size: 13, weight: .medium))
        }
        .toggleStyle(.switch)
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                appState.toggleRecording()
            } label: {
                Text(primaryActionTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            HStack {
                Button("Settings") {
                    openSettings()
                }
                Button("Permissions") {
                    appState.openPermissionCenter()
                }
                Button("Folder") {
                    appState.openSaveFolder()
                }
            }

            if appState.lastOutputURL != nil {
                Button("Reveal Last Recording") {
                    appState.revealLastRecording()
                }
                .buttonStyle(.link)
            }

            Divider()

            Button(role: .destructive) {
                appState.quitApplication()
            } label: {
                Text(quitActionTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private var primaryActionTitle: String {
        switch appState.recordingState {
        case .idle, .failed:
            return "Start Recording"
        case .countdown:
            return "Cancel Countdown"
        case .recording, .stopping:
            return "Stop Recording"
        }
    }

    private var activeZoomScale: CGFloat {
        appState.overlayPreviewState.activeZoomScale > appState.selectedZoomScale
            ? appState.overlayPreviewState.activeZoomScale
            : appState.selectedZoomScale
    }

    private var quitActionTitle: String {
        switch appState.recordingState {
        case .recording, .stopping:
            return "Finish Recording & Quit"
        case .countdown:
            return "Cancel & Quit"
        case .idle, .failed:
            return "Quit SuperScrec"
        }
    }
}
