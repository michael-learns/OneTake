import SwiftUI

struct MenuBarView: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            captureSection
            Divider()
            optionsSection
            Divider()
            actionsSection
        }
        .padding(14)
        .frame(width: 340)
        .onAppear {
            appState.refreshMicrophones()
            appState.installMainWindowPresenter { [weak appState] section in
                appState?.selectedAppSection = section
                openWindow(id: "main-window", value: "main")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("SuperScrec")
                    .font(.headline)

                Spacer()

                Text(appState.recordingState.isActivelyRecording ? "Recording" : "Ready")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(appState.statusMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private var captureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Capture")

            LabeledContent("Source") {
                Picker("Source", selection: $appState.selectedTargetID) {
                    if appState.availableTargets.isEmpty {
                        Text("No source available").tag(Optional<String>.none)
                    } else {
                        ForEach(appState.availableTargets) { target in
                            Text(target.title).tag(Optional(target.id))
                        }
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }

            LabeledContent("Preset") {
                Picker("Preset", selection: $appState.exportPreset) {
                    ForEach(ExportPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 170)
                .disabled(appState.recordingState.isActivelyRecording)
            }

            LabeledContent("Zoom") {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(String(format: "%.1f", Double(activeZoomScale)))x")
                    Text(appState.zoomShortcutDisplayCompact)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Button("Refresh Sources") {
                Task { await appState.refreshSources() }
            }
            .controlSize(.small)
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Options")

            Toggle("Camera overlay", isOn: Binding(
                get: { appState.cameraEnabled },
                set: { _ in appState.toggleCamera() }
            ))

            Toggle("Microphone", isOn: Binding(
                get: { appState.microphoneEnabled },
                set: { _ in appState.toggleMicrophone() }
            ))

            LabeledContent("Mic source") {
                Picker("Mic source", selection: Binding(
                    get: { appState.selectedMicrophoneSelection.id },
                    set: { appState.updateMicrophoneSelection(MicrophoneSelection(id: $0)) }
                )) {
                    ForEach(appState.availableMicrophones) { microphone in
                        Text(microphone.name).tag(microphone.id)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .disabled(!appState.microphoneEnabled)
            }

            Toggle("System audio", isOn: $appState.systemAudioEnabled)
                .disabled(appState.recordingState.isActivelyRecording)
            LabeledContent("Audio scope") {
                Picker("Audio scope", selection: Binding(
                    get: { appState.systemAudioCaptureMode },
                    set: { appState.updateSystemAudioCaptureMode($0) }
                )) {
                    ForEach(SystemAudioCaptureMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .disabled(
                    !appState.systemAudioEnabled
                        || appState.recordingState.isActivelyRecording
                        || !appState.wholeMacSystemAudioSupported
                )
            }
            if appState.systemAudioEnabled {
                Text(appState.wholeMacSystemAudioSupported
                    ? "Audio scope applies next recording."
                    : "Whole Mac audio requires macOS 14.2 or later.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Toggle("Click highlight", isOn: $appState.clickHighlightEnabled)
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(primaryActionTitle) {
                appState.toggleRecording()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(appState.recordingState.isActivelyRecording ? .red : .accentColor)
            .frame(maxWidth: .infinity)

            HStack {
                Button("Settings") { appState.openSettings() }
                Button("Permissions") { appState.openPermissionCenter() }
                Button("Folder") { appState.openSaveFolder() }
            }
            .controlSize(.small)

            if appState.lastOutputURL != nil {
                Button("Reveal Last Recording") {
                    appState.revealLastRecording()
                }
                .controlSize(.small)
            }

            Button(quitActionTitle, role: .destructive) {
                appState.quitApplication()
            }
            .controlSize(.small)
        }
    }

    private var primaryActionTitle: String {
        switch appState.recordingState {
        case .idle, .failed: return "Start Recording"
        case .countdown: return "Cancel Countdown"
        case .recording, .stopping: return "Stop Recording"
        }
    }

    private var quitActionTitle: String {
        switch appState.recordingState {
        case .recording, .stopping: return "Finish Recording & Quit"
        case .countdown: return "Cancel & Quit"
        case .idle, .failed: return "Quit SuperScrec"
        }
    }

    private var activeZoomScale: CGFloat {
        appState.overlayPreviewState.activeZoomScale > appState.selectedZoomScale
            ? appState.overlayPreviewState.activeZoomScale
            : appState.selectedZoomScale
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }
}
